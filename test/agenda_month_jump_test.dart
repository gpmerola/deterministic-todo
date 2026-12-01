import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/views/agenda_month_jump.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Monday 30 November 2026 is page 100 of every view below.
  const base = CivilDate(2026, 11, 30);
  CivilDate firstOf(int page, int days) => base.addDays((page - 100) * days);

  int jump(int page, int days, int delta) => monthJumpPage(
    currentPage: page,
    origin: 100,
    base: base,
    pageDays: days,
    delta: delta,
    pageCount: 1000,
  );

  test('a week moves to the week of the 1st, a month at a time', () {
    // 30 Nov - 6 Dec holds 1 December.
    expect(firstOf(jump(100, 7, 1), 7), const CivilDate(2026, 12, 28));
    expect(firstOf(jump(100, 7, -1), 7), const CivilDate(2026, 10, 26));
    // From the week of 1 January 2027 (28 Dec - 3 Jan) on to February,
    // and back to December: no press stalls on the same week.
    expect(firstOf(jump(104, 7, 1), 7), const CivilDate(2027, 2, 1));
    expect(firstOf(jump(104, 7, -1), 7), const CivilDate(2026, 11, 30));
    // Mid-month week: next is the week of the 1st of the next month.
    expect(firstOf(jump(102, 7, 1), 7), const CivilDate(2026, 12, 28));
  });

  test('four weeks land on the grid that shows the month', () {
    // 30 Nov - 27 Dec: December. Next: January 2027.
    final next = firstOf(jump(100, 28, 1), 28);
    expect(next, const CivilDate(2026, 12, 28));
    final back = firstOf(jump(100, 28, -1), 28);
    expect(back, const CivilDate(2026, 11, 2));
    // Repeated presses keep moving forward, never stalling on a page.
    var page = 100;
    final months = <int>[];
    for (var i = 0; i < 12; i++) {
      page = jump(page, 28, 1);
      final first = firstOf(page, 28);
      months.add(first.addDays(14).month);
    }
    expect(months, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
  });

  test('three days and two weeks open on the 1st of the month', () {
    final three = firstOf(jump(100, 3, 1), 3);
    final threeLast = three.addDays(2);
    expect(
      !three.asLocalDate.isAfter(DateTime(2027)) &&
          !threeLast.asLocalDate.isBefore(DateTime(2027)),
      isTrue,
      reason: '$three',
    );
    final two = firstOf(jump(100, 14, 1), 14);
    expect(two.addDays(7).month, 1, reason: '$two');
  });

  test('stays inside the pages that exist', () {
    expect(jump(0, 28, -1), 0);
    expect(jump(999, 28, 1), 999);
  });
}
