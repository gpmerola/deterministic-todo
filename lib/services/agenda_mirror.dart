import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/sync/sync_policy.dart';
import '../domain/agenda.dart';
import '../domain/clock.dart';
import '../domain/task.dart';
import 'agenda_service.dart';

/// Payload for `replace_agenda_snapshot_v1`: what the phone's Agenda shows
/// (calendars shown, filters applied, duplicates merged) in [first, first +
/// days). Tasks are excluded: the web has its own copy of the task list and
/// only needs the "Mostra in agenda" keys.
Map<String, Object?> buildAgendaMirror({
  required List<AgendaDay> days,
  required List<AgendaCalendar> calendars,
  required CivilDate first,
  required int count,
  required String deviceId,
  required String? zoneLabel,
  required Set<String> taskLinks,
  String? mainCalendarId,
  String? aiCalendarId,
}) {
  final seen = <String>{};
  final events = <Map<String, Object?>>[];
  for (final day in days) {
    for (final entry in day.entries) {
      if (entry.isTask || !seen.add(entry.instanceId)) continue;
      events.add({
        'instance_key': entry.instanceId,
        'calendar_keys': entry.calendarIds,
        'title': entry.title,
        'location': entry.location,
        'starts_at': entry.start.toUtc().toIso8601String(),
        'ends_at': entry.end.toUtc().toIso8601String(),
        'all_day': entry.allDay,
        // All-day spans travel as civil dates (end exclusive) so another
        // time zone does not shift them.
        if (entry.allDay)
          'start_date': CivilDate.fromDateTime(entry.start).toString(),
        if (entry.allDay)
          'end_date': CivilDate.fromDateTime(entry.end).toString(),
        'meeting_provider': entry.meeting?.provider,
        'meeting_url': entry.meeting?.url.toString(),
        'time_zone': entry.timeZone,
        'event_zone_times': entry.eventZoneTimes,
        'is_organizer': entry.isOrganizer,
      });
    }
  }
  return {
    'device_id': deviceId,
    'zone_label': zoneLabel,
    'window_start': first.asLocalDate.toUtc().toIso8601String(),
    'window_end': first.addDays(count).asLocalDate.toUtc().toIso8601String(),
    'calendars': [
      for (final calendar in calendars)
        {
          'key': calendar.id,
          'name': calendar.name,
          'account': calendar.accountName,
          'color': calendar.colorHex,
          // The web offers editing only where the phone can write.
          'writable': calendar.writable,
          if (calendar.localOnly) 'local': true,
          // «Nuovi eventi in» and the ✨ calendar, as defaults on the web.
          if (calendar.id == mainCalendarId) 'main': true,
          if (calendar.id == aiCalendarId) 'ai': true,
        },
    ],
    'task_links': taskLinks.toList()..sort(),
    'events': events,
  };
}

/// The filter of the web copy (build 366): events hidden one by one and
/// hidden words travel too, because the web applies those itself from the
/// shared preferences, so showing an event again there takes effect at
/// once. Unanswered invitations and holiday calendars stay out as before:
/// the copy has no reply status and only the shown calendars; when those
/// filters change on the web the phone sends a new copy if it is open.
AgendaFilter agendaMirrorFilter(AgendaFilter user) => AgendaFilter(
  hideUnanswered: user.hideUnanswered,
  hideHolidays: user.hideHolidays,
);

/// Sends the phone Agenda to Supabase for the read-only web Agenda: on app
/// start/resume at most every [minInterval], and right after an Agenda
/// change. No background work and no timers.
class AgendaMirror {
  AgendaMirror({
    required this.service,
    required this.client,
    required this.deviceId,
    DateTime Function()? now,
  }) : _now = now ?? AppClock.now;

  static const minInterval = Duration(minutes: 10);

  /// Build 363: SHA-256 of the last payload the server accepted and when,
  /// as `<hex> <utc iso>`; device-only, in `app_settings`.
  static const fingerprintKey = 'agenda_mirror_fingerprint';

