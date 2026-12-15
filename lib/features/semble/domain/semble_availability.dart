import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../domain/agenda.dart';
import '../../../domain/task.dart';
import 'semble_bookings.dart';

/// Availability rules read from Semble (build 285): when the clinic's
/// practice software shows the clinician as bookable. Read-only and pure:
/// booked appointments still arrive through the Google calendar fed by
/// Semble's iCal export, never from here.
final class SembleRule {
  const SembleRule({
    required this.id,
    required this.unavailability,
    required this.startDate,
    required this.startMinute,
    required this.endMinute,
    this.endDate,
    this.recurrence,
    this.exclusions = const {},
  });

  final String id;

  /// True for a block that removes availability (holiday, admin time…).
  final bool unavailability;

  /// First civil day of the rule; recurring rules may start long before the
  /// range that was asked for.
  final CivilDate startDate;

  /// Last civil day (inclusive), or open-ended when null.
  final CivilDate? endDate;

  /// Clinic wall-clock minutes from midnight, end exclusive.
  final int startMinute;
  final int endMinute;
  final SembleRecurrence? recurrence;

  /// Days on which a recurring rule does not apply.
  final Set<CivilDate> exclusions;

  /// Whether the rule covers [day] (times aside).
  bool appliesOn(CivilDate day) {
    if (day.compareTo(startDate) < 0) return false;
    if (endDate case final last? when day.compareTo(last) > 0) return false;
    if (exclusions.contains(day)) return false;
    final rule = recurrence;
    if (rule == null) {
      // A one-off rule without an end covers its start day only.
      return endDate != null || day == startDate;
    }
    return rule.appliesOn(day, startDate);
  }

  /// The shape [fromJson] reads (build 304): the rules cached on the phone
  /// for the background conflict check. Dates and times only.
  Map<String, Object?> toJson() {
    String time(int minute) =>
        '${(minute ~/ 60).toString().padLeft(2, '0')}:'
        '${(minute % 60).toString().padLeft(2, '0')}';
    return {
      'id': id,
      'unavailability': unavailability,
      'startDate': '$startDate',
      'endDate': endDate?.toString(),
      'startTime': time(startMinute),
      'endTime': time(endMinute),
      if (recurrence case final rule?) 'recurrence': rule.toJson(),
      'exclusions': [for (final day in exclusions) '$day'],
    };
  }

  /// Null when a field is missing or in a shape this build does not know:
  /// such a rule is counted and left out rather than guessed.
  static SembleRule? fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final unavailability = json['unavailability'];
    final start = _date(json['startDate']);
    final startMinute = _minutes(json['startTime']);
    final endMinute = _minutes(json['endTime']);
    if (id is! String ||
        unavailability is! bool ||
        start == null ||
        startMinute == null ||
        endMinute == null ||
        endMinute <= startMinute) {
      return null;
    }
    final rawEnd = json['endDate'];
    final end = rawEnd == null ? null : _date(rawEnd);
    if (rawEnd != null && end == null) return null;
    SembleRecurrence? recurrence;
    if (json['recurrence'] case final Map<String, Object?> raw) {
      recurrence = SembleRecurrence.fromJson(raw);
      if (recurrence == null) return null;
    }
    final exclusions = <CivilDate>{};
    if (json['exclusions'] case final List<Object?> list) {
      for (final value in list) {
        final date = _date(value);
        if (date != null) exclusions.add(date);
      }
    }
    return SembleRule(
      id: id,
      unavailability: unavailability,
      startDate: start,
      endDate: end,
      startMinute: startMinute,
      endMinute: endMinute,
      recurrence: recurrence,
      exclusions: exclusions,
    );
  }

  /// "2026-10-22" or an ISO timestamp starting with it.
  static CivilDate? _date(Object? value) {
    if (value is! String) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(value);
    if (match == null) return null;
    return CivilDate(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }

  /// "10:00", "15:30:00" or "24:00".
  static int? _minutes(Object? value) {
    if (value is! String) return null;
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(value);
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (minute > 59 || hour > 24 || (hour == 24 && minute > 0)) return null;
    return hour * 60 + minute;
  }
}

enum SembleFrequency { daily, weekly }

final class SembleRecurrence {
  const SembleRecurrence({
    required this.frequency,
    this.interval = 1,
    this.daysOfTheWeek = const {},
  });

  final SembleFrequency frequency;
  final int interval;

  /// Semble numbering: 0 = Sunday … 6 = Saturday. Empty for a weekly rule
  /// means the weekday of the start date.
  final Set<int> daysOfTheWeek;

