import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/ai_proposal.dart';
import '../domain/clock.dart';
import '../domain/task.dart';
import 'dashboard_sheet.dart';

enum JournalState { waiting, written, undoing, blocked }

/// One tap that changes DASHBOARD AZIONI, made on this device.
final class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.taskId,
    required this.at,
    required this.row,
    this.proposal = true,
    this.day,
    this.note,
    this.state = JournalState.waiting,
    this.change,
    this.error,
  });

  final String id, taskId;
  final DateTime at;
  final DashboardRow row;

  /// False when the task had been accepted: undoing reopens it as a task.
  final bool proposal;

  /// The new day of «Rimanda»; null for «Già fatto».
  final CivilDate? day;
  final String? note;
  final JournalState state;

  /// The old values, saved before writing.
  final DashboardChange? change;

  /// Why the last try did not succeed.
  final DashboardFailure? error;

  bool get open =>
      state == JournalState.waiting || state == JournalState.undoing;

  JournalEntry copy({
    JournalState? state,
    DashboardChange? change,
    String? note,
    DashboardFailure? error,
  }) => JournalEntry(
    id: id,
    taskId: taskId,
    at: at,
    row: row,
    proposal: proposal,
    day: day,
    note: note ?? this.note,
    state: state ?? this.state,
    change: change ?? this.change,
    error: error,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'task': taskId,
    'at': at.toUtc().toIso8601String(),
    'sheet': row.sheetId,
    'action': row.action,
    'date': row.date?.toString(),
    'proposal': proposal,
    'day': day?.toString(),
    'note': note,
    'state': state.name,
    'change': change?.toJson(),
    'error': error?.name,
  };

  static JournalEntry? of(Object? json) {
    try {
      final map = json! as Map<String, dynamic>;
      CivilDate? date(String key) => switch (map[key]) {
        final String text => CivilDate.parse(text),
        _ => null,
      };
      final change = switch (map['change']) {
        final Map<String, dynamic> found => DashboardChange.fromJson(found),
        _ => null,
      };
      // Until build 414 an entry was only what had been written.
      final old = map['state'] == null;
      return JournalEntry(
        id: old ? change!.id : map['id'] as String,
        taskId: map['task'] as String,
        at: DateTime.parse(map['at'] as String).toLocal(),
        row: old
            ? change!.row
            : DashboardRow(
                sheetId: map['sheet'] as String,
                action: map['action'] as String,
                date: date('date'),
              ),
        proposal: map['proposal'] != false,
        day: old ? change!.postponedTo : date('day'),
        note: map['note'] as String?,
        state: old
            ? JournalState.written
            : JournalState.values.byName(map['state'] as String),
        change: change,
        error: DashboardFailure.values.asNameMap()[map['error']],
      );
    } on Object {
      return null; // One unreadable entry never hides the others.
    }
  }
}

/// What the user asked for DASHBOARD AZIONI, kept on this device for [keep].
/// A tap counts at once and is saved; the sheet follows, now or when the
/// network is back, one change at a time. The old values are saved before
/// writing, so that nothing is lost if the app closes halfway.
final class DashboardJournal extends ChangeNotifier {
  DashboardJournal(this.repository, this.sheet);
  final TaskRepository repository;
  final DashboardSheet sheet;
  AppDatabase get _db => repository.db;

  static const _key = 'dashboard_changes';
  static const keep = Duration(days: 30);
  static const retry = Duration(seconds: 45);

  Timer? _later;
  bool _closed = false;

