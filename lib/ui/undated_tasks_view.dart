import 'dart:async';

import 'package:flutter/material.dart';

import '../data/local/database.dart';
import '../data/sync/sync_service.dart';
import '../data/task_repository.dart';
import '../domain/task.dart';
import 'app_undo.dart';
import 'confirm_dialog.dart';
import 'linked_text.dart';
import 'stable_stream.dart';
import 'task_list_sheet.dart';

class UndatedTasksView extends StatelessWidget {
  const UndatedTasksView({
    required this.repository,
    this.syncService,
    super.key,
  });

  final TaskRepository repository;
  final SyncService? syncService;

  Future<void> _delete(BuildContext context, Task task) async {
    await repository.softDelete(task);
    if (context.mounted) {
      AppUndo.show(
        context,
        message: 'Spostata nel cestino',
        undo: () async {
          await repository.restore(task);
          await syncService?.sync();
        },
      );
    }
    await syncService?.sync();
  }

  Future<void> _deleteAll(BuildContext context, List<Task> tasks) async {
    final confirmed = await confirmAction(
      context,
      title: 'Rimuovere ${tasks.length} attività?',
      content:
          'Tutte le attività attive senza data saranno rimosse e '
          'sincronizzate. Potrai ancora recuperarle dal Cestino.',
      confirm: 'Rimuovi tutte',
    );
    if (confirmed != true) return;
    for (final task in tasks) {
      await repository.softDelete(task);
    }
    await syncService?.sync();
  }

  @override
  Widget build(BuildContext context) => StableStream<List<Task>>(
    create: () => repository.watchUndatedActive(),
    builder: (context, snapshot) {
      final tasks = snapshot.data ?? const <Task>[];
      return taskListSheet(
        context,
        wrap: (child) => ScaffoldMessenger(child: Scaffold(body: child)),
        title: tasks.isEmpty ? 'Senza data' : 'Senza data (${tasks.length})',
        emptyLabel: 'Nessuna attività senza data',
        actionLabel: 'Rimuovi tutte',
        onAction: tasks.length > 1 ? () => _deleteAll(context, tasks) : null,
        list: tasks.isEmpty
            ? null
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: tasks.length,
                itemBuilder: (context, index) {
                  final task = tasks[index];
                  return ListTile(
                    leading: const Icon(Icons.inbox_outlined),
                    title: LinkedText(
                      task.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: task.status == TaskStatus.waiting.name
                        ? const Text('In attesa')
                        : null,
                    trailing: IconButton(
                      tooltip: 'Rimuovi attività senza data',
                      onPressed: () => _delete(context, task),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  );
                },
              ),
      );
    },
  );
}
