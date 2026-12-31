import 'dart:convert';

import 'agenda.dart';
import 'text_fold.dart';

/// Key of a saved month in `app_settings`: device-only, included in backups.
const earningsMonthPrefix = 'earnings_month:';

/// Where a saved visit ended up. Only [done] and [booked] are income.
enum EarningsStatus {
  done('svolta'),
  booked('prevista'),
  dna('DNA'),
  cancelled('cancellata'),
  unpaid('non pagata online');

  const EarningsStatus(this.label);
  final String label;

  bool get earns => this == done || this == booked;
}

/// What the title of an appointment says about its source (build 430).
typedef VisitSource = ({
  String type,
  int minutes,
  bool urgent,
  String age,
  String payer,
});

/// Visits of one month with the same source, outcome and fee; [pence] is the
/// fee of one visit, null without a price. No date, title or patient.
typedef EarningsGroup = ({
  VisitSource source,
  EarningsStatus status,
  int? pence,
});

/// Semble writes no payer for a patient who pays (confirmed by the user,
/// build 431).
const selfPay = 'Self pay';

/// Semble's «(R)»: how the patient arrived, not who pays. The payer is only
/// in the patient's record, which the API key may not read (build 432).
const referral = 'Referral, pagatore non indicato';

/// Labels of the months saved by earlier builds.
const _renamed = {'Self pay (presunto)': selfPay, 'R': referral};
const unknownPayer = 'Non riconosciuto';

final _insurers = {
  for (final name in const [
    'PLE',
    'Kove',
    'Vitality',
    'AVIVA',
    'WPA',
    'AXA',
    'Bupa',
    'Cigna',
    'Allianz',
    'Healix',
  ])
    name: RegExp('\\b${name.toLowerCase()}\\b'),
  'Altra assicurazione': RegExp(r'\bother insurances?\b'),
  'Assicurazione non specificata': RegExp(
    r'\b(insurances?|insured|assicurazion[ei])\b',
  ),
  selfPay: RegExp(r'\bself[ -]?(pay|paying|paid|funded|funding)\b'),
};

/// Broad group of a payer, for the analysis.
String payerGroup(String payer) => switch (payer) {
  selfPay => 'self pay',
  _ when _insurers.containsKey(payer) => 'assicurazione',
  _ => 'da chiarire',
};

final _minutes = RegExp(
  r"\b(\d{1,3})\s*(?:(?:minutes|minuti|mins|min)\b|['’′])",
);
final _child = RegExp(
  r'\bc\s*&\s*a\b|\b(child|children|adolescents?|adolescenti|minor[ei]|bambini)\b',
);
final _adult = RegExp(r'\badult[oi]?s?\b');
final _urgent = RegExp(r'\burgent[ei]?\b');
final _followUp = RegExp(r'\bfollow[\s‐‑–-]?up\b|\bcontrollo\b');

/// Everything in a title that is not about who pays.
final _service = RegExp(
  r'\b(room|online psychiatry|consultations?|initial|first|new patient|'
  r'prima visita|adhd|asd|autism|autismo|assessments?|valutazione|diagnostic|'
  r'feedback|repeat prescription|rinnovo ricetta|reports?|letters?|lettera|'
  r'relazione|admin|\d+(?:st|nd|rd|th)|appointments?|old|split session|and)\b',
);

/// The source written in the title of [entry]. [typeOnly] says the title is
/// Semble's appointment type: only then may an unknown label be kept as it
/// is. In any other calendar what is left could be a name.
VisitSource visitSource(AgendaEntry entry, {required bool typeOnly}) {
  final title = foldForSearch(entry.title);
  bool has(String pattern) => RegExp(pattern).hasMatch(title);
  final durations = {
    for (final match in _minutes.allMatches(title)) int.parse(match[1]!),
  };
  final followUp = _followUp.hasMatch(title);
  final type = switch (null) {
    _ when has(r'\b(asd|autism|autismo)\b') => 'ASD',
    _ when has(r'\badhd\b') => switch (null) {
      _ when followUp => 'ADHD follow-up',
      _ when has(r'\b(reports?|letters?|admin)\b') => 'Report',
      _ when has(r'\bfeedback\b') => 'ADHD feedback',
      _ => 'ADHD valutazione',
    },
    _ when has(r'\brepeat prescription\b|\brinnovo ricetta\b') => 'Ricetta',
    _ when has(r'\b(reports?|letters?|lettera|relazione)\b') => 'Report',
    _ when followUp => 'FU',
    _ when has(r'\b(prima visita|initial|first|new patient)\b') => 'IA',
    _ => 'Altro',
  };
  final child = _child.hasMatch(title);
  final adult = _adult.hasMatch(title);
  return (
    type: type,
    minutes: durations.length == 1
        ? durations.single
        : entry.end.difference(entry.start).inMinutes,
    urgent: _urgent.hasMatch(title),
    age: child == adult ? 'Non indicata' : (child ? 'Minore' : 'Adulto'),
    payer: _payer(title, typeOnly: typeOnly),
  );
}

