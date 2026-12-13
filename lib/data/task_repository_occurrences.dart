part of 'task_repository.dart';

/// Calendar occurrences of recurring tasks (split from TaskRepository,
/// build 382).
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
      inserted += await _insertOccurrence(task, date);
    }
    return inserted;
  }

  Future<int> _insertOccurrence(Task source, CivilDate date) async {
    final seriesId = source.seriesId ?? source.id;
    final id = recurringOccurrenceId(seriesId, date.toString());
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
      occurrenceKey: Value(date.toString()),
      createdAt: now,
      updatedAt: now,
      deviceId: deviceId,
    );
    return db.transaction(() async {
      final inserted = await db
          .into(db.tasks)
          .insertReturningOrNull(companion, mode: InsertMode.insertOrIgnore);
      if (inserted != null) {
        await _enqueue(id, 'upsert', await _creationPayload(id));
        return 1;
      }
      // Undo soft-deletes the generated occurrence; its deterministic ID
      // must not block the next explicit completion from recreating it.
      final existing = await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(id))).getSingle();
      if (existing.deletedAt == null) return 0;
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
        ),
      );
      return 1;
    });
  }

  Future<CivilDate> _seriesAnchor(Task task) async {
    final seriesId = task.seriesId;
    if (seriesId == null) return CivilDate.parse(task.showDate!);
    final rows =
        await (db.select(db.tasks)
              ..where(
                (row) =>
                    row.seriesId.equals(seriesId) & row.showDate.isNotNull(),
              )
              ..orderBy([(row) => OrderingTerm(expression: row.showDate)])
              ..limit(1))
            .get();
    return CivilDate.parse(
      rows.isEmpty ? task.showDate! : rows.first.showDate!,
    );
  }
}
