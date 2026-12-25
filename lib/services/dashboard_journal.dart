import 'dart:convert';

import 'package:drift/drift.dart';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/ai_proposal.dart';
import '../domain/clock.dart';
import '../domain/task.dart';
import 'dashboard_sheet.dart';

/// One change of DASHBOARD AZIONI made from this device.
final class JournalEntry {
  const JournalEntry(this.taskId, this.at, this.change, {this.proposal = true});
  final String taskId;

  /// False when the task had been accepted: undoing reopens it as a task.
  final bool proposal;
  final DateTime at;
  final DashboardChange change;

  Map<String, Object?> toJson() => {
    'task': taskId,
    'proposal': proposal,
    'at': at.toUtc().toIso8601String(),
    'change': change.toJson(),
  };

  static JournalEntry? of(Object? json) {
    try {
      final map = json! as Map<String, dynamic>;
      return JournalEntry(
        map['task'] as String,
        DateTime.parse(map['at'] as String).toLocal(),
        DashboardChange.fromJson(map['change'] as Map<String, dynamic>),
        proposal: map['proposal'] != false,
      );
    } on Object {
      return null; // One unreadable entry never hides the others.
    }
  }
}

/// The small register of what the app wrote in the sheet, kept on this device
/// for [keep]. An entry is saved before writing, so that an uncertain answer,
/// a closed app or a missed «Annulla» never loses the old values.
final class DashboardJournal {
  const DashboardJournal(this.repository);
  final TaskRepository repository;
  AppDatabase get _db => repository.db;

  static const _key = 'dashboard_changes';
  static const keep = Duration(days: 30);

  /// Newest first.
  Future<List<JournalEntry>> read() async {
    final Object? list;
    try {
      list = jsonDecode(await _db.readState(_key) ?? '[]');
    } on FormatException {
      return const [];
    }
    final oldest = AppClock.now().subtract(keep);
    return [
      for (final json in list is List ? list : const [])
        if (JournalEntry.of(json) case final entry?)
          if (entry.at.isAfter(oldest)) entry,
    ];
  }

  Future<void> _edit(
    List<JournalEntry> Function(List<JournalEntry> entries) work,
  ) => _db.transaction(
    () async =>
        _db.writeState(_key, jsonEncode(work(await read()).take(50).toList())),
  );

  Future<void> add(Task task, DashboardChange change) => _edit(
    (entries) => [
      JournalEntry(
        task.id,
        AppClock.now(),
        change,
        proposal: isProposal(task.status),
      ),
      ...entries,
    ],
  );

  static const _settledKey = 'dashboard_settled';

  Future<List<String>> _settled() async =>
      (await _db.readState(_settledKey) ?? '')
          .split('\n')
          .where((id) => id.isNotEmpty)
          .toList();

  /// The user chose to leave the row open, or it was closed already.
  Future<void> settle(String taskId) => _db.transaction(
    () async => _db.writeState(
      _settledKey,
      [taskId, ...await _settled()].take(200).join('\n'),
    ),
  );

  /// Tasks completed in the last [keep] whose row is still to be closed: no
  /// answer yet, no network, or completed from another device.
  Future<List<Task>> pending() async {
    final known = {
      ...await _settled(),
      for (final entry in await read()) entry.taskId,
    };
    final oldest = AppClock.nowUtc().subtract(keep).microsecondsSinceEpoch;
    final tasks =
        await (_db.select(_db.tasks)..where(
              (row) =>
                  row.deletedAt.isNull() &
                  row.status.equals(TaskStatus.completed.name) &
                  row.completedAt.isBiggerThanValue(oldest),
            ))
            .get();
    return [
      for (final task in tasks)
        if (!known.contains(task.id) && fromDashboard(task)) task,
    ];
  }

  static bool fromDashboard(Task task) =>
      (task.externalSource ?? '').startsWith('agent:') &&
      // Not a reminder to send: once sent, the wait goes on.
      RegExp(
        r'^(Da: DASHBOARD AZIONI|Riga: )',
        multiLine: true,
      ).hasMatch(task.notes ?? '') &&
      DashboardRow.of(task.notes) != null;

  Future<void> remove(DashboardChange change) => _edit(
    (entries) => [
      for (final entry in entries)
        if (entry.change.id != change.id) entry,
    ],
  );

  /// The change that already did this for the task, after an uncertain answer.
  Future<DashboardChange?> last(String taskId) async => (await read())
      .where((entry) => entry.taskId == taskId)
      .firstOrNull
      ?.change;

  /// The sheet first, then the proposal. Safe to repeat.
  Future<void> undo(
    DashboardSheet sheet,
    String taskId,
    DashboardChange? change, {
    bool proposal = true,
  }) async {
    if (change != null) await sheet.undo(change);
    final task = await (_db.select(
      _db.tasks,
    )..where((row) => row.id.equals(taskId))).getSingleOrNull();
    if (task != null && task.deletedAt != null) await repository.restore(task);
    if (task != null && task.status == TaskStatus.completed.name) {
      await (proposal
          ? repository.proposeAgain(task)
          : repository.undoCompletion(task));
    }
    if (change != null) await remove(change);
  }
}