String _payer(String title, {required bool typeOnly}) {
  for (final MapEntry(key: name, value: pattern) in _insurers.entries) {
    if (pattern.hasMatch(title)) return name;
  }
  var rest = title;
  for (final known in [
    _minutes,
    _child,
    _adult,
    _urgent,
    _followUp,
    _service,
  ]) {
    rest = rest.replaceAll(known, ' ');
  }
  rest = rest.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  if (rest.isEmpty) return selfPay;
  if (!typeOnly) return unknownPayer;
  if (rest == 'r') return referral;
  final label = rest.toUpperCase();
  return label.length <= 40 ? label : label.substring(0, 40);
}

/// The private work of one month as saved on the phone (build 430).
class EarningsMonth {
  const EarningsMonth({
    required this.month,
    required this.savedAt,
    required this.complete,
    required this.groups,
  });

  /// "2026-12".
  final String month;
  final DateTime savedAt;

  /// False when Semble should have been read and could not be: the calendar
  /// copies alone do not know cancellations and DNA.
  final bool complete;
  final Map<EarningsGroup, int> groups;

  static String keyOf(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';

  DateTime get start =>
      DateTime(int.parse(month.substring(0, 4)), int.parse(month.substring(5)));
  DateTime get end => DateTime(start.year, start.month + 1);

  /// Saved in the last hours of the month: bookings still had to happen.
  bool get provisional => savedAt.isBefore(end);

  int get visits => groups.entries.fold(
    0,
    (sum, e) => e.key.status.earns ? sum + e.value : sum,
  );
  int get pence => groups.entries.fold(0, (sum, e) => sum + _income(e));

  static int _income(MapEntry<EarningsGroup, int> e) =>
      e.key.status.earns ? (e.key.pence ?? 0) * e.value : 0;

  /// Income by payer, the largest first.
  List<MapEntry<String, int>> get byPayer {
    final totals = <String, int>{};
    for (final e in groups.entries) {
      if (!e.key.status.earns) continue;
      totals.update(
        e.key.source.payer,
        (sum) => sum + _income(e),
        ifAbsent: () => _income(e),
      );
    }
    return totals.entries.toList()..sort((a, b) {
      final byAmount = b.value.compareTo(a.value);
      return byAmount != 0 ? byAmount : a.key.compareTo(b.key);
    });
  }

  String encode() => jsonEncode({
    'v': 1,
    'month': month,
    'saved_at': savedAt.toUtc().toIso8601String(),
    'complete': complete,
    'groups': [
      for (final MapEntry(key: group, value: count) in groups.entries)
        {
          'type': group.source.type,
          'minutes': group.source.minutes,
          'urgent': group.source.urgent,
          'age': group.source.age,
          'payer': group.source.payer,
          'status': group.status.name,
          'pence': group.pence,
          'count': count,
        },
    ],
  });

  /// Null for a value this version cannot read.
  static EarningsMonth? decode(String value) {
    try {
      final json = jsonDecode(value) as Map<String, Object?>;
      final month = json['month']! as String;
      if (json['v'] != 1 || !RegExp(r'^\d{4}-\d{2}$').hasMatch(month)) {
        return null;
      }
      return EarningsMonth(
        month: month,
        savedAt: DateTime.parse(json['saved_at']! as String).toLocal(),
        complete: json['complete']! as bool,
        groups: {
          for (final raw in json['groups']! as List)
            if (raw case final Map<String, Object?> group)
              (
                source: (
                  type: group['type']! as String,
                  minutes: group['minutes']! as int,
                  urgent: group['urgent']! as bool,
                  age: group['age']! as String,
                  payer: switch (group['payer']! as String) {
                    final payer => _renamed[payer] ?? payer,
                  },
                ),
                status: EarningsStatus.values.byName(
                  group['status']! as String,
                ),
                pence: group['pence'] as int?,
              ): group['count']! as int,
        },
      );
    } on Object {
      return null;
    }
  }
}

String _csv(Iterable<List<Object>> rows) => rows
    .map((row) => row.map((v) => '"${'$v'.replaceAll('"', '""')}"').join(','))
    .join('\r\n');

/// Whole pounds without decimals: no comma or point for a spreadsheet to
/// misread in another language.
String _pounds(int pence) =>
    pence % 100 == 0 ? '${pence ~/ 100}' : (pence / 100).toStringAsFixed(2);

/// One row per group, for pivot tables.
String earningsCsv(Iterable<EarningsMonth> months) => _csv([
  [
    'mese',
    'stato',
    'tipo',
    'minuti',
    'urgente',
    'eta',
    'pagatore',
    'gruppo_pagatore',
    'esito',
    'visite',
    'tariffa_gbp',
    'guadagno_gbp',
    'salvato_il',
    'esiti_semble',
  ],
  for (final month in months)
    for (final e in month.groups.entries)
      [
        month.month,
        month.provisional ? 'provvisorio' : 'definitivo',
        e.key.source.type,
        e.key.source.minutes,
        e.key.source.urgent ? 'si' : 'no',
        e.key.source.age,
        e.key.source.payer,
        payerGroup(e.key.source.payer),
        e.key.status.label,
        e.value,
        switch (e.key.pence) {
          final pence? => _pounds(pence),
          null => '',
        },
        e.key.status.earns && e.key.pence == null
            ? ''
            : _pounds(EarningsMonth._income(e)),
        month.savedAt.toIso8601String().substring(0, 10),
        month.complete ? 'si' : 'no',
      ],
]);

/// The same months side by side, the oldest first (build 432): for each
/// item, visits and income of every month and their total. Excluded visits
/// (DNA, cancelled, unpaid) are counted only under "Esito".
String earningsSummaryCsv(Iterable<EarningsMonth> saved) {
  final months = saved.toList()..sort((a, b) => a.month.compareTo(b.month));
  final sections = <(String, bool, String Function(EarningsGroup))>[
    ('Totale', true, (_) => 'Tutte le visite'),
    ('Tipo', true, (g) => '${g.source.type} ${g.source.minutes} min'),
    ('Gruppo pagatore', true, (g) => payerGroup(g.source.payer)),
    ('Pagatore', true, (g) => g.source.payer),
    ('Eta', true, (g) => g.source.age),
    ('Urgenza', true, (g) => g.source.urgent ? 'Urgente' : 'Ordinaria'),
    ('Tariffa', true, (g) => g.pence == null ? 'Senza prezzo' : 'Con prezzo'),
    ('Esito', false, (g) => g.status.label),
  ];
  List<List<Object>> rows((String, bool, String Function(EarningsGroup)) s) {
    final (name, onlyIncome, labelOf) = s;
    final items = <String, List<(int, int)>>{};
    for (final (index, month) in months.indexed) {
      for (final e in month.groups.entries) {
        if (onlyIncome && !e.key.status.earns) continue;
        final cells = items.putIfAbsent(
          labelOf(e.key),
          () => List.filled(months.length, (0, 0)),
        );
        final (visits, pence) = cells[index];
        cells[index] = (visits + e.value, pence + EarningsMonth._income(e));
      }
    }
    (int, int) total(List<(int, int)> cells) =>
        cells.fold((0, 0), (sum, c) => (sum.$1 + c.$1, sum.$2 + c.$2));
    final ordered = items.entries.toList()
      ..sort((a, b) {
        final (visitsA, penceA) = total(a.value);
        final (visitsB, penceB) = total(b.value);
        if (penceA != penceB) return penceB.compareTo(penceA);
        if (visitsA != visitsB) return visitsB.compareTo(visitsA);
        return a.key.compareTo(b.key);
      });
    return [
      for (final MapEntry(key: item, value: cells) in ordered)
        [
          name,
          item,
          for (final (visits, pence) in [...cells, total(cells)]) ...[
            visits,
            _pounds(pence),
          ],
        ],
    ];
  }

  return _csv([
    [
      'sezione',
      'voce',
      for (final month in months) ...[
        '${month.month} visite',
        '${month.month} gbp',
      ],
      'totale visite',
      'totale gbp',
    ],
    [
      'Stato',
      'Dati del mese',
      for (final month in months) ...[
        month.provisional ? 'provvisorio' : 'definitivo',
        month.complete ? '' : 'senza esiti Semble',
      ],
      '',
      '',
    ],
    for (final section in sections) ...rows(section),
  ]);
}
