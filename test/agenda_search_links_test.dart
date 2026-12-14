import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/ui/search.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:deterministic_todo/ui/views/agenda_week_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'agenda_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  const first = CivilDate(2026, 10, 5);
  testWidgets('la vista settimana mette le ore in scala per colonna', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final created = <DateTime>[];
    final days = buildAgenda(
      events: [
        event(
          'a',
          'kcl',
          'A',
          DateTime(2026, 10, 6, 9),
          DateTime(2026, 10, 6, 10),
        ),
        event(
          'b',
          'kcl',
          'B',
          DateTime(2026, 10, 6, 11),
          DateTime(2026, 10, 6, 12),
        ),
      ],
      calendars: const [kcl],
      hiddenCalendarIds: const {},
      first: first,
      days: 7,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaWeekView(
            today: first,
            revision: 0,
            loadDays: (_, _) async => days,
            peekDays: (_, _) => days,
            colors: const {},
            onOpenDay: (_) {},
            onOpen: (_) async {},
            onCreate: (start, {end}) async => created.add(start),
            now: () => DateTime(2026, 10, 5, 8),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('agenda-week-day-2026-10-05')),
      findsOneWidget,
    );
    final a = tester.getTopLeft(
      find.byKey(const ValueKey('agenda-week-block-a')),
    );
    final b = tester.getTopLeft(
      find.byKey(const ValueKey('agenda-week-block-b')),
    );
    expect(b.dy - a.dy, closeTo(2 * AgendaWeekView.hourHeight, 0.5));
    expect(b.dx, a.dx);
    // Tuesday 10:15 is free: creates at 10:00 on that column.
    await tester.tapAt(a.translate(10, AgendaWeekView.hourHeight * 1.25));
    await tester.pumpAndSettle();
    expect(created, [DateTime(2026, 10, 6, 10)]);
  });

  test('la ricerca mette prima i prossimi, poi i passati più recenti', () {
    AgendaEntry at(String id, DateTime start) => AgendaEntry(
      instanceId: id,
      calendarIds: const ['kcl'],
      title: id,
      start: start,
      end: start.add(const Duration(hours: 1)),
      allDay: false,
    );
    final now = DateTime(2026, 10, 5, 12);
    final ordered = orderSearchResults(
      [
        at('old', DateTime(2026, 1, 1, 9)),
        at('later', DateTime(2026, 12, 1, 9)),
        at('recent', DateTime(2026, 10, 1, 9)),
        at('soon', DateTime(2026, 10, 6, 9)),
      ],
      now,
      limit: 3,
    );
    expect(ordered.map((e) => e.instanceId), ['soon', 'later', 'recent']);
  });

  testWidgets('la ricerca mostra anche gli eventi', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, deviceId: 'synthetic-device');
    final opened = <String>[];
    final queries = <String>[];
    final delegate = TaskSearchDelegate(
      repo,
      tileBuilder: (task, _) => ListTile(title: Text(task.title)),
      searchEvents: (text) async {
        queries.add(text);
        return [
          AgendaEntry(
            instanceId: '5',
            calendarIds: const ['kcl'],
            title: 'Ward round',
            start: DateTime(2026, 10, 6, 9),
            end: DateTime(2026, 10, 6, 10),
            allDay: false,
          ),
        ];
      },
      openEvent: (_, entry) async => opened.add(entry.instanceId),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showSearch<void>(context: context, delegate: delegate),
            child: const Text('cerca'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('cerca'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ward');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search-events-header')), findsOneWidget);
    expect(find.text('Ward round'), findsOneWidget);
    await tester.tap(find.text('Ward round'));
    await tester.pumpAndSettle();
    expect(opened, ['5']);
    expect(queries, ['ward']);
    // Let Drift's stream timers settle before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('si sceglie il calendario dei nuovi eventi', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final result = await showModalBottomSheet<AgendaPickerResult>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const AgendaCalendarPicker(
                  calendars: [
                    AgendaCalendar(
                      id: 'op',
                      name: 'op',
                      accountName: 'op',
                      writable: true,
                      isGooglePrimary: true,
                    ),
                    AgendaCalendar(
                      id: 'me',
                      name: 'Personale',
                      accountName: 'me@example.com',
                      writable: true,
                      isGooglePrimary: true,
                    ),
                  ],
                  hidden: {},
                  eventCalendarId: 'op',
                ),
              );
              picked.add(result?.eventCalendarId);
            },
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('agenda-event-calendar-default')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personale · me@example.com').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Applica'));
    await tester.pumpAndSettle();
    expect(picked, ['me']);
  });

  test('attività collegate: giorno lavorativo prima e dopo', () {
    // Monday meeting: prepare on Friday; follow up on Tuesday.
    final monday = AgendaEntry(
      instanceId: 'm',
      calendarIds: const ['kcl'],
      title: 'TNG Meeting',
      start: DateTime(2026, 10, 12, 11),
      end: DateTime(2026, 10, 12, 12),
      allDay: false,
    );
    final prep = linkedTaskFor(
      monday,
      followUp: false,
      eventLabel: 'TNG · lun',
    );
    expect(prep.title, 'Preparare: TNG Meeting');
    expect(prep.date, const CivilDate(2026, 10, 9));
    expect(prep.notes, 'Collegata a: TNG · lun');
    expect(
      linkedTaskFor(monday, followUp: true, eventLabel: '').date,
      const CivilDate(2026, 10, 13),
    );
    // All-day Thu–Fri congress: follow-up on the next Monday.
    final congress = AgendaEntry(
      instanceId: 'c',
      calendarIds: const ['kcl'],
      title: 'Congresso',
      start: DateTime(2026, 11, 12),
      end: DateTime(2026, 11, 14),
      allDay: true,
    );
    expect(
      linkedTaskFor(congress, followUp: true, eventLabel: '').date,
      const CivilDate(2026, 11, 16),
    );
  });

  testWidgets('Preparare dal dettaglio crea l attività collegata', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, [
      event(
        'k',
        'kcl',
        'TNG Meeting',
        DateTime(2026, 10, 8, 15, 30),
        DateTime(2026, 10, 8, 16, 30),
      ),
    ]);
    await service.saveViewMode(AgendaViewMode.twoWeeks);
    final created = <(String, CivilDate, String)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: service,
            today: first,
            onCreateTask: (title, date, notes) async =>
                created.add((title, date, notes)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openEvent(tester, 'TNG Meeting');
    await tester.tap(find.byKey(const ValueKey('agenda-sheet-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crea attività collegata'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('agenda-sheet-follow-up')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('agenda-sheet-prepare')));
    await tester.pumpAndSettle();
    expect(created.single.$1, 'Preparare: TNG Meeting');
    expect(created.single.$2, const CivilDate(2026, 10, 7));
    expect(created.single.$3, 'Collegata a: TNG Meeting · gio 8 ott 15:30');
  });
}
