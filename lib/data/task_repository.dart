import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../domain/clock.dart';
import '../domain/link_inventory.dart';
import '../domain/recurrence.dart';
import '../domain/task.dart';
import '../domain/task_status.dart';
import 'local/database.dart';
import 'sync/synced_settings.dart';
import 'task_queries.dart';

export 'task_queries.dart' show searchLikePattern;

part 'task_repository_links.dart';
part 'task_repository_occurrences.dart';
part 'task_repository_projects.dart';

class TaskRepository with TaskQueries {
  static const searchLimit = TaskQueries.searchLimit;
  TaskRepository(this.db, {required this.deviceId, Uuid? uuid})
    : _uuid = uuid ?? const Uuid();

  @override
  final AppDatabase db;
  final String deviceId;
  final Uuid _uuid;

  /// Keep only overdue calendar-daily open tasks on the current civil day.
  /// The filtered subscription also handles late sync/import arrivals, without
  /// polling. Re-read inside the transaction so queued snapshots cannot undo a
  /// completion, deletion or a user's newer scheduling change.
  Stream<int> maintainDailyTasks(String today) {
    final query = db.select(db.tasks)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.status.isIn([
              TaskStatus.inbox.name,
              TaskStatus.available.name,
              TaskStatus.scheduled.name,
            ]) &
            t.recurrence.equals(everyDayRecurrence) &
            t.showDate.isSmallerThanValue(today),
      );
    return query.watch().asyncMap(
      (_) => db.transaction(() async {
        final overdue = await query.get();
        for (final task in overdue) {
          await _update(
            task,
            TasksCompanion(
              showDate: Value(today),
              status: Value(TaskStatus.available.name),
            ),
            guard: dailyRolloverGuard,
          );
        }
        return overdue.length;
      }),
    );
  }

  Future<void> purgeLocalTrash() => db.transaction(() async {
    final deletedTaskIds =
        await (db.selectOnly(db.tasks)
              ..addColumns([db.tasks.id])
              ..where(db.tasks.deletedAt.isNotNull()))
            .map((row) => row.read(db.tasks.id)!)
            .get();
    if (deletedTaskIds.isNotEmpty) {
      await (db.delete(
        db.outboxEntries,
      )..where((row) => row.entityId.isIn(deletedTaskIds))).go();
    }
    await (db.delete(db.tasks)..where((row) => row.deletedAt.isNotNull())).go();
    await (db.delete(
      db.projectSections,
    )..where((row) => row.isArchived.equals(true))).go();
    await (db.delete(
      db.projects,
    )..where((row) => row.isArchived.equals(true))).go();
  });

  /// Deletes preferences the app no longer reads (build 380): the last
  /// quick-add project and the old per-project list/board view. Local only,
  /// never synced; returns how many rows went.
  Future<int> removeRetiredSettings() => db.customUpdate(
    "DELETE FROM app_settings WHERE key = 'last_quick_project' OR key GLOB 'project_view:*'",
    updates: {db.appSettings},
    updateKind: UpdateKind.delete,
  );

  Future<int> archiveCompletedOlderThan(DateTime cutoff) async {
    final cutoffMicros = cutoff.toUtc().microsecondsSinceEpoch;
    final old =
        await (db.select(db.tasks)..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.status.equals(TaskStatus.completed.name) &
                  task.completedAt.isNotNull() &
                  task.completedAt.isSmallerThanValue(cutoffMicros),
            ))
            .get();
    for (final task in old) {
      await softDelete(task);
    }
    return old.length;
  }

  Future<void> resetAllLocalData() => db.transaction(() async {
    await db.delete(db.outboxEntries).go();
    await db.delete(db.tasks).go();
    await db.delete(db.projectSections).go();
    await db.delete(db.projects).go();
    await db.delete(db.activityRevisions).go();
    await (db.delete(
      db.appSettings,
    )..where((row) => row.key.equals('device_id').not())).go();
  });

  /// Without an explicit [status] the open value is projected from the date.
  Future<String> create(
    String rawTitle, {
    TaskStatus? status,
    String? notes,
    String? showDate,
    String? recurrence,
    String? projectId,
    String? sectionId,
    int priority = 1,
    String itemKind = 'task',
    String? withId,
    String? externalSource,
    String? externalId,
  }) async {
    final title = rawTitle.trim();
    if (title.isEmpty) throw const FormatException('Il titolo è obbligatorio');
    final id = withId ?? _uuid.v4();
    final now = AppClock.nowUtc().microsecondsSinceEpoch;
    final maxQuery = db.selectOnly(db.tasks)
      ..addColumns([db.tasks.position.max()]);
    final maxRow = await maxQuery.getSingle();
    final maxPosition = maxRow.read(db.tasks.position.max());
    final row = TasksCompanion.insert(
      id: id,
      title: title,
      itemKind: Value(itemKind),
      status:
          (status ??
                  legacyOpenStatus(
                    showDate,
                    CivilDate.fromDateTime(AppClock.now()),
                  ))
              .name,
      notes: Value(notes),
      showDate: Value(showDate),
      recurrence: Value(recurrence),
      projectId: Value(projectId),
      sectionId: Value(sectionId),
      priority: Value(priority),
      externalSource: Value(externalSource),
      externalId: Value(externalId),
      seriesId: Value(recurrence == null ? null : id),
      occurrenceKey: Value(recurrence == null ? null : showDate),
      position: (maxPosition ?? 0) + 1024,
      createdAt: now,
      updatedAt: now,
      deviceId: deviceId,
    );
    await db.transaction(() async {
      await db.into(db.tasks).insert(row);
      await _enqueue(id, 'upsert', await _creationPayload(id));
    });
    return id;
  }

  Future<CivilDate?> setCompleted(Task task, bool completed) async {
    final now = AppClock.nowUtc().microsecondsSinceEpoch;
    await _update(
      task,
      TasksCompanion(
        status: Value(
          completed
              ? TaskStatus.completed.name
              : legacyOpenStatus(
                  task.showDate,
                  CivilDate.fromDateTime(AppClock.now()),
                ).name,
        ),
        completedAt: Value(completed ? now : null),
      ),
    );
    final rule = RecurrenceRule.decode(task.recurrence);
    if (completed && rule != null) {
      final today = CivilDate.fromDateTime(AppClock.now());
      if (rule.type == RecurrenceType.afterCompletion) {
        final next = afterCompletionOccurrence(completedOn: today, rule: rule);
        await _insertOccurrence(task, next);
        return next;
      } else if (task.showDate != null) {
        final anchor = await _seriesAnchor(task);
        var next = nextOccurrence(
          anchor,
          CivilDate.parse(task.showDate!),
          rule,
        );
        while (next.compareTo(today) < 0) {
          next = nextOccurrence(anchor, next, rule);
        }
        await _insertOccurrence(task, next);
        return next;
      }
    }
    return null;
  }

  Future<void> undoCompletion(Task task) async {
    final current = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(task.id))).getSingleOrNull();
    if (current == null || current.status != TaskStatus.completed.name) return;
    await db.transaction(() async {
      final completedAt = current.completedAt;
      final seriesId = current.seriesId;
      if (completedAt != null && seriesId != null) {
        final generated =
            await (db.select(db.tasks)
                  ..where(
                    (row) =>
                        row.id.equals(current.id).not() &
                        row.seriesId.equals(seriesId) &
                        row.createdAt.isBiggerOrEqualValue(completedAt),
                  )
                  ..orderBy([
                    (row) => OrderingTerm(
                      expression: row.createdAt,
                      mode: OrderingMode.desc,
                    ),
                  ])
                  ..limit(1))
                .getSingleOrNull();
        if (generated != null) await softDelete(generated);
      }
      await setCompleted(current, false);
    });
  }

  Future<void> softDelete(Task task) async {
    final now = AppClock.nowUtc().microsecondsSinceEpoch;
    await _update(
      task,
      TasksCompanion(deletedAt: Value(now)),
      operation: 'delete',
    );
  }

  Future<void> restore(Task task) async {
    final deleted = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(task.id))).getSingle();
    final seriesId = deleted.seriesId;
    if (seriesId != null && deleted.status != TaskStatus.completed.name) {
      final openSibling =
          await (db.select(db.tasks)
                ..where(
                  (row) =>
                      row.seriesId.equals(seriesId) &
                      row.id.equals(deleted.id).not() &
                      row.deletedAt.isNull() &
                      row.status.equals(TaskStatus.completed.name).not(),
                )
                ..limit(1))
              .getSingleOrNull();
      if (openSibling != null) {
        throw const FormatException(
          'La ricorrenza ha già un\'occorrenza aperta: ripristinarla creerebbe un doppione.',
        );
      }
    }
    await _update(
      deleted,
      const TasksCompanion(deletedAt: Value(null)),
      operation: 'upsert',
    );
  }

  Future<void> move(Task task, TaskStatus status) async =>
      _update(task, TasksCompanion(status: Value(status.name)));

  /// A completed or waiting item keeps its status. For an open item the
  /// legacy value is projected again only when the date actually changes, so
  /// saving other fields never produces a status intent.
  Future<void> updateDetails(
    Task task, {
    required String title,
    String? notes,
    String? showDate,
    String? recurrence,
    String? projectId,
    String? sectionId,
    int? priority,
    bool updateProject = false,
  }) async {
    if (title.trim().isEmpty) {
      throw const FormatException('Il titolo è obbligatorio');
    }
    final seriesId = recurrence != null && task.seriesId == null
        ? _uuid.v4()
        : task.seriesId;
    final status = isOpenStatus(task.status) && showDate != task.showDate
        ? legacyOpenStatus(showDate, CivilDate.fromDateTime(AppClock.now()))
        : null;
    await db.transaction(() async {
      await _update(
        task,
        TasksCompanion(
          title: Value(title.trim()),
          status: status == null ? const Value.absent() : Value(status.name),
          notes: Value(notes),
          showDate: Value(showDate),
          timeMinutes: const Value(null),
          timeZone: const Value(null),
          recurrence: Value(recurrence),
          priority: priority == null ? const Value.absent() : Value(priority),
          projectId: updateProject ? Value(projectId) : const Value.absent(),
          sectionId: updateProject ? Value(sectionId) : const Value.absent(),
          seriesId: Value(seriesId),
          occurrenceKey: Value(
            recurrence == null ? null : task.occurrenceKey ?? showDate,
          ),
        ),
      );
      // Keep the presentation choice when this task becomes a series; as a
      // synced change (build 352) so the other devices follow.
      if (task.seriesId == null && seriesId != null) {
        final settings = SyncedSettings.forDatabase(db);
        final old = await settings.read('evening_routine:${task.id}');
        if (old != null) {
          final existing = await settings.read('evening_routine:$seriesId');
          await settings.writeAll({
            'evening_routine:$seriesId': existing ?? old,
            'evening_routine:${task.id}': null,
          });
        }
      }
    });
  }

  /// [guard] marks an automatic change that the server applies only while
  /// its precondition still holds there (see [dailyRolloverGuard]).
  Future<void> _update(
    Task task,
    TasksCompanion changes, {
    String operation = 'upsert',
    String? guard,
  }) => db.transaction(() async {
    final current = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(task.id))).getSingle();
    // Only fields actually edited relative to the UI snapshot express intent.
    // Re-reading the row prevents a stale editor from reverting unrelated fields.
    final proposed = task.copyWithCompanion(changes).toJson();
    final baseline = task.toJson();
    final patch = <String, dynamic>{
      for (final key in proposed.keys)
        if (proposed[key] != baseline[key]) key: proposed[key],
    };
    if (patch.isEmpty) return;
    final observedSetting =
        await (db.select(db.appSettings)
              ..where((row) => row.key.equals('sync_lamport_counter')))
            .getSingleOrNull();
    final nextVersion = nextLogicalCounter(
      current.logicalVersion,
      int.tryParse(observedSetting?.value ?? '') ?? 0,
    );
    final updated = Task.fromJson({
      ...current.toJson(),
      ...patch,
      'updatedAt': AppClock.nowUtc().microsecondsSinceEpoch,
      'logicalVersion': nextVersion,
      'deviceId': deviceId,
    });
    await db.into(db.tasks).insertOnConflictUpdate(updated.toCompanion(false));
    await _enqueue(
      task.id,
      operation,
      jsonEncode({
        'schema': 2,
        'kind': 'patch',
        'id': task.id,
        'version': nextVersion,
        'changes': patch,
        'guard': ?guard,
      }),
    );
  });

  Future<void> _ensureNotPurged(String table, String id) async {
    final marker = await (db.select(
      db.appSettings,
    )..where((s) => s.key.equals('purged:$table:$id'))).getSingleOrNull();
    if (marker != null) {
      throw const FormatException(
        'Elemento eliminato definitivamente: puoi copiarne il contenuto dallo storico in un nuovo elemento.',
      );
    }
  }

  Future<void> restoreProjectRevision(
    String table,
    Map<String, dynamic> snapshot,
  ) => db.withRevisionSource('sync_user_restore', () async {
    if (!const {'projects', 'project_sections'}.contains(table)) {
      throw ArgumentError('Invalid entity type');
    }
    final id = snapshot['id'] as String;
    await _ensureNotPurged(table, id);
    final current = await db
        .customSelect(
          'SELECT logical_version FROM "$table" WHERE id = ?',
          variables: [Variable(id)],
        )
        .getSingleOrNull();
    final next = {
      ...snapshot,
      'logical_version':
          (current?.read<int>('logical_version') ??
              snapshot['logical_version'] as int) +
          1,
      'device_id': deviceId,
    };
    final json = <String, dynamic>{
      for (final e in next.entries)
        e.key.replaceAllMapped(
          RegExp('_([a-z])'),
          (m) => m[1]!.toUpperCase(),
        ): e.key == 'is_archived' || e.key == 'is_favorite'
            ? e.value == true || e.value == 1
            : e.value,
    };
    if (table == 'projects') {
      await db
          .into(db.projects)
          .insertOnConflictUpdate(Project.fromJson(json).toCompanion(false));
    } else {
      await db
          .into(db.projectSections)
          .insertOnConflictUpdate(
            ProjectSection.fromJson(json).toCompanion(false),
          );
    }
    await (db.delete(
      db.outboxEntries,
    )..where((r) => r.entityId.equals(id) & r.operation.equals(table))).go();
    await _enqueue(
      id,
      table,
      jsonEncode({
        'schema': 3,
        'table': table,
        'kind': 'replace',
        'snapshot': next,
      }),
    );
  });

  /// Explicit recovery: all selected task fields become new user intent.
  Future<void> restoreRevision(Task snapshot) =>
      db.withRevisionSource('user_restore', () async {
        await _ensureNotPurged('tasks', snapshot.id);
        final current = await (db.select(
          db.tasks,
        )..where((row) => row.id.equals(snapshot.id))).getSingleOrNull();
        final observed =
            await (db.select(db.appSettings)
                  ..where((row) => row.key.equals('sync_lamport_counter')))
                .getSingleOrNull();
        final version = nextLogicalCounter(
          current?.logicalVersion ?? snapshot.logicalVersion,
          int.tryParse(observed?.value ?? '') ?? 0,
        );
        final restored = snapshot.copyWith(
          logicalVersion: version,
          deviceId: deviceId,
          updatedAt: AppClock.nowUtc().microsecondsSinceEpoch,
        );
        await db
            .into(db.tasks)
            .insertOnConflictUpdate(restored.toCompanion(false));
        await _enqueue(
          restored.id,
          restored.deletedAt == null ? 'upsert' : 'delete',
          jsonEncode({
            'schema': 2,
            'kind': 'replace',
            'id': restored.id,
            'version': version,
            'snapshot': restored.toJson(),
          }),
        );
      });

  Future<void> _enqueue(String id, String operation, String payload) => db
      .into(db.outboxEntries)
      .insert(
        OutboxEntriesCompanion.insert(
          operationId: _uuid.v4(),
          entityId: id,
          operation: operation,
          payload: payload,
          createdAt: AppClock.nowUtc().microsecondsSinceEpoch,
        ),
      );

  Future<String> _creationPayload(String id) async {
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    return jsonEncode({
      'schema': 2,
      'kind': 'create',
      'id': id,
      'version': task.logicalVersion,
      'snapshot': task.toJson(),
    });
  }
}

String recurringOccurrenceId(String seriesId, String occurrenceKey) =>
    const Uuid().v5(
      Namespace.url.value,
      'deterministic-todo:recurrence:$seriesId:$occurrenceKey',
    );
