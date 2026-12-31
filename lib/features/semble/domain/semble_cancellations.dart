import 'semble_time.dart';

/// Late cancellations of Semble visits (build 428). The clinic's Terms ask
/// for 24 hours' notice, or by 14:00 on Friday for a Monday visit; after
/// that the patient normally owes the full fee.

/// A Semble visit seen in the phone calendar: opaque id and times only.
typedef SembleSeenVisit = ({String id, DateTime start, DateTime end});

/// A visit that left the calendar after its deadline. [certain] is false
/// when it may have been cancelled just before it: the calendar tells only
/// that it was still there at the previous read.
typedef SembleLateCancellation = ({SembleSeenVisit visit, bool certain});

/// How old the phone's copy can be: the import script runs every 30
/// minutes, then the phone syncs.
const sembleCopyLag = Duration(minutes: 45);

/// A visit is reported up to this long after its start: one cancelled at
/// the last minute leaves the calendar when it has already begun.
const sembleCancellationGrace = Duration(hours: 3);

/// More visits gone at once than this is a calendar problem, not
/// cancellations (the import script has the same limit).
const sembleMaxCancelledTogether = 5;

/// Last moment to cancel a visit without a fee, in the clinic's wall clock.
DateTime sembleCancellationDeadline(DateTime start) {
  final london = londonDigitsOf(start);
  final digits = london.weekday == DateTime.monday
      ? DateTime.utc(london.year, london.month, london.day - 3, 14)
      : DateTime.utc(
          london.year,
          london.month,
          london.day - 1,
          london.hour,
          london.minute,
        );
  return londonWallClock(digits);
}

/// Visits [seen] at [seenAt] and no longer [present] at [now], past their
/// deadline. A visit moved to another time keeps its id; one whose minute
/// holds another visit was recreated or replaced: neither is reported.
/// Null when so many are gone that the calendar itself is suspect.
List<SembleLateCancellation>? sembleLateCancellations({
  required List<SembleSeenVisit> seen,
  required DateTime seenAt,
  required List<SembleSeenVisit> present,
  required DateTime now,
}) {
  final ids = {for (final visit in present) visit.id};
  final starts = {
    for (final visit in present) visit.start.millisecondsSinceEpoch,
  };
  final oldest = now.subtract(sembleCancellationGrace);
  final expected = [
    for (final visit in seen)
      if (visit.start.isAfter(oldest)) visit,
  ];
  final gone = [
    for (final visit in expected)
      if (!ids.contains(visit.id) &&
          !starts.contains(visit.start.millisecondsSinceEpoch))
        visit,
  ];
  if (gone.length > sembleMaxCancelledTogether ||
      (gone.length > 1 && gone.length == expected.length && present.isEmpty)) {
    return null;
  }
  return [
    for (final visit in gone)
      if (sembleCancellationDeadline(visit.start) case final deadline
          when now.isAfter(deadline))
        (
          visit: visit,
          certain: !seenAt.subtract(sembleCopyLag).isBefore(deadline),
        ),
  ];
}
