import 'semble_availability.dart';
import 'semble_time.dart';

/// What adding an availability over earlier unavailability does (build 355):
/// a one-day unavailability that overlaps the new availability is removed,
/// and the parts of it outside the new window are created again, so only
/// the chosen hours open up. Recurring or multi-day blocks (holidays, a
/// weekly admin slot) are never removed from here: they are counted in
/// [kept] so the user can be told.
typedef SembleReplacePlan = ({
  List<SembleRule> remove,
  List<SembleBlock> recreate,
  int kept,
});

SembleReplacePlan planAvailabilityOver(
  List<SembleRule> rules,
  SembleBlock block,
) {
  final from = sembleMinutes(block.startTime);
  final to = sembleMinutes(block.endTime);
  final remove = <SembleRule>[];
  final recreate = <SembleBlock>[];
  var kept = 0;
  for (final rule in rules) {
    if (!rule.unavailability || !rule.appliesOn(block.date)) continue;
    if (rule.endMinute <= from || rule.startMinute >= to) continue;
    final oneDay =
        rule.recurrence == null &&
        rule.startDate == block.date &&
        (rule.endDate == null || rule.endDate == block.date);
    if (!oneDay) {
      kept++;
      continue;
    }
    remove.add(rule);
    if (rule.startMinute < from) {
      recreate.add((
        date: block.date,
        startTime: sembleTime(rule.startMinute),
        endTime: block.startTime,
      ));
    }
    if (rule.endMinute > to) {
      recreate.add((
        date: block.date,
        startTime: block.endTime,
        endTime: sembleTime(rule.endMinute),
      ));
    }
  }
  return (remove: remove, recreate: recreate, kept: kept);
}

/// "14:30" or "24:00" to minutes from midnight.
int sembleMinutes(String time) {
  final [hour, minute] = time.split(':').map(int.parse).toList();
  return hour * 60 + minute;
}

String sembleTime(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';
