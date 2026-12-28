import 'package:flutter/material.dart';

import '../../data/local/database.dart';
import '../../data/sync/sync_service.dart';
import '../../data/task_repository.dart';
import '../app_undo.dart';
import '../confirm_dialog.dart';
import '../project_card_link.dart';
import '../project_color.dart';
import 'empty_view_label.dart';
import 'task_order.dart';

export '../project_color.dart';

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
      reordering = false;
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

  /// Build 380: a long press opens the actions; reordering is a separate
  /// mode, entered from them, with visible handles and a «Fine» button.
  bool reordering = false;

  Widget _dragHandle(String id, int index) => ReorderableDragStartListener(
    key: ValueKey('drag-$id'),
    index: index,
    child: const Padding(
      padding: EdgeInsets.all(8),
      child: Icon(Icons.drag_handle),
    ),
  );

  Widget _reorderHeader() => ListTile(
    key: const ValueKey('reorder-header'),
    dense: true,
    leading: const Icon(Icons.swap_vert),
    title: const Text('Trascina le maniglie per riordinare'),
    trailing: TextButton(
      key: const ValueKey('reorder-done'),
      onPressed: () => setState(() => reordering = false),
      child: const Text('Fine'),
    ),
  );

  /// Menu next to the widget of [context], as a ⋮ button would open it.
  Future<String?> _menuAt(
    BuildContext context,
    List<PopupMenuEntry<String>> items,
  ) {
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(
      Offset(box.size.width, 0),
      ancestor: overlay,
    );
    return showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy,
        overlay.size.width - origin.dx,
        overlay.size.height - origin.dy,
      ),
      items: items,
    );
  }

  static const _actions = <PopupMenuEntry<String>>[
    PopupMenuItem(value: 'rename', child: Text('Rinomina')),
    PopupMenuItem(value: 'reorder', child: Text('Riordina')),
    PopupMenuDivider(),
    PopupMenuItem(value: 'delete', child: Text('Elimina')),
  ];
  static const _projectMenu = <PopupMenuEntry<String>>[
    PopupMenuItem(value: 'card', child: Text('Scheda Second Brain')),
    ..._actions,
  ];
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
            // Tap the name to rename it (build 380).
            title: Tooltip(
              message: 'Rinomina ${selected.name}',
              child: InkWell(
                key: const ValueKey('project-title-rename'),
                onTap: () => _handleProjectAction('rename', selected),
                child: Text(
                  selected.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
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
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ProjectCardLink(db: repository.db, projectId: selected.id),
              Expanded(
                child: _projectList(selected, projectSections, projectTasks),
              ),
            ],
          ),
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
                  header: reordering ? _reorderHeader() : null,
                  itemCount: activeProjects.length,
                  onReorderItem: (from, to) => _move(
                    repository.reorderProjects(activeProjects, from, to),
                  ),
                  itemBuilder: (context, index) {
                    final project = activeProjects[index];
                    final open = snapshot.data?[project.id] ?? 0;
                    // Projects with nothing open read quieter, in place
                    // (build 380).
                    final quiet = snapshot.hasData && open == 0;
                    return _HoverActions(
                      key: ValueKey('project-row-${project.id}'),
                      enabled: !reordering,
                      builder: (hovered) => Builder(
                        builder: (rowContext) => ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.circle,
                            size: 12,
                            color: projectColor(
                              project.color,
                            ).withValues(alpha: quiet ? 0.45 : 1),
                          ),
                          title: Text(
                            project.name,
                            style: quiet
                                ? TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  )
                                : null,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (open > 0) Text('$open'),
                              if (reordering)
                                _dragHandle(project.id, index)
                              else if (hovered)
                                _projectActions(project),
                            ],
                          ),
                          onTap: reordering
                              ? null
                              : () => widget.onSelectProject(project.id),
                          onLongPress: reordering
                              ? null
                              : () async {
                                  final action = await _menuAt(
                                    rowContext,
                                    _projectMenu,
                                  );
                                  if (action != null) {
                                    await _handleProjectAction(action, project);
                                  }
                                },
                        ),
                      ),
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
      header: reordering ? _reorderHeader() : null,
      itemCount: sections.length,
      onReorderItem: (from, to) =>
          _move(repository.reorderSections(sections, from, to)),
      itemBuilder: (_, index) {
        final section = sections[index];
        final add = reordering
            ? _dragHandle(section.id, index)
            : IconButton(
                key: ValueKey('add-task-${section.id}'),
                tooltip: 'Aggiungi attività in ${section.name}',
                icon: const Icon(Icons.add),
                onPressed: () => widget.onAddTask(project, section.id),
              );
        final sectionKey = PageStorageKey(
          'project-section-$projectId-${section.id}',
        );
        // Long press on the name for the actions, tap still expands
        // (build 380); the ⋮ shows only under a mouse pointer.
        final name = Builder(
          builder: (nameContext) => GestureDetector(
            key: ValueKey('section-name-${section.id}'),
            behavior: HitTestBehavior.opaque,
            onLongPress: reordering
                ? null
                : () async {
                    final action = await _menuAt(nameContext, _actions);
                    if (action != null) {
                      await _handleSectionAction(action, section);
                    }
                  },
            child: Text(section.name),
          ),
        );
        final tasks = bySection[section.id];
        return _HoverActions(
          key: sectionKey,
          enabled: !reordering,
          builder: (hovered) {
            final trailing = Row(
              mainAxisSize: MainAxisSize.min,
              children: [add, if (hovered) _sectionActions(section)],
            );
            final title = reordering
                ? Text(section.name)
                : tasks == null
                ? _sectionActions(section, child: name)
                : name;
            if (tasks == null) {
              return ListTile(
                dense: true,
                minTileHeight: 40,
                title: title,
                trailing: trailing,
              );
            }
            return ExpansionTile(
              key: PageStorageKey('project-section-tile-${section.id}'),
              initiallyExpanded: true,
              dense: true,
              minTileHeight: 40,
              childrenPadding: EdgeInsets.zero,
              title: title,
              trailing: trailing,
              children: [for (final task in tasks) widget.tileBuilder(task)],
            );
          },
        );
      },
      footer: loose.isEmpty
          ? null
          : ExpansionTile(
              key: PageStorageKey('project-unsectioned-$projectId'),
              initiallyExpanded: true,
              dense: true,
              minTileHeight: 40,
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
      itemBuilder: (_) => _projectMenu,
    );
  }

  Future<void> _handleProjectAction(String action, Project project) async {
    if (action == 'card') {
      await editProjectCard(context, repository.db, project);
      return;
    }
    if (action == 'reorder') {
      setState(() => reordering = true);
      return;
    }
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

  Future<bool> _confirmDeleteWithTasks(
    Project project,
    int open,
  ) async => await confirmAction(
    context,
    title: 'Eliminare “${project.name}”?',
    content:
        'Il progetto contiene $open ${open == 1 ? "attività aperta" : "attività aperte"}. '
        'Tutte le attività, anche quelle completate, perderanno progetto e sezione. '
        'Le date restano invariate. Puoi annullare subito dopo.',
    confirm: 'Sposta in Inbox ed elimina',
    confirmKey: const ValueKey('confirm-delete-project-with-tasks'),
  );

  Widget _sectionActions(ProjectSection section, {Widget? child}) {
    return PopupMenuButton<String>(
      key: ValueKey('section-actions-${section.id}'),
      tooltip: 'Azioni sezione',
      onSelected: (action) => _handleSectionAction(action, section),
      itemBuilder: (_) => _actions,
      child: child,
    );
  }

  Future<void> _handleSectionAction(
    String action,
    ProjectSection section,
  ) async {
    if (action == 'reorder') {
      setState(() => reordering = true);
      return;
    }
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

/// Tells [builder] whether a mouse pointer is over the row, to show the ⋮
/// only then (web and desktop); on touch the actions come from a long press
/// (build 380).
class _HoverActions extends StatefulWidget {
  const _HoverActions({required this.builder, this.enabled = true, super.key});

  final Widget Function(bool hovered) builder;
  final bool enabled;

  @override
  State<_HoverActions> createState() => _HoverActionsState();
}

class _HoverActionsState extends State<_HoverActions> {
  bool hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => hovered = true),
    onExit: (_) => setState(() => hovered = false),
    child: widget.builder(widget.enabled && hovered),
  );
}
