import 'package:flutter/material.dart';

import '../domain/clock.dart';
import '../domain/private_earnings.dart';
import '../domain/task.dart';
import '../services/earnings_history.dart';
import '../services/private_earnings_service.dart';
import 'display_dates.dart';
import 'earnings_history_sheet.dart';

Future<void> showPrivateEarnings(
  BuildContext context,
  PrivateEarningsService service,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => PrivateEarningsSheet(service: service),
);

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

  /// One row per type of work: done, still booked and the amount of both.
  Widget table(PrivateEarnings result) {
    final theme = Theme.of(context).textTheme;
    final current = _monthsBack == 0;
    Widget cell(String text, {bool end = true, TextStyle? style}) => Padding(
      padding: EdgeInsets.fromLTRB(end ? 12 : 0, 6, 0, 6),
      child: Text(
        text,
        textAlign: end ? TextAlign.end : TextAlign.start,
        style: style,
      ),
    );
    return Table(
      key: const ValueKey('earnings-table'),
      columnWidths: const {0: FlexColumnWidth()},
      defaultColumnWidth: const IntrinsicColumnWidth(),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          children: [
            cell('Tipo', end: false, style: theme.bodySmall),
            cell('Svolte', style: theme.bodySmall),
            if (current) cell('Future', style: theme.bodySmall),
            cell('Importo', style: theme.bodySmall),
          ],
        ),
        for (final fee in PrivateFee.values)
          if ((result.counts[fee] ?? 0) + (result.scheduledCounts[fee] ?? 0)
              case final total when total > 0)
            TableRow(
              children: [
                cell(fee.label, end: false),
                cell('${result.counts[fee] ?? 0}'),
                if (current) cell('${result.scheduledCounts[fee] ?? 0}'),
                cell(money(fee.pence * total)),
              ],
            ),
      ],
    );
  }

  /// What the totals leave out, in one closed line
  /// (build 422). The lists carry date and type, never a patient.
  Widget? notes(PrivateEarnings result) {
    final today = CivilDate.fromDateTime(widget.now());
    final unpriced = <EarningsVisit>[
      for (final entry in result.unpricedEntries)
        (start: entry.start, title: entry.title, fee: null, cancelledAt: null),
    ];
    final groups = [
      ('DNA', 'DNA, esclusi', result.dna),
      ('cancellate', 'Cancellate in Semble, escluse', result.cancelled),
      (
        'non pagate online',
        'Pagamento online mancante, escluse',
        result.incomplete,
      ),
      ('senza prezzo', 'Senza prezzo, non sommate', unpriced),
    ].where((group) => group.$3.isNotEmpty).toList();
    if (groups.isEmpty) return null;
    String line(EarningsVisit visit) => [
      momentLabel(visit.start, today: today),
      if (visit.fee case final fee?)
        '${fee.label} · ${money(fee.pence)}'
      else
        visit.title.trim().isEmpty ? '(senza titolo)' : visit.title,
      if (visit.cancelledAt case final at?)
        'cancellata il ${formatInstant(at, 'd MMM', today: today, yearSuffix: ' y')}',
    ].join(' · ');
    return ExpansionTile(
      key: const ValueKey('earnings-notes'),
      tilePadding: EdgeInsets.zero,
      shape: const Border(),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      title: Text(
        groups.map((group) => '${group.$3.length} ${group.$1}').join(' · '),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      children: [
        for (final (_, heading, visits) in groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              [
                heading,
                if (visits.fold(0, (sum, v) => sum + (v.fee?.pence ?? 0))
                    case final pence when pence > 0)
                  money(pence),
              ].join(' · '),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          for (final visit in visits)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(line(visit)),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    // The sheet reaches under the system bar: keep "Aggiorna" above it.
    padding: EdgeInsets.fromLTRB(
      24,
      8,
      24,
      24 + MediaQuery.viewPaddingOf(context).bottom,
    ),
    child: FutureBuilder<PrivateEarnings>(
      future: _result,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        // While reading, the last estimate of this month stays on screen.
        final result = loading
            ? widget.service.last(_month(_monthsBack))
            : snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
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
            // Fixed height: nothing moves when the new numbers arrive.
            SizedBox(
              height: 16,
              child: loading && result != null
                  ? const Align(
                      child: LinearProgressIndicator(
                        key: ValueKey('earnings-refreshing'),
                        minHeight: 2,
                      ),
                    )
                  : null,
            ),
            if (loading && result == null)
              const Center(child: CircularProgressIndicator())
            else if (!loading && snapshot.hasError)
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
              if (_monthsBack == 0)
                Text(
                  'Previsto a fine mese: ${money(result.monthPence)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              const SizedBox(height: 16),
              table(result),
              const SizedBox(height: 8),
              ?notes(result),
              if (result.sembleProblem case final problem?)
                Text(
                  problem,
                  key: const ValueKey('earnings-semble-problem'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 12),
              // Rules and limits: docs/architecture/AGENDA.md (build 258).
              Text(
                'Stima lorda, aggiornata alle ${clockLabel(result.asOf)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  key: const ValueKey('earnings-history'),
                  onPressed: () => showEarningsHistory(
                    context,
                    EarningsHistory(widget.service),
                  ),
                  child: const Text('Storico'),
                ),
                TextButton(
                  onPressed: snapshot.connectionState == ConnectionState.done
                      ? () => setState(() {
                          _result = _load();
                        })
                      : null,
                  child: const Text('Aggiorna'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
