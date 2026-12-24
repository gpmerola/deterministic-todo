/// [proposed]: suggested by the assistant, not yet accepted by the user.
enum TaskStatus { inbox, available, scheduled, waiting, completed, proposed }

enum RecurrenceType { calendar, afterCompletion }

enum RecurrenceUnit {
  day,
  weekday,
  week,
  month,
  monthEnd,
  monthWeekday,
  monthLastWeekday,
  year,
}

/// Exact calendar recurrence labelled «ogni giorno», excluding completion-based
/// and weekday rules. Shared by automatic rescheduling and Today presentation.
const everyDayRecurrence = 'calendar:day:1';

class RecurrenceRule {
  const RecurrenceRule({
    required this.type,
    required this.unit,
    this.interval = 1,
  }) : assert(interval > 0);

  final RecurrenceType type;
  final RecurrenceUnit unit;
  final int interval;

  String encode() => '${type.name}:${unit.name}:$interval';

  /// Null for a missing rule and for one this build does not know: a newer
  /// client on the same server may write values added after this release.
  static RecurrenceRule? decode(String? value) {
    if (value == null) return null;
    final parts = value.split(':');
    if (parts.length != 3) return null;
    final type = RecurrenceType.values.asNameMap()[parts[0]];
    final unit = RecurrenceUnit.values.asNameMap()[parts[1]];
    final interval = int.tryParse(parts[2]);
    if (type == null || unit == null || interval == null || interval < 1) {
      return null;
    }
    return RecurrenceRule(type: type, unit: unit, interval: interval);
  }

  /// The day of the month, weekday or day of the year comes from the first
  /// date of the series; the other units only count from the current one.
  bool get usesAnchor =>
      type == RecurrenceType.calendar &&
      const {
        RecurrenceUnit.month,
        RecurrenceUnit.monthWeekday,
        RecurrenceUnit.monthLastWeekday,
        RecurrenceUnit.year,
      }.contains(unit);
}

/// A rule written by a newer version of the app: completing the task here
/// would end its series, so the change is refused instead.
final class UnknownRecurrenceException implements Exception {
  const UnknownRecurrenceException();
  @override
  String toString() =>
      'Questa ricorrenza richiede una versione più recente dell’app.';
}

String recurrenceSmartLabel(String? encoded, String? showDate) {
  final rule = RecurrenceRule.decode(encoded);
  if (rule == null) return 'ricorrenza';
  CivilDate? anchor;
  if (showDate != null && showDate.isNotEmpty) {
    try {
      anchor = CivilDate.parse(showDate);
    } on FormatException {
      anchor = null;
    }
  }
  final interval = rule.interval;
  final unit = switch (rule.unit) {
    RecurrenceUnit.day => interval == 1 ? 'giorno' : '$interval giorni',
    RecurrenceUnit.weekday => 'giorno feriale',
    RecurrenceUnit.week =>
      interval == 1
          ? anchor == null
                ? 'settimana'
                : italianWeekday(anchor.asLocalDate.weekday)
          : '$interval settimane${anchor == null ? '' : ' · ${italianWeekday(anchor.asLocalDate.weekday)}'}',
    RecurrenceUnit.month =>
      interval == 1
          ? anchor == null
                ? 'mese'
                : '${anchor.day} del mese'
          : '$interval mesi${anchor == null ? '' : ' · giorno ${anchor.day}'}',
    RecurrenceUnit.monthEnd => 'ultimo giorno del mese',
    RecurrenceUnit.monthWeekday =>
      anchor == null
          ? 'mese'
          : '${_ordinalName(((anchor.day - 1) ~/ 7) + 1)} ${italianWeekday(anchor.asLocalDate.weekday)} del mese',
    RecurrenceUnit.monthLastWeekday =>
      anchor == null
          ? 'ultimo giorno feriale del mese'
          : 'ultimo ${italianWeekday(anchor.asLocalDate.weekday)} del mese',
    RecurrenceUnit.year =>
      anchor == null ? 'anno' : '${anchor.day} ${italianMonth(anchor.month)}',
  };
  return rule.type == RecurrenceType.afterCompletion
      ? 'ogni $unit dopo il completamento'
      : 'ogni $unit';
}

/// Italian name of an ISO [weekday] (1 = lunedì).
String italianWeekday(int weekday) => const [
  'lunedì',
  'martedì',
  'mercoledì',
  'giovedì',
  'venerdì',
  'sabato',
  'domenica',
][weekday - 1];

/// Italian name of [month] (1 = gennaio).
String italianMonth(int month) => const [
  'gennaio',
  'febbraio',
  'marzo',
  'aprile',
  'maggio',
  'giugno',
  'luglio',
  'agosto',
  'settembre',
  'ottobre',
  'novembre',
  'dicembre',
][month - 1];

