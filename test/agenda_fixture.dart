import 'dart:async';

import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:flutter_test/flutter_test.dart';

const kcl = AgendaCalendar(
  id: 'kcl',
  name: 'Calendar',
  accountName: 'kcl@example.ac.uk',
  colorHex: '#0078D4',
);
const slam = AgendaCalendar(
  id: 'slam',
  name: 'Calendar',
  accountName: 'slam@example.nhs.uk',
);
const personal = AgendaCalendar(
  id: 'gmail',
  name: 'Personale',
  accountName: 'me@example.com',
);

AgendaSourceEvent event(
  String id,
  String calendar,
  String title,
  DateTime start,
  DateTime end, {
  bool allDay = false,
  bool canceled = false,
  String? description,
  String? location,
}) => AgendaSourceEvent(
  instanceId: id,
  calendarId: calendar,
  title: title,
  start: start,
  end: end,
  allDay: allDay,
  canceled: canceled,
  description: description,
  location: location,
);

final picked = <String?>[];

class FakeAgendaService extends AndroidAgendaService {
  FakeAgendaService(super.database, this.source);

  final List<AgendaSourceEvent> source;
  final requestedCalendars = <List<String>>[];
  AgendaAccess currentAccess = AgendaAccess.granted;

  @override
  Future<AgendaAccess> access() async => currentAccess;

  @override
  Future<String?> deviceZoneLabel() async =>
      lastZoneLabel = 'Europe/London · UTC+1';

  @override
  Future<AgendaAccess> requestAccess() async =>
      currentAccess = AgendaAccess.granted;

  bool writableCalendars = false;
  final createdDrafts = <AgendaEventDraft>[];
  final updates = <(String, AgendaEventDraft, bool)>[];
  final deletions = <(String, bool)>[];

  @override
  Future<AgendaEventDraft?> draftFor(String instanceId) async {
    final event = source.firstWhere((e) => e.instanceId == instanceId);
    return AgendaEventDraft(
      calendarId: event.calendarId,
      title: event.title,
      start: event.start,
      end: event.end,
      allDay: event.allDay,
      location: event.location,
      notes: 'Note complete',
    );
  }

  @override
  Future<void> updateEvent(
    String instanceId,
    AgendaEventDraft draft, {
    bool series = false,
  }) async => updates.add((instanceId, draft, series));

  @override
  Future<void> deleteEvent(String instanceId, {bool series = false}) async =>
      deletions.add((instanceId, series));

  @override
  Future<String> createEvent(AgendaEventDraft draft) async {
    createdDrafts.add(draft);
    return 'new';
  }

  /// When set, provider reads wait for it: simulates a slow provider.
  Completer<void>? gate;
  final _memory = <String, List<AgendaSourceEvent>>{};

  @override
  Future<List<AgendaCalendar>> calendars() async =>
      lastCalendars = writableCalendars
      ? const [
          kcl,
          AgendaCalendar(
            id: 'gmail',
            name: 'Personale',
            accountName: 'me@example.com',
            writable: true,
            isGooglePrimary: true,
          ),
          slam,
        ]
      : const [kcl, personal, slam];

  @override
  List<AgendaSourceEvent>? cachedEvents(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) => _memory['$start|$end|$calendarIds'];

  @override
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) async {
    requestedCalendars.add(calendarIds);
    await gate?.future;
    return _memory['$start|$end|$calendarIds'] = [
      for (final event in source)
        if (calendarIds.contains(event.calendarId) &&
            event.start.isBefore(end) &&
            event.end.isAfter(start))
          event,
    ];
  }
}

/// Grids open the day first (build 300): the event's sheet is a second tap.
Future<void> openEvent(WidgetTester tester, String title) async {
  await tester.tap(find.text(title).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).last);
  await tester.pumpAndSettle();
}
