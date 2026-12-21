import 'package:flutter/material.dart';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../services/ai_settings.dart';
import '../services/reorganization.dart';
import 'ai_settings_view.dart';

export '../services/reorganization.dart' show canReorganize;

class ReorganizationButton extends StatelessWidget {
  const ReorganizationButton({
    super.key,
    required this.repository,
    required this.tasks,
    this.client,
  });
  final TaskRepository repository;
  final List<Task> tasks;
  final AiClient? client;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.auto_awesome_outlined, size: 18),
    label: const Text('Riorganizzazione suggerita'),
    onPressed: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _Review(
          repository,
          tasks.where(canReorganize).toList(),
          client ?? AiClient(AiSettings()),
        ),
      ),
    ),
  );
}

class _Review extends StatefulWidget {
  const _Review(this.repository, this.tasks, this.client);
  final TaskRepository repository;
  final List<Task> tasks;
  final AiClient client;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  final selected = <Task>{};
  final destinations = <Project>{};
  final approved = <(String, String)>{};
  late final projects = widget.repository.activeProjects().get();
  List<ReviewedEdit>? edits;
  bool busy = false;
  String? error;

  String priority(int value) => value == 1 ? 'Nessuna' : 'P${5 - value}';

  Future<void> request() async {
    setState(() {
      error = null;
    });
    try {
      final batch = Reorganization(selected.toList(), destinations.toList());
      final send = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Inviare a DeepSeek?'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Controlla i dati. Escludi informazioni cliniche, personali o riservate. Una chiamata API a pagamento.',
                ),
                for (final t in batch.tasks)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.title),
                    subtitle: Text('Priorità: ${priority(t.priority)}'),
                  ),
                if (batch.projects.isNotEmpty) const Text('Progetti inclusi'),
                for (final p in batch.projects) Text(p.name),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Invia a DeepSeek'),
            ),
          ],
        ),
      );
      if (!mounted || send != true) return;
      setState(() => busy = true);
      final suggestions = await batch.suggest(widget.client);
      if (mounted) setState(() => edits = suggestions);
    } on AiException catch (e) {
      error = e.failure == AiFailure.noKey
          ? 'Configura prima una chiave DeepSeek.'
          : e.message;
    } on Object {
      error = 'Selezione troppo lunga o risposta non valida. Nessuna modifica.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply() async {
    setState(() => busy = true);
    try {
      final changes = <ReviewedEdit>[];
      for (final e in edits!) {
        bool checked(String field) => approved.contains((e.task.id, field));
        if (!checked('title') && !checked('priority') && !checked('project')) {
          continue;
        }
        changes.add((
          task: e.task,
          title: checked('title') ? e.title : null,
          priority: checked('priority') ? e.priority : null,
          project: checked('project') ? e.project : null,
        ));
      }
      await widget.repository.applyReviewedEdits(changes);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(content: Text('Modifiche applicate: ${approved.length}')),
      );
    } on Object {
      if (mounted) {
        setState(() {
          busy = false;
          error =
              'Impossibile salvare o dati cambiati. Nessuna modifica. Chiudi e riapri la revisione.';
        });
      }
    }
  }

  Widget choice<T>(T item, Set<T> set, String label, {String? subtitle}) =>
      CheckboxListTile(
        title: Text(label),
        subtitle: subtitle == null ? null : Text(subtitle),
        value: set.contains(item),
        onChanged: busy || set.length >= 20 && !set.contains(item)
            ? null
            : (on) => setState(() {
                if (on == true) {
                  set.add(item);
                } else {
                  set.remove(item);
                }
              }),
      );

  Widget field(Task t, String key, String name, String before, String after) {
    final id = (t.id, key);
    return CheckboxListTile(
      key: ValueKey('review-$key-${t.id}'),
      title: Text(name),
      subtitle: Text('Prima: $before\nDopo: $after'),
      value: approved.contains(id),
      onChanged: busy
          ? null
          : (on) => setState(() {
              if (on == true) {
                approved.add(id);
              } else {
                approved.remove(id);
              }
            }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final review = edits;
    return Scaffold(
      appBar: AppBar(title: const Text('Riorganizzazione suggerita')),
      body: SafeArea(
        child: Column(
          children: [
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  if (review == null) ...[
                    const Text(
                      'Scegli fino a 20 attività senza progetto da Oggi. DeepSeek riceverà solo titoli, priorità e nomi dei progetti che selezioni. Escludi dati clinici e riservati.',
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => AiSettingsView(
                                  settings: widget.client.settings,
                                ),
                              ),
                            ),
                      child: const Text('Configura chiave DeepSeek'),
                    ),
                    FutureBuilder<List<Project>>(
                      future: projects,
                      builder: (context, snapshot) => ExpansionTile(
                        title: Text(
                          'Progetti facoltativi (${destinations.length})',
                        ),
                        children: [
                          for (final p in snapshot.data ?? const <Project>[])
                            choice(p, destinations, p.name),
                          if (snapshot.hasError)
                            const Text('Progetti non disponibili'),
                        ],
                      ),
                    ),
                    for (final t in widget.tasks)
                      choice(
                        t,
                        selected,
                        t.title,
                        subtitle: 'Priorità: ${priority(t.priority)}',
                      ),
                  ] else ...[
                    Text(
                      review.isEmpty
                          ? 'Nessuna modifica suggerita.'
                          : 'Approva solo i singoli cambiamenti che vuoi applicare. Gli altri verranno scartati.',
                    ),
                    for (final e in review)
                      Card(
                        child: Column(
                          children: [
                            ListTile(
                              title: Text(
                                e.task.title,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            if (e.title != null)
                              field(
                                e.task,
                                'title',
                                'Titolo',
                                e.task.title,
                                e.title!,
                              ),
                            if (e.priority != null)
                              field(
                                e.task,
                                'priority',
                                'Priorità',
                                priority(e.task.priority),
                                priority(e.priority!),
                              ),
                            if (e.project != null)
                              field(
                                e.task,
                                'project',
                                'Progetto',
                                'Nessuno',
                                e.project!.name,
                              ),
                            if (e.project != null && e.task.showDate == null)
                              const Padding(
                                padding: EdgeInsets.all(12),
                                child: Text(
                                  'Con un progetto e senza data questa attività uscirà da Oggi.',
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (review == null)
              FilledButton(
                onPressed: busy || selected.isEmpty ? null : request,
                child: Text('Anteprima (${selected.length})'),
              )
            else
              FilledButton(
                onPressed: busy || approved.isEmpty ? null : apply,
                child: Text('Applica modifiche (${approved.length})'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
