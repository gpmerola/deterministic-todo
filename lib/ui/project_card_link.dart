import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/local/database.dart';
import '../data/sync/synced_settings.dart';
import '../domain/project_card.dart';
import 'notice.dart';

Future<void> editProjectCard(
  BuildContext context,
  AppDatabase db,
  Project project,
) async {
  final settings = SyncedSettings.forDatabase(db);
  final key = '${ProjectCard.prefix}${project.id}';
  final previous = await settings.read(key);
  if (!context.mounted) return;
  final card = ProjectCard.decode(previous);
  final form = GlobalKey<FormState>();
  var link = card?.uri.toString() ?? '';
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('Scheda Second Brain'),
      content: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(project.name, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: link,
              autofocus: card == null,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Link Google Docs',
                hintText: 'https://docs.google.com/document/…',
                errorMaxLines: 3,
              ),
              onChanged: (value) => link = value,
              validator: (value) => ProjectCard.fromLink(value ?? '') == null
                  ? 'Incolla il link HTTPS di un documento Google.'
                  : null,
            ),
            const SizedBox(height: 12),
            const Text(
              'Il collegamento vale per tutte le attività del progetto. Todo non legge né modifica il documento.',
            ),
          ],
        ),
      ),
      actions: [
        if (previous != null)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Scollega'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annulla'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(context, ProjectCard.fromLink(link)!.encode());
            }
          },
          child: Text(previous == null ? 'Collega' : 'Salva'),
        ),
      ],
    ),
  );
  if (result == null || result == previous) return;
  final saved = await db.transaction(() async {
    if (await settings.read(key) != previous) return false;
    await settings.write(key, result.isEmpty ? null : result);
    return true;
  });
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).notice(
    !saved
        ? 'Il collegamento è cambiato. Riapri la scheda.'
        : result.isEmpty
        ? 'Scheda scollegata'
        : 'Scheda collegata',
  );
}

class ProjectCardLink extends StatefulWidget {
  ProjectCardLink({
    required this.db,
    required this.projectId,
    this.compact = false,
  }) : super(key: ValueKey((db, projectId)));

  final AppDatabase db;
  final String projectId;
  final bool compact;

  @override
  State<ProjectCardLink> createState() => _CardButtonState();
}

class _CardButtonState extends State<ProjectCardLink> {
  late final changes = SyncedSettings.forDatabase(
    widget.db,
  ).watch('${ProjectCard.prefix}${widget.projectId}');

  @override
  Widget build(BuildContext context) => StreamBuilder<String?>(
    stream: changes,
    builder: (context, snapshot) {
      final card = ProjectCard.decode(snapshot.data);
      if (card == null) return const SizedBox.shrink();
      const label = 'Apri scheda Second Brain';
      if (widget.compact) {
        return IconButton(
          tooltip: label,
          icon: const Icon(Icons.description_outlined),
          onPressed: () => openProjectCard(context, card),
        );
      }
      return TextButton.icon(
        icon: const Icon(Icons.open_in_new, size: 18),
        label: const Text(label),
        onPressed: () => openProjectCard(context, card),
      );
    },
  );
}

Future<void> openProjectCard(BuildContext context, ProjectCard card) async {
  try {
    if (await launchUrl(card.uri, mode: LaunchMode.externalApplication)) {
      return;
    }
  } on Exception {
    // Do not include the document identifier in diagnostics.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).notice('Impossibile aprire la scheda Google Docs.');
  }
}