String _ordinalName(int ordinal) => const [
  'primo',
  'secondo',
  'terzo',
  'quarto',
  'quinto',
][ordinal.clamp(1, 5) - 1];

class CivilDate implements Comparable<CivilDate> {
  const CivilDate(this.year, this.month, this.day);

  factory CivilDate.fromDateTime(DateTime value) =>
      CivilDate(value.year, value.month, value.day);

  factory CivilDate.parse(String value) {
    final parts = value.split('-');
    if (parts.length != 3) throw const FormatException('Data non valida');
    return CivilDate(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  static CivilDate lastWeekday(int year, int month, int weekday) {
    final last = DateTime.utc(year, month + 1, 0);
    return CivilDate(year, month, last.day - (last.weekday - weekday) % 7);
  }

  final int year;
  final int month;
  final int day;

  /// Civil days from this date to [other]. Counted in UTC: local midnights
  /// are 23 or 25 hours apart when the clock changes.
  int daysUntil(CivilDate other) => DateTime.utc(
    other.year,
    other.month,
    other.day,
  ).difference(DateTime.utc(year, month, day)).inDays;

  DateTime get asLocalDate => DateTime(year, month, day);

  CivilDate addDays(int days) =>
      CivilDate.fromDateTime(DateTime(year, month, day + days));

  CivilDate addMonths(int months, {int? anchorDay}) {
    final index = year * 12 + month - 1 + months;
    final targetYear = index ~/ 12;
    final targetMonth = index % 12 + 1;
    final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
    final desired = anchorDay ?? day;
    return CivilDate(targetYear, targetMonth, desired.clamp(1, lastDay));
  }

  @override
  int compareTo(CivilDate other) => toString().compareTo(other.toString());

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) =>
      other is CivilDate && toString() == other.toString();

  @override
  int get hashCode => Object.hash(year, month, day);
}

CivilDate nextOccurrence(
  CivilDate anchor,
  CivilDate current,
  RecurrenceRule rule,
) {
  return switch (rule.unit) {
    RecurrenceUnit.day => current.addDays(rule.interval),
    RecurrenceUnit.weekday => _nextWeekday(current, rule.interval),
    RecurrenceUnit.week => current.addDays(7 * rule.interval),
    RecurrenceUnit.month => current.addMonths(
      rule.interval,
      anchorDay: anchor.day,
    ),
    RecurrenceUnit.monthWeekday => _nextMonthlyWeekday(
      anchor,
      current,
      rule.interval,
    ),
    RecurrenceUnit.monthEnd => _nextMonthEnd(current, rule.interval),
    RecurrenceUnit.monthLastWeekday => _nextMonthlyLastWeekday(
      anchor,
      current,
      rule.interval,
    ),
    RecurrenceUnit.year => current.addMonths(
      12 * rule.interval,
      anchorDay: anchor.day,
    ),
  };
}

CivilDate _nextWeekday(CivilDate current, int interval) {
  var result = current;
  var remaining = interval;
  while (remaining > 0) {
    result = result.addDays(1);
    if (result.asLocalDate.weekday <= DateTime.friday) remaining--;
  }
  return result;
}

CivilDate _nextMonthEnd(CivilDate current, int interval) {
  final month = CivilDate(current.year, current.month, 1).addMonths(interval);
  return CivilDate(
    month.year,
    month.month,
    DateTime(month.year, month.month + 1, 0).day,
  );
}

CivilDate _nextMonthlyLastWeekday(
  CivilDate anchor,
  CivilDate current,
  int interval,
) {
  final month = CivilDate(current.year, current.month, 1).addMonths(interval);
  final weekday = anchor.asLocalDate.weekday;
  return CivilDate.lastWeekday(month.year, month.month, weekday);
}

CivilDate _nextMonthlyWeekday(
  CivilDate anchor,
  CivilDate current,
  int interval,
) {
  final target = current.addMonths(interval);
  final ordinal = ((anchor.day - 1) ~/ 7) + 1;
  final weekday = anchor.asLocalDate.weekday;
  final first = DateTime(target.year, target.month);
  var day = 1 + (weekday - first.weekday) % 7 + (ordinal - 1) * 7;
  final lastDay = DateTime(target.year, target.month + 1, 0).day;
  if (day > lastDay) day -= 7;
  return CivilDate(target.year, target.month, day);
}

class LogicalVersion implements Comparable<LogicalVersion> {
  const LogicalVersion(this.counter, this.deviceId);

  final int counter;
  final String deviceId;

  @override
  int compareTo(LogicalVersion other) {
    final byCounter = counter.compareTo(other.counter);
    return byCounter != 0 ? byCounter : deviceId.compareTo(other.deviceId);
  }
}

int nextLogicalCounter(int localCounter, int observedRemoteCounter) =>
    (localCounter > observedRemoteCounter
        ? localCounter
        : observedRemoteCounter) +
    1;
