import 'agenda.dart';
import 'text_fold.dart';
import 'visit_outcome.dart';

/// OPUK schedule, September 2026. Pounds are represented as integer pence.
enum PrivateFee {
  initial('Prima visita · 60 min', 17000),
  childInitial('Prima visita C&A · 90 min', 20000),
  followUp15('Follow-up · 15 min', 6500),
  followUp30('Follow-up · 30 min', 11000),
  prescription('Repeat prescription', 1000),
  letter('Report / lettera', 4500),
  adhdAssessment('ADHD · valutazione', 21500),
  adhdFeedback('ADHD · feedback', 8500);

  const PrivateFee(this.label, this.pence);
  final String label;
  final int pence;
}

bool isPrivateWorkCalendar(AgendaCalendar calendar) => RegExp(
  r'\b(opuk|semble|heydoc)\b|online psychiatry',
  caseSensitive: false,
).hasMatch('${calendar.name} ${calendar.accountName}');

/// Only explicit service labels are priced. A person's name or duration alone
/// is never enough. ASD has no final agreed fee and is deliberately unpriced.
PrivateFee? privateFeeFor(AgendaEntry entry) {
  final title = foldForSearch(entry.title);
  bool has(String pattern) => RegExp(pattern).hasMatch(title);
  final slotMinutes = entry.end.difference(entry.start).inSeconds / 60;
  final durations = RegExp(
    r'\b(\d{1,3})\s*(?:minutes|minuti|mins|min)\b',
  ).allMatches(title).map((m) => int.parse(m.group(1)!)).toSet();
  if (durations.length > 1) return null;
  // Booking systems can append administration time to the calendar slot.
  // Use an explicit service duration only if it fits inside that slot.
  final minutes = durations.isEmpty ? slotMinutes : durations.single;
  if (minutes <= 0 || minutes > slotMinutes) return null;
  final child = has(
    r'\bc\s*&\s*a\b|\b(child|adolescent|children|adolescenti|bambini|minori)\b',
  );
  if (has(r'\b(asd|autism|autismo)\b')) return null;
  if (has(r'\badhd\b')) {
    // Follow-ups use the ordinary schedule; reports/admin are already included
    // in the assessment package, so never charge them for a second time.
    if (has(r'\bfollow[\s‐‑–-]?up\b')) {
      return switch (minutes) {
        15 => PrivateFee.followUp15,
        30 => PrivateFee.followUp30,
        _ => null,
      };
    }
    // The schedule names adults only; child and adolescent assessments are
    // paid the same until OPUK says otherwise (user's choice, 3 November
    // 2026, build 320).
    if (has(r'\b(report|reports|letter|letters|admin)\b')) return null;
    if (has(r'\bfeedback\b')) return PrivateFee.adhdFeedback;
    if (has(r'\b(assessment|valutazione)\b')) {
      return PrivateFee.adhdAssessment;
    }
    return null;
  }
  if (has(r'\brepeat prescription\b|\brinnovo ricetta\b')) {
    return PrivateFee.prescription;
  }
  if (has(r'\b(report|reports|letter|letters|lettera|relazione)\b')) {
    return PrivateFee.letter;
  }
  if (has(r'\bfollow[\s‐‑–-]?up\b|\bcontrollo\b')) {
    return switch (minutes) {
      15 => PrivateFee.followUp15,
      30 => PrivateFee.followUp30,
      _ => null,
    };
  }
  if (has(r'\b(prima visita|initial|first|new patient)\b')) {
    if (minutes == 60) return PrivateFee.initial;
    if (minutes == 90 && child) {
      return PrivateFee.childInitial;
    }
  }
  return null;
}

/// One visit listed under the table (build 422): kept in memory only.
typedef EarningsVisit = ({
  DateTime start,
  String title,
  PrivateFee? fee,
  DateTime? cancelledAt,
});

class PrivateEarnings {
  const PrivateEarnings({
    required this.asOf,
    required this.counts,
    required this.unpriced,
    required this.scheduledCounts,
    required this.scheduledUnpriced,
    this.dna = const [],
    this.cancelled = const [],
    this.incomplete = const [],
    this.unconfirmed = const [],
    this.sembleMatched,
    this.sembleProblem,
    this.sembleVisits,
    this.unpricedEntries = const [],
  });
  final DateTime asOf;

  /// The events left without a price (build 319), done and scheduled, so
  /// the sheet can say which ones: start and title only, kept in memory.
  final List<({DateTime start, String title})> unpricedEntries;
  final Map<PrivateFee, int> counts;
  final int unpriced;

  /// Appointments not yet ended, including those currently in progress.
  final Map<PrivateFee, int> scheduledCounts;
  final int scheduledUnpriced;

  /// Visits Semble marked "did not attend" (build 288): left out of both
  /// totals and shown apart.
  final List<EarningsVisit> dna;

  /// Bookings cancelled in Semble, left out of both totals.
  final List<EarningsVisit> cancelled;

  /// Online bookings with a pending or failed payment (build 422), left out.
  final List<EarningsVisit> incomplete;

  /// Visits counted as done because their time is over, with no arrival,
  /// consultation or absence marked in Semble (build 422).
  final List<EarningsVisit> unconfirmed;

  /// Calendar visits for which Semble gave an outcome; null when Semble was
  /// not read (no key, offline, other zone).
  final ({int matched, int checked})? sembleMatched;