  @override
  void dispose() {
    _closed = true;
    _later?.cancel();
    super.dispose();
  }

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
          // What is still to be written never expires.
          if (entry.open || entry.at.isAfter(oldest)) entry,
    ];
  }

  Future<JournalEntry?> entry(String id) async =>
      (await read()).where((entry) => entry.id == id).firstOrNull;

  Future<void> _edit(
    List<JournalEntry> Function(List<JournalEntry> entries) work,
  ) async {
    await _db.transaction(() async {
      final entries = work(await read());
      var written = 0;
      await _db.writeState(
        _key,
        jsonEncode([
          for (final entry in entries)
            if (entry.open || written++ < 50) entry,
        ]),
      );
    });
    if (!_closed) notifyListeners();
  }

  Future<void> _put(String id, JournalEntry Function(JournalEntry) work) =>
      _edit(
        (entries) => [
          for (final entry in entries) entry.id == id ? work(entry) : entry,
        ],
      );

  Future<void> remove(String id) => _edit(
    (entries) => [
      for (final entry in entries)
        if (entry.id != id) entry,
    ],
  );

  Future<String> _add(
    Task task,
    DashboardRow row, {
    String? note,
    CivilDate? day,
  }) async {
    final id = '${AppClock.now().microsecondsSinceEpoch}-${task.id}';
    await _edit(
      (entries) => [
        JournalEntry(
          id: id,
          taskId: task.id,
          at: AppClock.now(),
          row: row,
          proposal: isProposal(task.status),
          note: note,
          day: day,
        ),
        for (final entry in entries)
          if (entry.taskId != task.id || entry.state != JournalState.blocked)
            entry,
      ],
    );
    return id;
  }

  /// «Già fatto». Saved before the task closes: call [flush] after.
  Future<String> done(Task task, DashboardRow row) async {
    final id = await _add(task, row, note: row.outcome);
    await repository.setCompleted(task, true);
    return id;
  }

  /// «Rimanda».
  Future<String> postpone(Task task, DashboardRow row, CivilDate day) async {
    final id = await _add(task, row, day: day);
    await repository.softDelete(task);
    return id;
  }

  /// How it went, also after the row was closed.
  Future<void> describe(String id, String note) => _put(
    id,
    (entry) => entry.state == JournalState.undoing
        ? entry
        : entry.copy(note: note, state: JournalState.waiting),
  );

  /// The task comes back at once; the row as soon as Google answers.
  Future<void> undo(String id) async {
    final found = await entry(id);
    if (found == null) return;
    // Nothing was ever sent: there is nothing to take back.
    if (found.change == null && _busy != id) {
      await remove(id);
    } else {
      await _put(id, (entry) => entry.copy(state: JournalState.undoing));
    }
    await _reopen(found);
  }

  Future<void> _reopen(JournalEntry entry) async {
    final task = await (_db.select(
      _db.tasks,
    )..where((row) => row.id.equals(entry.taskId))).getSingleOrNull();
    if (task == null) return;
    if (task.deletedAt != null) {
      await repository.restore(task);
    } else if (task.status == TaskStatus.completed.name) {
      await (entry.proposal
          ? repository.proposeAgain(task)
          : repository.undoCompletion(task));
    }
  }

  String? _busy;
  Future<void>? _running;

  /// Writes what waits, oldest first. With [ask] Google may show its consent.
  Future<void> flush({bool ask = false}) async {
    while (_running != null) {
      await _running;
    }
    final run = _running = _flush(ask);
    try {
      await run;
    } finally {
      _running = null;
    }
  }

  Future<void> _flush(bool ask) async {
    _later?.cancel();
    while (!_closed) {
      final next = (await read()).where((entry) => entry.open).lastOrNull;
      if (next == null) return;
      _busy = next.id;
      try {
        sheet.ask = ask;
        await _write(next);
      } on DashboardException catch (error) {
        final failure = error.failure;
        if (failure.passes) {
          await _put(next.id, (entry) => entry.copy(error: failure));
          if (!_closed) _later = Timer(retry, () => unawaited(flush()));
          return;
        }
        final current = await entry(next.id);
        await _put(
          next.id,
          (entry) => entry.copy(state: JournalState.blocked, error: failure),
        );
        if (current?.state == JournalState.waiting) await _reopen(next);
      } finally {
        _busy = null;
      }
    }
  }

  Future<void> _write(JournalEntry entry) async {
    final id = entry.id;
    if (entry.state == JournalState.undoing) {
      if (entry.change case final change?) await sheet.undo(change);
      return remove(id);
    }
    Future<void> save(DashboardChange change) =>
        _put(id, (entry) => entry.copy(change: change));
    final day = entry.day;
    var change =
        (day == null
            ? await sheet.done(
                entry.row,
                note: entry.note,
                previous: entry.change,
                onChange: save,
              )
            : await sheet.postpone(entry.row, day, onChange: save)) ??
        entry.change;
    if (change == null) {
      // Someone had done it already: nothing to undo.
      await settle(entry.taskId);
      return remove(id);
    }
    if (day == null) {
      change = await sheet.describe(change, entry.note) ?? change;
    }
    await _put(
      id,
      (now) => now.copy(
        change: change,
        // Undone or described while Google was answering: one more turn.
        state: now.state == JournalState.waiting && now.note == entry.note
            ? JournalState.written
            : now.state,
      ),
    );
  }

  static const _settledKey = 'dashboard_settled';

  Future<List<String>> _settled() async =>
      (await _db.readState(_settledKey) ?? '')
          .split('\n')
          .where((id) => id.isNotEmpty)
          .toList();

  /// The user chose to leave the row open, or it was closed already.
  Future<void> settle(String taskId) async {
    await _db.transaction(
      () async => _db.writeState(
        _settledKey,
        [taskId, ...await _settled()].take(200).join('\n'),
      ),
    );
    if (!_closed) notifyListeners();
  }

  /// Tasks completed in the last [keep] whose row is still to be closed: no
  /// answer yet, or completed from another device.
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
}