  bool appliesOn(CivilDate day, CivilDate start) {
    final days = day.asLocalDate.difference(start.asLocalDate).inDays;
    switch (frequency) {
      case SembleFrequency.daily:
        return days % interval == 0;
      case SembleFrequency.weekly:
        final weekday = day.asLocalDate.weekday % 7;
        final allowed = daysOfTheWeek.isEmpty
            ? {start.asLocalDate.weekday % 7}
            : daysOfTheWeek;
        if (!allowed.contains(weekday)) return false;
        // Weeks counted from the Monday of the start date.
        final firstMonday = start.addDays(-(start.asLocalDate.weekday - 1));
        final weeks =
            day.asLocalDate.difference(firstMonday.asLocalDate).inDays ~/ 7;
        return weeks % interval == 0;
    }
  }

  Map<String, Object?> toJson() => {
    'frequency': frequency.name,
    'interval': interval,
    'daysOfTheWeek': daysOfTheWeek.toList()..sort(),
  };

  static SembleRecurrence? fromJson(Map<String, Object?> json) {
    final frequency = switch (json['frequency']) {
      'daily' => SembleFrequency.daily,
      'weekly' => SembleFrequency.weekly,
      _ => null,
    };
    final interval = json['interval'] ?? 1;
    if (frequency == null || interval is! int || interval < 1) return null;
    final days = <int>{};
    if (json['daysOfTheWeek'] case final List<Object?> list) {
      for (final value in list) {
        final day = value is int ? value : int.tryParse('$value');
        if (day == null || day < 0 || day > 6) return null;
        days.add(day);
      }
    }
    return SembleRecurrence(
      frequency: frequency,
      interval: interval,
      daysOfTheWeek: days,
    );
  }
}

/// [available]: a free slot Semble offers (or, outside the slot window,
/// open by the rules); [open]: open by the rules but not offered as a slot
/// (booked, admin time, booking settings), build 389; [unavailable]: blocked.
enum SembleBandKind { available, open, unavailable }

/// A free slot Semble would offer to book (build 318), as instants.
typedef SembleSlot = ({DateTime start, DateTime end});

/// The instant of a Semble `LocalDateTime` ("2026-11-03T10:00:00"): the
/// clinic's Europe/London wall clock, shown in the phone's zone.
DateTime? sembleLocalTime(String value) {
  final digits = DateTime.tryParse(
    '${value.trim().replaceFirst(RegExp('[Zz]\$'), '')}Z',
  );
  return digits == null ? null : londonWallClock(digits).toLocal();
}

/// [ruleBands] of [day] with the available ones replaced by Semble's free
/// [slots] (build 318): green only where a visit can really be booked, net
/// of bookings and breaks. Adjacent slots join; unavailable bands stay.
/// The rest of the rules' open time stays as [SembleBandKind.open] (build
/// 389), so hours opened in Semble show even when nothing is bookable.
List<SembleBand> sembleSlotBands(
  List<SembleBand> ruleBands,
  Iterable<SembleSlot> slots,
  CivilDate day,
) {
  final midnight = day.asLocalDate;
  final next = day.addDays(1).asLocalDate;
  int minute(DateTime value) => value.difference(midnight).inMinutes;
  final spans = <(int, int)>[
    for (final slot in slots)
      if (slot.end.isAfter(midnight) && slot.start.isBefore(next))
        (
          minute(slot.start.isBefore(midnight) ? midnight : slot.start),
          minute(slot.end.isAfter(next) ? next : slot.end),
        ),
  ];
  final free = _union(spans);
  final notOffered = _union([
    ...free,
    for (final band in ruleBands)
      if (band.kind == SembleBandKind.unavailable)
        (band.startMinute, band.endMinute),
  ]);
  return [
    for (final band in ruleBands)
      if (band.kind == SembleBandKind.unavailable) band,
    for (final (start, end) in free)
      SembleBand(SembleBandKind.available, start, end),
    for (final band in ruleBands)
      if (band.kind == SembleBandKind.available)
        for (final (start, end) in _subtract((
          band.startMinute,
          band.endMinute,
        ), notOffered))
          SembleBand(SembleBandKind.open, start, end),
  ]..sort((a, b) => a.startMinute.compareTo(b.startMinute));
}

/// A stretch of one civil day drawn behind the events, in minutes from
/// midnight (end exclusive).
final class SembleBand {
  const SembleBand(this.kind, this.startMinute, this.endMinute);

