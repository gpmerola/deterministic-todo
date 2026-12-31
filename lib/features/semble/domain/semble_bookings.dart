import '../../../domain/agenda.dart';
import '../../../domain/clock.dart';
import '../../../domain/private_earnings.dart';
import '../../../domain/text_fold.dart';
import '../../../domain/visit_outcome.dart';
import 'semble_ical.dart';
import 'semble_time.dart';

export 'semble_time.dart';

/// What Semble recorded for a booking (build 288). Read from
/// `bookingJourney`: Semble has no status enum for attendance, only the
/// moments the reception marks.
typedef SembleOutcome = VisitOutcome;

/// A clinic booking without the patient's details: start, length, type and
/// journey. The key cannot read the clinician (`settingsSeeUsers`), so
/// [doctorName] is set only when Semble returns it.
final class SembleBooking {
  const SembleBooking({
    required this.start,
    required this.deleted,
    this.end,
    this.appointmentTitle,
    this.doctorName,
    this.arrived = false,
    this.dna = false,
    this.confirmed = true,
    this.cancelledAt,
    this.patientId,
  });

  /// Semble's code of the person, only when asked for (build 435). Never
  /// saved nor shown: see `SembleDnaHistory.person`.
  final String? patientId;

  final DateTime start;
  final DateTime? end;
  final bool deleted;
  final String? appointmentTitle;
  final String? doctorName;

  /// Arrival, consultation or departure was marked.
  final bool arrived;

  /// "Did not attend" was marked.
  final bool dna;

  /// False when an online booking waits for its payment or failed it
  /// (build 422). Semble says "confirmed" for every other booking.
  final bool confirmed;

  /// When it was first cancelled, if Semble recorded it (build 422).
  final DateTime? cancelledAt;

  SembleOutcome get outcome {
    if (deleted) return SembleOutcome.cancelled;
    if (dna) return SembleOutcome.dna;
    if (arrived) return SembleOutcome.attended;
    if (!confirmed) return SembleOutcome.incomplete;
    return SembleOutcome.unknown;
  }

  static SembleBooking? fromJson(Map<String, Object?> json) {
    final start = _instant(json['start']);
    if (start == null) return null;
    final journey = json['bookingJourney'];
    bool marked(String field) =>
        journey is Map<String, Object?> && _instant(journey[field]) != null;
    final appointment = json['appointment'];
    return SembleBooking(
      start: start,
      end: _instant(json['end']),
      deleted: json['deleted'] == true,
      appointmentTitle: appointment is Map<String, Object?>
          ? appointment['title'] as String?
          : null,
      doctorName: json['doctorName'] as String?,
      arrived:
          marked('arrived') || marked('consultation') || marked('departed'),
      dna: marked('dna'),
      confirmed: switch (json['status']) {
        'pending' || 'processing' || 'failed' => false,
        _ => true,
      },
      cancelledAt: _instant(json['cancelledAt']),
      patientId: switch (json['patientId']) {
        final String id when id.isNotEmpty => id,
        _ => null,
      },
    );
  }

  /// Semble's API labels the clinic's wall-clock time as UTC: a booking at
  /// 10:00 London in BST comes as `10:00:00.000Z` (Semble's own screen and
  /// the iCal copy show 10:00; checked on 23 October 2026). The digits are
  /// read as Europe/London time and converted to the phone's zone, so a
  /// visit at 10:00 in London shows at 11:00 with the phone in Italy (build
  /// 296). ISO strings with or without `Z`, or epoch milliseconds of the same
  /// digits; an explicit offset other than `Z` is a real instant.
  static DateTime? _instant(Object? value) {
    final epoch = value is int
        ? value
        : value is String
        ? int.tryParse(value)
        : null;
    if (epoch != null) {
      return londonWallClock(
        DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true),
      ).toLocal();
    }
    if (value is! String || value.trim().isEmpty) return null;
    final text = value.trim();
    if (RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(text)) {
      return DateTime.tryParse(text)?.toLocal();
    }
    final digits = DateTime.tryParse(
      '${text.replaceFirst(RegExp('[Zz]\$'), '')}Z',
    );
    return digits == null ? null : londonWallClock(digits).toLocal();
  }
}

/// The bookings of the clinician named [surname], out of the whole clinic's.
/// One without a clinician is in nobody's diary on Semble's own screen, so
/// it is left out (build 429). Only when Semble names nobody at all are the
/// live ones kept: matching then relies on time and type.
List<SembleBooking> sembleOwnBookings(
  List<SembleBooking> bookings,
  String? surname,
) {
  if (surname == null) return bookings;
  bool named(SembleBooking booking) =>
      booking.doctorName?.trim().isNotEmpty ?? false;
  if (!bookings.any(named)) {
    // A cancelled one may be a colleague's.
    return [
      for (final booking in bookings)
        if (!booking.deleted) booking,
    ];
  }
  final mine = foldForSearch(surname);
  return [
    for (final booking in bookings)
      if (named(booking) && foldForSearch(booking.doctorName!).contains(mine))
        booking,
  ];
}

