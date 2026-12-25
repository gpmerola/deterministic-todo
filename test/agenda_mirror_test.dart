import 'dart:io';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_mirror.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/agenda_web_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:deterministic_todo/ui/views/agenda_weeks_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const first = CivilDate(2026, 10, 5);
const calendar = AgendaCalendar(
  id: 'cal',
  name: 'Personale',
  accountName: 'me@example.com',
  colorHex: '#039BE5',
  writable: true,
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('la copia contiene ogni evento una volta, senza attività', () {
    final days = buildAgenda(
      events: [
        AgendaSourceEvent(
          instanceId: 'night',
          calendarId: 'cal',
          title: 'Turno',
          start: DateTime(2026, 10, 5, 22),
          end: DateTime(2026, 10, 6, 2),
          allDay: false,
          description: 'https://teams.microsoft.com/l/meetup-join/x',
        ),
        AgendaSourceEvent(
          instanceId: 'congress',
          calendarId: 'cal',
          title: 'Congresso',
          start: DateTime(2026, 10, 6),
          end: DateTime(2026, 10, 8),
          allDay: true,
        ),
      ],
      tasks: const [
        AgendaTaskItem(id: 't', title: 'Slide', date: CivilDate(2026, 10, 5)),
      ],
      calendars: const [calendar],
      hiddenCalendarIds: const {},
      first: first,
      days: 3,
    );
    final payload = buildAgendaMirror(
      days: days,
      calendars: const [calendar],
      first: first,
      count: 3,
      deviceId: 'device',
      zoneLabel: 'Europe/London · UTC+1',
      taskLinks: {'task:t', 'series:s'},
    );
    final events = payload['events']! as List<Map<String, Object?>>;
    // The night shift spans two days but is sent once; the task is not sent.
    expect(events.map((e) => e['instance_key']), ['night', 'congress']);
    expect(
      events.first['starts_at'],
      DateTime(2026, 10, 5, 22).toUtc().toIso8601String(),
    );
    expect(events.first['meeting_provider'], 'Teams');
    expect(events.last['start_date'], '2026-10-06');
    expect(events.last['end_date'], '2026-10-08');
    expect(events.first.containsKey('start_date'), isFalse);
    expect(payload['task_links'], ['series:s', 'task:t']);
    expect(payload['calendars'], [
      {
        'key': 'cal',
        'name': 'Personale',
        'account': 'me@example.com',
        'color': '#039BE5',
        'writable': true,
      },
    ]);
    expect(
      payload['window_end'],
      first.addDays(3).asLocalDate.toUtc().toIso8601String(),
    );
  });

  test('la copia arriva a 24 mesi, e il lavoro in background con lei', () {
    const today = CivilDate(2026, 12, 25);
    final last = today.addDays(AgendaMirror.daysAhead);
    expect(
      last.compareTo(const CivilDate(2028, 12, 25)),
      greaterThanOrEqualTo(0),
    );
    // The week view of the Calendar reaches as far as the copy.
    expect(AgendaWeeksView.pagesAhead * 7, greaterThan(AgendaMirror.daysAhead));
    final java = File(
      'android/app/src/main/java/app/deterministic/todo/deterministic_todo/'
      'AgendaBackground.java',
    ).readAsStringSync();
    final window = RegExp(r'now, (\d+), (\d+)\);').firstMatch(java)!;
    expect(int.parse(window[1]!), greaterThan(AgendaMirror.daysBack));
    expect(int.parse(window[2]!), greaterThan(AgendaMirror.daysAhead));
  });

  test('con troppi eventi la copia finisce prima, a giorni interi', () {
    final days = buildAgenda(
      events: [
        for (var day = 0; day < 5; day++)
          for (var i = 0; i < 2; i++)
            AgendaSourceEvent(
              instanceId: '$day-$i',
              calendarId: 'cal',
              title: 'Evento $day $i',
              start: DateTime(2026, 10, 5 + day, 9 + i),
              end: DateTime(2026, 10, 5 + day, 10 + i),
              allDay: false,
            ),
      ],
      calendars: const [calendar],
      hiddenCalendarIds: const {},
      first: first,
      days: 5,
    );
    final payload = buildAgendaMirror(
      days: days,
      calendars: const [calendar],
      first: first,
      count: 5,
      deviceId: 'device',
      zoneLabel: null,
      taskLinks: const {},
      maxEvents: 5,
    );
    expect(payload['events'], hasLength(4));
    expect(
      payload['window_end'],
      first.addDays(2).asLocalDate.toUtc().toIso8601String(),
    );
  });

  test('24 mesi pieni si preparano in fretta', () {
    final clock = Stopwatch()..start();
    final days = buildAgenda(
      events: [
        for (var i = 0; i < 3000; i++)
          AgendaSourceEvent(
            instanceId: '$i',
            calendarId: 'cal',
            title: 'Evento $i',
            start: DateTime(2026, 10, 5 + i ~/ 4, 8 + i % 4),
            end: DateTime(2026, 10, 5 + i ~/ 4, 9 + i % 4),
            allDay: false,
          ),
      ],
      calendars: const [calendar],
      hiddenCalendarIds: const {},
      first: first,
      days: 762,
    );
    final payload = buildAgendaMirror(
      days: days,
      calendars: const [calendar],
      first: first,
      count: 762,
      deviceId: 'device',
      zoneLabel: null,
      taskLinks: const {},
    );
    clock.stop();
    expect(payload['events'], hasLength(3000));
    debugPrint('copia di 24 mesi: ${clock.elapsedMilliseconds} ms');
    expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('la copia segna «Nuovi eventi in» senza il calendario AI', () {
    const other = AgendaCalendar(
      id: 'ai',
      name: '✨ Assistente',
      accountName: 'me@example.com',
      writable: true,
    );
    final payload = buildAgendaMirror(
      days: const [],
      calendars: const [calendar, other],
      first: first,
      count: 1,
      deviceId: 'device',
      zoneLabel: null,
      taskLinks: const {},
      mainCalendarId: 'cal',
    );
    final rows = payload['calendars']! as List<Map<String, Object?>>;
    expect(rows.first['main'], isTrue);
    expect(rows.first.containsKey('ai'), isFalse);
    expect(rows.last.containsKey('ai'), isFalse);
    expect(rows.last.containsKey('main'), isFalse);
  });

  test('sul Web le righe tornano eventi, giornate intere comprese', () {
    final timed = WebAgendaService.fromRow({
      'instance_key': 'e1',
      'calendar_keys': ['cal', 'other'],
      'title': 'TNG',
      'starts_at': '2026-10-08T14:30:00Z',
      'ends_at': '2026-10-08T15:30:00Z',
      'all_day': false,
      'meeting_url': 'https://teams.microsoft.com/l/meetup-join/x',
      'is_organizer': false,
    });
    expect(timed.calendarId, 'cal');
    expect(timed.start, DateTime.utc(2026, 10, 8, 14, 30).toLocal());
    expect(findMeetingLink(timed)?.provider, 'Teams');
    expect(timed.isOrganizer, isFalse);
    final allDay = WebAgendaService.fromRow({
      'instance_key': 'e2',
      'calendar_keys': ['cal'],
      'title': 'Congresso',
      'starts_at': '2026-10-05T23:00:00Z',
      'ends_at': '2026-10-07T23:00:00Z',
      'all_day': true,
      'start_date': '2026-10-06',
      'end_date': '2026-10-08',
    });
    expect(allDay.start, DateTime(2026, 10, 6));
    expect(allDay.end, DateTime(2026, 10, 8));
  });

  testWidgets('senza scrittura né app calendario restano solo i dettagli', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = _ReadOnlyService(db);
    await service.saveViewMode(AgendaViewMode.twoWeeks);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda-new-event')), findsNothing);
    expect(
      find.textContaining('Copia dal telefono · 5 ott 09:00'),
      findsOneWidget,
    );
    await openEvent(tester, 'Riunione');
    expect(find.byKey(const ValueKey('agenda-sheet-edit')), findsNothing);
    expect(find.byKey(const ValueKey('agenda-sheet-delete')), findsNothing);
    expect(find.text('Apri nel calendario'), findsNothing);
    expect(find.textContaining('Calendario in sola lettura'), findsOneWidget);
  });

  testWidgets('senza copia spiega cosa fare', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = _ReadOnlyService(db)..mirrored = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('copia inviata dal telefono'), findsOneWidget);
  });
}

