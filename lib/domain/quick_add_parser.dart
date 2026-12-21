import 'clock.dart';
import 'task.dart';

class QuickTaskDraft {
  const QuickTaskDraft({required this.title, this.showDate, this.recurrence});

  final String title;
  final CivilDate? showDate;
  final String? recurrence;
}

class QuickAddParser {
  const QuickAddParser();

  static final RegExp _recognizedSyntax = RegExp(
    r'\b(?:ogni\s+(?:(?:\d+\s+)?(?:giorno|giorni|settimana|settimane|mese|mesi|anno|anni)(?:\s+dopo\s+il\s+completamento)?|giorno\s+feriale|weekend|ultimo\s+giorno\s+del\s+mese|ultim[oa]\s+(?:lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)(?:\s+del\s+mese)?|[0-3]?\d\s+del\s+mese|(?:primo|secondo|terzo|quarto|quinto)\s+(?:lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)(?:\s+del\s+mese)?|(?:lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)|[0-3]?\d\s+(?:gennaio|febbraio|marzo|aprile|maggio|giugno|luglio|agosto|settembre|ottobre|novembre|dicembre))|stasera|questo\s+weekend|inizio\s+settimana\s+prossima|fine\s+mese|(?:tra|fra)\s+(?:\d+|un|uno|una|due|tre|quattro|cinque|sei|sette|otto|nove|dieci|quindici|venti)\s+(?:giorn[oi]|settiman[ae]|mes[ei]|ann[oi])|dopodomani|domani|oggi|(?:prossimo\s+)?(?:lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)|(?:il\s+)?[0-3]?\d[\/-][01]?\d(?:[\/-](?:\d{2}|\d{4}))?|(?:il\s+)?[0-3]?\d\s+(?:gennaio|febbraio|marzo|aprile|maggio|giugno|luglio|agosto|settembre|ottobre|novembre|dicembre)(?:\s+\d{4})?)(?=\s|$)',
    caseSensitive: false,
  );

  Iterable<RegExpMatch> recognizedSyntax(String input) =>
      _recognizedSyntax.allMatches(input);

  QuickTaskDraft parse(String input, {DateTime? now}) {
    final reference = now ?? AppClock.now();
    var title = input.trim();
    CivilDate? date;
    String? recurrence;

    const weekdayNames = <String>[
      'lunedi',
      'martedi',
      'mercoledi',
      'giovedi',
      'venerdi',
      'sabato',
      'domenica',
    ];

    final afterCompletion = RegExp(
      r'\bogni\s+(?:(\d+)\s+)?(giorno|giorni|settimana|settimane|mese|mesi|anno|anni)\s+dopo\s+il\s+completamento(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (afterCompletion != null) {
      final interval = int.parse(afterCompletion.group(1) ?? '1');
      if (interval < 1) throw const FormatException('Ricorrenza non valida');
      final word = afterCompletion.group(2)!.toLowerCase();
      final unit = word.startsWith('giorn')
          ? RecurrenceUnit.day
          : word.startsWith('settiman')
          ? RecurrenceUnit.week
          : word.startsWith('mes')
          ? RecurrenceUnit.month
          : RecurrenceUnit.year;
      recurrence = RecurrenceRule(
        type: RecurrenceType.afterCompletion,
        unit: unit,
        interval: interval,
      ).encode();
      date = CivilDate.fromDateTime(reference);
      title = _removeMatch(title, afterCompletion);
    }

    final everyWeekday = RegExp(
      r'\bogni\s+giorno\s+feriale(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (everyWeekday != null) {
      var candidate = CivilDate.fromDateTime(reference);
      while (candidate.asLocalDate.weekday > DateTime.friday) {
        candidate = candidate.addDays(1);
      }
      date = candidate;
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.weekday,
      ).encode();
      title = _removeMatch(title, everyWeekday);
    }