  final SembleBandKind kind;
  final int startMinute;
  final int endMinute;

  @override
  bool operator ==(Object other) =>
      other is SembleBand &&
      other.kind == kind &&
      other.startMinute == startMinute &&
      other.endMinute == endMinute;

  @override
  int get hashCode => Object.hash(kind, startMinute, endMinute);

  @override
  String toString() => '${kind.name} $startMinute–$endMinute';
}

/// Bands for [day]: availability with unavailability cut out, then every
/// unavailability (also outside availability, so a blocked evening is
/// visible). Sorted by start.
List<SembleBand> sembleBandsFor(Iterable<SembleRule> rules, CivilDate day) {
  final open = <(int, int)>[];
  final closed = <(int, int)>[];
  for (final rule in rules) {
    if (!rule.appliesOn(day)) continue;
    (rule.unavailability ? closed : open).add((
      rule.startMinute,
      rule.endMinute,
    ));
  }
  final blocked = _union(closed);
  final available = [
    for (final span in _union(open)) ..._subtract(span, blocked),
  ];
  return [
    for (final (start, end) in available)
      SembleBand(SembleBandKind.available, start, end),
    for (final (start, end) in blocked)
      SembleBand(SembleBandKind.unavailable, start, end),
  ]..sort((a, b) => a.startMinute.compareTo(b.startMinute));
}

/// [bands] moved by [minutes] and clipped to the day: what goes past
/// midnight is not drawn on the next day.
List<SembleBand> sembleShiftBands(List<SembleBand> bands, int minutes) {
  if (minutes == 0) return bands;
  int clip(int minute) => (minute + minutes).clamp(0, 24 * 60);
  return [
    for (final band in bands)
      if (clip(band.endMinute) > clip(band.startMinute))
        SembleBand(band.kind, clip(band.startMinute), clip(band.endMinute)),
  ];
}

typedef SembleSlotWindow = ({
  List<SembleSlot> slots,
  CivilDate first,
  CivilDate last,
});

List<SembleBand> sembleDayBands(
  List<SembleRule> rules,
  CivilDate day,
  int Function(CivilDate) zoneShift,
  SembleSlotWindow? slots,
) {
  final bands = sembleShiftBands(sembleBandsFor(rules, day), zoneShift(day));
  if (slots == null ||
      day.compareTo(slots.first) < 0 ||
      day.compareTo(slots.last) > 0) {
    return bands;
  }
  return sembleSlotBands(bands, slots.slots, day);
}

/// Minutes of [day] taken by events (build 287): timed, not tasks, not
/// invitations still unanswered unless [unanswered]. Clipped to the day,
/// end exclusive.
List<(int, int)> agendaBusyMinutes(
  Iterable<AgendaEntry> entries,
  CivilDate day, {
  bool unanswered = false,
}) {
  final clip = _busyClipper(day);
  return [
    for (final entry in entries)
      if (unanswered || !entry.unanswered) ?clip(entry),
  ];
}

(int, int)? Function(AgendaEntry) _busyClipper(CivilDate day) {
  final dayStart = day.asLocalDate;
  final dayEnd = day.addDays(1).asLocalDate;
  int minuteOf(DateTime value) {
    if (!value.isAfter(dayStart)) return 0;
    if (!value.isBefore(dayEnd)) return 24 * 60;
    return value.hour * 60 + value.minute;
  }

  return (entry) {
    if (entry.allDay ||
        entry.isTask ||
        entry.isSembleCancelled ||
        !entry.end.isAfter(dayStart) ||
        !entry.start.isBefore(dayEnd)) {
      return null;
    }
    final start = minuteOf(entry.start), end = minuteOf(entry.end);
    return end > start ? (start, end) : null;
  };
}

/// Instance ids of [entries] that are not visits ([isVisit]) and overlap
/// bookable time in [bands] on [day] (build 300): the user wants them
/// highlighted, since they may clash with bookings. With [now], events
/// already over are left out (build 302): nothing to block any more.
Set<String> sembleOverlaps(
  Iterable<AgendaEntry> entries,
  CivilDate day,
  List<SembleBand> bands,
  bool Function(AgendaEntry entry) isVisit, {
  DateTime? now,
}) {
  final open = [
    for (final band in bands)
      if (band.kind == SembleBandKind.available)
        (band.startMinute, band.endMinute),
  ];
  if (open.isEmpty) return const {};
  final clip = _busyClipper(day);
  return {
    for (final entry in entries)
      if (!isVisit(entry) && (now == null || entry.end.isAfter(now)))
        // An invitation not answered yet (Teams) still takes the time
        // (build 307).
        if (clip(entry) case (final start, final end))
          if (open.any((band) => start < band.$2 && end > band.$1))
            entry.instanceId,
  };
}

