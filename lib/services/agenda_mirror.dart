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
  Set<String> hiddenCalendarIds = const {},
  String? mainCalendarId,
  int maxEvents = AgendaMirror.maxEvents,
}) {
  final seen = <String>{};
  final events = <Map<String, Object?>>[];
  var end = first.addDays(count);
  for (final day in days) {
    final added = [
      for (final entry in day.entries)
        if (!entry.isTask && !seen.contains(entry.instanceId)) entry,
    ];
    // Whole days only, nearest first: the window says where the copy ends.
    if (events.length + added.length > maxEvents) {
      end = day.date;
      break;
    }
    for (final entry in added) {
      if (!seen.add(entry.instanceId)) continue;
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
    'window_end': end.asLocalDate.toUtc().toIso8601String(),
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
          // Build 367: every calendar travels, those not shown here
          // without events, so the web can offer them; it decides what to
          // show from the shared choices and this flag.
          if (hiddenCalendarIds.contains(calendar.id)) 'shown': false,
          // «Nuovi eventi in» as the default on the web.
          if (calendar.id == mainCalendarId) 'main': true,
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

  /// 24 months (build 416). `AgendaBackground.java` watches the same window.
  static const daysAhead = 731;

  /// Below the 5,000 the server accepts and the 900,000 characters of the
  /// Second Brain document, which contains every event of the copy.
  static const maxEvents = 3500;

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

  /// Whether the last upload sent only the differences (build 367).
  bool lastDelta = false;

  /// Build 367: per-event fingerprints of the copy last accepted by the
  /// server, and their digest ([AgendaMirrorEvents]); device-only.
  static const eventsKey = 'agenda_mirror_events';

  static final _deltaMissing = Expando<bool>();

  static bool isMissingRpc(PostgrestException error) =>
      error.code == 'PGRST202' || error.code == '42883';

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
        calendars: await service.calendars(),
        hiddenCalendarIds: await service.hiddenCalendarIds(),
        first: first,
        count: count,
        deviceId: deviceId,
        zoneLabel: await service.deviceZoneLabel(),
        taskLinks: await service.taskLinks.keys(),
        mainCalendarId: await service.lastEventCalendar(),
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
      final events = AgendaMirrorEvents.of(
        (payload['events']! as List).cast<Map<String, Object?>>(),
      );
      final previous = AgendaMirrorEvents.parse(
        await service.localSetting(eventsKey),
      );
      lastDelta = false;
      final delta = previous == null || _deltaMissing[client] == true
          ? null
          : events.deltaFrom(previous);
      if (delta != null) {
        try {
          lastDelta =
              await client.rpc<bool>(
                'apply_agenda_snapshot_delta_v1',
                params: {
                  'snapshot': {
                    for (final MapEntry(:key, :value) in payload.entries)
                      if (key != 'events') key: value,
                    'upserts': delta.upserts,
                    'deletes': delta.deletes,
                    'base_digest': previous!.digest,
                    'events_digest': events.digest,
                  },
                },
              ) ==
              true;
        } on PostgrestException catch (error) {
          if (!isMissingRpc(error)) rethrow;
          _deltaMissing[client] = true;
        }
      }
      if (!lastDelta) {
        // First copy, a server without the delta function, or a copy on
        // the server that is not the one last sent from here.
        await client.rpc(
          'replace_agenda_snapshot_v1',
          params: {
            'snapshot': {...payload, 'events_digest': events.digest},
          },
        );
      }
      await service.saveLocalSetting(eventsKey, events.encode());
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

/// The events of a Calendar copy as `instance_key → fingerprint`, with a
/// digest of the whole set (build 367). The server keeps the digest of the
/// copy it holds; a delta applies only over the same digest.
class AgendaMirrorEvents {
  AgendaMirrorEvents(this.fingerprints, {this.events = const []})
    : digest = _digestOf(fingerprints);

  factory AgendaMirrorEvents.of(List<Map<String, Object?>> events) =>
      AgendaMirrorEvents({
        for (final event in events)
          event['instance_key']! as String: sha256
              .convert(utf8.encode(jsonEncode(event)))
              .toString()
              .substring(0, 16),
      }, events: events);

  /// Null when absent or unreadable: the next copy is sent whole.
  static AgendaMirrorEvents? parse(String? stored) {
    if (stored == null) return null;
    try {
      final raw = jsonDecode(stored) as Map;
      final parsed = AgendaMirrorEvents({
        for (final MapEntry(:key, :value) in (raw['events'] as Map).entries)
          key as String: value as String,
      });
      return parsed.digest == raw['digest'] ? parsed : null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  final Map<String, String> fingerprints;
  final List<Map<String, Object?>> events;
  final String digest;

  static String _digestOf(Map<String, String> fingerprints) {
    final keys = fingerprints.keys.toList()..sort();
    return sha256
        .convert(
          utf8.encode(
            [for (final key in keys) '$key\t${fingerprints[key]}\n'].join(),
          ),
        )
        .toString();
  }

  String encode() => jsonEncode({'digest': digest, 'events': fingerprints});

  /// Events added or changed since [previous] and keys removed; null when
  /// the delta would not be smaller than the whole copy.
  ({List<Map<String, Object?>> upserts, List<String> deletes})? deltaFrom(
    AgendaMirrorEvents previous,
  ) {
    final upserts = [
      for (final event in events)
        if (previous.fingerprints[event['instance_key']] !=
            fingerprints[event['instance_key']])
          event,
    ];
    final deletes = [
      for (final key in previous.fingerprints.keys)
        if (!fingerprints.containsKey(key)) key,
    ]..sort();
    if (upserts.length + deletes.length >= events.length && events.isNotEmpty) {
      return null;
    }
    return (upserts: upserts, deletes: deletes);
  }
}
