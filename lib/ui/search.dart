import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/agenda.dart';
import '../domain/clock.dart';
import '../domain/task.dart';
import '../domain/text_fold.dart';
import 'completion_hold.dart';
import 'event_search_controller.dart';
import 'link_inventory_view.dart';

/// Search tasks and events. A leading `#` restricts matches to projects.
///
/// Matching, ordering and the bound live in SQLite
/// ([TaskRepository.watchSearch]); one query per distinct input.
class TaskSearchDelegate extends SearchDelegate<void> {
  TaskSearchDelegate(
    this.repository, {
    required this.tileBuilder,
    this.searchEvents,
    this.openEvent,
  });

  /// Android only: Agenda events matching the text, shown after the tasks.
  final Future<List<AgendaEntry>> Function(String text)? searchEvents;
  final Future<void> Function(BuildContext context, AgendaEntry entry)?
  openEvent;
  final TaskRepository repository;

  /// Builds a result; [words] are the query words to highlight.
  final Widget Function(Task task, List<String> words) tileBuilder;
  final Set<TaskSearchFilter> _filters = {};
  final _revision = ValueNotifier(0);

  @override
  void dispose() {
    _revision.dispose();
    super.dispose();
  }

  /// "Oggi" and "Senza data" exclude each other: choosing one drops the
  /// other instead of producing an always empty list.
  void _toggle(TaskSearchFilter filter, bool selected) {
    if (selected) {
      _filters.add(filter);
      if (filter == TaskSearchFilter.today) {
        _filters.remove(TaskSearchFilter.undated);
      } else if (filter == TaskSearchFilter.undated) {
        _filters.remove(TaskSearchFilter.today);
      }
    } else {
      _filters.remove(filter);
    }
    _revision.value++;
  }

  String? _streamKey;
  Stream<List<Task>>? _stream;

