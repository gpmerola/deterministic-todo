import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';

import '../data/local/database.dart';
import '../data/sync/synced_settings.dart';
import '../domain/agenda.dart';
import '../domain/agenda_request.dart';
import '../domain/clock.dart';
import '../domain/task.dart' show CivilDate;
import 'agenda_tasks.dart';

enum AgendaAccess {
  granted,
  askable,
  denied,

  /// Web: no mirrored copy yet (not signed in, or the phone never sent one).
  noMirror,
}

/// Four Monday-first weeks are the default (build 231); the choice is kept.
/// [threeDays] (build 220): today and the next two days, to scale.
enum AgendaViewMode {
  threeDays,
  week,
  twoWeeks,
  fourWeeks;

  /// A saved or restored name; 3 weeks, Month and List were removed at the
  /// user's request (build 299), so they and unknown names open 4 weeks.
  static AgendaViewMode parse(String? name) =>
      values.firstWhere((mode) => mode.name == name, orElse: () => fourWeeks);

  int get gridWeeks => switch (this) {
    twoWeeks => 2,
    fourWeeks => 4,
    _ => 0,
  };
}

/// Access to every calendar the Android system provider holds, including
/// Outlook/Exchange accounts synced by their own apps. Events are read on
/// demand and never stored, logged or synchronised; they are written only on
/// an explicit create, edit or delete.
class AgendaService {
  AgendaService(
    this._database, {
    DeviceCalendar? calendar,
    DateTime Function()? now,
  }) : _calendar = calendar ?? DeviceCalendar.instance,
       _now = now ?? AppClock.now;

  /// `{calendarId: shown}` chosen in Agenda; device-local, never synced.
  static const calendarChoicesKey = 'agenda_calendar_choices';

  /// Version 3 migrates the former month default to four weeks once.
  static const viewModeKey = 'agenda_view_mode_v4';

  /// Before build 299: may hold a view that is no longer offered.
  static const legacyViewModeKey = 'agenda_view_mode_v3';

  /// The user's main calendar ("Nuovi eventi in"), used by + and by task
  /// exports; set only explicitly.
  static const lastEventCalendarKey = 'agenda_last_event_calendar';

  /// Optional separate calendar for events created by the ✨ assistant.
  static const aiEventCalendarKey = 'agenda_ai_event_calendar';

  /// Before build 352: the whole filter as one device-local JSON
  /// (`{"hide_unanswered", "words", "hide_holidays", "hidden_events"}`),
  /// read once and split into the synced keys below.
  static const filterKey = 'agenda_filter';

  /// Synced (build 352): `{"hide_unanswered", "words", "hide_holidays"}`.
  static const filterFlagsKey = 'agenda_filter_flags';

  /// Synced (build 352): one key per hidden event, value
  /// [HiddenAgendaEvent.toJson]; the suffix hashes the event key.
  static const hiddenEventPrefix = 'agenda_hidden:';

  static String hiddenEventSettingKey(String eventKey) =>
      '$hiddenEventPrefix${sha256.convert(utf8.encode(eventKey)).toString().substring(0, 40)}';

  /// Account of Todo's own phone calendar (build 226). `LOCAL` accounts are
  /// never synced by Android: what is written there stays on the phone.
  static const localAccountName = 'Todo';
  static const localCalendarName = 'Todo (solo telefono)';

  /// `{calendarId: "#RRGGBB"}` chosen by the user over the provider's
  /// colours (build 221); device-local.
  static const calendarColorsKey = 'agenda_calendar_colors';

  /// Build 191 stored only hidden IDs; read once as explicit "hidden" choices.
  static const legacyHiddenCalendarsKey = 'agenda_hidden_calendars';

  final AppDatabase _database;
  final DeviceCalendar _calendar;
  final DateTime Function() _now;

  /// Shared with the Supabase backup of the Agenda choices.
  AppDatabase get database => _database;

  /// Events can be created, edited and deleted (on the web through the
  /// phone, see [writesViaPhone]).
  bool get canWrite => true;

  /// The web queues changes for the phone instead of writing them.
  bool get writesViaPhone => false;

  /// "Modifica solo in Todo": a copy in [localCalendar] replaces the
  /// original, hidden here (build 226).
  bool get canCopyInTodo => true;

  /// "Apri nel calendario": only where a system calendar app exists.
  bool get canOpenInSystem => true;

  /// Bumped when the shown copy changed elsewhere, while [watchRemote] is
  /// on; null where nothing can change it remotely (the phone reads its
  /// own provider).
  ValueListenable<int>? get remoteChanges => null;

