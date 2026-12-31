import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../../../domain/agenda.dart';
import '../../../domain/clock.dart';
import '../../../domain/task.dart';
import '../../../services/agenda_reminders.dart';
import '../../../services/agenda_service.dart';
import '../domain/semble_bookings.dart';
import '../domain/semble_dna.dart';
import '../semble_flag.dart';
import 'semble_client.dart';
import 'semble_settings.dart';

/// Visits missed, from Semble and from the user's own marks (build 435).
/// The marks are kept by Android, which takes them from the notification
/// with the app closed; the people behind them only here, in the Keystore.
/// Nothing is ever written to Semble. Android only.
class SembleDna {
  SembleDna({SembleSettings? settings})
    : _settings = settings ?? SembleSettings();

  static const _channel = AgendaReminders.channel;
  final SembleSettings _settings;

  SembleDnaHistory? _history;
  Set<int> _marks = const {};
  bool _reading = false;
  bool enabled = false;

  /// Settings and marks as they are now; true when something changed.
  Future<bool> load() async {
    final was = enabled;
    enabled = await _settings.dnaEnabled();
    if (!enabled) {
      _history = null;
      return was;
    }
    _history ??=
        SembleDnaHistory.decode(await _settings.dnaHistory()) ??
        SembleDnaHistory(
          salt: base64Encode([
            for (var i = 0; i < 16; i++) Random.secure().nextInt(256),
          ]),
        );
    return await _call('marksSembleDna') || !was;
  }

  /// Every call answers with the marks as they are after it.
  Future<bool> _call(String method, [Map<String, Object>? arguments]) async {
    final List<int>? starts;
    try {
      starts = await _channel.invokeListMethod<int>(method, arguments);
    } on MissingPluginException {
      return false; // Tests and other platforms.
    } on PlatformException {
      return false;
    }
    final next = {...?starts};
    final changed = next.length != _marks.length || !next.containsAll(_marks);
    _marks = next;
    return changed;
  }

  /// Switched off in Settings: no wait for the next background run.
  static Future<void> stopAsking() async {
    try {
      await _channel.invokeMethod<Object?>('planSembleDna', {
        'events': const <Object>[],
      });
    } on MissingPluginException {
      // Tests and other platforms.
    } on PlatformException {
      // The next background run takes it back.
    }
  }

  Future<void> mark(DateTime start, bool dna) => _call('markSembleDna', {
    'start': start.millisecondsSinceEpoch,
    'dna': dna,
  });

  bool isMarked(DateTime start) =>
      _marks.contains(start.millisecondsSinceEpoch);

  /// What Semble says about the visits already over in a read that is
  /// complete from [from].
  Future<void> learn(
    List<SembleBooking> bookings,
    DateTime from,
    DateTime now,
  ) => _learn(bookings, from: from, until: now, now: now);

  Future<void> _learn(
    List<SembleBooking> bookings, {
    required DateTime from,
    required DateTime until,
    required DateTime now,
    CivilDate? month,
  }) async {
    final history = _history;
    if (history == null) return;
    final next = history.learn(
      bookings,
      from: from,
      until: until,
      marks: _marks,
      now: now,
      month: month,
    );
    if (next.encode() == history.encode()) return;
    _history = next;
    await _settings.saveDnaHistory(next.encode());
  }

  List<DateTime> missed(SembleBooking booking) => switch (booking.patientId) {
    final id? => _history?.missed(id, booking.start, _marks) ?? const [],
    _ => const [],
  };

  /// Reads the months still due, one at a time and each saved at once, so a
  /// closed app goes on from there. True when a month was read.
  Future<bool> readHistory(
    SembleClient client, {
    required String key,
    required String doctorName,
    required DateTime now,
  }) async {
    if (_reading || _history == null) return false;
    _reading = true;
    var read = false;
    try {
      for (final month in _history!.due(now, _marks)) {
        final until = CivilDate.fromDateTime(
          DateTime(month.year, month.month + 1),
        );
        final bookings = await client.bookings(
          key: key,
          first: month,
          last: until.addDays(-1),
          doctorName: doctorName,
          patient: true,
          whole: true,
          maxPages: 40,
          together: 3,
        );
        await _learn(
          bookings,
          from: month.asLocalDate,
          until: until.asLocalDate,
          now: now,
          month: month,
        );
        read = true;
      }
    } on SembleException {
      // The months left are asked again at the next Calendar read.
    } finally {
      _reading = false;
    }
    return read;
  }
}

/// Tells Android which visits end in the next days, so that it can ask
/// «DNA?» by itself. From the phone's Semble calendar, without network.
class SembleDnaQuestions {
  SembleDnaQuestions(this.service, {SembleSettings? settings})
    : settings = settings ?? SembleSettings();

  final AgendaService service;
  final SembleSettings settings;

  static const days = 8;

  Future<void> check({DateTime Function() now = AppClock.now}) async {
    if (!sembleEnabled) return;
    try {
      final config = await settings.read();
      final on =
          config.enabled &&
          config.maskedKey != null &&
          await settings.dnaEnabled();
      if (on && await service.access() != AgendaAccess.granted) return;
      final at = now();
      final calendars = [
        if (on)
          for (final calendar in await service.calendars())
            if (isSembleCalendar(calendar)) calendar.id,
      ];
      await AgendaReminders.channel.invokeMethod<Object?>('planSembleDna', {
        'events': calendars.isEmpty
            ? const <Object>[]
            : sembleDnaPlan(
                await service.events(
                  DateTime(at.year, at.month, at.day - 1),
                  DateTime(at.year, at.month, at.day + days),
                  calendars,
                ),
                at,
              ),
      });
    } catch (_) {
      // Never logged: provider errors can carry calendar details.
    }
  }
}

/// Start, end of the clinical time and calendar id of each visit: no title.
/// A visit over for more than two hours is not asked about for the first
/// time.
List<Map<String, Object>> sembleDnaPlan(
  Iterable<AgendaSourceEvent> events,
  DateTime now,
) {
  final result = <int, Map<String, Object>>{};
  for (final event in events) {
    if (event.allDay || event.canceled || isSembleAdminTitle(event.title)) {
      continue;
    }
    final minutes = sembleTitleMinutes(event.title);
    final clinical = minutes == null
        ? event.end
        : event.start.add(Duration(minutes: minutes));
    final end = clinical.isBefore(event.end) ? clinical : event.end;
    if (end.isBefore(now.subtract(const Duration(hours: 2)))) continue;
    final start = event.start.millisecondsSinceEpoch;
    result[start] = {
      'start': start,
      'at': end.millisecondsSinceEpoch,
      'eventId': event.instanceId.split('@').first,
    };
  }
  return result.values.toList()
    ..sort((a, b) => (a['at']! as int).compareTo(b['at']! as int));
}
