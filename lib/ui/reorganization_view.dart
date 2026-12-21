import 'package:flutter/material.dart';

import '../data/local/database.dart';
import '../data/local_settings.dart';
import '../data/task_repository.dart';
import '../domain/clock.dart';
import '../domain/task.dart';
import '../services/ai_settings.dart';
import '../services/reorganization.dart';
import '../services/reorganization_cost.dart';
import 'ai_settings_view.dart';

class ReorganizationButton extends StatelessWidget {
  const ReorganizationButton({
    super.key,
    required this.repository,
    this.tasks,
    this.client,
  });
  final TaskRepository repository;
  final List<Task>? tasks;
  final AiClient? client;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.auto_awesome_outlined, size: 18),
    label: const Text('Riorganizzazione suggerita'),
    onPressed: () async {
      final first = CivilDate.fromDateTime(AppClock.now());
      final rows = tasks ?? await repository.reviewWindow(first);
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _Review(
            repository,
            rows,
            client ?? AiClient(AiSettings()),
            first,
          ),
        ),
      );
    },
  );
}

class _Review extends StatefulWidget {
  const _Review(this.repository, this.tasks, this.client, this.first);
  final CivilDate first;
  final TaskRepository repository;
  final List<Task> tasks;
  final AiClient client;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  late final costs = ReorganizationCosts(LocalSettings(widget.repository.db));
  late final history = costs.watch();
  late final period = widget.tasks
      .where(
        (t) =>
            t.showDate != null &&
            t.showDate!.compareTo(widget.first.toString()) >= 0,
      )
      .toList();
  Map<String, String> reasons = {};
  String details(Task t) =>
      '${t.showDate ?? "Senza data"} · ${priority(t.priority)}${fixedDay(t) ? " · Data fissa" : ""}${t.projectId == null ? "" : " · Con progetto"}';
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
      final batch = Reorganization(
        selected.toList(),
        destinations.toList(),
        start: widget.first,
        costs: costs,
      );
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
                Text(
                  'Stima: ${usd(batch.meter.estimate())} · ${batch.first} / ${batch.last}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Text(
                  'Invio di titolo, priorità, giorno, data fissa, presenza di progetto e indici temporanei. Solo i progetti selezionati sono identificati per nome.',
                ),
                for (final t in batch.tasks)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.title),
                    subtitle: Text(details(t)),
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
      if (mounted) {
        setState(() {
          edits = suggestions;
          reasons = batch.reasons;
        });
      }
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
        if (!checked('date') &&
            !checked('title') &&
            !checked('priority') &&
            !checked('project')) {
          continue;
        }
        changes.add((
          task: e.task,
          date: checked('date') ? e.date : null,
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
        onChanged: busy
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
                  StreamBuilder<List<Map<String, dynamic>>>(
                    stream: history,
                    builder: (context, snapshot) {
                      final rows = snapshot.data ?? [];
                      final total = rows.fold<double>(
                        0,
                        (sum, r) => sum + (r['usd'] as num).toDouble(),
                      );
                      return ExpansionTile(
                        title: Text(
                          rows.isEmpty
                              ? 'Costi DeepSeek'
                              : 'Ultima stima: ${usd((rows.first['usd'] as num).toDouble())}',
                        ),
                        subtitle: Text(
                          '${rows.length} invii · Totale stimato ${usd(total)}',
                        ),
                        children: [
                          const Text(
                            'Ultimi 100 invii locali. Tariffe Flash del 21/12/2026, fascia UTC. Senza dati del fornitore resta la previsione, anche per invii falliti.',
                          ),
                          for (final r in rows)
                            ListTile(
                              title: Text(
                                '${DateTime.parse(r['at'] as String).toLocal().toString().substring(0, 16)} · ${usd((r['usd'] as num).toDouble())}',
                              ),
                              subtitle: Text(
                                "${r['count']} attività · ${r['measured'] == true ? 'Token API' : 'Previsione'}: ${r['input']} in, ${r['output']} out",
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  if (review == null) ...[
                    Text(
                      '${widget.first} / ${widget.first.addMonths(3).addDays(-1)} · ${period.length} attività',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Text(
                      'DeepSeek valuta insieme le attività selezionate e propone fino a 35 interventi. Arretrati e Inbox si aggiungono singolarmente. Escludi dati clinici e riservati.',
                    ),
                    CheckboxListTile(
                      title: const Text('Seleziona il trimestre'),
                      value: period.isNotEmpty && selected.containsAll(period),
                      onChanged: busy || period.isEmpty
                          ? null
                          : (on) => setState(() {
                              if (on == true) {
                                selected.addAll(period);
                              } else {
                                selected.removeAll(period);
                              }
                            }),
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
                      choice(t, selected, t.title, subtitle: details(t)),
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
                            if (reasons[e.task.id] != null)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text('DeepSeek: ${reasons[e.task.id]}'),
                              ),
                            if (e.date != null)
                              field(
                                e.task,
                                'date',
                                'Giorno',
                                e.task.showDate ?? 'Senza data',
                                e.date!,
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
                            if (e.project != null &&
                                e.task.showDate == null &&
                                !approved.contains((e.task.id, 'date')))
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