  /// Starts or stops listening for [remoteChanges]: only while the Calendar
  /// is on screen. Nothing to do on the phone.
  void watchRemote(bool active) {}

  /// "Copia del telefono · 14:32" on the web; null on the phone.
  String? get mirrorLabel => null;

  /// Web changes the phone could not apply, until dismissed.
  List<AgendaRequest> get failedRequests => const [];

  Future<void> dismissRequest(String id) async {}

  /// Queues a refused web request again (web only).
  Future<void> retryRequest(String id) async {}

  /// Calendars shown in Agenda (choices applied), from memory or storage.
  /// Calendars not shown here (choices, system setting, holidays).
  Future<Set<String>> hiddenCalendarIds() async => hiddenAgendaCalendars(
    lastCalendars ?? await calendars(),
    lastChoices ?? await calendarChoices(),
    hideHolidays: (lastFilter ?? await filter()).hideHolidays,
  );

  Future<List<AgendaCalendar>> shownCalendars() async {
    final all = lastCalendars ?? await calendars();
    final hidden = hiddenAgendaCalendars(
      all,
      lastChoices ?? await calendarChoices(),
      hideHolidays: (lastFilter ?? await filter()).hideHolidays,
    );
    return [
      for (final calendar in all)
        if (!hidden.contains(calendar.id)) calendar,
    ];
  }

  static const _channel = MethodChannel('app.deterministic.todo/agenda');

  /// Last results, kept in memory only so reopening Agenda paints at once and
  /// then revalidates. Never written to disk.
  List<AgendaCalendar>? lastCalendars;
  Map<String, bool>? lastChoices;
  AgendaViewMode? lastMode;
  AgendaFilter? lastFilter;
  String? lastZoneLabel;
  final Map<String, List<AgendaSourceEvent>> _events = {};
  final Map<String, List<AgendaTaskItem>> _tasks = {};
  final Map<String, (String, DateTime)> _eventFreshness = {};
  final Map<String, Future<List<AgendaSourceEvent>>> _eventReads = {};
  int _eventGeneration = 0;
  static const eventCacheLifetime = Duration(minutes: 2);

