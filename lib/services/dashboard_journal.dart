import 'dart:convert';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/clock.dart';
import '../domain/task.dart';
import 'dashboard_sheet.dart';

/// One change of DASHBOARD AZIONI made from this device.
final class JournalEntry {
  const JournalEntry(this.taskId, this.at, this.change);
  final String taskId;
  final DateTime at;
  final DashboardChange change;

  Map<String, Object?> toJson() => {
    'task': taskId,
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

  Future<void> add(String taskId, DashboardChange change) => _edit(
    (entries) => [JournalEntry(taskId, AppClock.now(), change), ...entries],
  );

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
    DashboardChange? change,
  ) async {
    if (change != null) await sheet.undo(change);
    final task = await (_db.select(
      _db.tasks,
    )..where((row) => row.id.equals(taskId))).getSingleOrNull();
    if (task != null && task.deletedAt != null) await repository.restore(task);
    if (task != null && task.status == TaskStatus.completed.name) {
      await repository.proposeAgain(task);
    }
    if (change != null) await remove(change);
  }
}
