part of 'task_repository.dart';

/// Link inventory reads and edits (split from TaskRepository, build 382).
extension TaskRepositoryLinks on TaskRepository {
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
}
