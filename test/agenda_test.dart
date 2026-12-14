import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:deterministic_todo/ui/views/calendar_visit_group.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'agenda_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  const first = CivilDate(2026, 10, 5);
  for (final mode in AgendaViewMode.values) {
    testWidgets('visit groups expand in ${mode.name}', (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final service = FakeAgendaService(db, [
        for (var i = 0; i < 3; i++)
          event(
            'visit-$i',
            'gmail',
            'Visita sintetica $i',
            DateTime(2026, 10, 5, 9, i * 30),
            DateTime(2026, 10, 5, 9, i * 30 + 15),
          ),
      ]);
      await service.saveViewMode(mode);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AgendaView(service: service, today: first),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final group = find.byType(CalendarVisitGroup).first;
      expect(group, findsOneWidget);
      await tester.ensureVisible(group);
      await tester.tap(group);
      await tester.pumpAndSettle();
      if (mode.gridWeeks > 0) {
        // The grids open the day first (build 300); there it expands.
        expect(find.text('09:30 – 09:45'), findsNothing);
        final inDay = find.byType(CalendarVisitGroup).last;
        await tester.ensureVisible(inDay);
        await tester.tap(inDay);
        await tester.pumpAndSettle();
      }
      expect(find.text('09:30 – 09:45'), findsOneWidget);
      await tester.tap(find.text('Visita sintetica 1'));
      await tester.pumpAndSettle();
      expect(find.text('Visita sintetica 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('mostra una sola volta la stessa riunione su due account', () {
    final days = buildAgenda(
      events: [
        event(
          's1',
          'slam',
          'Ward round',
          DateTime(2026, 10, 5, 9),
          DateTime(2026, 10, 5, 10),
        ),
        event(
          'k1',
          'kcl',
          'ward round ',
          DateTime(2026, 10, 5, 9),
          DateTime(2026, 10, 5, 10),
          description:
              'Join: <https://teams.microsoft.com/l/meetup-join/19%3ameeting_x/0?context=1>',
        ),
      ],
      calendars: const [kcl, slam],
      hiddenCalendarIds: const {},
      first: first,
      days: 1,
    );
    final entries = days.single.entries;
    expect(entries, hasLength(1));
    expect(entries.single.calendarIds, ['kcl', 'slam']);
    expect(entries.single.meeting?.provider, 'Teams');
    expect(
      entries.single.meeting?.url.toString(),
      'https://teams.microsoft.com/l/meetup-join/19%3Ameeting_x/0?context=1',
    );
  });

  test('esclude calendari nascosti, sconosciuti ed eventi annullati', () {
    final days = buildAgenda(
      events: [
        event(
          'a',
          'gmail',
          'Palestra',
          DateTime(2026, 10, 5, 18),
          DateTime(2026, 10, 5, 19),
        ),
        event(
          'b',
          'kcl',
          'Annullata',
          DateTime(2026, 10, 5, 11),
          DateTime(2026, 10, 5, 12),
          canceled: true,
        ),
        event(
          'c',
          'other',
          'Fuori elenco',
          DateTime(2026, 10, 5, 8),
          DateTime(2026, 10, 5, 9),
        ),
        event(
          'd',
          'kcl',
          'Seminario',
          DateTime(2026, 10, 5, 14),
          DateTime(2026, 10, 5, 15),
        ),
      ],
      calendars: const [kcl, personal],
      hiddenCalendarIds: const {'gmail'},
      first: first,
      days: 1,
    );
    expect(days.single.entries.map((entry) => entry.title), ['Seminario']);
  });

  test('ordina e distribuisce eventi su più giorni', () {
    final days = buildAgenda(
      events: [
        event(
          'late',
          'kcl',
          'Notte',
          DateTime(2026, 10, 5, 22),
          DateTime(2026, 10, 6, 2),
        ),
        event(
          'conf',
          'kcl',
          'Congresso',
          DateTime(2026, 10, 5),
          DateTime(2026, 10, 7),
          allDay: true,
        ),
        event(
          'early',
          'kcl',
          'Presto',
          DateTime(2026, 10, 5, 8),
          DateTime(2026, 10, 5, 8),
        ),
      ],
      calendars: const [kcl],
      hiddenCalendarIds: const {},
      first: first,
      days: 3,
    );
    expect(days.map((day) => day.date.toString()), [
      '2026-10-05',
      '2026-10-06',
      '2026-10-07',
    ]);
    expect(days[0].entries.map((entry) => entry.title), [
      'Congresso',
      'Presto',
      'Notte',
    ]);
    expect(days[1].entries.map((entry) => entry.title), ['Congresso', 'Notte']);
    expect(days[2].entries, isEmpty);
  });

  test('riconosce Zoom e Meet e ignora testo senza link', () {
    MeetingLink? link(String text) => findMeetingLink(
      event('x', 'kcl', 't', DateTime(2026), DateTime(2026), location: text),
    );
    expect(link('https://kcl.zoom.us/j/123?pwd=a.')?.provider, 'Zoom');
    expect(
      link('https://kcl.zoom.us/j/123?pwd=a.')?.url.toString(),
      'https://kcl.zoom.us/j/123?pwd=a',
    );
    expect(link('https://meet.google.com/abc-defg-hij')?.provider, 'Meet');
    expect(link('Riunione di Microsoft Teams'), isNull);
  });

  test('un codice Meet senza https diventa un link apribile (build 384)', () {
    MeetingLink? link(String text) => findMeetingLink(
      event('x', 'kcl', 't', DateTime(2026), DateTime(2026), location: text),
    );
    expect(
      link('meet.google.com/abc-defg-hij')?.url.toString(),
      'https://meet.google.com/abc-defg-hij',
    );
    expect(
      link('Partecipa: http://meet.google.com/abc-defg-hij.')?.url.toString(),
      'https://meet.google.com/abc-defg-hij',
    );
    // Not a place to look up on a map.
    expect(agendaMapsUri('meet.google.com/abc-defg-hij'), isNull);
    expect(agendaMapsUri('Bush House, Londra'), isNotNull);
  });

  test('i calendari nascosti dal telefono restano attivabili', () {
    const systemHidden = AgendaCalendar(
      id: 'unifi',
      name: 'unifi',
      accountName: 'me@example.it',
      visibleBySystem: false,
    );
    const calendars = [kcl, systemHidden];
    expect(hiddenAgendaCalendars(calendars, const {}), {'unifi'});
    expect(
      hiddenAgendaCalendars(calendars, const {'unifi': true, 'kcl': false}),
      {'kcl'},
    );
  });

  test('ricorda le scelte dei calendari solo in locale', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = AndroidAgendaService(db);
    expect(await service.localCalendarChoices(), isEmpty);
    await service.saveCalendarChoices({'slam': false, 'unifi': true});
    expect(await service.localCalendarChoices(), {
      'slam': false,
      'unifi': true,
    });
  });

  test('legge come nascosti i calendari scelti con la build 191', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db
        .into(db.appSettings)
        .insert(
          AppSettingsCompanion.insert(
            key: AgendaService.legacyHiddenCalendarsKey,
            value: '["gmail"]',
          ),
        );
    final service = AndroidAgendaService(db);
    expect(await service.localCalendarChoices(), {'gmail': false});
    await service.saveCalendarChoices({'gmail': true});
    expect(await service.localCalendarChoices(), {'gmail': true});
  });

  testWidgets('mostra gli eventi uniti e filtra i calendari', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, [
      event(
        'k1',
        'kcl',
        'Supervisione',
        DateTime(2026, 10, 5, 9),
        DateTime(2026, 10, 5, 10),
        description: 'https://teams.microsoft.com/l/meetup-join/abc',
      ),
      event(
        'g1',
        'gmail',
        'Cena',
        DateTime(2026, 10, 6, 20),
        DateTime(2026, 10, 6, 22),
      ),
    ]);
    await service.saveViewMode(AgendaViewMode.twoWeeks);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Supervisione'), findsOneWidget);
    expect(find.text('Cena'), findsOneWidget);
    expect(find.text('Aggiungi alla schermata Home'), findsNothing);
    expect(find.text('Backup del Calendario'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agenda-choose-calendars')));
    await tester.pumpAndSettle();
    final personal = find.descendant(
      of: find.byType(SwitchListTile),
      matching: find.text('Personale'),
    );
    // The list in the sheet is lazy: scroll to the calendar first.
    await tester.scrollUntilVisible(
      personal,
      200,
      scrollable: find
          .descendant(
            of: find.byType(AgendaCalendarPicker),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // Shorter rows since build 380: bring it fully above the buttons.
    await tester.drag(
      find
          .descendant(
            of: find.byType(AgendaCalendarPicker),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    await tester.tap(personal);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Applica'));
    await tester.pumpAndSettle();
    expect(find.text('Cena'), findsNothing);
    expect(await service.localCalendarChoices(), {
      'kcl': true,
      'gmail': false,
      'slam': true,
    });
    expect(service.requestedCalendars.last, ['kcl', 'slam']);
  });
}