  /// Null means invalidation is unavailable: always fall back to fresh reads.
  Future<String?> providerRevision() async {
    try {
      return await _channel.invokeMethod<String>('revision');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Asks Android to sync the phone's calendar accounts with their servers
  /// now (Google included), as a calendar app's refresh button does. Returns
  /// at once: the sync runs in the system and the provider revision shows
  /// its result. Throttled natively to one request every two minutes; does
  /// nothing on other platforms or when refused.
  Future<void> requestCloudSync() async {
    try {
      await _channel.invokeMethod<bool>('requestCloudSync');
    } on MissingPluginException {
      // Not on Android.
    } on PlatformException {
      // Refused: the system's own sync schedule still applies.
    }
  }

  /// Explicit refresh and writes also invalidate reads already in flight.
  void invalidateEventCache() {
    _eventGeneration++;
    _events.clear();
    _eventFreshness.clear();
    _eventReads.clear();
  }

  late final taskLinks = AgendaTaskLinks(_database);
  static const _maxCachedRanges = 64;

  static String _rangeKey(DateTime start, DateTime end, List<String> ids) =>
      '${start.millisecondsSinceEpoch}|${end.millisecondsSinceEpoch}|'
      '${ids.join(',')}';

  /// Events of a range read earlier in this session, if any.
  List<AgendaSourceEvent>? cachedEvents(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) => _events[_rangeKey(start, end, calendarIds)];

  Future<AgendaAccess> access() async =>
      switch (await _calendar.hasPermissions()) {
        CalendarPermissionStatus.granted => AgendaAccess.granted,
        CalendarPermissionStatus.notDetermined => AgendaAccess.askable,
        _ => AgendaAccess.denied,
      };

  Future<AgendaAccess> requestAccess() async {
    final status = await _calendar.requestPermissions();
    return status == CalendarPermissionStatus.granted
        ? AgendaAccess.granted
        : await access();
  }

  Future<void> openSystemSettings() => _calendar.openAppSettings();

  /// Every calendar on the phone, grouped by account then name. Calendars
  /// hidden in the phone's calendar app are listed too, off by default.
  Future<List<AgendaCalendar>> calendars() async {
    final colors = lastColors ?? await calendarColors();
    final result = [
      for (final calendar in await _calendar.listCalendars())
        AgendaCalendar(
          id: calendar.id,
          name: calendar.name,
          accountName: calendar.accountName ?? '',
          colorHex: colors[calendar.id] ?? calendar.colorHex,
          visibleBySystem: !calendar.hidden,
          writable: !calendar.readOnly,
          isGooglePrimary:
              calendar.isPrimary &&
              (calendar.accountType?.contains('google') ?? false),
          localOnly:
              calendar.accountType == 'LOCAL' &&
              calendar.accountName == localAccountName,
        ),
    ];
    result.sort((a, b) {
      final byAccount = a.accountName.compareTo(b.accountName);
      if (byAccount != 0) return byAccount;
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });
    return lastCalendars = result;
  }

  /// One provider query per range through [AgendaChannel]; descriptions are
  /// reduced natively to meeting URLs.
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) async {
    if (calendarIds.isEmpty) return const [];
    final generation = _eventGeneration;
    final token = await providerRevision();
    final key = _rangeKey(start, end, calendarIds);
    final fresh = _eventFreshness[key];
    if (token != null &&
        fresh?.$1 == token &&
        _now().difference(fresh!.$2) >= Duration.zero &&
        _now().difference(fresh.$2) < eventCacheLifetime &&
        generation == _eventGeneration &&
        _events.containsKey(key)) {
      return _events[key]!;
    }
    final readKey = '$generation|$token|$key';
    final active = _eventReads[readKey];
    if (active != null) return active;
    late final Future<List<AgendaSourceEvent>> operation;
    operation = _readEvents(start, end, calendarIds, key, token, generation)
        .whenComplete(() {
          if (identical(_eventReads[readKey], operation)) {
            _eventReads.remove(readKey);
          }
        });
    _eventReads[readKey] = operation;
    return operation;
  }

  Future<List<AgendaSourceEvent>> _readEvents(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
    String key,
    String? token,
    int generation,
  ) async {
    final rows =
        await _channel.invokeListMethod<Map<Object?, Object?>>('instances', {
          'start': start.millisecondsSinceEpoch,
          'end': end.millisecondsSinceEpoch,
          'calendarIds': calendarIds,
        }) ??
        const [];
    final result = [for (final row in rows) agendaEventFromRow(row)];
    // A write or provider notification during the read cannot validate its cache.
    final after = await providerRevision();
    if (generation == _eventGeneration) {
      if (_events.length >= _maxCachedRanges && !_events.containsKey(key)) {
        final oldest = _events.keys.first;
        _events.remove(oldest);
        _eventFreshness.remove(oldest);
      }
      _events[key] = result;
      if (token != null && token == after) {
        _eventFreshness[key] = (token, _now());
      } else {
        _eventFreshness.remove(key);
      }
    }
    return result;
  }

  /// Opens the occurrence in the phone's own calendar app.
  Future<void> openEvent(String instanceId) =>
      _calendar.showEventModal(instanceId);

  Map<String, String>? lastColors;

  /// Colours the user picked, by calendar id.
  Future<Map<String, String>> calendarColors() async {
    final row =
        await (_database.select(_database.appSettings)
              ..where((setting) => setting.key.equals(calendarColorsKey)))
            .getSingleOrNull();
    var result = <String, String>{};
    if (row != null) {
      try {
        result = {
          for (final entry in (jsonDecode(row.value) as Map).entries)
            entry.key as String: entry.value as String,
        };
      } on FormatException {
        result = {};
      } on TypeError {
        result = {};
      }
    }
    return lastColors = result;
  }

  Future<void> saveCalendarColors(Map<String, String> colors) {
    lastColors = Map.of(colors);
    lastCalendars = null;
    return _database
        .into(_database.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: calendarColorsKey,
            value: jsonEncode(
              Map.fromEntries(
                colors.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
              ),
            ),
          ),
        );
  }

  /// This device's own choices by calendar ID, without the shared ones.
  Future<Map<String, bool>> localCalendarChoices() => _readChoices();

  /// This device's choices by calendar ID plus the shared ones by
  /// [agendaCalendarShownKey] (build 367); [hiddenAgendaCalendars] reads both.
  Future<Map<String, bool>> calendarChoices() async {
    final local = await _readChoices();
    final shared = await _synced.readPrefix(agendaCalendarShownPrefix);
    if (adoptsLocalCalendarChoices && local.isNotEmpty) {
      await _adoptCalendarChoices(local, shared);
    }
    return lastChoices = {
      ...local,
      for (final MapEntry(:key, :value) in shared.entries) key: value == '1',
    };
  }

  /// The phone shares the choices it made before build 367, once, so the
  /// web starts from what the phone shows. The web does not: its own old
  /// choices were made over the phone's copy.
  bool get adoptsLocalCalendarChoices => true;

  static const _calendarChoicesAdoptedKey = 'agenda_calendar_shown_adopted';

