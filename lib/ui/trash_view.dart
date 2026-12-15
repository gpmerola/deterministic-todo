import 'dart:async';

import 'package:flutter/material.dart';

import '../data/local/database.dart';
import '../data/sync/sync_service.dart';
import '../data/task_repository.dart';
import 'confirm_dialog.dart';
import 'linked_text.dart';
import 'notice.dart';
import 'stable_stream.dart';
import 'task_list_sheet.dart';

class TrashView extends StatelessWidget {
  const TrashView({required this.repository, this.syncService, super.key});

  final TaskRepository repository;
  final SyncService? syncService;

  Future<void> _emptyTrash(BuildContext context) async {
    final confirmed = await confirmAction(
      context,
      title: 'Svuotare il Cestino?',
      content: syncService == null
          ? 'Tutti gli elementi nel Cestino saranno eliminati '
                'definitivamente da questo dispositivo. Questa azione '
                'non può essere annullata.'
          : 'Tutti gli elementi nel Cestino saranno eliminati '
                'definitivamente dal cloud e da questo dispositivo. '
                'Una traccia della cancellazione impedirà la ricomparsa dagli altri dispositivi. '
                'Questa azione non può essere annullata.',
      confirm: 'Svuota cestino',
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (syncService != null) {
        await syncService!.purgeRemoteTrash();
      } else {
        await repository.purgeLocalTrash();
      }
      messenger.notice('Cestino svuotato');
    } on Object {
      messenger.notice(
        'Cestino non svuotato completamente. Verifica la sincronizzazione e che il server supporti la cancellazione protetta.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => StableStream<List<Task>>(
    create: repository.watchTrash,
    builder: (context, tasks) => StableStream<List<Project>>(
      create: () => (repository.db.select(
        repository.db.projects,
      )..where((row) => row.isArchived.equals(true))).watch(),
      builder: (context, projects) => StableStream<List<ProjectSection>>(
        create: () => (repository.db.select(
          repository.db.projectSections,
        )..where((row) => row.isArchived.equals(true))).watch(),
        builder: (context, sections) => _content(
          context,
          tasks.data ?? const [],
          projects.data ?? const [],
          sections.data ?? const [],
        ),
      ),
    ),
  );

  Widget _content(
    BuildContext context,
    List<Task> tasks,
    List<Project> projects,
    List<ProjectSection> sections,
  ) {
    final empty = tasks.isEmpty && projects.isEmpty && sections.isEmpty;
    return taskListSheet(
      context,
      title: 'Cestino',
      emptyLabel: 'Cestino vuoto',
      actionLabel: 'Svuota',
      onAction: empty ? null : () => _emptyTrash(context),
      list: empty
          ? null
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                if (tasks.isNotEmpty)
                  _group(
                    'trash-tasks',
                    'Attività',
                    Icons.check_box_outlined,
                    tasks,
                    (task) => LinkedText(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    (task) async {
                      try {
                        await repository.restore(task);
                      } on FormatException catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).notice(error.message);
                        }
                        return;
                      }
                      await syncService?.sync();
                    },
                  ),
                if (projects.isNotEmpty)
                  _group(
                    'trash-projects',
                    'Progetti',
                    Icons.folder_outlined,
                    projects,
                    (project) => Text(project.name),
                    (project) async {
                      await repository.updateProject(
                        project,
                        isArchived: false,
                      );
                      await syncService?.sync();
                    },
                  ),
                if (sections.isNotEmpty)
                  _group(
                    'trash-sections',
                    'Sezioni',
                    Icons.view_agenda_outlined,
                    sections,
                    (section) => Text(section.name),
                    (section) async {
                      await repository.updateProjectSection(
                        section,
                        isArchived: false,
                      );
                      await syncService?.sync();
                    },
                  ),
              ],
            ),
    );
  }

  Widget _group<T>(
    String id,
    String label,
    IconData icon,
    List<T> items,
    Widget Function(T) title,
    Future<void> Function(T) restore,
  ) => ExpansionTile(
    key: PageStorageKey(id),
    initiallyExpanded: true,
    title: Text('$label (${items.length})'),
    children: [
      for (final item in items)
        ListTile(
          dense: true,
          leading: Icon(icon),
          title: title(item),
          trailing: IconButton(
            tooltip: 'Ripristina',
            onPressed: () => restore(item),
            icon: const Icon(Icons.restore),
          ),
        ),
    ],
  );
}
