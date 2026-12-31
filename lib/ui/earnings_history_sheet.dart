import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/earnings_history.dart';
import '../domain/task.dart';
import '../services/earnings_history.dart';
import 'display_dates.dart';

String money(int pence) => NumberFormat.currency(
  locale: 'en_GB',
  symbol: '£',
  decimalDigits: pence % 100 == 0 ? 0 : 2,
).format(pence / 100);

Future<void> showEarningsHistory(
  BuildContext context,
  EarningsHistory history,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => EarningsHistorySheet(history: history),
);

Future<void> _share(String csv) async {
  const name = 'lavoro-privato.csv';
  await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(utf8.encode(csv), name: name, mimeType: 'text/csv'),
      ],
      fileNameOverrides: [name],
      title: 'Storico lavoro privato',
    ),
  );
}

/// The saved months and their export (build 430).
class EarningsHistorySheet extends StatefulWidget {
  const EarningsHistorySheet({
    required this.history,
    this.share = _share,
    super.key,
  });
  final EarningsHistory history;
  final Future<void> Function(String csv) share;

  @override
  State<EarningsHistorySheet> createState() => _EarningsHistorySheetState();
}

class _EarningsHistorySheetState extends State<EarningsHistorySheet> {
  late final _months = widget.history.months();

  Widget _month(BuildContext context, EarningsMonth month) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  monthLabel(CivilDate.fromDateTime(month.start)),
                  style: theme.titleMedium,
                ),
              ),
              Text(money(month.pence), style: theme.titleMedium),
            ],
          ),
          Text(
            [
              month.visits == 1 ? '1 visita' : '${month.visits} visite',
              for (final e in month.byPayer) '${e.key} ${money(e.value)}',
            ].join(' · '),
          ),
          if (!month.complete || month.provisional)
            Text(
              month.complete
                  ? 'Provvisorio: si aggiorna a mese finito.'
                  : 'Senza gli esiti di Semble: si riprova da solo.',
              style: theme.bodySmall,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<EarningsMonth>>(
    future: _months,
    builder: (context, snapshot) {
      final months = snapshot.data;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          8,
          24,
          24 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Storico lavoro privato',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            if (snapshot.hasError)
              const Text('Storico non disponibile. Riprova tra poco.')
            else if (months == null)
              const Center(child: CircularProgressIndicator())
            else if (months.isEmpty)
              const Text(
                'Nessun mese salvato. L’app li salva da sola la sera '
                'dell’ultimo giorno del mese.',
              )
            else ...[
              for (final month in months) _month(context, month),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const ValueKey('earnings-export'),
                  onPressed: () => widget.share(earningsCsv(months)),
                  child: const Text('Esporta CSV'),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );
}