  Future<void> _adoptCalendarChoices(
    Map<String, bool> local,
    Map<String, String> shared,
  ) async {
    final calendarList = lastCalendars;
    if (calendarList == null) return; // Next time, without a provider query.
    if (await localSetting(_calendarChoicesAdoptedKey) != null) return;
    final adopted = <String, String?>{};
    for (final calendar in calendarList) {
      final choice = local[calendar.id];
      final key = agendaCalendarShownKey(calendar);
      if (choice != null && !shared.containsKey(key)) {
        adopted[key] = choice ? '1' : '0';
      }
    }
    await _synced.writeAll(adopted);
    shared.addAll({
      for (final MapEntry(:key, :value) in adopted.entries) key: value!,
    });
    await saveLocalSetting(_calendarChoicesAdoptedKey, '1');
  }

  Future<Map<String, bool>> _readChoices() async {
    final rows =
        await (_database.select(_database.appSettings)..where(
              (setting) => setting.key.isIn([
                calendarChoicesKey,
                legacyHiddenCalendarsKey,
              ]),
            ))
            .get();
    final values = {for (final row in rows) row.key: row.value};
    try {
      final current = values[calendarChoicesKey];
      if (current != null) {
        return {
          for (final entry in (jsonDecode(current) as Map).entries)
            entry.key as String: entry.value as bool,
        };
      }
      final legacy = values[legacyHiddenCalendarsKey];
      if (legacy == null) return {};
      return {for (final id in jsonDecode(legacy) as List) id as String: false};
    } on FormatException {
      return {};
    } on TypeError {
      return {};
    }
  }

  /// Saves this device's choices by ID and shares those that change what is
  /// shown (build 367): the other devices follow.
  Future<void> saveCalendarChoices(Map<String, bool> choices) async {
    final byId = {
      for (final MapEntry(:key, :value) in choices.entries)
        if (!key.startsWith(agendaCalendarShownPrefix)) key: value,
    };
    final before = lastChoices ?? await calendarChoices();
    final shared = <String, String?>{};
    for (final calendar in lastCalendars ?? const <AgendaCalendar>[]) {
      final choice = byId[calendar.id];
      if (choice == null) continue;
      final key = agendaCalendarShownKey(calendar);
      final current =
          before[key] ?? before[calendar.id] ?? calendar.visibleBySystem;
      if (choice != current || before.containsKey(key)) {
        if (before[key] != choice) shared[key] = choice ? '1' : '0';
      }
    }
    lastChoices = {
      for (final MapEntry(:key, :value) in before.entries)
        if (key.startsWith(agendaCalendarShownPrefix)) key: value,
      ...byId,
      for (final MapEntry(:key, :value) in shared.entries) key: value == '1',
    };
    await _saveChoices(byId);
    await _synced.writeAll(shared);
  }