/// The calendar fed by Semble's iCal export.
bool isSembleCalendar(AgendaCalendar calendar) => RegExp(
  r'\bsemble\b',
  caseSensitive: false,
).hasMatch('${calendar.name} ${calendar.accountName}');

/// Prefix of [AgendaEntry.instanceId] for bookings read straight from
/// Semble (build 289).
const sembleBookingPrefix = 'semble-booking:';

extension SembleBookingEntry on AgendaEntry {
  bool get isSembleBooking => instanceId.startsWith(sembleBookingPrefix);

  /// A booking cancelled in Semble, kept as a faded outline until its time
  /// is over so the freed slot is visible (build 303). Not busy time.
  bool get isSembleCancelled => instanceId.startsWith(sembleCancelledPrefix);
}

/// Prefix of cancelled bookings; also a [sembleBookingPrefix].
const sembleCancelledPrefix = '${sembleBookingPrefix}cancelled:';

/// Clinical minutes written in a Semble visit title: "Follow-up
/// Consultation (15 min)", "Prima visita (adulto) 60'". Semble's slot adds
/// 15 minutes of rest after each visit (checked on 23 October 2026: every
/// `appointment.duration` is the title plus 15). Null when the title has no
/// single duration.
int? sembleTitleMinutes(String title) {
  final found = RegExp(
    r"(\d{1,3})\s*(?:min(?:uti|utes|s)?\b|['’′])",
    caseSensitive: false,
  ).allMatches(title).map((m) => int.parse(m.group(1)!)).toSet();
  return found.length == 1 && found.single > 0 ? found.single : null;
}

/// [entry] ending when its clinical time ends (build 295), so the rest
/// after it shows as such; unchanged when the title gives no shorter time.
AgendaEntry sembleClinicalEntry(AgendaEntry entry) {
  final minutes = sembleTitleMinutes(entry.title);
  if (minutes == null || entry.allDay) return entry;
  final end = entry.start.add(Duration(minutes: minutes));
  if (!end.isBefore(entry.end)) return entry;
  return entry.copyWith(end: end);
}

/// The Calendar entries with Semble's bookings added (build 289): bookings
/// still missing from the phone calendar are added, coloured like the
/// Semble calendar and titled with the appointment type only; any timed event starting in the
/// same minute hides them, and a missing booking is better than a doubled
/// one. Cancelled bookings are never added. Timed events of the Semble
/// calendar and the added bookings end with their clinical time from the
/// title (build 295). Nothing happens without a visible Semble calendar.
/// A cancelled booking whose time is not over, with no live booking or
/// event at its minute, is added as «Annullata · type» (build 303).
/// With [feedUntil] the bookings are complete up to then (the iCal feed,
/// build 314, or the API, build 428): future timed events of the Semble calendar before it with no live
/// booking at their minute were moved or cancelled in Semble and the
/// import script has not run yet, so they are hidden; more than
/// [sembleMaxStaleCopies] is treated as a faulty feed and nothing is
/// hidden, like the script's own limit on deletions.
List<AgendaEntry> sembleAdjustEntries({
  required Iterable<SembleBooking> bookings,
  required List<AgendaEntry> merged,
  required List<AgendaCalendar> calendars,
  required Set<String> hiddenCalendarIds,
  DateTime? now,
  DateTime? feedUntil,
}) {
  final at = now ?? AppClock.now();
  final semble = [
    for (final calendar in calendars)
      if (isSembleCalendar(calendar) &&
          !hiddenCalendarIds.contains(calendar.id))
        calendar.id,
  ];
  if (semble.isEmpty) return merged;
  final live = <int, SembleBooking>{
    for (final booking in bookings)
      if (!booking.deleted &&
          booking.end != null &&
          booking.end!.isAfter(booking.start))
        _minute(booking.start): booking,
  };
  bool isCopy(AgendaEntry entry) =>
      !entry.allDay && !entry.isTask && entry.calendarIds.any(semble.contains);
  final stale = feedUntil == null
      ? const <AgendaEntry>{}
      : {
          for (final entry in merged)
            if (isCopy(entry) &&
                entry.start.isAfter(at) &&
                entry.start.isBefore(feedUntil) &&
                !live.containsKey(_minute(entry.start)))
              entry,
        };
  final hidden = stale.length > sembleMaxStaleCopies
      ? const <AgendaEntry>{}
      : stale;
  if (hidden.isNotEmpty) {
    merged = [
      for (final entry in merged)
        if (!hidden.contains(entry)) entry,
    ];
  }
  final taken = {
    for (final entry in merged)
      if (!entry.allDay && !entry.isTask) _minute(entry.start),
  };
  String typeOf(SembleBooking booking) =>
      switch (booking.appointmentTitle?.trim()) {
        final type? when type.isNotEmpty => sembleShortTitle(type),
        _ => 'Prenotazione Semble',
      };
  final cancelled = <int, SembleBooking>{
    for (final booking in bookings)
      if (booking.deleted &&
          booking.end != null &&
          booking.end!.isAfter(booking.start) &&
          booking.end!.isAfter(at) &&
          !live.containsKey(_minute(booking.start)) &&
          !taken.contains(_minute(booking.start)))
        _minute(booking.start): booking,
  };
  final added = [
    for (final MapEntry(key: minute, value: booking) in live.entries)
      if (!taken.contains(minute))
        sembleClinicalEntry(
          AgendaEntry(
            instanceId:
                '$sembleBookingPrefix${booking.start.millisecondsSinceEpoch}',
            calendarIds: [semble.first],
            title: typeOf(booking),
            start: booking.start,
            end: booking.end!,
            allDay: false,
            isOrganizer: false,
          ),
        ),
    for (final booking in cancelled.values)
      sembleClinicalEntry(
        AgendaEntry(
          cancelled: true,
          instanceId:
              '$sembleCancelledPrefix${booking.start.millisecondsSinceEpoch}',
          calendarIds: [semble.first],
          title: 'Annullata · ${typeOf(booking)}',
          start: booking.start,
          end: booking.end!,
          allDay: false,
          isOrganizer: false,
        ),
      ),
  ];
  var trimmed = false;
  final entries = <AgendaEntry>[];
  for (final entry in merged) {
    final clinical = !entry.isTask && entry.calendarIds.any(semble.contains)
        ? sembleClinicalEntry(entry)
        : entry;
    if (!identical(clinical, entry)) trimmed = true;
    entries.add(clinical);
  }
  if (added.isEmpty && !trimmed && hidden.isEmpty) return merged;
  return [...entries, ...added]..sort(compareAgendaEntries);
}

