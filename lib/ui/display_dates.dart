import 'package:intl/intl.dart';

import '../domain/clock.dart';
import '../domain/task.dart';

/// One place for the Italian date labels of the interface (build 380).
///
/// The year appears only when it differs from the current one, near days
/// read as words ("Oggi", "Domani", "Ieri", "giovedì") and the rest as
/// short dates. Pure functions: [today] defaults to [AppClock].

CivilDate _today(CivilDate? today) =>
    today ?? CivilDate.fromDateTime(AppClock.now());

/// Whole days from [from] to [to], independent of daylight saving time.
int civilDaysBetween(CivilDate from, CivilDate to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// `pattern`, with " yyyy" appended when [date] is not in [today]'s year.
String formatCivil(
  CivilDate date,
  String pattern, {
  CivilDate? today,
  String yearSuffix = ' yyyy',
}) => DateFormat(
  date.year == _today(today).year ? pattern : '$pattern$yearSuffix',
  'it',
).format(date.asLocalDate);

/// Same as [formatCivil] for an instant shown in local time.
String formatInstant(
  DateTime value,
  String pattern, {
  CivilDate? today,
  String yearSuffix = ' yyyy',
}) => DateFormat(
  value.year == _today(today).year ? pattern : '$pattern$yearSuffix',
  'it',
).format(value);

String _capitalized(String value) =>
    value.isEmpty ? value : value[0].toUpperCase() + value.substring(1);

/// "Oggi", "Domani", "Ieri", a weekday within the coming week ("Giovedì"),
/// otherwise "Sab 12 dic" (with the year only when it differs).
String relativeDayLabel(CivilDate date, {CivilDate? today}) {
  final now = _today(today);
  final days = civilDaysBetween(now, date);
  if (days == 0) return 'Oggi';
  if (days == 1) return 'Domani';
  if (days == -1) return 'Ieri';
  if (days > 1 && days < 7) {
    return _capitalized(DateFormat('EEEE', 'it').format(date.asLocalDate));
  }
  return _capitalized(formatCivil(date, 'EEE d MMM', today: now));
}

/// "Sabato 12 dicembre", with the year only when it differs from today's.
String longDayLabel(CivilDate date, {CivilDate? today}) =>
    _capitalized(formatCivil(date, 'EEEE d MMMM', today: today));

/// "12 dic", with the year only when it differs from today's.
String shortDayLabel(CivilDate date, {CivilDate? today}) =>
    formatCivil(date, 'd MMM', today: today);

/// "Ieri", "3 giorni fa" up to a week, then "dal 27 nov": how long an open
/// task has been waiting. Null for today or a future day.
String? overdueDayLabel(CivilDate date, {CivilDate? today}) {
  final now = _today(today);
  final days = civilDaysBetween(date, now);
  if (days <= 0) return null;
  if (days == 1) return 'Ieri';
  if (days <= 7) return '$days giorni fa';
  return 'dal ${shortDayLabel(date, today: now)}';
}

/// "Dicembre", or "Dicembre 2027" outside the current year.
String monthLabel(CivilDate anchor, {CivilDate? today}) =>
    _capitalized(formatCivil(anchor, 'MMMM', today: today));

/// [monthLabel], or both months when a period crosses them: "Dic / Gen"
/// (build 426). The year only when neither month is in the current one.
String periodLabel(CivilDate first, CivilDate last, {CivilDate? today}) {
  if (first.year == last.year && first.month == last.month) {
    return monthLabel(last, today: today);
  }
  final year = _today(today).year;
  final start = DateFormat('MMM', 'it').format(first.asLocalDate);
  final end = DateFormat(
    first.year == year || last.year == year ? 'MMM' : 'MMM yyyy',
    'it',
  ).format(last.asLocalDate);
  return '${_capitalized(start)} / ${_capitalized(end)}';
}

/// "14:05": a clock time in local time. Digits only, so no locale data is
/// needed (it also works before `initializeDateFormatting`).
String clockLabel(DateTime value) => DateFormat('HH:mm').format(value);

/// "14:05:09", for retries a few seconds away.
String clockSecondsLabel(DateTime value) =>
    DateFormat('HH:mm:ss').format(value);

/// "12 dic, 14:05" for a past moment such as a backup or a check; the year
/// appears only when it differs from today's ("12 dic 2025, 14:05").
String momentLabel(DateTime value, {CivilDate? today}) {
  final local = value.toLocal();
  return '${formatInstant(local, 'd MMM', today: today, yearSuffix: ' y')}, '
      '${clockLabel(local)}';
}

/// "sab 12 dic" for a local instant, with the year only when it differs.
String dayOfLabel(DateTime value, {CivilDate? today}) =>
    formatInstant(value, 'EEE d MMM', today: today, yearSuffix: ' y');

/// "sabato 12 dicembre" for a local instant, year only when it differs.
String longDayOfLabel(DateTime value, {CivilDate? today}) =>
    formatInstant(value, 'EEEE d MMMM', today: today, yearSuffix: ' y');

/// "12 dic, 14:05:09": like [momentLabel] with seconds, for diagnostics.
String momentSecondsLabel(DateTime value, {CivilDate? today}) {
  final local = value.toLocal();
  return '${formatInstant(local, 'd MMM', today: today, yearSuffix: ' y')}, '
      '${clockSecondsLabel(local)}';
}

/// "sab 12 dic, 14:05" (year only when it differs).
String dayMomentLabel(DateTime value, {CivilDate? today}) {
  final local = value.toLocal();
  return '${dayOfLabel(local, today: today)}, ${clockLabel(local)}';
}

/// "sabato 12 dicembre, 14:05" (year only when it differs): backup copies.
String longMomentLabel(DateTime value, {CivilDate? today}) {
  final local = value.toLocal();
  return '${longDayOfLabel(local, today: today)}, ${clockLabel(local)}';
}