class _ReadOnlyService extends AndroidAgendaService {
  _ReadOnlyService(super.database);
  bool mirrored = true;

  @override
  bool get canWrite => false;

  @override
  bool get canOpenInSystem => false;

  @override
  bool get mirrorNeedsAttention => true;
  @override
  String? get mirrorLabel => 'Copia dal telefono · 5 ott 09:00';

  @override
  Future<AgendaAccess> access() async =>
      mirrored ? AgendaAccess.granted : AgendaAccess.noMirror;

  @override
  Future<String?> deviceZoneLabel() async =>
      lastZoneLabel = 'Europe/London · UTC+1';

  @override
  Future<List<AgendaCalendar>> calendars() async => lastCalendars = const [
    AgendaCalendar(id: 'cal', name: 'Personale', accountName: ''),
  ];

  @override
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) async => [
    AgendaSourceEvent(
      instanceId: 'r',
      calendarId: 'cal',
      title: 'Riunione',
      start: DateTime(2026, 10, 5, 11),
      end: DateTime(2026, 10, 5, 12),
      allDay: false,
    ),
  ];
}

/// Grids open the day first (build 300): the event's sheet is a second tap.
Future<void> openEvent(WidgetTester tester, String title) async {
  await tester.tap(find.text(title).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(title).last);
  await tester.pumpAndSettle();
}
