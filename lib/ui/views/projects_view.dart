import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../data/sync/sync_service.dart';
import '../../data/task_repository.dart';
import '../app_undo.dart';
import 'empty_view_label.dart';
import 'task_order.dart';

Color projectColor(String? value) => switch (value) {
  'red' || 'berry_red' => Colors.red,
  'orange' => Colors.orange,
  'yellow' => Colors.amber,
  'blue' || 'sky_blue' => Colors.blue,
  'purple' || 'violet' => Colors.purple,
  'pink' || 'magenta' => Colors.pink,
  'green' || 'lime_green' => Colors.green,
  _ => Colors.grey,
};

/// Project list, or the selected project's sections and items.
///
/// Selection is owned by the shell (back navigation and the SQL view depend
/// on it); [tasks] are the selected project's items from `watchView`.
class ProjectsView extends StatefulWidget {
  const ProjectsView({
    required this.repository,
    required this.tasks,
    required this.selectedProjectId,
    required this.onSelectProject,
    required this.beforeLeavingProject,
    required this.onAddTask,
    required this.actions,
    required this.tileBuilder,
    this.syncService,
    super.key,
  });

  final TaskRepository repository;
  final SyncService? syncService;
  final List<Task> tasks;
  final String? selectedProjectId;
  final ValueChanged<String?> onSelectProject;

  /// Lets the shell save an open desktop editor; false keeps the project.
  final Future<bool> Function() beforeLeavingProject;
  final List<Widget> actions;
  final void Function(Project project, String? sectionId) onAddTask;
  final Widget Function(Task task) tileBuilder;

  @override
  State<ProjectsView> createState() => _ProjectsViewState();
}

class _ProjectsViewState extends State<ProjectsView> {
  TaskRepository get repository => widget.repository;

  late final projectStream = repository.activeProjects().watch();
  Stream<List<ProjectSection>>? sectionStream;
  @override
  void initState() {
    super.initState();
    _selectSections();
  }