  /// An unchanged copy is resent after this long anyway, so the web's
  /// «Copia dal telefono» time stays recent and a copy lost on the server
  /// comes back.
  static const maxUnchangedAge = Duration(hours: 6);
  static const daysBack = 30;
  static const daysAhead = 90;

  final AgendaService service;
  final SupabaseClient client;
  final String deviceId;
  final DateTime Function() _now;
  DateTime? _last;
  Future<bool>? _running;

  /// Why the last [upload] returned false, content-free: `no_session`,
  /// `no_access` or `error_<class>[_<code>]` (see [safeSyncErrorClass]).
  String? lastFailure;

  /// Whether the last successful [upload] sent nothing because the copy on
  /// the server was already identical.
  bool lastSkipped = false;

  Future<void> uploadIfStale() async {
    final last = _last;
    if (last != null && _now().difference(last) < minInterval) return;
    await upload();
  }

  /// One atomic replacement of the mirror; false when skipped (not signed
  /// in, no calendar access) or failed. A call made while another upload
  /// runs waits for it and then uploads again, so a calendar change is never
  /// reported as a failure or covered by an older snapshot (build 309).
  /// Failures are silent: the next start or change retries, the web shows
  /// the old copy.
  ///
  /// Since build 363 an upload identical to the last accepted one, sent
  /// less than [maxUnchangedAge] ago, sends nothing (no network); [force]
  /// sends it anyway, as after applying web requests, whose «In attesa»
  /// marks end only with a newer copy.
  Future<bool> upload({bool force = false}) async {
    while (_running != null) {
      await _running;
    }
    final run = _upload(force);
    _running = run;
    try {
      return await run;
    } finally {
      if (identical(_running, run)) _running = null;
    }
  }

  Future<bool> _upload(bool force) async {
    if (client.auth.currentSession == null) {
      lastFailure = 'no_session';
      return false;
    }
    try {
      if (await service.access() != AgendaAccess.granted) {
        lastFailure = 'no_access';
        return false;
      }
      final now = _now();
      final first = CivilDate.fromDateTime(now).addDays(-daysBack);
      const count = daysBack + daysAhead + 1;
      final days = await service.agendaDays(
        first,
        count,
        filter: agendaMirrorFilter,
      );
      final payload = buildAgendaMirror(
        days: days,
        calendars: await service.shownCalendars(),
        first: first,
        count: count,
        deviceId: deviceId,
        zoneLabel: await service.deviceZoneLabel(),
        taskLinks: await service.taskLinks.keys(),
        mainCalendarId: await service.lastEventCalendar(),
        aiCalendarId: await service.aiEventCalendar(),
      );
      final hash = sha256.convert(utf8.encode(jsonEncode(payload))).toString();
      final sent = (await service.localSetting(fingerprintKey))?.split(' ');
      final sentAt = sent?.length == 2 ? DateTime.tryParse(sent![1]) : null;
      if (!force &&
          sent?.first == hash &&
          sentAt != null &&
          now.toUtc().difference(sentAt).abs() < maxUnchangedAge) {
        _last = now;
        lastFailure = null;
        lastSkipped = true;
        return true;
      }
      await client.rpc(
        'replace_agenda_snapshot_v1',
        params: {'snapshot': payload},
      );
      await service.saveLocalSetting(
        fingerprintKey,
        '$hash ${now.toUtc().toIso8601String()}',
      );
      _last = now;
      lastFailure = null;
      lastSkipped = false;
      return true;
    } catch (error) {
      // Only the error class is kept: the payload carries event titles.
      lastFailure = agendaFailureCode(error);
      return false;
    }
  }
}

/// Content-free cause for background diagnostics: the sync error class and,
/// for Supabase, its SQLSTATE/PostgREST code (never messages or details).
String agendaFailureCode(Object error) {
  final code = error is PostgrestException ? error.code : null;
  final safeCode = code != null && RegExp(r'^[A-Za-z0-9]{1,12}$').hasMatch(code)
      ? '_$code'
      : '';
  return 'error_${safeSyncErrorClass(error)}$safeCode';
}
