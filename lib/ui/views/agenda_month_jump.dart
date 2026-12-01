import '../../domain/task.dart';

/// Month-by-month navigation (build 354) over the Calendar's fixed pages.
///
/// Every view pages through fixed periods of [pageDays] days starting at
/// [base] (page [origin]). A week or three days open on the page holding
/// the 1st of the month [delta] months away. A grid of 2 or 4 weeks counts
/// as the month with most days on it, and lands on the grid that shows most
/// of the target month.
int monthJumpPage({
  required int currentPage,
  required int origin,
  required CivilDate base,
  required int pageDays,
  required int delta,
  required int pageCount,
}) {
  CivilDate firstOf(int page) => base.addDays((page - origin) * pageDays);
  int pageOf(CivilDate day) =>
      origin + (_daysBetween(base, day) / pageDays).floor();

  final first = firstOf(currentPage);
  final (int, int) shown;
  if (pageDays <= 7) {
    // A week or three days belong to the month of their last day: the page
    // holding a 1st is where a jump lands, so it counts as that month.
    final last = first.addDays(pageDays - 1);
    shown = (last.year, last.month);
  } else {
    final counts = <(int, int), int>{};
    for (var i = 0; i < pageDays; i++) {
      final day = first.addDays(i);
      counts.update((day.year, day.month), (n) => n + 1, ifAbsent: () => 1);
    }
    var best = counts.keys.first;
    for (final MapEntry(:key, :value) in counts.entries) {
      if (value >= counts[best]!) best = key;
    }
    shown = best;
  }
  final targetMonth = DateTime.utc(shown.$1, shown.$2 + delta);
  final target = CivilDate(targetMonth.year, targetMonth.month, 1);

  var page = pageOf(target);
  // A grid whose 1st falls in its last part shows mostly the month
  // before: take the next one.
  if (pageDays > 7 && _daysIn(target, firstOf(page), pageDays) * 2 < pageDays) {
    page++;
  }
  return page.clamp(0, pageCount - 1);
}

int _daysBetween(CivilDate a, CivilDate b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

int _daysIn(CivilDate month, CivilDate first, int pageDays) {
  var n = 0;
  for (var i = 0; i < pageDays; i++) {
    final day = first.addDays(i);
    if (day.year == month.year && day.month == month.month) n++;
  }
  return n;
}