    final everyWeekend = RegExp(
      r'\bogni\s+weekend(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (everyWeekend != null) {
      final delta = (DateTime.saturday - reference.weekday) % 7;
      date = CivilDate.fromDateTime(reference).addDays(delta);
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.week,
      ).encode();
      title = _removeMatch(title, everyWeekend);
    }

    final everyMonthEnd = RegExp(
      r'\bogni\s+ultimo\s+giorno\s+del\s+mese(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (everyMonthEnd != null) {
      date = CivilDate(
        reference.year,
        reference.month,
        DateTime(reference.year, reference.month + 1, 0).day,
      );
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.monthEnd,
      ).encode();
      title = _removeMatch(title, everyMonthEnd);
    }

    final everyLastWeekday = RegExp(
      r'\bogni\s+ultim[oa]\s+(lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)(?:\s+del\s+mese)?(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (everyLastWeekday != null) {
      final normalized = everyLastWeekday
          .group(1)!
          .toLowerCase()
          .replaceAll('ì', 'i');
      final weekday = weekdayNames.indexOf(normalized) + 1;
      var candidate = CivilDate.lastWeekday(
        reference.year,
        reference.month,
        weekday,
      );
      if (candidate.asLocalDate.isBefore(
        DateTime(reference.year, reference.month, reference.day),
      )) {
        final next = CivilDate(reference.year, reference.month, 1).addMonths(1);
        candidate = CivilDate.lastWeekday(next.year, next.month, weekday);
      }
      date = candidate;
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.monthLastWeekday,
      ).encode();
      title = _removeMatch(title, everyLastWeekday);
    }

    // "tra 3 giorni", "fra una settimana", "tra due mesi", "fra un anno"
    // (words and digits since build 350; months and years since build 350).
    final relativeDistance = RegExp(
      r'\b(?:tra|fra)\s+(\d+|un|uno|una|due|tre|quattro|cinque|sei|sette|otto|nove|dieci|quindici|venti)\s+(giorno|giorni|settimana|settimane|mese|mesi|anno|anni)(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (relativeDistance != null) {
      final amount = _amount(relativeDistance.group(1)!.toLowerCase());
      final unit = relativeDistance.group(2)!.toLowerCase();
      final today = CivilDate.fromDateTime(reference);
      date = unit.startsWith('mes')
          ? today.addMonths(amount)
          : unit.startsWith('ann')
          ? today.addMonths(amount * 12)
          : today.addDays(amount * (unit.startsWith('settiman') ? 7 : 1));
      title = _removeMatch(title, relativeDistance);
    }

    final tonight = RegExp(
      r'\bstasera\b',
      caseSensitive: false,
    ).firstMatch(title);
    if (tonight != null) {
      date = CivilDate.fromDateTime(reference);
      title = _removeMatch(title, tonight);
    }

    final thisWeekend = RegExp(
      r'\bquesto\s+weekend(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (thisWeekend != null) {
      final delta = (DateTime.saturday - reference.weekday) % 7;
      date = CivilDate.fromDateTime(reference).addDays(delta);
      title = _removeMatch(title, thisWeekend);
    }

    final nextWeekStart = RegExp(
      r'\binizio\s+settimana\s+prossima(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (nextWeekStart != null) {
      date = CivilDate.fromDateTime(reference).addDays(8 - reference.weekday);
      title = _removeMatch(title, nextWeekStart);
    }

    final monthEnd = RegExp(
      r'\bfine\s+mese(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (monthEnd != null) {
      date = CivilDate(
        reference.year,
        reference.month,
        DateTime(reference.year, reference.month + 1, 0).day,
      );
      title = _removeMatch(title, monthEnd);
    }

    final recurringAnnualDate = RegExp(
      r'\bogni\s+([0-3]?\d)\s+(gennaio|febbraio|marzo|aprile|maggio|giugno|luglio|agosto|settembre|ottobre|novembre|dicembre)(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (recurringAnnualDate != null) {
      final day = int.parse(recurringAnnualDate.group(1)!);
      final month = _months[recurringAnnualDate.group(2)!.toLowerCase()]!;
      date = _nextAnnualDate(reference, month, day);
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.year,
      ).encode();
      title = _removeMatch(title, recurringAnnualDate);
    }

    final recurringMonthDay = RegExp(
      r'\bogni\s+([0-3]?\d)\s+del\s+mese(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (recurringMonthDay != null) {
      final day = int.parse(recurringMonthDay.group(1)!);
      if (day < 1 || day > 31) {
        throw const FormatException('Giorno mensile non valido');
      }
      var monthOffset = 0;
      CivilDate? candidate;
      while (candidate == null) {
        final month = CivilDate(
          reference.year,
          reference.month,
          1,
        ).addMonths(monthOffset++);
        final lastDay = DateTime(month.year, month.month + 1, 0).day;
        if (day > lastDay) continue;
        final value = CivilDate(month.year, month.month, day);
        if (!value.asLocalDate.isBefore(
          DateTime(reference.year, reference.month, reference.day),
        )) {
          candidate = value;
        }
      }
      date = candidate;
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.month,
      ).encode();
      title = _removeMatch(title, recurringMonthDay);
    }

    final recurringOrdinalWeekday = RegExp(
      r'\bogni\s+(primo|secondo|terzo|quarto|quinto)\s+(lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)(?:\s+del\s+mese)?(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (recurringOrdinalWeekday != null) {
      const ordinals = {
        'primo': 1,
        'secondo': 2,
        'terzo': 3,
        'quarto': 4,
        'quinto': 5,
      };
      final ordinal =
          ordinals[recurringOrdinalWeekday.group(1)!.toLowerCase()]!;
      final normalized = recurringOrdinalWeekday
          .group(2)!
          .toLowerCase()
          .replaceAll('ì', 'i');
      final weekday = weekdayNames.indexOf(normalized) + 1;
      // The day found here is the one the series repeats from: a month
      // with only four Mondays must not turn «quinto» into «quarto».
      final today = CivilDate.fromDateTime(reference);
      CivilDate? candidate;
      for (var offset = 0; candidate == null; offset++) {
        final month = CivilDate(today.year, today.month, 1).addMonths(offset);
        final value = _nthWeekday(month.year, month.month, weekday, ordinal);
        if (value != null && value.compareTo(today) >= 0) candidate = value;
      }
      date = candidate;
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.monthWeekday,
      ).encode();
      title = _removeMatch(title, recurringOrdinalWeekday);
    }

    final recurringWeekday = RegExp(
      r'\bogni\s+(lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (recurringWeekday != null) {
      final normalized = recurringWeekday
          .group(1)!
          .toLowerCase()
          .replaceAll('ì', 'i');
      final target = weekdayNames.indexOf(normalized) + 1;
      final delta = (target - reference.weekday) % 7;
      date = CivilDate.fromDateTime(reference).addDays(delta);
      recurrence = const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.week,
      ).encode();
      title = _removeMatch(title, recurringWeekday);
    }

    final recurringUnit = RegExp(
      r'\bogni\s+(?:(\d+)\s+)?(giorno|giorni|settimana|settimane|mese|mesi|anno|anni)(?=\s|$)',
      caseSensitive: false,
    ).firstMatch(title);
    if (recurringUnit != null) {
      final interval = int.parse(recurringUnit.group(1) ?? '1');
      if (interval < 1) throw const FormatException('Ricorrenza non valida');
      final unitWord = recurringUnit.group(2)!.toLowerCase();
      final unit = unitWord.startsWith('giorn')
          ? RecurrenceUnit.day
          : unitWord.startsWith('settiman')
          ? RecurrenceUnit.week
          : unitWord.startsWith('mes')
          ? RecurrenceUnit.month
          : RecurrenceUnit.year;
      recurrence = RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: unit,
        interval: interval,
      ).encode();
      date ??= CivilDate.fromDateTime(reference);
      title = _removeMatch(title, recurringUnit);
    }

    final relative = RegExp(
      r'\b(dopodomani|domani|oggi)\b',
      caseSensitive: false,
    ).firstMatch(title);
    if (relative != null) {
      final word = relative.group(1)!.toLowerCase();
      final offset = word == 'oggi' ? 0 : (word == 'domani' ? 1 : 2);
      date = CivilDate.fromDateTime(reference).addDays(offset);
      title = _removeMatch(title, relative);
    }

    if (date == null) {
      final numeric = RegExp(
        r'\b(?:il\s+)?([0-3]?\d)[\/-]([01]?\d)(?:[\/-](\d{2}|\d{4}))?\b',
        caseSensitive: false,
      ).firstMatch(title);
      if (numeric != null) {
        final day = int.parse(numeric.group(1)!);
        final month = int.parse(numeric.group(2)!);
        var year = numeric.group(3) == null
            ? reference.year
            : int.parse(numeric.group(3)!);
        if (year < 100) year += 2000;
        date = numeric.group(3) == null
            ? _nextAnnualDate(reference, month, day)
            : _validatedDate(year, month, day);
        title = _removeMatch(title, numeric);
      }
    }

    if (date == null) {
      final named = RegExp(
        r'\b(?:il\s+)?([0-3]?\d)\s+(gennaio|febbraio|marzo|aprile|maggio|giugno|luglio|agosto|settembre|ottobre|novembre|dicembre)(?:\s+(\d{4}))?(?=\s|$)',
        caseSensitive: false,
      ).firstMatch(title);
      if (named != null) {
        final day = int.parse(named.group(1)!);
        final month = _months[named.group(2)!.toLowerCase()]!;
        date = named.group(3) == null
            ? _nextAnnualDate(reference, month, day)
            : _validatedDate(int.parse(named.group(3)!), month, day);
        title = _removeMatch(title, named);
      }
    }

    if (date == null) {
      final weekday = RegExp(
        r'\b(?:prossimo\s+)?(lunedi|lunedì|martedi|martedì|mercoledi|mercoledì|giovedi|giovedì|venerdi|venerdì|sabato|domenica)(?=\s|$)',
        caseSensitive: false,
      ).firstMatch(title);
      if (weekday != null) {
        final normalized = weekday.group(1)!.toLowerCase().replaceAll('ì', 'i');
        final target = weekdayNames.indexOf(normalized) + 1;
        var delta = (target - reference.weekday) % 7;
        if (delta == 0 ||
            weekday.group(0)!.toLowerCase().startsWith('prossimo')) {
          delta += 7;
        }
        date = CivilDate.fromDateTime(reference).addDays(delta);
        title = _removeMatch(title, weekday);
      }
    }

    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) {
      throw const FormatException('Il titolo è obbligatorio');
    }
    return QuickTaskDraft(title: title, showDate: date, recurrence: recurrence);
  }

  CivilDate _validatedDate(int year, int month, int day) {
    final value = DateTime(year, month, day);
    if (value.year != year || value.month != month || value.day != day) {
      throw const FormatException('Data non valida');
    }
    return CivilDate(year, month, day);
  }

  /// The first [day] [month] from today on. 29 February waits for the next
  /// leap year, at most eight years away (2096 to 2104).
  CivilDate _nextAnnualDate(DateTime reference, int month, int day) {
    final today = CivilDate.fromDateTime(reference);
    for (var year = reference.year; year <= reference.year + 8; year++) {
      final value = DateTime(year, month, day);
      if (value.month != month || value.day != day) continue;
      final date = CivilDate(year, month, day);
      if (date.compareTo(today) >= 0) return date;
    }
    throw const FormatException('Data non valida');
  }

  /// Null when the month has no such weekday (a fifth Monday).
  CivilDate? _nthWeekday(int year, int month, int weekday, int ordinal) {
    final first = DateTime(year, month);
    final day = 1 + (weekday - first.weekday) % 7 + (ordinal - 1) * 7;
    final lastDay = DateTime(year, month + 1, 0).day;
    return day > lastDay ? null : CivilDate(year, month, day);
  }

  static const _numberWords = {
    'un': 1,
    'uno': 1,
    'una': 1,
    'due': 2,
    'tre': 3,
    'quattro': 4,
    'cinque': 5,
    'sei': 6,
    'sette': 7,
    'otto': 8,
    'nove': 9,
    'dieci': 10,
    'quindici': 15,
    'venti': 20,
  };

  static int _amount(String token) => _numberWords[token] ?? int.parse(token);

  String _removeMatch(String source, RegExpMatch match) =>
      source.replaceRange(match.start, match.end, ' ');
}

const _months = <String, int>{
  'gennaio': 1,
  'febbraio': 2,
  'marzo': 3,
  'aprile': 4,
  'maggio': 5,
  'giugno': 6,
  'luglio': 7,
  'agosto': 8,
  'settembre': 9,
  'ottobre': 10,
  'novembre': 11,
  'dicembre': 12,
};
