import 'dart:async';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/calendar_shortcut_service.dart';
import 'package:deterministic_todo/ui/views/agenda_day_view.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'agenda_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  const first = CivilDate(2026, 10, 5);
  Future<FakeAgendaService> listWith(
    WidgetTester tester,
    List<AgendaSourceEvent> events,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, events)..writableCalendars = true;
    await service.saveViewMode(AgendaViewMode.twoWeeks);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return service;
  }

  testWidgets('modifica un evento dal dettaglio', (tester) async {
    final service = await listWith(tester, [
      AgendaSourceEvent(
        instanceId: '7',
        calendarId: 'gmail',
        title: 'Palestra',
        start: DateTime(2026, 10, 5, 18),
        end: DateTime(2026, 10, 5, 19),
        allDay: false,
        timeZone: 'Europe/Rome',
        eventZoneTimes: '19:00–20:00',
      ),
    ]);
    await openEvent(tester, 'Palestra');
    expect(
      find.textContaining('Orario originale 19:00–20:00 Europe/Rome'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('agenda-sheet-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Modifica evento'), findsOneWidget);
    expect(find.text('Note complete'), findsOneWidget);
    expect(find.text('Fuso orario: Europe/London · UTC+1'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('agenda-event-title')),
      'Palestra con Luca',
    );
    await tester.tap(find.byKey(const ValueKey('agenda-event-save')));
    await tester.pumpAndSettle();
    final (id, draft, series) = service.updates.single;
    expect((id, series), ('7', false));
    expect(draft.title, 'Palestra con Luca');
    expect(draft.start, DateTime(2026, 10, 5, 18));
    expect(draft.end, DateTime(2026, 10, 5, 19));
    expect(find.text('Evento aggiornato.'), findsNothing);
  });

  testWidgets('elimina una serie solo dopo la scelta esplicita', (
    tester,
  ) async {
    final service = await listWith(tester, [
      AgendaSourceEvent(
        instanceId: '9@1759654800000',
        calendarId: 'gmail',
        title: 'Corso',
        start: DateTime(2026, 10, 5, 9),
        end: DateTime(2026, 10, 5, 10),
        allDay: false,
      ),
      AgendaSourceEvent(
        instanceId: '10',
        calendarId: 'gmail',
        title: 'Cena',
        start: DateTime(2026, 10, 5, 20),
        end: DateTime(2026, 10, 5, 21),
        allDay: false,
      ),
    ]);
    await openEvent(tester, 'Corso');
    await tester.tap(find.byKey(const ValueKey('agenda-sheet-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-scope-series')));
    await tester.pumpAndSettle();
    expect(service.deletions, [('9@1759654800000', true)]);

    await openEvent(tester, 'Cena');
    await tester.tap(find.byKey(const ValueKey('agenda-sheet-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(service.deletions, hasLength(1));
  });

  testWidgets('il tocco sulla notifica Semble apre l evento o il giorno', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final start = DateTime(2026, 10, 7, 11);
    final service = FakeAgendaService(db, [
      event('t', 'gmail', 'Test', start, start.add(const Duration(hours: 1))),
    ]);
    final launch = ValueNotifier<CalendarLaunch?>(
      CalendarLaunch(start, single: true),
    );
    addTearDown(launch.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first, launch: launch),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Straight to the sheet, consumed once.
    expect(launch.value, isNull);
    expect(find.byKey(const ValueKey('agenda-sheet-more')), findsOneWidget);
    Navigator.of(tester.element(find.byType(AgendaView))).pop();
    await tester.pumpAndSettle();
    // Several events: the day of the first.
    launch.value = CalendarLaunch(start, single: false);
    await tester.pumpAndSettle();
    expect(launch.value, isNull);
    expect(find.byType(AgendaDayPage), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda-sheet-more')), findsNothing);
  });

  testWidgets('gli inviti altrui non si modificano', (tester) async {
    await listWith(tester, [
      AgendaSourceEvent(
        instanceId: '11',
        calendarId: 'gmail',
        title: 'Riunione esterna',
        start: DateTime(2026, 10, 5, 9),
        end: DateTime(2026, 10, 5, 10),
        allDay: false,
        isOrganizer: false,
      ),
    ]);
    await openEvent(tester, 'Riunione esterna');
    expect(find.byKey(const ValueKey('agenda-sheet-edit')), findsNothing);
    expect(find.byKey(const ValueKey('agenda-sheet-delete')), findsNothing);
    expect(find.textContaining('Invito di un altro organizzatore'), findsOne);
  });

  test('legge le righe native senza descrizioni complete', () {
    final entry = agendaEventFromRow({
      'instanceId': '42@1759654800000',
      'calendarId': 'kcl',
      'title': 'Supervisione',
      'location': null,
      'links': 'https://teams.microsoft.com/l/meetup-join/abc',
      'start': DateTime(2026, 10, 5, 9).millisecondsSinceEpoch,
      'end': DateTime(2026, 10, 5, 10).millisecondsSinceEpoch,
      'allDay': false,
      'canceled': false,
      'timeZone': 'Europe/Rome',
      'eventZoneTimes': '10:00–11:00',
      'organizer': false,
    });
    expect(entry.start, DateTime(2026, 10, 5, 9));
    expect(entry.timeZone, 'Europe/Rome');
    expect(entry.eventZoneTimes, '10:00–11:00');
    expect(entry.isOrganizer, isFalse);
    expect(findMeetingLink(entry)?.provider, 'Teams');
    expect(
      agendaEventFromRow({
        'instanceId': '1',
        'calendarId': 'kcl',
        'title': null,
        'start': 0,
        'end': 0,
      }).title,
      '',
    );
  });

  testWidgets('riaprendo mostra subito i dati e poi li aggiorna', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, [
      event(
        'k1',
        'kcl',
        'Supervisione',
        DateTime(2026, 10, 5, 9),
        DateTime(2026, 10, 5, 10),
      ),
    ]);
    Widget app() => MaterialApp(
      home: Scaffold(
        body: AgendaView(service: service, today: first),
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.textContaining('Supervisione'), findsOneWidget);

    // Leave Agenda, then come back while the provider is slow.
    await tester.pumpWidget(const SizedBox());
    service.gate = Completer<void>();
    await tester.pumpWidget(app());
    final readsBefore = service.requestedCalendars.length;
    await tester.pump();
    expect(find.textContaining('Supervisione'), findsOneWidget);

    service.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Supervisione'), findsOneWidget);
    // The visible months were read again in the background.
    expect(service.requestedCalendars.length, greaterThan(readsBefore));
  });

  testWidgets('chiede il permesso senza leggere calendari', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, const [])
      ..currentAccess = AgendaAccess.askable;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Consenti accesso al calendario'), findsOneWidget);
    expect(service.requestedCalendars, isEmpty);

    await tester.tap(find.text('Consenti accesso al calendario'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda-mode')), findsOneWidget);
    expect(service.requestedCalendars, isNotEmpty);
  });
}
