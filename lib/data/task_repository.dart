import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:uuid/uuid.dart';

import '../domain/clock.dart';
import '../domain/link_inventory.dart';
import '../domain/recurrence.dart';
import '../domain/task.dart';
import '../domain/task_planning.dart';
import '../domain/text_fold.dart';
import 'local/database.dart';
import 'sync/synced_settings.dart';
import 'sync/task_sync_writer.dart' show dailyRolloverGuard;

class TaskRepository {
  Stream<Map<String, int>> watchProjectCounts() => db
      .customSelect(
        "SELECT project_id, COUNT(*) AS n FROM tasks WHERE project_id IS NOT NULL AND deleted_at IS NULL AND status != 'completed' GROUP BY project_id",
        readsFrom: {db.tasks},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.read<String>('project_id'): row.read<int>('n'),
        },
      )
      .distinct(mapEquals);

  TaskRepository(this.db, {required this.deviceId, Uuid? uuid})
    : _uuid = uuid ?? const Uuid();

  final AppDatabase db;
  final String deviceId;
  final Uuid _uuid;

  /// Read only the current screen; long descriptions in other views stay in SQLite.
  ///
  /// This is the only definition of view membership: the UI sorts and groups
  /// the rows but never filters them again. See [legacyOpenStatus].
  Stream<List<Task>> watchView({
    required String view,
    required String today,
    String? projectId,
    String? fromDate,
    String? throughDate,
  }) {
    if (view == 'completed') return watchCompleted();
    final query = db.select(db.tasks)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.status.equals(TaskStatus.completed.name).not(),
      );
    Expression<bool> open($TasksTable t) =>
        t.status.equals(TaskStatus.waiting.name).not();
    switch (view) {
      case 'today':
        // Overdue and today's dated items, plus the Inbox: undated items
        // without a project. Waiting items only on their exact date.
        query.where(
          (t) =>
              (open(t) & t.showDate.isSmallerOrEqualValue(today)) |
              (open(t) & t.showDate.isNull() & t.projectId.isNull()) |
              t.showDate.equals(today),
        );
      case 'upcoming':
        query.where(
          (t) =>
              open(t) &
              t.showDate.isBiggerThanValue(today) &
              t.showDate.isBiggerOrEqualValue(fromDate ?? today) &
              t.showDate.isSmallerOrEqualValue(throughDate ?? today),
        );
      case 'projects':
        query.where(
          (t) => projectId == null
              ? const Constant(false)
              : t.projectId.equals(projectId),
        );
      default:
        query.where((t) => const Constant(false));
    }
    query.orderBy([
      (t) => OrderingTerm(expression: t.position),
      (t) => OrderingTerm(expression: t.createdAt),
      (t) => OrderingTerm(expression: t.id),
    ]);
    return query.watch();
  }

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

  /// Search filtered and bounded in SQLite: active items before completed
  /// ones, then by date. Matching ignores case and accents ("attivita"
  /// finds "attività"): accents are folded on both sides, `LIKE` folds case.
  Stream<List<Task>> watchSearch({
    required String text,
    bool projectOnly = false,
    String? onDate,
    bool undated = false,
    bool recurring = false,
    bool highPriority = false,
    int limit = searchLimit,
  }) {
    final pattern = searchLikePattern(text);
    final terms = serviceUrlTerms(text);
    Expression<bool> matches(String column) {
      Expression<bool> result = CustomExpression<String>(
        sqlFoldAccents(column),
      ).like(pattern, escapeChar: r'\');
      for (final term in terms) {
        result = result | CustomExpression<String>(column).like('%$term%');
      }
      return result;
    }

    final matchingProjects = db.selectOnly(db.projects)
      ..addColumns([db.projects.id])
      ..where(matches('"projects"."name"'));
    final inProject = db.tasks.projectId.isInQuery(matchingProjects);
    final query = db.select(db.tasks)..where((t) => t.deletedAt.isNull());
    if (text.isNotEmpty) {
      query.where(
        (t) => projectOnly
            ? inProject
            : matches('"tasks"."title"') |
                  matches('"tasks"."notes"') |
                  inProject,
      );
    }
    if (onDate != null) query.where((t) => t.showDate.equals(onDate));
    if (undated) query.where((t) => t.showDate.isNull());
    if (recurring) query.where((t) => t.recurrence.isNotNull());
    if (highPriority) query.where((t) => t.priority.isBiggerOrEqualValue(3));
    query
      ..orderBy([
        (t) => OrderingTerm(
          expression: t.status.equals(TaskStatus.completed.name),
        ),
        (t) => OrderingTerm(expression: t.showDate.isNull()),
        (t) => OrderingTerm(expression: t.showDate),
        (t) => OrderingTerm(expression: t.position),
        (t) => OrderingTerm(expression: t.id),
      ])
      ..limit(limit);
    return query.watch();
  }

  /// Only subscribe while the inventory is open. Exclude trash and avoid
  /// transferring unrelated history to Dart, even for completed tasks.
  Stream<List<LinkOccurrence>> watchLinks() {
    String candidate(String column) =>
        "($column LIKE '%http://%' OR $column LIKE '%https://%' OR $column LIKE '%www.%')";
    return db
        .customSelect(
          '''
      SELECT t.id, t.title, t.notes, p.name AS project, t.status, 'task' AS kind
      FROM tasks t LEFT JOIN projects p ON p.id = t.project_id
      WHERE t.deleted_at IS NULL AND
        (${candidate('t.title')} OR ${candidate('t.notes')})
      UNION ALL
      SELECT id, name, NULL, '', '', 'project' FROM projects
      WHERE ${candidate('name')}
      UNION ALL
      SELECT s.id, s.name, NULL, p.name, '', 'section'
      FROM project_sections s LEFT JOIN projects p ON p.id = s.project_id
      WHERE ${candidate('s.name')}
      ORDER BY project, title, id
    ''',
          readsFrom: {db.tasks, db.projects, db.projectSections},
        )
        .watch()
        .map((rows) {
          final links = <LinkOccurrence>[];
          for (final row in rows) {
            final title = row.read<String>('title');
            final project = row.readNullable<String>('project') ?? 'Inbox';
            final completed =
                row.read<String>('status') == TaskStatus.completed.name;
            void add(LinkField field, String text) {
              links.addAll(
                LinkSource(
                  row.read<String>('id'),
                  field,
                  text,
                  title,
                  project,
                  completed,
                ).links(),
              );
            }

            add(switch (row.read<String>('kind')) {
              'project' => LinkField.project,
              'section' => LinkField.section,
              _ => LinkField.title,
            }, title);
            final notes = row.readNullable<String>('notes');
            if (notes != null) add(LinkField.notes, notes);
          }
          return links;
        });
  }

  /// Offsets are valid only for the exact field seen when opening the dialog.
  Future<bool> replaceLink(LinkOccurrence link, String address, String name) =>
      setLinkSourceText(
        link.source,
        expected: link.source.text,
        value: link.replace(address, name),
      );

  /// Writes [value] into the field [source] points to, only while it still
  /// holds [expected]: a link replacement, or its undo, never overwrites a
  /// text changed elsewhere in the meantime.
  Future<bool> setLinkSourceText(
    LinkSource source, {
    required String expected,
    required String value,
  }) => db.transaction(() async {
    switch (source.field) {
      case LinkField.project:
        final project = await (db.select(
          db.projects,
        )..where((p) => p.id.equals(source.id))).getSingleOrNull();
        if (project == null || project.name != expected) return false;
        await updateProject(project, name: value);
      case LinkField.section:
        final section = await (db.select(
          db.projectSections,
        )..where((s) => s.id.equals(source.id))).getSingleOrNull();
        if (section == null || section.name != expected) return false;
        await updateProjectSection(section, name: value);
      case LinkField.title:
      case LinkField.notes:
        final task =
            await (db.select(db.tasks)
                  ..where((t) => t.id.equals(source.id) & t.deletedAt.isNull()))
                .getSingleOrNull();
        final title = source.field == LinkField.title;
        if (task == null || (title ? task.title : task.notes) != expected) {
          return false;
        }
        await _update(
          task,
          title
              ? TasksCompanion(title: Value(value))
              : TasksCompanion(notes: Value(value)),
        );
    }
    return true;
  });

  static const searchLimit = 100;

  Stream<List<Task>> watchAll() =>
      (db.select(db.tasks)
            ..where((task) => task.deletedAt.isNull())
            ..orderBy([
              (task) => OrderingTerm(expression: task.position),
              (task) => OrderingTerm(expression: task.createdAt),
              (task) => OrderingTerm(expression: task.id),
            ]))
          .watch();

  Stream<List<Task>> watchActive() =>
      (db.select(db.tasks)
            ..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.status.equals(TaskStatus.completed.name).not(),
            )
            ..orderBy([
              (task) => OrderingTerm(expression: task.position),
              (task) => OrderingTerm(expression: task.createdAt),
              (task) => OrderingTerm(expression: task.id),
            ]))
          .watch();

  // Count the same recoverable rows as watchTrash, without its page limit.
  Stream<({int trash, int undated})> watchSettingsCounts() => db
      .customSelect(
        '''
 SELECT (SELECT COUNT(*) FROM tasks WHERE deleted_at IS NULL AND show_date IS NULL
 AND project_id IS NULL AND status <> 'completed') AS undated,
 (SELECT COUNT(*) FROM projects WHERE is_archived = 1)
 + (SELECT COUNT(*) FROM project_sections WHERE is_archived = 1)
 + (SELECT COUNT(*) FROM tasks t WHERE t.deleted_at IS NOT NULL AND
 (t.status='completed' OR NOT EXISTS(SELECT 1 FROM tasks live WHERE live.series_id=t.series_id
 AND live.id<>t.id AND live.deleted_at IS NULL AND live.status<>'completed'))) AS trash
 ''',
        readsFrom: {db.tasks, db.projects, db.projectSections},
      )
      .watchSingle()
      .map(
        (row) =>
            (trash: row.read<int>('trash'), undated: row.read<int>('undated')),
      )
      .distinct();

  Stream<List<Task>> watchUndatedActive() =>
      (db.select(db.tasks)
            ..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.showDate.isNull() &
                  task.projectId.isNull() &
                  task.status.equals(TaskStatus.completed.name).not(),
            )
            ..orderBy([
              (task) => OrderingTerm(expression: task.position),
              (task) => OrderingTerm(expression: task.createdAt),
              (task) => OrderingTerm(expression: task.id),
            ]))
          .watch();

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

  Stream<List<Task>> watchCompleted({int limit = 200}) =>
      (db.select(db.tasks)
            ..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.status.equals(TaskStatus.completed.name),
            )
            ..orderBy([
              (task) => OrderingTerm(
                expression: task.completedAt,
                mode: OrderingMode.desc,
              ),
              (task) => OrderingTerm(expression: task.id),
            ])
            ..limit(limit))
          .watch();

  /// Trashed tasks the user can restore. An open occurrence whose series
  /// still has another live open occurrence is left out: it is the copy an
  /// Undo of a completion removed, and restoring it would duplicate the
  /// series (build 311). Its tombstone stays for sync and for the next
  /// completion, which revives it.
  Stream<List<Task>> watchTrash({int limit = 200}) {
    final live = db.alias(db.tasks, 'live');
    return (db.select(db.tasks)
          ..where(
            (task) =>
                task.deletedAt.isNotNull() &
                (task.status.equals(TaskStatus.completed.name) |
                    notExistsQuery(
                      db.select(live)..where(
                        (other) =>
                            other.seriesId.equalsExp(task.seriesId) &
                            other.id.equalsExp(task.id).not() &
                            other.deletedAt.isNull() &
                            other.status
                                .equals(TaskStatus.completed.name)
                                .not(),
                      ),
                    )),
          )
          ..orderBy([
            (task) => OrderingTerm(
              expression: task.deletedAt,
              mode: OrderingMode.desc,
            ),
            (task) => OrderingTerm(expression: task.id),
          ])
          ..limit(limit))
        .watch();
  }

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
  }) async {
    final title = rawTitle.trim();
    if (title.isEmpty) throw const FormatException('Il titolo è obbligatorio');
    final id = _uuid.v4();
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

  Future<String> createProject(String rawName, {String? color}) async {
    final name = rawName.trim();
    if (name.isEmpty) throw const FormatException('Il nome è obbligatorio');
    final id = _uuid.v4();
    final rows = await db.select(db.projects).get();
    final position =
        rows.fold<int>(
          0,
          (max, row) => row.position > max ? row.position : max,
        ) +
        1024;
    await db
        .into(db.projects)
        .insert(
          ProjectsCompanion.insert(
            id: id,
            name: name,
            color: Value(color),
            position: position,
            deviceId: deviceId,
          ),
        );
    return id;
  }

  Future<String> createProjectSection(String projectId, String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty) throw const FormatException('Il nome è obbligatorio');
    final id = _uuid.v4();
    final rows = await (db.select(
      db.projectSections,
    )..where((row) => row.projectId.equals(projectId))).get();
    final position =
        rows.fold<int>(
          0,
          (max, row) => row.position > max ? row.position : max,
        ) +
        1024;
    await db
        .into(db.projectSections)
        .insert(
          ProjectSectionsCompanion.insert(
            id: id,
            projectId: projectId,
            name: name,
            position: position,
            deviceId: deviceId,
          ),
        );
    return id;
  }

  Future<void> updateProject(
    Project project, {
    String? name,
    int? position,
    bool? isArchived,
  }) async {
    final normalizedName = name?.trim();
    if (normalizedName != null && normalizedName.isEmpty) {
      throw const FormatException('Il nome è obbligatorio');
    }
    if ((normalizedName == null || normalizedName == project.name) &&
        (position == null || position == project.position) &&
        (isArchived == null || isArchived == project.isArchived)) {
      return;
    }
    await db.transaction(() async {
      final current = await (db.select(
        db.projects,
      )..where((r) => r.id.equals(project.id))).getSingle();
      await (db.update(
        db.projects,
      )..where((row) => row.id.equals(project.id))).write(
        ProjectsCompanion(
          name: normalizedName == null || normalizedName == project.name
              ? const Value.absent()
              : Value(normalizedName),
          position: position == null || position == project.position
              ? const Value.absent()
              : Value(position),
          isArchived: isArchived == null || isArchived == project.isArchived
              ? const Value.absent()
              : Value(isArchived),
          logicalVersion: Value(current.logicalVersion + 1),
          deviceId: Value(deviceId),
        ),
      );
    });
  }

  Future<void> updateProjectSection(
    ProjectSection section, {
    String? name,
    int? position,
    bool? isArchived,
  }) async {
    final normalizedName = name?.trim();
    if (normalizedName != null && normalizedName.isEmpty) {
      throw const FormatException('Il nome è obbligatorio');
    }
    if ((normalizedName == null || normalizedName == section.name) &&
        (position == null || position == section.position) &&
        (isArchived == null || isArchived == section.isArchived)) {
      return;
    }
    await db.transaction(() async {
      final current = await (db.select(
        db.projectSections,
      )..where((r) => r.id.equals(section.id))).getSingle();
      await (db.update(
        db.projectSections,
      )..where((row) => row.id.equals(section.id))).write(
        ProjectSectionsCompanion(
          name: normalizedName == null || normalizedName == section.name
              ? const Value.absent()
              : Value(normalizedName),
          position: position == null || position == section.position
              ? const Value.absent()
              : Value(position),
          isArchived: isArchived == null || isArchived == section.isArchived
              ? const Value.absent()
              : Value(isArchived),
          logicalVersion: Value(current.logicalVersion + 1),
          deviceId: Value(deviceId),
        ),
      );
    });
  }

  /// Explicit conversion of a legacy Inbox project (or any project): its
  /// items lose project and section, becoming Inbox items, and the project is
  /// archived. Returns the previous placement for [undoMoveProjectToInbox].
  Future<List<({String id, String? sectionId})>> moveProjectToInbox(
    Project project,
  ) => db.transaction(() async {
    final tasks =
        await (db.select(db.tasks)..where(
              (row) =>
                  row.projectId.equals(project.id) & row.deletedAt.isNull(),
            ))
            .get();
    for (final task in tasks) {
      await _update(
        task,
        const TasksCompanion(projectId: Value(null), sectionId: Value(null)),
      );
    }
    final current = await (db.select(
      db.projects,
    )..where((row) => row.id.equals(project.id))).getSingle();
    await updateProject(current, isArchived: true);
    return [for (final task in tasks) (id: task.id, sectionId: task.sectionId)];
  });

  /// Deleted (archived) projects that still own open tasks. Their dated
  /// tasks stay visible by date, but no project view shows them and the
  /// editor cannot name the project: an explicit move to Inbox repairs it.
  Stream<List<({Project project, int open})>>
  watchArchivedProjectsWithTasks() => db
      .customSelect(
        'SELECT p.id AS id, COUNT(t.id) AS open FROM projects p '
        'JOIN tasks t ON t.project_id = p.id '
        'WHERE p.is_archived = 1 AND t.deleted_at IS NULL '
        "AND t.status != 'completed' GROUP BY p.id",
        readsFrom: {db.projects, db.tasks},
      )
      .watch()
      .asyncMap((rows) async {
        if (rows.isEmpty) return const [];
        final counts = {
          for (final row in rows) row.read<String>('id'): row.read<int>('open'),
        };
        final projects = await (db.select(
          db.projects,
        )..where((p) => p.id.isIn(counts.keys))).get();
        return [
          for (final project in projects)
            (project: project, open: counts[project.id]!),
        ]..sort((a, b) => a.project.name.compareTo(b.project.name));
      });

  /// Open, not deleted tasks of [projectId].
  Future<int> openTaskCount(String projectId) async {
    final count = db.tasks.id.count();
    final row =
        await (db.selectOnly(db.tasks)
              ..addColumns([count])
              ..where(
                db.tasks.projectId.equals(projectId) &
                    db.tasks.deletedAt.isNull() &
                    db.tasks.status.equals(TaskStatus.completed.name).not(),
              ))
            .getSingle();
    return row.read(count) ?? 0;
  }

  /// Restores only items still without a project: a later explicit choice wins.
  Future<void> undoMoveProjectToInbox(
    Project project,
    List<({String id, String? sectionId})> moved,
  ) => db.transaction(() async {
    final current = await (db.select(
      db.projects,
    )..where((row) => row.id.equals(project.id))).getSingle();
    await updateProject(current, isArchived: false);
    for (final placement in moved) {
      final task = await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(placement.id))).getSingleOrNull();
      if (task == null || task.projectId != null) continue;
      await _update(
        task,
        TasksCompanion(
          projectId: Value(project.id),
          sectionId: Value(placement.sectionId),
        ),
      );
    }
  });

  Selectable<Project> activeProjects() => db.select(db.projects)
    ..where((r) => r.isArchived.equals(false))
    ..orderBy([
      (r) => OrderingTerm(expression: r.position),
      (r) => OrderingTerm(expression: r.name),
      (r) => OrderingTerm(expression: r.id),
    ]);

  Selectable<ProjectSection> activeSections(String projectId) =>
      db.select(db.projectSections)
        ..where(
          (r) => r.isArchived.equals(false) & r.projectId.equals(projectId),
        )
        ..orderBy([
          (r) => OrderingTerm(expression: r.position),
          (r) => OrderingTerm(expression: r.id),
        ]);

  /// Move, don't swap. Reuse existing slots and reject stale drags after a sync.
  Future<bool> reorderProjects(List<Project> shown, int from, int to) =>
      _reorder(
        shown,
        from,
        to,
        activeProjects(),
        (p) => p.id,
        (p) => p.position,
        (p, position) => updateProject(p, position: position),
      );

  Future<bool> reorderSections(List<ProjectSection> shown, int from, int to) =>
      _reorder(
        shown,
        from,
        to,
        activeSections(shown.first.projectId),
        (s) => s.id,
        (s) => s.position,
        (s, position) => updateProjectSection(s, position: position),
      );

  Future<bool> _reorder<T>(
    List<T> shown,
    int from,
    int to,
    Selectable<T> query,
    String Function(T) id,
    int Function(T) position,
    Future<void> Function(T, int) save,
  ) => db.transaction(() async {
    if (from == to) return true;
    final rows = await query.get();
    if (rows.length != shown.length) return false;
    for (var i = 0; i < rows.length; i++) {
      if (id(rows[i]) != id(shown[i])) return false;
    }
    final slots = rows.map(position).toList();
    final ordered = List<T>.of(rows);
    ordered.insert(to, ordered.removeAt(from));
    for (var i = 0; i < ordered.length; i++) {
      // Concurrent additions can occupy the same slot.
      if (i > 0 && slots[i] <= slots[i - 1]) slots[i] = slots[i - 1] + 1;
      if (position(ordered[i]) != slots[i]) await save(ordered[i], slots[i]);
    }
    return true;
  });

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
        final settings =
            SyncedSettings.shared != null &&
                identical(SyncedSettings.shared!.db, db)
            ? SyncedSettings.shared!
            : SyncedSettings(db);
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

/// `LIKE` pattern for a search: the words of [text], accents folded, in
/// order with anything between them (build 380). Spacing, apostrophes and
/// common punctuation no longer have to match: "dell appuntamento" finds
/// "dell’appuntamento", "follow up" finds "follow-up".
String searchLikePattern(String text) {
  String escape(String value) =>
      value.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');
  final words = searchWords(text);
  if (words.isEmpty) return '%${escape(foldAccents(text))}%';
  return '%${words.map(escape).join('%')}%';
}
