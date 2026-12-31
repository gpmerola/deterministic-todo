import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../domain/task.dart';
import 'semble_bookings.dart';

/// A past visit worth remembering (build 435): one Semble marks as «did not
/// attend», or one the user marked. [person] is a keyed hash of Semble's
/// patient code: enough to recognise the same person, not to name them.
typedef SembleDnaVisit = ({DateTime start, String person, bool inSemble});

/// Months read, back from the current one, which counts.
const sembleDnaMonths = 13;

/// A «did not attend» may be marked days later: a month is read again, at
/// most daily, until this long after its end.
const _settles = Duration(days: 35);

/// What the phone keeps: no name, title or readable code.
final class SembleDnaHistory {
  const SembleDnaHistory({
    required this.salt,
    this.visits = const [],
    this.months = const {},
  });

  final String salt;
  final List<SembleDnaVisit> visits;

  /// Month (`2026-12`) to its last complete read.
  final Map<String, DateTime> months;

  String person(String patientId) => Hmac(
    sha256,
    utf8.encode(salt),
  ).convert(utf8.encode(patientId)).toString().substring(0, 24);

  static String monthKey(CivilDate day) =>
      '${day.year}-${'${day.month}'.padLeft(2, '0')}';

  /// First days of the months to read at [now], newest first. [marks] are
  /// the starts the user marked: one still without a person asks its month.
  List<CivilDate> due(DateTime now, Set<int> marks) {
    final known = {for (final v in visits) v.start.millisecondsSinceEpoch};
    final lost = {
      for (final mark in marks)
        if (!known.contains(mark))
          monthKey(
            CivilDate.fromDateTime(DateTime.fromMillisecondsSinceEpoch(mark)),
          ),
    };
    final result = <CivilDate>[];
    for (var back = 0; back < sembleDnaMonths; back++) {
      final first = CivilDate.fromDateTime(
        DateTime(now.year, now.month - back),
      );
      final read = months[monthKey(first)];
      final open = now.isBefore(
        DateTime(now.year, now.month - back + 1).add(_settles),
      );
      final wait = lost.contains(monthKey(first))
          ? const Duration(hours: 6)
          : open
          ? const Duration(days: 1)
          : null;
      if (read == null || (wait != null && now.difference(read) >= wait)) {
        result.add(first);
      }
    }
    return result;
  }

  /// With what Semble says of [bookings], complete from [from] to [until]:
  /// a mark taken away there goes away here. [month] is recorded as read.
  SembleDnaHistory learn(
    Iterable<SembleBooking> bookings, {
    required DateTime from,
    required DateTime until,
    required Set<int> marks,
    required DateTime now,
    CivilDate? month,
  }) {
    final oldest = DateTime(now.year, now.month - sembleDnaMonths + 1);
    bool inside(DateTime at) => !at.isBefore(from) && at.isBefore(until);
    return SembleDnaHistory(
      salt: salt,
      visits: [
        for (final visit in visits)
          if (!inside(visit.start) && !visit.start.isBefore(oldest)) visit,
        for (final booking in bookings)
          if (booking.patientId case final id?)
            if (inside(booking.start) &&
                !booking.deleted &&
                // Never a colleague's, not even when Semble names nobody.
                booking.doctorName != null &&
                (booking.outcome == SembleOutcome.dna ||
                    marks.contains(booking.start.millisecondsSinceEpoch)))
              (
                start: booking.start,
                person: person(id),
                inSemble: booking.outcome == SembleOutcome.dna,
              ),
      ],
      months: {
        for (final MapEntry(:key, :value) in months.entries)
          if (key.compareTo(monthKey(CivilDate.fromDateTime(oldest))) >= 0)
            key: value,
        if (month != null) monthKey(month): now,
      },
    );
  }

  /// Starts of the visits [patientId] missed before [before], newest first.
  List<DateTime> missed(String patientId, DateTime before, Set<int> marks) {
    final who = person(patientId);
    return {
      for (final visit in visits)
        if (visit.person == who &&
            visit.start.isBefore(before) &&
            (visit.inSemble ||
                marks.contains(visit.start.millisecondsSinceEpoch)))
          visit.start,
    }.toList()..sort((a, b) => b.compareTo(a));
  }

  String encode() => jsonEncode({
    'salt': salt,
    'visits': [
      for (final visit in visits)
        [
          visit.start.millisecondsSinceEpoch,
          visit.person,
          visit.inSemble ? 1 : 0,
        ],
    ],
    'months': {
      for (final MapEntry(:key, :value) in months.entries)
        key: value.millisecondsSinceEpoch,
    },
  });

  static SembleDnaHistory? decode(String? raw) {
    try {
      final json = jsonDecode(raw!) as Map<String, Object?>;
      return SembleDnaHistory(
        salt: json['salt']! as String,
        visits: [
          for (final item in json['visits']! as List<Object?>)
            if (item case [final int start, final String person, final int own])
              (
                start: DateTime.fromMillisecondsSinceEpoch(start),
                person: person,
                inSemble: own == 1,
              ),
        ],
        months: {
          for (final MapEntry(:key, :value)
              in (json['months']! as Map<String, Object?>).entries)
            if (value is int) key: DateTime.fromMillisecondsSinceEpoch(value),
        },
      );
    } on Object {
      return null;
    }
  }
}
