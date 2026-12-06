import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/features/semble/domain/semble_availability.dart';
import 'package:deterministic_todo/features/semble/domain/semble_replace.dart';
import 'package:flutter_test/flutter_test.dart';

// Synthetic rules only; no real Semble data.
const day = CivilDate(2026, 12, 4);

SembleRule rule(
  String id,
  int from,
  int to, {
  bool unavailability = true,
  CivilDate start = day,
  CivilDate? end,
  SembleRecurrence? recurrence,
}) => SembleRule(
  id: id,
  unavailability: unavailability,
  startDate: start,
  endDate: end,
  startMinute: from * 60,
  endMinute: to * 60,
  recurrence: recurrence,
);

void main() {
  const window = (date: day, startTime: '09:00', endTime: '17:00');

  test('a whole-day unavailability is removed by the availability', () {
    final plan = planAvailabilityOver([rule('u1', 0, 24)], window);
    expect(plan.remove.map((r) => r.id), ['u1']);
    // Outside the new window the day stays closed as before.
    expect(plan.recreate, [
      (date: day, startTime: '00:00', endTime: '09:00'),
      (date: day, startTime: '17:00', endTime: '24:00'),
    ]);
    expect(plan.kept, 0);
  });

  test('an unavailability inside the window goes, nothing is recreated', () {
    final plan = planAvailabilityOver([rule('u1', 10, 12)], window);
    expect(plan.remove.single.id, 'u1');
    expect(plan.recreate, isEmpty);
  });

  test('other days, other hours and availabilities are untouched', () {
    final plan = planAvailabilityOver([
      rule('other-day', 9, 17, start: const CivilDate(2026, 12, 5)),
      rule('evening', 17, 20),
      rule('open', 9, 17, unavailability: false),
    ], window);
    expect(plan.remove, isEmpty);
    expect(plan.kept, 0);
  });

  test('recurring and multi-day blocks are kept and counted', () {
    final plan = planAvailabilityOver([
      rule(
        'weekly',
        9,
        13,
        start: const CivilDate(2026, 11, 6),
        recurrence: const SembleRecurrence(frequency: SembleFrequency.weekly),
      ),
      rule(
        'holiday',
        0,
        24,
        start: const CivilDate(2026, 12, 1),
        end: const CivilDate(2026, 12, 10),
      ),
    ], window);
    expect(plan.remove, isEmpty);
    expect(plan.kept, 2);
  });
}