/// The most Semble calendar copies an iCal read may hide (build 314), as
/// the import script's `MAX_CANCELLAZIONI`.
const sembleMaxStaleCopies = 5;

int _minute(DateTime value) => value.millisecondsSinceEpoch ~/ 60000;

/// The month's private work with Semble's bookings as the source of its
/// visits (build 293): type, times and outcome come from each booking, so
/// the estimate no longer depends on the iCal copy, its titles or its wrong
/// times. Calendar entries of a Semble calendar are dropped, and so is any
/// other private calendar entry starting with a booking. heydoc and other
/// visits stay. A
/// deleted booking counts as cancelled only when no live booking of the user
/// starts in the same minute (moved in place).
PrivateEarnings estimateWithSembleBookings({
  required Iterable<AgendaEntry> calendarEntries,
  required Iterable<SembleBooking> bookings,
  required Set<String> sembleCalendarIds,
  required DateTime now,
}) {
  int minute(DateTime value) => value.millisecondsSinceEpoch ~/ 60000;
  final all = bookings.toList();
  final booked = {for (final booking in all) minute(booking.start)};
  final live = {
    for (final booking in all)
      if (!booking.deleted) minute(booking.start),
  };
  final outcomes = <String, SembleOutcome>{};
  final cancelledAt = <String, DateTime?>{};
  final visits = <AgendaEntry>[];
  for (final (index, booking) in all.indexed) {
    if (booking.deleted && live.contains(minute(booking.start))) continue;
    final id =
        '$sembleBookingPrefix${booking.start.millisecondsSinceEpoch}#$index';
    outcomes[id] = booking.outcome;
    cancelledAt[id] = booking.cancelledAt;
    visits.add(
      AgendaEntry(
        instanceId: id,
        calendarIds: const ['semble'],
        title: booking.appointmentTitle ?? '',
        start: booking.start,
        end: booking.end ?? booking.start,
        allDay: false,
      ),
    );
  }
  final others = [
    for (final entry in calendarEntries)
      if (!entry.calendarIds.any(sembleCalendarIds.contains) &&
          !booked.contains(minute(entry.start)))
        entry,
  ];
  final result = estimatePrivateEarnings(
    [...others, ...visits],
    now,
    outcome: (entry) => outcomes[entry.instanceId] ?? SembleOutcome.unknown,
    sembleEntry: (entry) => outcomes.containsKey(entry.instanceId),
    cancelledAt: (entry) => cancelledAt[entry.instanceId],
  );
  final month = visits
      .where(
        (visit) =>
            !visit.start.isBefore(DateTime(now.year, now.month)) &&
            visit.start.isBefore(DateTime(now.year, now.month + 1)),
      )
      .length;
  return result.withSembleVisits(month);
}
