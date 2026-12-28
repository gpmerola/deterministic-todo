import 'package:flutter/material.dart';

import '../data/local/database.dart';
import '../data/sync/synced_settings.dart';
import '../domain/card_index.dart';
import '../domain/clock.dart';
import '../domain/project_card.dart';
import 'project_card_link.dart';

class TaskContext extends StatefulWidget {
  TaskContext({required this.db, required this.title, required this.projectId})
    : super(key: ValueKey((db, projectId)));

  final AppDatabase db;
  final String title;
  final String? projectId;

  @override
  State<TaskContext> createState() => _TaskContextState();
}

class _TaskContextState extends State<TaskContext> {
  late final settings = SyncedSettings.forDatabase(widget.db);
  late final index = settings.watch(CardIndex.key).map(CardIndex.decode);
  late final project = widget.projectId == null
      ? null
      : settings
            .watch('${ProjectCard.prefix}${widget.projectId}')
            .map(ProjectCard.decode);

  @override
  Widget build(BuildContext context) => StreamBuilder<CardIndex?>(
    stream: index,
    builder: (context, snapshot) {
      final cards = snapshot.data;
      if (cards == null) return const SizedBox.shrink();
      return StreamBuilder<ProjectCard?>(
        stream: project,
        builder: (context, linked) {
          if (linked.connectionState == ConnectionState.waiting) {
            return const SizedBox.shrink();
          }
          final matches = cards.suggest(
            widget.title,
            now: AppClock.now(),
            exclude: linked.data?.id,
          );
          if (matches.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Text('Contesto', style: Theme.of(context).textTheme.titleSmall),
              for (final match in matches)
                TextButton(
                  key: ValueKey(match.card.id),
                  onPressed: () => openProjectCard(context, match.card),
                  child: Row(
                    children: [
                      const Icon(Icons.description_outlined, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          match.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Icon(Icons.open_in_new, size: 16),
                    ],
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}