  @override
  String get searchFieldLabel => 'Cerca attività, progetti e link';

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(
      tooltip: 'Link per servizio',
      icon: const Icon(Icons.link),
      onPressed: () {
        FocusScope.of(context).unfocus();
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LinkInventoryView(repository),
          ),
        );
      },
    ),
    if (query.isNotEmpty)
      IconButton(
        tooltip: 'Cancella ricerca',
        onPressed: () => query = '',
        icon: const Icon(Icons.clear),
      ),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    onPressed: () => close(context, null),
    icon: const Icon(Icons.arrow_back),
  );

  @override
  Widget buildResults(BuildContext context) => _results(context);

  @override
  Widget buildSuggestions(BuildContext context) => _results(context);

  Stream<List<Task>> _search(String rawQuery) {
    final projectOnly = rawQuery.startsWith('#');
    final text = rawQuery.replaceFirst(RegExp(r'^[#]\s*'), '');
    final today = CivilDate.fromDateTime(AppClock.now()).toString();
    final key = [
      text,
      projectOnly,
      for (final filter in TaskSearchFilter.values) _filters.contains(filter),
      if (_filters.contains(TaskSearchFilter.today)) today,
    ].join('|');
    if (key != _streamKey) {
      _streamKey = key;
      _stream = CompletionHold.of(repository).keep(
        repository.watchSearch(
          text: text,
          projectOnly: projectOnly,
          onDate: _filters.contains(TaskSearchFilter.today) ? today : null,
          undated: _filters.contains(TaskSearchFilter.undated),
          recurring: _filters.contains(TaskSearchFilter.recurring),
          highPriority: _filters.contains(TaskSearchFilter.highPriority),
        ),
      );
    }
    return _stream!;
  }

  Widget _results(BuildContext context) {
    final rawQuery = query.trim();
    return ValueListenableBuilder<int>(
      valueListenable: _revision,
      builder: (context, _, _) => _taskResults(context, rawQuery),
    );
  }

  Widget _taskResults(BuildContext context, String rawQuery) {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: Row(
            children: [
              PopupMenuButton<TaskSearchFilter>(
                tooltip: 'Filtri attività',
                icon: const Icon(Icons.filter_list),
                onSelected: (value) =>
                    _toggle(value, !_filters.contains(value)),
                itemBuilder: (_) => [
                  for (final f in TaskSearchFilter.values)
                    CheckedPopupMenuItem(
                      value: f,
                      checked: _filters.contains(f),
                      child: Text(f.label),
                    ),
                ],
              ),
              for (final filter in TaskSearchFilter.values)
                if (_filters.contains(filter))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(filter.label),
                      selected: _filters.contains(filter),
                      onSelected: (selected) => _toggle(filter, selected),
                    ),
                  ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<Task>>(
            stream: _search(rawQuery),
            builder: (context, snapshot) {
              final waiting =
                  snapshot.connectionState == ConnectionState.waiting;
              // StreamBuilder retains the old snapshot when the query changes.
              // It must not appear to answer the new text or filters.
              final results = waiting || snapshot.hasError
                  ? const <Task>[]
                  : snapshot.data ?? const <Task>[];
              return ListView(
                children: [
                  if (waiting)
                    const LinearProgressIndicator()
                  else if (snapshot.hasError)
                    ListTile(
                      title: const Text('Ricerca attività non riuscita.'),
                      trailing: TextButton(
                        onPressed: () {
                          _streamKey = null;
                          _revision.value++;
                        },
                        child: const Text('Riprova'),
                      ),
                    )
                  else if (results.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Nessuna attività trovata.'),
                    ),
                  for (final task in results)
                    tileBuilder(
                      task,
                      rawQuery.startsWith('#')
                          ? const []
                          : searchWords(rawQuery),
                    ),
                  if (searchEvents != null &&
                      _filters.isEmpty &&
                      !rawQuery.startsWith('#'))
                    _eventResults(context, rawQuery),
                  if (results.length >= TaskRepository.searchLimit)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Mostro i primi ${TaskRepository.searchLimit} '
                        'risultati: affina la ricerca',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _eventResults(BuildContext context, String text) => _EventResults(
    key: const ValueKey('event-search-results'),
    query: text,
    search: searchEvents!,
    open: openEvent,
  );
}

enum TaskSearchFilter {
  today('Oggi'),
  undated('Senza data'),
  recurring('Ricorrenti'),
  highPriority('Priorità alta');

  const TaskSearchFilter(this.label);
  final String label;
}

class _EventResults extends StatefulWidget {
  const _EventResults({
    required this.query,
    required this.search,
    this.open,
    super.key,
  });
  final String query;
  final Future<List<AgendaEntry>> Function(String) search;
  final Future<void> Function(BuildContext, AgendaEntry)? open;
  @override
  State<_EventResults> createState() => _EventResultsState();
}

class _EventResultsState extends State<_EventResults>
    with WidgetsBindingObserver {
  late final controller = EventSearchController(widget.search);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.setQuery(widget.query);
  }

  @override
  void didUpdateWidget(covariant _EventResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    controller.setQuery(widget.query);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) controller.invalidate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (controller.failed) {
        return ListTile(
          title: const Text('Ricerca eventi non disponibile'),
          trailing: TextButton(
            onPressed: controller.invalidate,
            child: const Text('Riprova'),
          ),
        );
      }
      final events = controller.results;
      if (events.isEmpty) return const SizedBox.shrink();
      final theme = Theme.of(context);
      final day = DateFormat('EEE d MMM yyyy', 'it');
      final clock = DateFormat.Hm('it');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Eventi',
              key: const ValueKey('search-events-header'),
              style: theme.textTheme.titleSmall,
            ),
          ),
          for (final event in events)
            ListTile(
              key: ValueKey('search-event-${event.instanceId}'),
              leading: const Icon(Icons.event_outlined),
              title: Text(event.title.isEmpty ? '(senza titolo)' : event.title),
              subtitle: Text(
                event.allDay
                    ? day.format(event.start)
                    : '${day.format(event.start)} · ${clock.format(event.start)}',
              ),
              onTap: () async {
                await widget.open?.call(context, event);
                if (mounted) controller.invalidate();
              },
            ),
        ],
      );
    },
  );
}