  Future<void> _saveChoices(Map<String, bool> choices) => _database
      .into(_database.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: calendarChoicesKey,
          value: jsonEncode(
            Map.fromEntries(
              choices.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
            ),
          ),
        ),
      );

  /// Four current/future weeks; preserve other explicitly selected views.
  Future<AgendaViewMode> viewMode() async => lastMode = await _readMode();

  Future<AgendaViewMode> _readMode() async {
    // Older keys are read once and moved to the current one: v3 may hold a
    // view removed in build 299, v2 the old month default.
    for (final key in [viewModeKey, legacyViewModeKey, 'agenda_view_mode_v2']) {
      final row = await (_database.select(
        _database.appSettings,
      )..where((setting) => setting.key.equals(key))).getSingleOrNull();
      if (row == null) continue;
      final mode = AgendaViewMode.parse(row.value);
      if (key != viewModeKey) await _saveMode(mode);
      return mode;
    }
    await _saveMode(AgendaViewMode.fourWeeks);
    return AgendaViewMode.fourWeeks;
  }

  Future<void> saveViewMode(AgendaViewMode mode) {
    lastMode = mode;
    return _saveMode(mode);
  }

  Future<void> _saveMode(AgendaViewMode mode) => _database
      .into(_database.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: viewModeKey, value: mode.name),
      );

  SyncedSettings get _synced {
    final shared = SyncedSettings.shared;
    return shared != null && identical(shared.db, _database)
        ? shared
        : SyncedSettings(_database);
  }

  Future<AgendaFilter> filter() async {
    final legacy = await (_database.select(
      _database.appSettings,
    )..where((setting) => setting.key.equals(filterKey))).getSingleOrNull();
    if (legacy != null) {
      // One-time split of the pre-352 filter into synced keys.
      var old = AgendaFilter.none;
      try {
        old = filterFromJson(jsonDecode(legacy.value) as Map);
      } on FormatException {
        old = AgendaFilter.none;
      } on TypeError {
        old = AgendaFilter.none;
      }
      await _writeFilter(old, AgendaFilter.none, force: true);
      await (_database.delete(
        _database.appSettings,
      )..where((setting) => setting.key.equals(filterKey))).go();
      return lastFilter = old;
    }
    var flags = const <Object?, Object?>{};
    final rawFlags = await _synced.read(filterFlagsKey);
    if (rawFlags != null) {
      try {
        flags = jsonDecode(rawFlags) as Map;
      } on FormatException {
        flags = const {};
      } on TypeError {
        flags = const {};
      }
    }
    final hidden = <HiddenAgendaEvent>[];
    for (final raw in (await _synced.readPrefix(hiddenEventPrefix)).values) {
      try {
        final event = HiddenAgendaEvent.fromJson(jsonDecode(raw));
        if (event != null) hidden.add(event);
      } on FormatException {
        continue;
      }
    }
    hidden.sort((a, b) => a.start.compareTo(b.start));
    try {
      return lastFilter = filterFromJson({
        ...flags,
        'hidden_events': [],
      }).copyWith(hiddenEvents: List.unmodifiable(hidden));
    } on TypeError {
      return lastFilter = AgendaFilter(
        hiddenEvents: List.unmodifiable(hidden),
        hideSembleAdmin: true,
      );
    }
  }

  /// Writes only what differs from [previous] (or everything with
  /// [force]): each hidden event is its own synced key.
  Future<void> _writeFilter(
    AgendaFilter next,
    AgendaFilter previous, {
    bool force = false,
  }) async {
    final changes = <String, String?>{};
    Map<String, Object?> flagsOf(AgendaFilter f) => {
      'hide_unanswered': f.hideUnanswered,
      'words': f.hiddenWords,
      'hide_holidays': f.hideHolidays,
      'hide_semble_admin': f.hideSembleAdmin,
    };
    final nextFlags = jsonEncode(flagsOf(next));
    if (force || nextFlags != jsonEncode(flagsOf(previous))) {
      changes[filterFlagsKey] = nextFlags;
    }
    final before = {
      for (final h in previous.hiddenEvents) h.key: jsonEncode(h.toJson()),
    };
    final after = {
      for (final h in next.hiddenEvents) h.key: jsonEncode(h.toJson()),
    };
    for (final MapEntry(:key, :value) in after.entries) {
      if (force || before[key] != value) {
        changes[hiddenEventSettingKey(key)] = value;
      }
    }
    for (final key in before.keys) {
      if (!after.containsKey(key)) changes[hiddenEventSettingKey(key)] = null;
    }
    await _synced.writeAll(changes);
  }

  /// Stored form of [AgendaFilter], also used by the Supabase backup.
  static Map<String, Object?> filterToJson(AgendaFilter filter) => {
    'hide_unanswered': filter.hideUnanswered,
    'words': filter.hiddenWords,
    'hide_holidays': filter.hideHolidays,
    'hide_semble_admin': filter.hideSembleAdmin,
    'hidden_events': [
      for (final hidden in filter.hiddenEvents) hidden.toJson(),
    ],
  };

  /// Throws [TypeError] on a malformed value.
  static AgendaFilter filterFromJson(Map<Object?, Object?> decoded) =>
      AgendaFilter(
        hideUnanswered: decoded['hide_unanswered'] as bool? ?? false,
        hiddenWords: [
          for (final word in decoded['words'] as List? ?? const [])
            word as String,
        ],
        // Absent in filters saved before build 225: on.
        hideHolidays: decoded['hide_holidays'] as bool? ?? true,
        // Absent before build 369: on, as asked by the user.
        hideSembleAdmin: decoded['hide_semble_admin'] as bool? ?? true,
        hiddenEvents: [
          for (final value in decoded['hidden_events'] as List? ?? const [])
            ?HiddenAgendaEvent.fromJson(value),
        ],
      );

  Future<void> saveFilter(AgendaFilter filter) async {
    final previous = await this.filter();
    await _writeFilter(filter, previous);
    lastFilter = filter;
  }

  /// A device-only value in `app_settings` (never synced: not in
  /// [SyncedSettings]); null when absent.
  Future<String?> localSetting(String key) async => (await (_database.select(
    _database.appSettings,
  )..where((setting) => setting.key.equals(key))).getSingleOrNull())?.value;

  Future<void> saveLocalSetting(String key, String value) => _database
      .into(_database.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value),
      );

  Future<String?> lastEventCalendar() async =>
      (await (_database.select(_database.appSettings)
                ..where((setting) => setting.key.equals(lastEventCalendarKey)))
              .getSingleOrNull())
          ?.value;

  /// Writes [draft] into its phone calendar with the system IANA time zone;
  /// the account's own sync uploads it. Returns the new event id.
  Future<String> createEvent(AgendaEventDraft draft) async {
    final id = await _calendar.createEvent(
      calendarId: draft.calendarId,
      title: draft.title.trim(),
      startDate: draft.start,
      endDate: draft.end,
      isAllDay: draft.allDay,
      timeZone: draft.timeZone,
      location: _blankToNull(draft.location),
      description: _blankToNull(draft.notes),
      recurrenceRule: recurrenceRuleFor(draft),
    );
    invalidateEventCache();
    // The default calendar changes only by explicit choice (Agenda ›
    // Calendari): remembering the last one used let an assistant event move
    // + and exports to "✨ Assistente" (build 211).
    return id;
  }

  /// Todo's own calendar, created on first use from an explicit action
  /// (a new event or a copy edited in Todo). Null where it cannot exist.
  Future<AgendaCalendar?> localCalendar({bool create = true}) async {
    final existing = (await calendars())
        .where((calendar) => calendar.localOnly)
        .firstOrNull;
    if (existing != null || !create) return existing;
    await _calendar.createCalendar(
      name: localCalendarName,
      colorHex: '#616161',
      platformOptions: const CreateCalendarOptionsAndroid(
        accountName: localAccountName,
      ),
    );
    return (await calendars()).where((calendar) => calendar.localOnly).first;
  }

  /// Retry-safe provider copy, then the independent local visibility choice.
  /// The provider stores the identity with the event, closing the crash window.
  Future<void> copyInTodo(AgendaEntry entry, AgendaEventDraft draft) async {
    final problem = draft.problem;
    if (problem != null) throw ArgumentError(problem);
    final zone = await deviceZoneLabel();
    final zoneId = zone?.split(' · ').first;
    if (!draft.allDay && (draft.timeZone ?? zoneId) == null) {
      throw StateError('Unknown time zone');
    }
    int instant(DateTime value) => draft.allDay
        ? DateTime.utc(
            value.year,
            value.month,
            value.day,
          ).millisecondsSinceEpoch
        : value.millisecondsSinceEpoch;
    await _channel.invokeMethod<String>('copyLocalEvent', {
      'calendarId': draft.calendarId,
      'event': {
        'copy_key':
            'todo-copy:${sha256.convert(utf8.encode(entry.instanceId))}',
        'title': draft.title.trim(),
        'dtstart': instant(draft.start),
        'dtend': instant(draft.end),
        'all_day': draft.allDay ? 1 : 0,
        'tz': draft.allDay ? 'UTC' : (draft.timeZone ?? zoneId),
        'location': draft.location ?? '',
        'description': draft.notes ?? '',
        'rrule': recurrenceRuleFor(draft)?.rruleString,
      },
    });
    invalidateEventCache();
    await hideEvent(entry);
  }

  /// Hides [entry] in Todo only, or with [series] every event with its
  /// title; the calendar it comes from is not touched.
  Future<void> hideEvent(AgendaEntry entry, {bool series = false}) async {
    final current = lastFilter ?? await filter();
    await saveFilter(
      current.hiding(
        HiddenAgendaEvent(
          key: series ? agendaTitleKey(entry.title) : entry.key,
          title: entry.title,
          start: entry.start,
          allDay: entry.allDay,
        ),
        AppClock.now(),
      ),
    );
  }

  Future<void> showHiddenEvent(String key) async =>
      saveFilter((lastFilter ?? await filter()).showing(key));

  static String? _blankToNull(String? value) =>
      value == null || value.trim().isEmpty ? null : value.trim();

  /// IANA id and offset of the phone's zone, e.g. `Europe/London · UTC+1`.
  /// Null when the platform cannot tell: the UI says so instead of guessing.
  Future<String?> deviceZoneLabel() async {
    try {
      final value = await _channel.invokeMapMethod<String, Object?>(
        'deviceZone',
      );
      final id = value?['id'] as String?;
      final offset = value?['offsetSeconds'] as int?;
      if (id == null || offset == null) return null;
      return lastZoneLabel = zoneLabel(id, offset);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<List<String>> timeZones() async =>
      (await _channel.invokeListMethod<String>('timeZones')) ?? const [];

  /// Civil input in a selected IANA zone. Reject gaps and ambiguous clock times.
  Future<AgendaEventDraft> resolveTimeZone(AgendaEventDraft draft) async {
    if (draft.allDay || draft.timeZone == null) return draft;
    String wall(DateTime d) => DateTime.utc(
      d.year,
      d.month,
      d.day,
      d.hour,
      d.minute,
    ).toIso8601String().replaceFirst('Z', '');
    final value = await _channel
        .invokeMapMethod<String, Object?>('resolveZone', {
          'zone': draft.timeZone,
          'start': wall(draft.start),
          'end': wall(draft.end),
          if (draft.repeatUntil != null) 'until': draft.repeatUntil.toString(),
        });
    return AgendaEventDraft(
      calendarId: draft.calendarId,
      title: draft.title,
      start: DateTime.fromMillisecondsSinceEpoch(
        value!['start'] as int,
        isUtc: true,
      ),
      end: DateTime.fromMillisecondsSinceEpoch(
        value['end'] as int,
        isUtc: true,
      ),
      location: draft.location,
      notes: draft.notes,
      repeat: draft.repeat,
      repeatUntil: draft.repeatUntil,
      timeZone: draft.timeZone,
      repeatUntilInstant: value['until'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              value['until'] as int,
              isUtc: true,
            ),
    );
  }

  /// Full occurrence for the edit form, including notes the Agenda never
  /// keeps in memory. Null when the event no longer exists.
  Future<AgendaEventDraft?> draftFor(String instanceId) async {
    final event = await _calendar.getEvent(instanceId);
    if (event == null) return null;
    return AgendaEventDraft(
      calendarId: event.calendarId,
      title: event.title,
      start: event.startDate,
      end: event.endDate,
      allDay: event.isAllDay,
      location: event.location,
      notes: event.description,
    );
  }

  /// Applies [draft] to one occurrence, or with [series] to every occurrence
  /// (the series moves by the same wall-clock shift as this occurrence).
  Future<void> updateEvent(
    String instanceId,
    AgendaEventDraft draft, {
    bool series = false,
  }) async {
    Patch<String> patch(String? value) => _blankToNull(value) == null
        ? const Patch.clear()
        : Patch.set(_blankToNull(value)!);
    if (series) {
      await _calendar.updateRecurring(
        await _seriesInstance(instanceId),
        EventSpan.allEvents,
        title: draft.title.trim(),
        start: draft.start,
        duration: draft.end.difference(draft.start),
        isAllDay: draft.allDay,
        timeZone: draft.timeZone,
        location: patch(draft.location),
        description: patch(draft.notes),
      );
    } else {
      await _calendar.updateEvent(
        instanceId: instanceId,
        title: draft.title.trim(),
        startDate: draft.start,
        endDate: draft.end,
        isAllDay: draft.allDay,
        timeZone: draft.timeZone,
        location: patch(draft.location),
        description: patch(draft.notes),
      );
    }
    invalidateEventCache();
  }

  /// Deletes one occurrence, or with [series] the whole series.
  Future<void> deleteEvent(String instanceId, {bool series = false}) async {
    final occurrence = await _seriesInstance(instanceId);
    if (series) {
      await _calendar.deleteRecurring(occurrence, EventSpan.allEvents);
    } else if (occurrence != instanceId) {
      // A changed occurrence: mark its exception canceled. Deleting the
      // row would bring the original occurrence back.
      final changed = await _channel.invokeMethod<int>('cancelOccurrence', {
        'eventId': instanceId,
      });
      if (changed != 1) throw StateError('Occurrence not canceled');
    } else {
      await _calendar.deleteEvent(instanceId: instanceId);
    }
    invalidateEventCache();
  }

  /// [instanceId] itself, or for a changed occurrence (listed under its own
  /// bare id) the plugin id of the series slot it replaced.
  Future<String> _seriesInstance(String instanceId) async {
    if (instanceId.contains('@')) return instanceId;
    try {
      return await _channel.invokeMethod<String>('seriesOccurrence', {
            'eventId': instanceId,
          }) ??
          instanceId;
    } on MissingPluginException {
      return instanceId;
    }
  }

  /// Todo tasks flagged "Mostra in agenda" in [first, first + days).
  Future<List<AgendaTaskItem>> tasks(CivilDate first, int days) async {
    final result = await taskLinks.tasksBetween(first, days);
    if (_tasks.length >= _maxCachedRanges) _tasks.clear();
    return _tasks['$first|$days'] = result;
  }

  List<AgendaTaskItem>? cachedTasks(CivilDate first, int days) =>
      _tasks['$first|$days'];

  /// Plugin rule for a new event's repetition; the weekday or day of month
  /// is implicit from the start, as Android's calendar expects.
  static RecurrenceRule? recurrenceRuleFor(AgendaEventDraft draft) {
    final until = draft.repeatUntil;
    // Inclusive last day: the end of that civil day, in UTC as RRULE wants.
    final end = until == null
        ? null
        : UntilEnd(
            draft.repeatUntilInstant ??
                DateTime(
                  until.year,
                  until.month,
                  until.day,
                  23,
                  59,
                  59,
                ).toUtc(),
          );
    return switch (draft.repeat) {
      AgendaRepeat.none => null,
      AgendaRepeat.daily => DailyRecurrence(end: end),
      AgendaRepeat.weekdays => WeeklyRecurrence(
        daysOfWeek: const [
          DayOfWeek.monday,
          DayOfWeek.tuesday,
          DayOfWeek.wednesday,
          DayOfWeek.thursday,
          DayOfWeek.friday,
        ],
        end: end,
      ),
      AgendaRepeat.weekly => WeeklyRecurrence(end: end),
      AgendaRepeat.monthly => MonthlyByDate(end: end),
      AgendaRepeat.yearly => YearlyByDate(end: end),
    };
  }

  /// Events whose title contains [text] in the calendars shown in Agenda
  /// (filters applied), from a year ago to two years ahead. Empty without
  /// calendar access. Nothing is stored.
  Future<List<AgendaEntry>> searchEvents(String text, DateTime now) async {
    final query = text.trim();
    if (query.length < 2 || await access() != AgendaAccess.granted) {
      return const [];
    }
    final calendarList = lastCalendars ?? await calendars();
    final hidden = hiddenAgendaCalendars(
      calendarList,
      lastChoices ?? await calendarChoices(),
      hideHolidays: (lastFilter ?? await filter()).hideHolidays,
    );
    final ids = [
      for (final calendar in calendarList)
        if (!hidden.contains(calendar.id)) calendar.id,
    ];
    if (ids.isEmpty) return const [];
    final rows =
        await _channel.invokeListMethod<Map<Object?, Object?>>('instances', {
          'start': DateTime(
            now.year - 1,
            now.month,
            now.day,
          ).millisecondsSinceEpoch,
          'end': DateTime(
            now.year + 2,
            now.month,
            now.day,
          ).millisecondsSinceEpoch,
          'calendarIds': ids,
          'titleQuery': query,
        }) ??
        const [];
    return orderSearchResults(
      mergeAgendaEntries(
        events: [for (final row in rows) agendaEventFromRow(row)],
        calendars: calendarList,
        hiddenCalendarIds: hidden,
        filter: lastFilter ?? await filter(),
      ),
      now,
    );
  }

  /// Explicit choice of the calendar for new events (Agenda › Calendari);
  /// the same key also remembers the last calendar used.
  Future<void> saveEventCalendar(String calendarId) => _database
      .into(_database.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: lastEventCalendarKey,
          value: calendarId,
        ),
      );

  /// Calendar chosen for ✨ assistant events, or null to use the same as +.
  Future<String?> aiEventCalendar() async =>
      (await (_database.select(_database.appSettings)
                ..where((setting) => setting.key.equals(aiEventCalendarKey)))
              .getSingleOrNull())
          ?.value;

  Future<void> saveAiEventCalendar(String? calendarId) async {
    if (calendarId == null) {
      await (_database.delete(
        _database.appSettings,
      )..where((setting) => setting.key.equals(aiEventCalendarKey))).go();
      return;
    }
    await _database
        .into(_database.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: aiEventCalendarKey,
            value: calendarId,
          ),
        );
  }

  /// Agenda days outside the Agenda view (Today strip, day page from Today):
  /// calendars shown, filters and flagged tasks, as the Agenda shows them.
  /// Empty without calendar access.
  ///
  /// [filter] replaces the user's filter (the web copy, build 366).
  Future<List<AgendaDay>> agendaDays(
    CivilDate first,
    int count, {
    AgendaFilter Function(AgendaFilter user)? filter,
  }) async {
    if (await access() != AgendaAccess.granted) {
      return [
        for (var i = 0; i < count; i++) AgendaDay(first.addDays(i), const []),
      ];
    }
    final calendarList = lastCalendars ?? await calendars();
    final user = lastFilter ?? await this.filter();
    final hidden = hiddenAgendaCalendars(
      calendarList,
      lastChoices ?? await calendarChoices(),
      hideHolidays: user.hideHolidays,
    );
    final found =
        await events(first.asLocalDate, first.addDays(count).asLocalDate, [
          for (final calendar in calendarList)
            if (!hidden.contains(calendar.id)) calendar.id,
        ]);
    return buildAgenda(
      events: found,
      tasks: await tasks(first, count),
      calendars: calendarList,
      hiddenCalendarIds: hidden,
      filter: filter == null ? user : filter(user),
      first: first,
      days: count,
    );
  }
}
