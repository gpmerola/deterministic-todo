part of 'task_repository.dart';

/// A recurring series whose last occurrence was completed without a next one.
typedef InterruptedSeries = ({
  String seriesId,
  Task last,
  CivilDate next,
  TaskSeries series,
});

/// Occurrences of recurring tasks (split from TaskRepository, build 382).
///
/// An occurrence is identified by its series and by the date it was planned
/// for, so two devices that complete the same task offline create the same
/// row. That date can already be taken: the user moved tomorrow's occurrence
/// to today and completed it. Until build 399 the insert was then skipped
/// and the series ended without a word.
extension TaskRepositoryOccurrences on TaskRepository {
  Future<int> generateCalendarOccurrences(Task task, CivilDate through) async {
    final rule = RecurrenceRule.decode(task.recurrence);
    if (rule == null ||
        rule.type != RecurrenceType.calendar ||
        task.showDate == null) {
      return 0;
    }
    var inserted = 0;
    final anchor = CivilDate.parse(task.showDate!);
    for (final date in calendarOccurrences(
      anchor: anchor,
      through: through,
      rule: rule,
    ).skip(1)) {
      final placed = await _placeOccurrence(task, date);
      if (placed.outcome == _Placed.written) inserted++;
    }
    return inserted;
  }

  /// Creates the occurrence after [source], completed on [today], and
  /// returns its date. Calendar rules move past dates already done; a rule
  /// that counts from the completion keeps its date under a second key.
  Future<CivilDate> _continueSeries(Task source, CivilDate today) async {
    final rule = RecurrenceRule.decode(source.recurrence)!;
    if (rule.type == RecurrenceType.afterCompletion) {
      final date = afterCompletionOccurrence(completedOn: today, rule: rule);
      for (var repeat = 1; ; repeat++) {
        final placed = await _placeOccurrence(source, date, repeat: repeat);
        if (placed.outcome != _Placed.taken) return placed.date;
      }
    }
    final anchor = await _seriesAnchor(source, rule);
    var next = CivilDate.parse(source.showDate!);
    while (true) {
      do {
        next = nextOccurrence(anchor, next, rule);
      } while (next.compareTo(today) < 0);
      final placed = await _placeOccurrence(source, next);
      if (placed.outcome != _Placed.taken) return placed.date;
    }
  }

  static String _occurrenceKey(CivilDate date, int repeat) =>
      repeat == 1 ? '$date' : '$date#$repeat';