  /// Why Semble outcomes are missing, for the sheet; null when read or not
  /// configured.
  final String? sembleProblem;

  /// Semble visits of the month taken from the bookings themselves (build
  /// 293), not from the calendar; null when the calendar was used.
  final int? sembleVisits;

  PrivateEarnings withSembleProblem(String problem) =>
      _copy(sembleProblem: problem);

  PrivateEarnings withSembleVisits(int visits) => _copy(sembleVisits: visits);

  PrivateEarnings _copy({String? sembleProblem, int? sembleVisits}) =>
      PrivateEarnings(
        asOf: asOf,
        counts: counts,
        unpriced: unpriced,
        scheduledCounts: scheduledCounts,
        scheduledUnpriced: scheduledUnpriced,
        dna: dna,
        cancelled: cancelled,
        incomplete: incomplete,
        unconfirmed: unconfirmed,
        sembleMatched: sembleMatched,
        sembleProblem: sembleProblem ?? this.sembleProblem,
        sembleVisits: sembleVisits ?? this.sembleVisits,
        unpricedEntries: unpricedEntries,
      );
  int get pence =>
      counts.entries.fold(0, (sum, e) => sum + e.key.pence * e.value);
  int get visits => counts.values.fold(0, (sum, n) => sum + n);
  int get scheduledPence =>
      scheduledCounts.entries.fold(0, (sum, e) => sum + e.key.pence * e.value);
  int get scheduledVisits =>
      scheduledCounts.values.fold(0, (sum, n) => sum + n);
  int get monthPence => pence + scheduledPence;
}

/// [outcome] gives Semble's record for an entry when bookings were read;
/// [sembleEntry] says which entries come from the Semble calendar.
PrivateEarnings estimatePrivateEarnings(
  Iterable<AgendaEntry> entries,
  DateTime now, {
  VisitOutcome Function(AgendaEntry entry)? outcome,
  bool Function(AgendaEntry entry)? sembleEntry,
  DateTime? Function(AgendaEntry entry)? cancelledAt,
}) {
  final start = DateTime(now.year, now.month);
  final until = DateTime(now.year, now.month + 1);
  final seen = <String>{};
  final counts = <PrivateFee, int>{};
  final scheduledCounts = <PrivateFee, int>{};
  final dna = <EarningsVisit>[];
  final cancelled = <EarningsVisit>[];
  final incomplete = <EarningsVisit>[];
  final unconfirmed = <EarningsVisit>[];
  var unpriced = 0;
  var scheduledUnpriced = 0;
  final unpricedEntries = <({DateTime start, String title})>[];
  var checked = 0;
  var matched = 0;
  for (final entry in entries) {
    if (entry.isTask ||
        entry.allDay ||
        entry.unanswered ||
        entry.start.isBefore(start) ||
        !entry.start.isBefore(until) ||
        !entry.end.isAfter(entry.start) ||
        isCanceledTitle(entry.title)) {
      continue;
    }
    final title = foldForSearch(entry.title);
    if (RegExp(
      r'\b(cancelled|canceled|annullat[oa]|no[ -]?show|dna)\b',
    ).hasMatch(title)) {
      continue;
    }
    final key = '${entry.instanceId}|${entry.start.millisecondsSinceEpoch}';
    if (!seen.add(key)) continue;
    final fee = privateFeeFor(entry);
    final scheduled = entry.end.isAfter(now);
    if (outcome != null && (sembleEntry?.call(entry) ?? true)) {
      checked++;
      final recorded = outcome(entry);
      if (recorded != VisitOutcome.unknown) matched++;
      final visit = (
        start: entry.start,
        title: entry.title,
        fee: fee,
        cancelledAt: cancelledAt?.call(entry),
      );
      final excluded = switch (recorded) {
        VisitOutcome.cancelled => cancelled,
        VisitOutcome.dna => dna,
        VisitOutcome.incomplete => incomplete,
        VisitOutcome.attended || VisitOutcome.unknown => null,
      };
      if (excluded != null) {
        excluded.add(visit);
        continue;
      }
      // Prescriptions and letters have no arrival to mark.
      if (recorded == VisitOutcome.unknown &&
          !scheduled &&
          fee != null &&
          fee != PrivateFee.prescription &&
          fee != PrivateFee.letter) {
        unconfirmed.add(visit);
      }
    }
    if (fee == null) {
      unpricedEntries.add((start: entry.start, title: entry.title));
      if (scheduled) {
        scheduledUnpriced++;
      } else {
        unpriced++;
      }
    } else {
      (scheduled ? scheduledCounts : counts).update(
        fee,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
  }
  List<EarningsVisit> ordered(List<EarningsVisit> visits) =>
      List.unmodifiable(visits..sort((a, b) => a.start.compareTo(b.start)));
  return PrivateEarnings(
    asOf: now,
    counts: Map.unmodifiable(counts),
    unpriced: unpriced,
    scheduledCounts: Map.unmodifiable(scheduledCounts),
    scheduledUnpriced: scheduledUnpriced,
    dna: ordered(dna),
    cancelled: ordered(cancelled),
    incomplete: ordered(incomplete),
    unconfirmed: ordered(unconfirmed),
    sembleMatched: outcome == null
        ? null
        : (matched: matched, checked: checked),
    unpricedEntries: List.unmodifiable(
      unpricedEntries..sort((a, b) => a.start.compareTo(b.start)),
    ),
  );
}
