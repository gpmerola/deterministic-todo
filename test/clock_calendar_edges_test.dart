// Calendar edges with a pinned clock: daylight saving changes of March and
// October (and the other hemispheres' ones), and 29 February.
//
// The properties hold in every device time zone. CI runs the whole suite
// again with TZ=Europe/London, America/New_York and Australia/Sydney, so
// each list of transition days below is exercised where it really is a
// 23-hour or a 25-hour day.
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/quick_add_parser.dart';
import 'package:deterministic_todo/domain/recurrence.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/domain/task_planning.dart';
import 'package:deterministic_todo/services/civil_day_clock.dart';
import 'package:flutter_test/flutter_test.dart';

/// Days on which some zone changes its offset in 2026.
const _transitionDays = [
  CivilDate(2026, 3, 29), // Europe: clocks forward.
  CivilDate(2026, 10, 25), // Europe: clocks back.
  CivilDate(2026, 3, 8), // North America: forward.
  CivilDate(2026, 11, 1), // North America: back.
  CivilDate(2026, 4, 5), // Australia: back.
  CivilDate(2026, 10, 4), // Australia: forward.
];

/// The civil day after [date], computed without any local time.
CivilDate _next(CivilDate date) =>
    CivilDate.fromDateTime(DateTime.utc(date.year, date.month, date.day + 1));

