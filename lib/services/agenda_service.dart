import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

import '../data/local/database.dart';
import '../data/local_settings.dart';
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
/// Only Monday-first grids remain: 3 days and Week were removed and 3 weeks
/// brought back at the user's request (build 395).
enum AgendaViewMode {
  twoWeeks,
  threeWeeks,
  fourWeeks;

  /// A saved or restored name; removed views (Month and List in build 299,
  /// 3 days and Week in build 395) and unknown names open 4 weeks.
  static AgendaViewMode parse(String? name) =>
      values.firstWhere((mode) => mode.name == name, orElse: () => fourWeeks);

  int get gridWeeks => switch (this) {
    twoWeeks => 2,
    threeWeeks => 3,
    fourWeeks => 4,
  };
}

/// Shared visibility, preferences and linked tasks. The two platforms
/// supply their own event transport and never inherit each other's I/O.
abstract class AgendaService {
  AgendaService(this._database);
  Future<AgendaAccess> access();
  Future<AgendaAccess> requestAccess();
  Future<void> openSystemSettings();
  Future<List<AgendaCalendar>> calendars();
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  );
  Future<void> openEvent(String instanceId);
  Future<String> createEvent(AgendaEventDraft draft);
  Future<AgendaCalendar?> localCalendar({bool create = true});
  Future<String?> deviceZoneLabel();
  Future<AgendaEventDraft?> draftFor(String instanceId);
  Future<void> updateEvent(
    String instanceId,
    AgendaEventDraft draft, {
    bool series = false,
  });
  Future<void> deleteEvent(String instanceId, {bool series = false});
  Future<List<AgendaEntry>> searchEvents(String text, DateTime now);

  /// [force]: the user's pull, not throttled natively (build 390).
  Future<void> requestCloudSync({bool force = false});
  Future<String?> providerRevision() async => null;
  void invalidateEventCache() {}
  List<AgendaSourceEvent>? cachedEvents(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) => null;
  Future<List<String>> timeZones() async => const [];
  Future<AgendaEventDraft> resolveTimeZone(AgendaEventDraft draft) async =>
      draft;
  Future<void> copyInTodo(AgendaEntry entry, AgendaEventDraft draft) async =>
      throw UnsupportedError('Local calendar unavailable');

  /// `{calendarId: shown}` chosen in Agenda; device-local, never synced.
  static const calendarChoicesKey = 'agenda_calendar_choices';

  /// Version 3 migrates the former month default to four weeks once.
  static const viewModeKey = 'agenda_view_mode_v4';

  /// Before build 299: may hold a view that is no longer offered.
  static const legacyViewModeKey = 'agenda_view_mode_v3';

  /// The user's main calendar ("Nuovi eventi in"), used by + and by task
  /// exports; set only explicitly.
  static const lastEventCalendarKey = 'agenda_last_event_calendar';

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
  bool get mirrorNeedsAttention => false;

  /// Web changes the phone could not apply, until dismissed.
  List<AgendaRequest> get failedRequests => const [];

  Future<void> dismissRequest(String id) async {}

  /// Queues a refused web request again (web only).
  Future<void> retryRequest(String id) async {}

  /// Calendars, hidden ids and filter as the Calendar applies them. With
  /// [cached] the last results in memory are preferred; without, work
  /// outside the view (reminders, urgent visits, Semble alerts) reads
  /// storage afresh.
  Future<AgendaVisibility> visibility({bool cached = true}) async {
    final all = (cached ? lastCalendars : null) ?? await calendars();
    final user = (cached ? lastFilter : null) ?? await filter();
    return AgendaVisibility(
      all,
      hiddenAgendaCalendars(
        all,
        (cached ? lastChoices : null) ?? await calendarChoices(),
        hideHolidays: user.hideHolidays,
      ),
      user,
    );
  }

  /// Calendars not shown here (choices, system setting, holidays).
  Future<Set<String>> hiddenCalendarIds() async => (await visibility()).hidden;

  /// Calendars shown in Agenda (choices applied), from memory or storage.
  Future<List<AgendaCalendar>> shownCalendars() async {
    final seen = await visibility();
    return [
      for (final calendar in seen.calendars)
        if (!seen.hidden.contains(calendar.id)) calendar,
    ];
  }

  /// Last results, kept in memory only so reopening Agenda paints at once and
  /// then revalidates. Never written to disk.
  List<AgendaCalendar>? lastCalendars;
  Map<String, bool>? lastChoices;
  AgendaViewMode? lastMode;
  AgendaFilter? lastFilter;
  String? lastZoneLabel;
  final Map<String, List<AgendaTaskItem>> _tasks = {};
  static const eventCacheLifetime = Duration(minutes: 2);

  late final taskLinks = AgendaTaskLinks(_database);
  static const maxCachedRanges = 64;

  Map<String, String>? lastColors;

  /// Colours the user picked, by calendar id.
  Future<Map<String, String>> calendarColors() async {
    final colors = _decoded<Map<String, String>>(
      await localSetting(calendarColorsKey),
      (json) => {
        for (final entry in (json as Map).entries)
          entry.key as String: entry.value as String,
      },
      {},
    );
    return lastColors = colors;
  }

  /// [raw] JSON read by [read]; [fallback] when absent or malformed.
  static T _decoded<T>(String? raw, T Function(Object? json) read, T fallback) {
    if (raw == null) return fallback;
    try {
      return read(jsonDecode(raw));
    } on FormatException {
      return fallback;
    } on TypeError {
      return fallback;
    }
  }

  /// [map] as JSON with sorted keys, so equal maps save equal text.
  static String _sortedJson(Map<String, Object> map) => jsonEncode(
    Map.fromEntries(
      map.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    ),
  );

  Future<void> saveCalendarColors(Map<String, String> colors) {
    lastColors = Map.of(colors);
    lastCalendars = null;
    return saveLocalSetting(calendarColorsKey, _sortedJson(colors));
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
    final current = await localSetting(calendarChoicesKey);
    if (current != null) {
      return _decoded(
        current,
        (json) => {
          for (final entry in (json as Map).entries)
            entry.key as String: entry.value as bool,
        },
        {},
      );
    }
    return _decoded(
      await localSetting(legacyHiddenCalendarsKey),
      (json) => {for (final id in json as List) id as String: false},
      {},
    );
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

  Future<void> _saveChoices(Map<String, bool> choices) =>
      saveLocalSetting(calendarChoicesKey, _sortedJson(choices));

  /// Four current/future weeks; preserve other explicitly selected views.
  Future<AgendaViewMode> viewMode() async => lastMode = await _readMode();

  Future<AgendaViewMode> _readMode() async {
    // Older keys are read once and moved to the current one: v3 may hold a
    // view removed in build 299, v2 the old month default.
    for (final key in [viewModeKey, legacyViewModeKey, 'agenda_view_mode_v2']) {
      final value = await localSetting(key);
      if (value == null) continue;
      final mode = AgendaViewMode.parse(value);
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

  Future<void> _saveMode(AgendaViewMode mode) =>
      saveLocalSetting(viewModeKey, mode.name);

  SyncedSettings get _synced => SyncedSettings.forDatabase(_database);

  Future<AgendaFilter> filter() async {
    final legacy = await localSetting(filterKey);
    if (legacy != null) {
      // One-time split of the pre-352 filter into synced keys.
      final old = _decoded(
        legacy,
        (json) => filterFromJson(json as Map),
        AgendaFilter.none,
      );
      await _writeFilter(old, AgendaFilter.none, force: true);
      await LocalSettings(_database).remove(filterKey);
      return lastFilter = old;
    }
    final flags = _decoded<Map<Object?, Object?>>(
      await _synced.read(filterFlagsKey),
      (json) => json as Map,
      const {},
    );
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
  Future<String?> localSetting(String key) =>
      LocalSettings(_database).read(key);

  Future<void> saveLocalSetting(String key, String value) =>
      LocalSettings(_database).write(key, value);

  Future<String?> lastEventCalendar() => localSetting(lastEventCalendarKey);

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

  /// Todo tasks flagged "Mostra in agenda" in [first, first + days).
  Future<List<AgendaTaskItem>> tasks(CivilDate first, int days) async {
    final result = await taskLinks.tasksBetween(first, days);
    if (_tasks.length >= maxCachedRanges) _tasks.clear();
    return _tasks['$first|$days'] = result;
  }

  List<AgendaTaskItem>? cachedTasks(CivilDate first, int days) =>
      _tasks['$first|$days'];

  /// Explicit choice of the calendar for new events (Agenda › Calendari);
  /// the same key also remembers the last calendar used.
  Future<void> saveEventCalendar(String calendarId) =>
      saveLocalSetting(lastEventCalendarKey, calendarId);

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
    final seen = await visibility();
    final (entries, linked) = await (
      events(
        first.asLocalDate,
        first.addDays(count).asLocalDate,
        seen.shownIds,
      ),
      tasks(first, count),
    ).wait;
    return buildAgenda(
      events: entries,
      tasks: linked,
      calendars: seen.calendars,
      hiddenCalendarIds: seen.hidden,
      filter: filter == null ? seen.filter : filter(seen.filter),
      first: first,
      days: count,
    );
  }
}

/// What the Calendar shows: every calendar, the hidden ones, the filter.
class AgendaVisibility {
  const AgendaVisibility(this.calendars, this.hidden, this.filter);

  final List<AgendaCalendar> calendars;
  final Set<String> hidden;
  final AgendaFilter filter;

  List<String> get shownIds => [
    for (final calendar in calendars)
      if (!hidden.contains(calendar.id)) calendar.id,
  ];
}