  Future<({_Placed outcome, CivilDate date})> _placeOccurrence(
    Task source,
    CivilDate date, {
    int repeat = 1,
  }) => db.transaction(() async {
    final seriesId = source.seriesId ?? source.id;
    var key = _occurrenceKey(date, repeat);
    var id = recurringOccurrenceId(seriesId, key);
    // The server refuses an id it deleted for good, and a task whose
    // repetition was removed and added again keeps its id under a new key.
    while (await db.isPurged('tasks', id) ||
        await _heldUnderAnotherKey(id, key)) {
      key = _occurrenceKey(date, ++repeat);
      id = recurringOccurrenceId(seriesId, key);
    }
    final now = AppClock.nowUtc().microsecondsSinceEpoch;
    final companion = TasksCompanion.insert(
      id: id,
      title: source.title,
      status: legacyOpenStatus(
        date.toString(),
        CivilDate.fromDateTime(AppClock.now()),
      ).name,
      showDate: Value(date.toString()),
      timeMinutes: const Value(null),
      timeZone: const Value(null),
      notes: Value(source.notes),
      priority: Value(source.priority),
      projectId: Value(source.projectId),
      sectionId: Value(source.sectionId),
      position: source.position,
      recurrence: Value(source.recurrence),
      seriesId: Value(seriesId),
      occurrenceKey: Value(key),
      createdAt: now,
      updatedAt: now,
      deviceId: deviceId,
    );
    // The first task of a series has its own id, but holds a key too.
    final existing =
        await (db.select(db.tasks)
              ..where(
                (row) =>
                    row.id.equals(id) |
                    (row.seriesId.equals(seriesId) &
                        row.occurrenceKey.equals(key)),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existing == null) {
      await db.into(db.tasks).insert(companion);
      await _enqueue(
        id,
        'upsert',
        await _creationPayload(id, after: source.id),
      );
      return (outcome: _Placed.written, date: date);
    }
    final done = existing.status == TaskStatus.completed.name;
    if (done || existing.id == source.id) {
      return (outcome: _Placed.taken, date: date);
    }
    if (existing.deletedAt == null) {
      final shown = existing.showDate;
      return (
        outcome: _Placed.alreadyOpen,
        date: shown == null ? date : CivilDate.parse(shown),
      );
    }
    // Undo trashes the generated occurrence; its deterministic id must not
    // block the next completion. The new creation time lets a second undo
    // find it again.
    await _update(
      existing,
      TasksCompanion(
        deletedAt: const Value(null),
        completedAt: const Value(null),
        status: companion.status,
        title: companion.title,
        notes: companion.notes,
        priority: companion.priority,
        projectId: companion.projectId,
        sectionId: companion.sectionId,
        recurrence: companion.recurrence,
        showDate: companion.showDate,
        createdAt: companion.createdAt,
      ),
    );
    return (outcome: _Placed.written, date: date);
  });

  Future<bool> _heldUnderAnotherKey(String id, String key) async {
    final row = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    return row != null && row.occurrenceKey != key;
  }

  /// The recorded first date, or the earliest row with the same rule for a
  /// series older than its record; then recorded for good.
  Future<CivilDate> _seriesAnchor(Task task, RecurrenceRule rule) async {
    final shown = CivilDate.parse(task.showDate!);
    final seriesId = task.seriesId;
    if (!rule.usesAnchor || seriesId == null) return shown;
    final known = await series.read(seriesId);
    if (known != null && known.rule == task.recurrence) return known.anchor;
    final first =
        await (db.select(db.tasks)
              ..where(
                (row) =>
                    row.seriesId.equals(seriesId) &
                    row.recurrence.equals(task.recurrence!) &
                    row.showDate.isNotNull(),
              )
              ..orderBy([(row) => OrderingTerm(expression: row.showDate)])
              ..limit(1))
            .getSingleOrNull();
    final anchor = first == null ? shown : CivilDate.parse(first.showDate!);
    await series.write(
      seriesId,
      TaskSeries(anchor: anchor, rule: task.recurrence!),
    );
    return anchor;
  }

  /// After an edit: a new rule starts from the date chosen with it, and the
  /// first task of a series carries its date along. Moving a later
  /// occurrence moves only that one.
  Future<void> _recordSeriesEdit(
    Task before, {
    required String? seriesId,
    required String? recurrence,
    required String? showDate,
  }) async {
    if (seriesId == null || recurrence == null || showDate == null) return;
    if (RecurrenceRule.decode(recurrence)?.usesAnchor != true) return;
    final key = before.occurrenceKey;
    final generated =
        key != null && before.id == recurringOccurrenceId(seriesId, key);
    final edited = generated
        ? recurrence != before.recurrence
        : (recurrence != before.recurrence || showDate != before.showDate) &&
              await series.read(seriesId) != null;
    if (!edited) return;
    await series.write(
      seriesId,
      TaskSeries(anchor: CivilDate.parse(showDate), rule: recurrence),
    );
  }

  /// The key kept or given to an occurrence by an edit: never one that
  /// another row of the series already holds.
  Future<String?> _editedOccurrenceKey(
    Task task, {
    required String? seriesId,
    required String? recurrence,
    required String? showDate,
  }) async {
    if (recurrence == null) return null;
    if (task.occurrenceKey != null) return task.occurrenceKey;
    if (showDate == null || seriesId == null) return showDate;
    final date = CivilDate.parse(showDate);
    for (var repeat = 1; ; repeat++) {
      final key = _occurrenceKey(date, repeat);
      final holder =
          await (db.selectOnly(db.tasks)
                ..addColumns([db.tasks.id])
                ..where(
                  db.tasks.seriesId.equals(seriesId) &
                      db.tasks.occurrenceKey.equals(key) &
                      db.tasks.id.equals(task.id).not(),
                )
                ..limit(1))
              .getSingleOrNull();
      if (holder == null) return key;
    }
  }

  /// Series whose latest occurrence is completed and has no successor. Not
  /// listed: series the user ended by trashing the open occurrence or by
  /// removing its repetition, and those declared over in Salute dati.
  Future<List<InterruptedSeries>> interruptedSeries() async {
    final ids = await db
        .customSelect(
          '''
      SELECT series_id AS id FROM tasks
      WHERE series_id IS NOT NULL
      GROUP BY series_id
      HAVING SUM(deleted_at IS NULL AND status != 'completed') = 0
        AND SUM(deleted_at IS NULL AND status = 'completed') > 0
    ''',
          readsFrom: {db.tasks},
        )
        .get();
    final today = CivilDate.fromDateTime(AppClock.now());
    final found = <InterruptedSeries>[];
    for (final row in ids) {
      final item = await _interrupted(row.read<String>('id'), today);
      if (item != null) found.add(item);
    }
    return found..sort(
      (a, b) => (b.last.completedAt ?? 0).compareTo(a.last.completedAt ?? 0),
    );
  }

  Future<InterruptedSeries?> _interrupted(
    String seriesId,
    CivilDate today,
  ) async {
    final rows = await (db.select(
      db.tasks,
    )..where((row) => row.seriesId.equals(seriesId))).get();
    bool isDone(Task row) => row.status == TaskStatus.completed.name;
    if (rows.any((row) => row.deletedAt == null && !isDone(row))) return null;
    final done = [
      for (final row in rows)
        if (row.deletedAt == null && isDone(row)) row,
    ]..sort((a, b) => (a.completedAt ?? 0).compareTo(b.completedAt ?? 0));
    if (done.isEmpty) return null;
    final last = done.last;
    final completedAt = last.completedAt ?? 0;
    final rule = RecurrenceRule.decode(last.recurrence);
    if (rule == null || last.showDate == null) return null;
    // Trashed after the last completion: ended by the user. An occurrence
    // withdrawn by an undo (deleted at its own creation) says nothing: when
    // two devices undo and complete across each other it may be all that is
    // left of the series.
    if (rows.any(
      (row) =>
          !isDone(row) &&
          row.deletedAt! >= completedAt &&
          row.deletedAt! > row.createdAt,
    )) {
      return null;
    }
    final known = await series.read(seriesId);
    if ((known?.endedAfter ?? -1) >= completedAt) return null;
    final completedOn = CivilDate.fromDateTime(
      DateTime.fromMicrosecondsSinceEpoch(completedAt),
    );
    final shown = CivilDate.parse(last.showDate!);
    final CivilDate anchor;
    var next = shown;
    // Trashed and then deleted everywhere: ended by the user as well.
    Future<bool> purged() =>
        db.isPurged('tasks', recurringOccurrenceId(seriesId, '$next'));
    if (rule.type == RecurrenceType.afterCompletion) {
      anchor = shown;
      next = afterCompletionOccurrence(completedOn: completedOn, rule: rule);
      if (await purged()) return null;
      if (next.compareTo(today) < 0) next = today;
    } else {
      final sameRule = [
        for (final row in rows)
          if (row.recurrence == last.recurrence && row.showDate != null)
            row.showDate!,
      ]..sort();
      anchor = known != null && known.rule == last.recurrence
          ? known.anchor
          : CivilDate.parse(sameRule.first);
      final keys = {for (final row in done) row.occurrenceKey};
      void advance(CivilDate from) {
        while (next.compareTo(from) < 0 || keys.contains('$next')) {
          next = nextOccurrence(anchor, next, rule);
        }
      }

      next = nextOccurrence(anchor, next, rule);
      advance(completedOn);
      if (await purged()) return null;
      advance(today);
    }
    return (
      seriesId: seriesId,
      last: last,
      next: next,
      series: TaskSeries(anchor: anchor, rule: last.recurrence!),
    );
  }

  /// Series whose open occurrence is in the trash: the only sign that the
  /// user ended them, about to be deleted with it.
  Future<Set<String>> _seriesEndedInTrash() async {
    final rows = await db
        .customSelect(
          'SELECT DISTINCT series_id AS id FROM tasks '
          'WHERE series_id IS NOT NULL AND deleted_at IS NOT NULL '
          "AND status != 'completed'",
        )
        .get();
    final today = CivilDate.fromDateTime(AppClock.now());
    return {
      for (final row in rows)
        if (await _interrupted(row.read<String>('id'), today) == null)
          row.read<String>('id'),
    };
  }

  Future<void> _keepEnded(Set<String> seriesIds) async {
    final today = CivilDate.fromDateTime(AppClock.now());
    for (final id in seriesIds) {
      final item = await _interrupted(id, today);
      if (item != null) await endSeries(item);
    }
  }

  /// Creates the missing occurrence of one series, after the user's choice.
  /// Checked again on current data: null when another device already did.
  Future<CivilDate?> resumeSeries(String seriesId) => db.transaction(() async {
    final item = await _interrupted(
      seriesId,
      CivilDate.fromDateTime(AppClock.now()),
    );
    if (item == null) return null;
    if (RecurrenceRule.decode(item.last.recurrence)!.usesAnchor) {
      await series.write(seriesId, item.series);
    }
    for (var repeat = 1; ; repeat++) {
      final placed = await _placeOccurrence(
        item.last,
        item.next,
        repeat: repeat,
      );
      if (placed.outcome != _Placed.taken) return placed.date;
    }
  });

  /// The user says the series is over: no longer listed, on any device.
  Future<void> endSeries(InterruptedSeries item) => series.write(
    item.seriesId,
    item.series.ended(item.last.completedAt ?? 0),
  );
}

enum _Placed {
  written,

  /// Another open occurrence already continues the series.
  alreadyOpen,

  /// The date belongs to a completed occurrence.
  taken,
}