  @override
  void didUpdateWidget(ProjectsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedProjectId != widget.selectedProjectId) {
      _selectSections();
    }
  }

  void _selectSections() {
    final id = widget.selectedProjectId;
    sectionStream = id == null ? null : repository.activeSections(id).watch();
  }

  Future<void> _move(Future<bool> change) async {
    if (await change) {
      await _sync();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('L’elenco è cambiato. Ripeti lo spostamento.'),
        ),
      );
    }
  }

  late final counts = repository.watchProjectCounts();
  Widget _name(String id, int index, String name) =>
      ReorderableDelayedDragStartListener(
        key: ValueKey('drag-$id'),
        index: index,
        child: Semantics(
          hint: 'Tieni premuto per riordinare',
          child: Text(name),
        ),
      );
  late final orphanStream = repository.watchArchivedProjectsWithTasks();

  Future<void> _sync() async => widget.syncService?.sync();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Project>>(
    stream: projectStream,
    builder: (context, projectSnapshot) => StreamBuilder<List<ProjectSection>>(
      stream: sectionStream,
      builder: (context, sectionSnapshot) {
        final activeProjects = projectSnapshot.data ?? const <Project>[];
        final selected = activeProjects
            .where((item) => item.id == widget.selectedProjectId)
            .firstOrNull;
        if (selected == null) {
          if (widget.selectedProjectId == null) {
            return _projectIndex(activeProjects);
          }
          if (projectSnapshot.hasData) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) widget.onSelectProject(null);
            });
          }
          return const SizedBox.shrink();
        }
        if (sectionSnapshot.connectionState == ConnectionState.waiting) {
          return const SizedBox.shrink();
        }
        final projectSections =
            sectionSnapshot.data ?? const <ProjectSection>[];
        final projectTasks = List<Task>.of(widget.tasks)
          ..sort((a, b) => compareByPriority(a, b, ''));
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              key: const ValueKey('back-to-projects'),
              tooltip: 'Tutti i progetti',
              onPressed: () async {
                if (await widget.beforeLeavingProject() && mounted) {
                  widget.onSelectProject(null);
                }
              },
              icon: const Icon(Icons.arrow_back),
            ),
            titleSpacing: 0,
            title: Tooltip(
              message: selected.name,
              child: Text(
                selected.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            actions: [
              ...widget.actions,
              IconButton(
                tooltip: 'Aggiungi sezione',
                onPressed: () => _addSection(selected.id),
                icon: const Icon(Icons.add_box_outlined),
              ),
              _projectActions(selected),
            ],
          ),
          body: _projectList(selected, projectSections, projectTasks),
          floatingActionButton: FloatingActionButton(
            heroTag: 'project-add-${selected.id}',
            tooltip: 'Nuova attività',
            onPressed: () => widget.onAddTask(selected, null),
            child: const Icon(Icons.add),
          ),
        );
      },
    ),
  );

  Widget _projectIndex(List<Project> activeProjects) => Column(
    children: [
      StreamBuilder<List<({Project project, int open})>>(
        stream: orphanStream,
        builder: (context, snapshot) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item
                in snapshot.data ?? const <({Project project, int open})>[])
              ListTile(
                key: ValueKey('orphaned-project-${item.project.id}'),
                dense: true,
                leading: const Icon(Icons.move_to_inbox_outlined),
                title: Text('“${item.project.name}” è stato eliminato'),
                subtitle: Text(
                  item.open == 1
                      ? 'Ha ancora 1 attività aperta'
                      : 'Ha ancora ${item.open} attività aperte',
                ),
                trailing: TextButton(
                  key: ValueKey('orphaned-to-inbox-${item.project.id}'),
                  onPressed: () => _moveToInbox(item.project),
                  child: const Text('Sposta in Inbox'),
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: activeProjects.isEmpty
            ? const EmptyViewLabel(
                'Nessun progetto',
                key: ValueKey('empty-projects'),
              )
            : StreamBuilder<Map<String, int>>(
                stream: counts,
                builder: (_, snapshot) => ReorderableListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  buildDefaultDragHandles: false,
                  itemCount: activeProjects.length,
                  onReorderItem: (from, to) => _move(
                    repository.reorderProjects(activeProjects, from, to),
                  ),
                  itemBuilder: (context, index) {
                    final project = activeProjects[index];
                    return ListTile(
                      key: ValueKey('project-row-${project.id}'),
                      dense: true,
                      leading: Icon(
                        Icons.circle,
                        size: 12,
                        color: projectColor(project.color),
                      ),
                      title: _name(project.id, index, project.name),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if ((snapshot.data?[project.id] ?? 0) > 0)
                            Text('${snapshot.data![project.id]}'),
                          _projectActions(project),
                        ],
                      ),
                      onTap: () => widget.onSelectProject(project.id),
                    );
                  },
                ),
              ),
      ),
    ],
  );

  Widget _projectList(
    Project project,
    List<ProjectSection> sections,
    List<Task> tasks,
  ) {
    final projectId = project.id;
    final bySection = <String?, List<Task>>{};
    final ids = sections.map((s) => s.id).toSet();
    for (final task in tasks) {
      final id = ids.contains(task.sectionId) ? task.sectionId : null;
      bySection.putIfAbsent(id, () => []).add(task);
    }
    final loose = bySection[null] ?? const <Task>[];
    final key = PageStorageKey('project-list-$projectId');
    if (sections.isEmpty) {
      return ListView.builder(
        key: key,
        padding: const EdgeInsets.only(bottom: 96),
        itemCount: loose.length,
        itemBuilder: (_, i) => widget.tileBuilder(loose[i]),
      );
    }
    return ReorderableListView.builder(
      key: key,
      padding: const EdgeInsets.only(bottom: 96),
      buildDefaultDragHandles: false,
      itemCount: sections.length,
      onReorderItem: (from, to) =>
          _move(repository.reorderSections(sections, from, to)),
      itemBuilder: (_, index) {
        final section = sections[index];
        final add = IconButton(
          key: ValueKey('add-task-${section.id}'),
          tooltip: 'Aggiungi attività in ${section.name}',
          icon: const Icon(Icons.add),
          onPressed: () => widget.onAddTask(project, section.id),
        );
        final name = _name(section.id, index, section.name);
        final sectionKey = PageStorageKey(
          'project-section-$projectId-${section.id}',
        );
        if (!bySection.containsKey(section.id)) {
          return ListTile(
            key: sectionKey,
            dense: true,
            title: _sectionActions(section, child: name),
            trailing: add,
          );
        }
        return ExpansionTile(
          key: sectionKey,
          initiallyExpanded: true,
          title: name,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [add, _sectionActions(section)],
          ),
          children: [
            for (final task in bySection[section.id] ?? const <Task>[])
              widget.tileBuilder(task),
          ],
        );
      },
      footer: loose.isEmpty
          ? null
          : ExpansionTile(
              key: PageStorageKey('project-unsectioned-$projectId'),
              initiallyExpanded: true,
              title: const Text('Senza sezione'),
              children: [for (final task in loose) widget.tileBuilder(task)],
            ),
    );
  }

  Future<String?> _askName(
    String title,
    String label, {
    String? initialValue,
  }) async {
    final controller = TextEditingController(text: initialValue);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Crea'),
          ),
        ],
      ),
    );
    controller.dispose();
    return value?.trim().isEmpty == true ? null : value?.trim();
  }

  Future<void> _addSection(String projectId) async {
    final name = await _askName('Nuova sezione', 'Nome');
    if (name == null) return;
    await repository.createProjectSection(projectId, name);
    await _sync();
  }

  Widget _projectActions(Project project) {
    return PopupMenuButton<String>(
      key: ValueKey('project-actions-${project.id}'),
      tooltip: 'Azioni progetto',
      onSelected: (action) => _handleProjectAction(action, project),
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'rename', child: Text('Rinomina')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'delete', child: Text('Elimina')),
      ],
    );
  }

  Future<void> _handleProjectAction(String action, Project project) async {
    if (action == 'rename') {
      final name = await _askName(
        'Rinomina progetto',
        'Nome',
        initialValue: project.name,
      );
      if (name == null) return;
      await repository.updateProject(project, name: name);
    } else if (action == 'delete') {
      // Archiving a project with open tasks used to orphan them (seen with
      // «Collaudo Web 250», build 265): they now go to Inbox first.
      final open = await repository.openTaskCount(project.id);
      if (open > 0) {
        if (!await _confirmDeleteWithTasks(project, open)) return;
        await _moveToInbox(project);
        return;
      }
      await repository.updateProject(project, isArchived: true);
      if (!mounted) return;
      if (widget.selectedProjectId == project.id) widget.onSelectProject(null);
      AppUndo.show(
        context,
        message: 'Progetto “${project.name}” eliminato',
        undo: () async {
          final current = await (repository.db.select(
            repository.db.projects,
          )..where((row) => row.id.equals(project.id))).getSingle();
          await repository.updateProject(current, isArchived: false);
          await _sync();
        },
      );
    }
    await _sync();
  }

  /// Moves every task of [project] to Inbox and archives it, with undo.
  /// For an already deleted project undo keeps it deleted.
  Future<void> _moveToInbox(Project project) async {
    final wasArchived = project.isArchived;
    final moved = await repository.moveProjectToInbox(project);
    if (mounted) {
      if (widget.selectedProjectId == project.id) widget.onSelectProject(null);
      AppUndo.show(
        context,
        message: '${moved.length} attività spostate in Inbox',
        undo: () async {
          await repository.undoMoveProjectToInbox(project, moved);
          if (wasArchived) {
            final current = await (repository.db.select(
              repository.db.projects,
            )..where((row) => row.id.equals(project.id))).getSingle();
            await repository.updateProject(current, isArchived: true);
          }
          await _sync();
        },
      );
    }
    await _sync();
  }

  Future<bool> _confirmDeleteWithTasks(Project project, int open) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Eliminare “${project.name}”?'),
          content: Text(
            'Il progetto contiene $open ${open == 1 ? "attività aperta" : "attività aperte"}. '
            'Tutte le attività, anche quelle completate, perderanno progetto e sezione. '
            'Le date restano invariate. Puoi annullare subito dopo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              key: const ValueKey('confirm-delete-project-with-tasks'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sposta in Inbox ed elimina'),
            ),
          ],
        ),
      ) ??
      false;

  Widget _sectionActions(ProjectSection section, {Widget? child}) {
    return PopupMenuButton<String>(
      key: ValueKey('section-actions-${section.id}'),
      tooltip: 'Azioni sezione',
      onSelected: (action) => _handleSectionAction(action, section),
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'rename', child: Text('Rinomina')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'delete', child: Text('Elimina')),
      ],
      child: child,
    );
  }

  Future<void> _handleSectionAction(
    String action,
    ProjectSection section,
  ) async {
    if (action == 'rename') {
      final name = await _askName(
        'Rinomina sezione',
        'Nome',
        initialValue: section.name,
      );
      if (name == null) return;
      await repository.updateProjectSection(section, name: name);
    } else if (action == 'delete') {
      await repository.updateProjectSection(section, isArchived: true);
      if (!mounted) return;
      AppUndo.show(
        context,
        message: 'Sezione “${section.name}” eliminata',
        undo: () async {
          final current = await (repository.db.select(
            repository.db.projectSections,
          )..where((row) => row.id.equals(section.id))).getSingle();
          await repository.updateProjectSection(current, isArchived: false);
          await _sync();
        },
      );
    }
    await _sync();
  }
}

Future<String?> createProjectDialog(
  BuildContext context,
  TaskRepository repository,
) async {
  final controller = TextEditingController();
  var color = 'green';
  final result = await showDialog<(String, String)>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Nuovo progetto'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nome'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final value in const [
                  'red',
                  'orange',
                  'yellow',
                  'green',
                  'blue',
                  'purple',
                  'pink',
                ])
                  ChoiceChip(
                    avatar: CircleAvatar(backgroundColor: projectColor(value)),
                    label: const SizedBox.shrink(),
                    selected: color == value,
                    onSelected: (_) => setDialogState(() => color = value),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, (controller.text, color)),
            child: const Text('Crea'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  if (result == null || result.$1.trim().isEmpty) return null;
  return repository.createProject(result.$1, color: result.$2);
}