void main() {
  test('March DST keeps last Sunday and exclusive civil end', () {
    const feb = CivilDate(2027, 2, 28);
    const rule = RecurrenceRule(
      type: RecurrenceType.calendar,
      unit: RecurrenceUnit.monthLastWeekday,
    );
    expect(nextOccurrence(feb, feb, rule).toString(), '2027-03-28');
    final draft = const QuickAddParser().parse(
      'Prova ogni ultima domenica',
      now: DateTime(2027, 3),
    );
    expect(draft.showDate.toString(), '2027-03-28');
    expect(draft.recurrence, rule.encode());
    final event = AgendaEntry(
      instanceId: '1',
      calendarIds: const [],
      title: 'Test',
      start: DateTime(2027, 3, 26),
      end: DateTime(2027, 3, 29),
      allDay: true,
    );
    expect(event.lastCivilDay.toString(), '2027-03-28');
  });

  tearDown(AppClock.reset);

  test('AppClock can be pinned and restored', () {
    final pinned = DateTime(2028, 2, 29, 23, 59, 59);
    AppClock.source = () => pinned;
    expect(AppClock.now(), pinned);
    expect(AppClock.nowUtc(), pinned.toUtc());
    expect(AppClock.nowUtc().isUtc, isTrue);
    AppClock.reset();
    final before = DateTime.now();
    final read = AppClock.now();
    expect(read.isBefore(before), isFalse);
    expect(read.difference(before).inSeconds, lessThan(5));
  });

  group('cambio dell\'ora', () {
    test('i giorni civili non si saltano e non si ripetono', () {
      for (final change in _transitionDays) {
        var day = change.addDays(-3);
        var expected = CivilDate.fromDateTime(
          DateTime.utc(change.year, change.month, change.day - 3),
        );
        for (var i = 0; i < 7; i++) {
          expect(day, expected, reason: 'around $change');
          expect(CivilDate.fromDateTime(day.asLocalDate), day);
          expect(day.addDays(1).addDays(-1), day);
          day = day.addDays(1);
          expected = _next(expected);
        }
      }
    });

    test('«oggi» e «domani» seguono il giorno civile a ogni ora', () {
      for (final change in _transitionDays) {
        for (final day in [change.addDays(-1), change, change.addDays(1)]) {
          // 00:30, 01:30, 02:30 and 03:30 include the missing and the
          // repeated hour; 23:30 is the last half hour of the day.
          for (final (hour, minute) in [(0, 30), (1, 30), (3, 30), (23, 30)]) {
            final now = DateTime(day.year, day.month, day.day, hour, minute);
            AppClock.source = () => now;
            expect(
              parsePlannedQuickTask('Prova').showDate,
              day,
              reason: 'oggi alle $hour:$minute del $day',
            );
            expect(
              const QuickAddParser().parse('Prova domani').showDate,
              _next(day),
              reason: 'domani alle $hour:$minute del $day',
            );
            expect(plannedEditorDate('non una data'), day);
          }
        }
      }
    });

    test('le ricorrenze attraversano il cambio senza scivolare', () {
      const daily = RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      );
      const weekly = RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.week,
      );
      for (final change in _transitionDays) {
        final anchor = change.addDays(-2);
        final days = calendarOccurrences(
          anchor: anchor,
          through: change.addDays(2),
          rule: daily,
        );
        expect(days, hasLength(5));
        expect(days.toSet(), hasLength(5));
        expect(days[2], change);
        final weeks = calendarOccurrences(
          anchor: change.addDays(-7),
          through: change.addDays(7),
          rule: weekly,
        );
        expect(weeks, [change.addDays(-7), change, change.addDays(7)]);
        expect(
          weeks.map((day) => day.asLocalDate.weekday).toSet(),
          hasLength(1),
          reason: 'same weekday across $change',
        );
      }
    });

    testWidgets(
      'la mezzanotte dopo un giorno di 23 o 25 ore scatta una volta',
      (tester) async {
        for (final change in _transitionDays) {
          // 22:00 of the transition day: the next midnight is 2 hours away
          // whatever the length of the day was.
          var now = DateTime(change.year, change.month, change.day, 22);
          final clock = CivilDayClock(now: () => now);
          var notifications = 0;
          clock.addListener(() => notifications++);
          expect(clock.today, change);

          final midnight = DateTime(change.year, change.month, change.day + 1);
          final wait = midnight.difference(now);
          expect(wait, const Duration(hours: 2), reason: 'evening of $change');
          now = now.add(wait - const Duration(seconds: 1));
          await tester.pump(wait - const Duration(seconds: 1));
          expect(notifications, 0);
          now = now.add(const Duration(seconds: 3));
          await tester.pump(const Duration(seconds: 3));
          expect(clock.today, _next(change));
          expect(notifications, 1);
          clock.dispose();

          // Started just after the previous midnight: the timer covers the
          // real length of the day (23, 24 or 25 hours), not a fixed 24.
          now = DateTime(change.year, change.month, change.day, 0, 0, 5);
          final whole = CivilDayClock(now: () => now);
          var changes = 0;
          whole.addListener(() => changes++);
          final length = midnight.difference(now);
          expect(length.inHours, inInclusiveRange(22, 24));
          now = now.add(length - const Duration(seconds: 1));
          await tester.pump(length - const Duration(seconds: 1));
          expect(changes, 0, reason: 'not before midnight of $change');
          expect(whole.today, change);
          now = now.add(const Duration(seconds: 3));
          await tester.pump(const Duration(seconds: 3));
          expect(changes, 1, reason: 'once after $change');
          expect(whole.today, _next(change));
          whole.dispose();
        }
      },
    );
  });

  group('29 febbraio', () {
    test('oggi, domani e ieri intorno al giorno bisestile', () {
      AppClock.source = () => DateTime(2028, 2, 28, 23, 59);
      expect(
        const QuickAddParser().parse('Prova domani').showDate,
        const CivilDate(2028, 2, 29),
      );
      AppClock.source = () => DateTime(2028, 2, 29, 12);
      expect(
        parsePlannedQuickTask('Prova').showDate,
        const CivilDate(2028, 2, 29),
      );
      expect(
        const QuickAddParser().parse('Prova domani').showDate,
        const CivilDate(2028, 3, 1),
      );
      // Not a leap year: 28 February is followed by 1 March.
      AppClock.source = () => DateTime(2027, 2, 28, 12);
      expect(
        const QuickAddParser().parse('Prova domani').showDate,
        const CivilDate(2027, 3, 1),
      );
      expect(
        const CivilDate(2028, 3, 1).addDays(-1),
        const CivilDate(2028, 2, 29),
      );
      expect(
        const CivilDate(2027, 3, 1).addDays(-1),
        const CivilDate(2027, 2, 28),
      );
      // 2100 is not a leap year, 2000 was.
      expect(
        const CivilDate(2100, 2, 28).addDays(1),
        const CivilDate(2100, 3, 1),
      );
      expect(
        const CivilDate(2000, 2, 28).addDays(1),
        const CivilDate(2000, 2, 29),
      );
    });

    test('una ricorrenza annuale del 29 febbraio torna sul 29', () {
      const yearly = RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.year,
      );
      expect(
        calendarOccurrences(
          anchor: const CivilDate(2028, 2, 29),
          through: const CivilDate(2032, 12, 31),
          rule: yearly,
        ),
        const [
          CivilDate(2028, 2, 29),
          CivilDate(2029, 2, 28),
          CivilDate(2030, 2, 28),
          CivilDate(2031, 2, 28),
          CivilDate(2032, 2, 29),
        ],
      );
    });

    test('una ricorrenza mensile del 31 e del 29 non si sposta', () {
      const monthly = RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.month,
      );
      expect(
        calendarOccurrences(
          anchor: const CivilDate(2028, 1, 31),
          through: const CivilDate(2028, 4, 30),
          rule: monthly,
        ),
        const [
          CivilDate(2028, 1, 31),
          CivilDate(2028, 2, 29),
          CivilDate(2028, 3, 31),
          CivilDate(2028, 4, 30),
        ],
      );
      expect(
        calendarOccurrences(
          anchor: const CivilDate(2027, 1, 29),
          through: const CivilDate(2027, 3, 31),
          rule: monthly,
        ),
        const [
          CivilDate(2027, 1, 29),
          CivilDate(2027, 2, 28),
          CivilDate(2027, 3, 29),
        ],
      );
    });
  });
}
