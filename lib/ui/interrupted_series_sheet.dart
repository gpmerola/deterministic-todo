import 'package:flutter/material.dart';

import '../data/task_repository.dart';
import '../domain/link_syntax.dart';
import '../domain/task.dart';
import 'display_dates.dart';
import 'notice.dart';

/// «Ricorrenze interrotte» of Salute dati (build 400): one decision per
/// series. Nothing is created without a tap on that series.
class InterruptedSeriesSheet extends StatefulWidget {
  const InterruptedSeriesSheet({required this.repository, super.key});
  final TaskRepository repository;

  static Future<void> show(BuildContext context, TaskRepository repository) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => InterruptedSeriesSheet(repository: repository),
      );

  @override
  State<InterruptedSeriesSheet> createState() => _InterruptedSeriesSheetState();
}

class _InterruptedSeriesSheetState extends State<InterruptedSeriesSheet> {
  late var items = widget.repository.interruptedSeries();
  final busy = <String>{};

  Future<void> _decide(
    InterruptedSeries item,
    Future<String> Function() action,
  ) async {
    if (!busy.add(item.seriesId)) return;
    setState(() {});
    String message;
    try {
      message = await action();
    } on Object {
      message = 'Non riuscito. Nulla è stato modificato.';
    }
    if (!mounted) return;
    setState(() {
      busy.remove(item.seriesId);
      items = widget.repository.interruptedSeries();
    });
    ScaffoldMessenger.maybeOf(context)?.notice(message);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: items,
    builder: (context, snapshot) {
      final found = snapshot.data;
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(
            'Ricorrenze interrotte',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            snapshot.hasError
                ? 'Controllo non riuscito.'
                : found == null
                ? 'Controllo…'
                : found.isEmpty
                ? 'Nessuna ricorrenza da controllare.'
                : 'Completate senza che sia rimasta una prossima data. '
                      'Scegli per ognuna.',
          ),
          for (final item in found ?? const <InterruptedSeries>[])
            _tile(context, item),
        ],
      );
    },
  );

  Widget _tile(BuildContext context, InterruptedSeries item) {
    final waiting = busy.contains(item.seriesId);
    final rule = recurrenceSmartLabel(
      item.series.rule,
      '${item.series.anchor}',
    );
    final done = DateTime.fromMicrosecondsSinceEpoch(
      item.last.completedAt ?? item.last.updatedAt,
    );
    return Padding(
      key: ValueKey('interrupted-${item.seriesId}'),
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            markdownToPlainText(item.last.title),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '↻ $rule · completata ${momentLabel(done)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: waiting
                    ? null
                    : () => _decide(item, () async {
                        final next = await widget.repository.resumeSeries(
                          item.seriesId,
                        );
                        return next == null
                            ? 'La ricorrenza era già ripresa.'
                            : 'Ripresa · prossima: ${longDayLabel(next).toLowerCase()}';
                      }),
                child: Text('Riprendi da ${shortDayLabel(item.next)}'),
              ),
              TextButton(
                onPressed: waiting
                    ? null
                    : () => _decide(item, () async {
                        await widget.repository.endSeries(item);
                        return 'Segnata come conclusa.';
                      }),
                child: const Text('È conclusa'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
