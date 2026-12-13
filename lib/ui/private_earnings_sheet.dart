import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../domain/clock.dart';
import '../domain/private_earnings.dart';
import '../domain/task.dart';
import '../services/private_earnings_service.dart';
import 'display_dates.dart';

class PrivateEarningsSheet extends StatefulWidget {
  const PrivateEarningsSheet({
    required this.service,
    DateTime Function()? now,
    super.key,
  }) : now = now ?? AppClock.now;
  final PrivateEarningsService service;
  final DateTime Function() now;

  /// Past months offered besides the current one (build 318).
  static const pastMonths = 3;
  @override
  State<PrivateEarningsSheet> createState() => _PrivateEarningsSheetState();
}

class _PrivateEarningsSheetState extends State<PrivateEarningsSheet> {
  /// 0 is the current month, 1 the previous one and so on (build 318).
  int _monthsBack = 0;

  DateTime _month(int back) {
    final now = widget.now();
    return DateTime(now.year, now.month - back);
  }

  late Future<PrivateEarnings> _result = _load();
  Future<PrivateEarnings> _load() {
    // A past month is estimated as at its last moment: everything is over.
    final asOf = _monthsBack == 0
        ? widget.now()
        : DateTime(
            _month(_monthsBack).year,
            _month(_monthsBack).month + 1,
          ).subtract(const Duration(milliseconds: 1));
    final result = widget.service
        .load(now: asOf)
        .timeout(const Duration(seconds: 15));
    // A retry may fail before the next frame attaches FutureBuilder. Handle
    // that interval too; FutureBuilder still receives the original error.
    result.ignore();
    return result;
  }

  String money(int pence) =>
      NumberFormat.currency(locale: 'en_GB', symbol: '£').format(pence / 100);

  /// Which events got no price (build 319): date, time and title.
  Widget unpricedList(PrivateEarnings result) => ExpansionTile(
    key: const ValueKey('earnings-unpriced'),
    tilePadding: EdgeInsets.zero,
    title: const Text('Non valorizzati'),
    subtitle: Text('${result.unpricedEntries.length} eventi senza prezzo'),
    children: [
      for (final entry in result.unpricedEntries)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${momentLabel(entry.start, today: CivilDate.fromDateTime(widget.now()))} · '
              '${entry.title.trim().isEmpty ? '(senza titolo)' : entry.title}',
            ),
          ),
        ),
    ],
  );

  Widget breakdown(
    String label,
    Map<PrivateFee, int> counts,
    int unpriced,
  ) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(
      '${counts.values.fold(0, (sum, n) => sum + n)} prestazioni · $unpriced eventi non valorizzati',
    ),
    children: [
      for (final fee in PrivateFee.values)
        if (counts.containsKey(fee))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${counts[fee]} × ${fee.label} · ${money(fee.pence * counts[fee]!)}',
              ),
            ),
          ),
    ],
  );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
    child: FutureBuilder<PrivateEarnings>(
      future: _result,
      builder: (context, snapshot) {
        final result = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'Lavoro privato · ',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                DropdownButton<int>(
                  key: const ValueKey('earnings-month'),
                  value: _monthsBack,
                  underline: const SizedBox.shrink(),
                  style: Theme.of(context).textTheme.titleLarge,
                  items: [
                    for (
                      var back = 0;
                      back <= PrivateEarningsSheet.pastMonths;
                      back++
                    )
                      DropdownMenuItem(
                        value: back,
                        child: Text(
                          monthLabel(
                            CivilDate.fromDateTime(_month(back)),
                            today: CivilDate.fromDateTime(widget.now()),
                          ),
                        ),
                      ),
                  ],
                  onChanged: snapshot.connectionState == ConnectionState.done
                      ? (back) => setState(() {
                          _monthsBack = back ?? 0;
                          _result = _load();
                        })
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (snapshot.connectionState != ConnectionState.done)
              const Center(child: CircularProgressIndicator())
            else if (snapshot.hasError)
              Text(
                snapshot.error is PrivateEarningsUnavailable
                    ? (snapshot.error! as PrivateEarningsUnavailable).message
                    : 'Stima non disponibile. Riprova tra poco.',
              )
            else if (result != null) ...[
              Text(_monthsBack == 0 ? 'Maturato finora' : 'Maturato nel mese'),
              Text(
                money(result.pence),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              if (_monthsBack == 0) ...[
                const SizedBox(height: 16),
                const Text('Totale previsto del mese'),
                Text(
                  money(result.monthPence),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                Text('Finora + ${money(result.scheduledPence)} programmati'),
              ],
              const SizedBox(height: 12),
              const Text('Stime lorde'),
              breakdown('Dettaglio finora', result.counts, result.unpriced),
              if (_monthsBack == 0)
                breakdown(
                  'Ancora programmati',
                  result.scheduledCounts,
                  result.scheduledUnpriced,
                ),
              if (result.unpricedEntries.isNotEmpty) unpricedList(result),
              if (result.dnaVisits > 0 || result.sembleCancelled > 0)
                Padding(
                  key: const ValueKey('earnings-semble-dna'),
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    [
                      if (result.dnaVisits > 0)
                        'DNA da Semble: ${result.dnaVisits}'
                            '${result.dnaPence > 0 ? ', ${money(result.dnaPence)} non maturati' : ''}',
                      if (result.sembleCancelled > 0)
                        'Cancellate in Semble: ${result.sembleCancelled}',
                    ].join(' · '),
                  ),
                ),
              if (result.sembleProblem case final problem?)
                Text(
                  problem,
                  key: const ValueKey('earnings-semble-problem'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 12),
              // Rules and limits: docs/architecture/AGENDA.md (build 258).
              Text(
                'Aggiornata alle ${clockLabel(result.asOf)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: snapshot.connectionState == ConnectionState.done
                    ? () => setState(() {
                        _result = _load();
                      })
                    : null,
                child: const Text('Aggiorna'),
              ),
            ),
          ],
        );
      },
    ),
  );
}