/// One occurrence, for the amber edges the user removed by hand (build
/// 322): a hash of its title, start and end ([AgendaEntry.key]). The phone's
/// event ids change when some calendars (Outlook, Exchange) sync again, so
/// the removed edge came back with the id-based key of build 307. Only the
/// hash is stored, never the title.
String sembleOverlapKey(AgendaEntry entry) => entry.key.isEmpty
    ? sembleLegacyOverlapKey(entry)
    : 'k:${sha256.convert(utf8.encode(entry.key))}';

/// The id-based key of builds 307–321, still honoured for edges removed
/// before build 322.
String sembleLegacyOverlapKey(AgendaEntry entry) =>
    '${entry.instanceId}|${entry.start.millisecondsSinceEpoch}';

/// Events not yet over, from [now] to [until] and inside the rules'
/// window [first]–[last], that are not visits and fall in bookable Semble
/// time, blockable as one London day (build 304): what the background check
/// notifies. [zoneShift] moves London times to the phone's zone.
List<AgendaEntry> sembleConflicts({
  required Iterable<AgendaEntry> entries,
  required List<SembleRule> rules,
  required CivilDate first,
  required CivilDate last,
  required DateTime now,
  required DateTime until,
  required bool Function(AgendaEntry entry) isVisit,
  int Function(CivilDate day) zoneShift = sembleZoneShift,
  SembleSlotWindow? slots,
}) {
  final timed = [
    for (final entry in entries)
      if (!entry.allDay &&
          !entry.isTask &&
          entry.end.isAfter(now) &&
          entry.start.isBefore(until) &&
          sembleBlockFor(entry.start, entry.end) != null)
        entry,
  ];
  final found = <String, AgendaEntry>{};
  var day = CivilDate.fromDateTime(now);
  if (day.compareTo(first) < 0) day = first;
  final end = CivilDate.fromDateTime(until);
  while (day.compareTo(end) <= 0 && day.compareTo(last) <= 0) {
    final bands = sembleDayBands(rules, day, zoneShift, slots);
    final ids = sembleOverlaps(timed, day, bands, isVisit, now: now);
    for (final entry in timed) {
      if (ids.contains(entry.instanceId)) found[entry.instanceId] = entry;
    }
    day = day.addDays(1);
  }
  return found.values.toList()..sort((a, b) => a.start.compareTo(b.start));
}

/// [bands] with [busy] cut out of the available ones: what is still free
/// to book. Unavailable bands stay as they are. A piece left shorter than
/// [minFree] is not bookable (Semble's shortest slot is 30 minutes) and is
/// dropped, so the 15 minutes of rest after a visit are not green (build
/// 295).
List<SembleBand> sembleFreeBands(
  List<SembleBand> bands,
  Iterable<(int, int)> busy, {
  int minFree = 30,
}) {
  final taken = _union(busy.toList());
  if (taken.isEmpty) return bands;
  final result = <SembleBand>[];
  for (final band in bands) {
    if (band.kind == SembleBandKind.unavailable) {
      result.add(band);
      continue;
    }
    for (final (start, end) in _subtract((
      band.startMinute,
      band.endMinute,
    ), taken)) {
      final whole = start == band.startMinute && end == band.endMinute;
      if (whole || end - start >= minFree) {
        result.add(SembleBand(band.kind, start, end));
      }
    }
  }
  return result..sort((a, b) => a.startMinute.compareTo(b.startMinute));
}

List<(int, int)> _subtract((int, int) span, List<(int, int)> blocked) {
  final (start, end) = span;
  final out = <(int, int)>[];
  var from = start;
  for (final (blockStart, blockEnd) in blocked) {
    if (blockEnd <= from || blockStart >= end) continue;
    if (blockStart > from) out.add((from, blockStart));
    if (blockEnd > from) from = blockEnd;
  }
  if (from < end) out.add((from, end));
  return out;
}

List<(int, int)> _union(List<(int, int)> spans) {
  final sorted = [...spans]..sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final span in sorted) {
    if (merged.isNotEmpty && span.$1 <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, span.$2 > last.$2 ? span.$2 : last.$2));
    } else {
      merged.add(span);
    }
  }
  return merged;
}
