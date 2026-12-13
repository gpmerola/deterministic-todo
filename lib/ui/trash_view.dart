part of '../main.dart';

class TrashView extends StatelessWidget {
  const TrashView({required this.repository, this.syncService, super.key});

  final TaskRepository repository;
  final SyncService? syncService;

  Future<void> _emptyTrash(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Svuotare il Cestino?'),
        content: Text(
          syncService == null
              ? 'Tutti gli elementi nel Cestino saranno eliminati '
                    'definitivamente da questo dispositivo. Questa azione '
                    'non può essere annullata.'
              : 'Tutti gli elementi nel Cestino saranno eliminati '
                    'definitivamente dal cloud e da questo dispositivo. '
                    'Una traccia della cancellazione impedirà la ricomparsa dagli altri dispositivi. '
                    'Questa azione non può essere annullata.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Svuota cestino'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (syncService != null) {
        await syncService!.purgeRemoteTrash();
      } else {
        await repository.purgeLocalTrash();
      }
      messenger.showSnackBar(
        const SnackBar(content: Text('Cestino svuotato'), showCloseIcon: true),
      );
    } on Object {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Cestino non svuotato completamente. Verifica la sincronizzazione e che il server supporti la cancellazione protetta.',
          ),
          showCloseIcon: true,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.82,
    child: _StableStream<List<Task>>(
      create: () => repository.watchTrash(),
      builder: (context, taskSnapshot) => _StableStream<List<Project>>(
        create: () => (repository.db.select(
          repository.db.projects,
        )..where((row) => row.isArchived.equals(true))).watch(),
        builder: (context, projectSnapshot) =>
            _StableStream<List<ProjectSection>>(
              create: () => (repository.db.select(
                repository.db.projectSections,
              )..where((row) => row.isArchived.equals(true))).watch(),
              builder: (context, sectionSnapshot) {
                final tasks = taskSnapshot.data ?? const <Task>[];
                final projects = projectSnapshot.data ?? const <Project>[];
                final sections =
                    sectionSnapshot.data ?? const <ProjectSection>[];
                final empty =
                    tasks.isEmpty && projects.isEmpty && sections.isEmpty;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Cestino',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          if (!empty)
                            TextButton(
                              onPressed: () => _emptyTrash(context),
                              child: const Text('Svuota'),
                            ),
                          IconButton(
                            tooltip: 'Chiudi',
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: empty
                          ? const Center(child: Text('Cestino vuoto'))
                          : ListView(
                              padding: const EdgeInsets.only(bottom: 24),
                              children: [
                                if (tasks.isNotEmpty)
                                  ExpansionTile(
                                    key: const PageStorageKey('trash-tasks'),
                                    initiallyExpanded: true,
                                    title: Text('Attività (${tasks.length})'),
                                    children: [
                                      for (final task in tasks)
                                        ListTile(
                                          dense: true,
                                          leading: const Icon(
                                            Icons.check_box_outlined,
                                          ),
                                          title: LinkedText(
                                            task.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          trailing: IconButton(
                                            tooltip: 'Ripristina',
                                            onPressed: () async {
                                              try {
                                                await repository.restore(task);
                                              } on FormatException catch (
                                                error
                                              ) {
                                                if (!context.mounted) return;
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      error.message,
                                                    ),
                                                    showCloseIcon: true,
                                                  ),
                                                );
                                                return;
                                              }
                                              await syncService?.sync();
                                            },
                                            icon: const Icon(Icons.restore),
                                          ),
                                        ),
                                    ],
                                  ),
                                if (projects.isNotEmpty)
                                  ExpansionTile(
                                    key: const PageStorageKey('trash-projects'),
                                    initiallyExpanded: true,
                                    title: Text(
                                      'Progetti (${projects.length})',
                                    ),
                                    children: [
                                      for (final project in projects)
                                        ListTile(
                                          dense: true,
                                          leading: const Icon(
                                            Icons.folder_outlined,
                                          ),
                                          title: Text(project.name),
                                          trailing: IconButton(
                                            tooltip: 'Ripristina',
                                            onPressed: () async {
                                              await repository.updateProject(
                                                project,
                                                isArchived: false,
                                              );
                                              await syncService?.sync();
                                            },
                                            icon: const Icon(Icons.restore),
                                          ),
                                        ),
                                    ],
                                  ),
                                if (sections.isNotEmpty)
                                  ExpansionTile(
                                    key: const PageStorageKey('trash-sections'),
                                    initiallyExpanded: true,
                                    title: Text('Sezioni (${sections.length})'),
                                    children: [
                                      for (final section in sections)
                                        ListTile(
                                          dense: true,
                                          leading: const Icon(
                                            Icons.view_agenda_outlined,
                                          ),
                                          title: Text(section.name),
                                          trailing: IconButton(
                                            tooltip: 'Ripristina',
                                            onPressed: () async {
                                              await repository
                                                  .updateProjectSection(
                                                    section,
                                                    isArchived: false,
                                                  );
                                              await syncService?.sync();
                                            },
                                            icon: const Icon(Icons.restore),
                                          ),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
      ),
    ),
  );
}
