part of 'task_repository.dart';

/// Projects and sections: create, edit, move to Inbox, reorder (split from
/// TaskRepository, build 382).
extension TaskRepositoryProjects on TaskRepository {
  String _validatedName(String raw) {
    final name = raw.trim();
    if (name.isEmpty) throw const FormatException('Il nome è obbligatorio');
    return name;
  }

  Value<T> _changed<T extends Object>(T? value, T previous) =>
      value == null || value == previous ? const Value.absent() : Value(value);

  int _nextPosition(Iterable<int> positions) =>
      positions.fold<int>(0, (highest, n) => n > highest ? n : highest) + 1024;

  Future<String> createProject(String rawName, {String? color}) async {
    final name = _validatedName(rawName);
    final id = _uuid.v4();
    final rows = await db.select(db.projects).get();
    final position = _nextPosition(rows.map((row) => row.position));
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
    final name = _validatedName(rawName);
    final id = _uuid.v4();
    final rows = await (db.select(
      db.projectSections,
    )..where((row) => row.projectId.equals(projectId))).get();
    final position = _nextPosition(rows.map((row) => row.position));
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
    final newName = _changed(
      name == null ? null : _validatedName(name),
      project.name,
    );
    final newPosition = _changed(position, project.position);
    final archived = _changed(isArchived, project.isArchived);
    if (!newName.present && !newPosition.present && !archived.present) return;
    await db.transaction(() async {
      final current = await (db.select(
        db.projects,
      )..where((r) => r.id.equals(project.id))).getSingle();
      await (db.update(
        db.projects,
      )..where((row) => row.id.equals(project.id))).write(
        ProjectsCompanion(
          name: newName,
          position: newPosition,
          isArchived: archived,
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
    final newName = _changed(
      name == null ? null : _validatedName(name),
      section.name,
    );
    final newPosition = _changed(position, section.position);
    final archived = _changed(isArchived, section.isArchived);
    if (!newName.present && !newPosition.present && !archived.present) return;
    await db.transaction(() async {
      final current = await (db.select(
        db.projectSections,
      )..where((r) => r.id.equals(section.id))).getSingle();
      await (db.update(
        db.projectSections,
      )..where((row) => row.id.equals(section.id))).write(
        ProjectSectionsCompanion(
          name: newName,
          position: newPosition,
          isArchived: archived,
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
}

/// Explicitly checked fields only. A stale review never partially commits.
typedef ReviewedEdit = ({
  Task task,
  String? date,
  String? title,
  int? priority,
  Project? project,
});

extension ReviewedEdits on TaskRepository {
  Future<void> applyReviewedEdits(
    List<ReviewedEdit> edits,
  ) => db.transaction(() async {
    final today = CivilDate.fromDateTime(AppClock.now());
    final ids = edits.map((e) => e.task.id).toSet();
    final tasks = await (db.select(
      db.tasks,
    )..where((t) => t.id.isIn(ids))).get();
    final destinations = edits.map((e) => e.project?.id).nonNulls.toSet();
    final projects = destinations.isEmpty
        ? <Project>[]
        : await (db.select(
            db.projects,
          )..where((p) => p.id.isIn(destinations) & p.isArchived.not())).get();
    if (ids.length != edits.length ||
        edits.any(
          (e) =>
              !tasks.contains(e.task) ||
              !isOpenStatus(e.task.status) ||
              (e.date != null &&
                  (e.task.recurrence != null ||
                      e.task.seriesId != null ||
                      e.task.timeMinutes != null ||
                      e.date!.compareTo(today.toString()) < 0 ||
                      e.date!.compareTo(today.addMonths(3).toString()) >= 0 ||
                      CivilDate.fromDateTime(
                            CivilDate.parse(e.date!).asLocalDate,
                          ).toString() !=
                          e.date)) ||
              e.task.deletedAt != null ||
              e.task.completedAt != null ||
              (e.project != null &&
                  (e.task.projectId != null ||
                      e.task.sectionId != null ||
                      !projects.contains(e.project))),
        )) {
      throw StateError('Stale review');
    }
    for (final edit in edits) {
      await _update(
        edit.task,
        TasksCompanion(
          showDate: edit.date == null ? const Value.absent() : Value(edit.date),
          status: edit.date == null
              ? const Value.absent()
              : Value(legacyOpenStatus(edit.date, today).name),
          title: edit.title == null ? const Value.absent() : Value(edit.title!),
          priority: edit.priority == null
              ? const Value.absent()
              : Value(edit.priority!),
          projectId: edit.project == null
              ? const Value.absent()
              : Value(edit.project!.id),
        ),
      );
    }
  });
}
