import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/ui/views/today_agenda_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  test('quanto manca al prossimo impegno', () {
    final start = DateTime(2026, 10, 5, 11);
    final end = DateTime(2026, 10, 5, 12);
    expect(
      relativeStartLabel(start, end, DateTime(2026, 10, 5, 10, 35)),
      'tra 25 min',
    );
    expect(
      relativeStartLabel(start, end, DateTime(2026, 10, 5, 10, 59, 30)),
      'tra 1 min',
    );
    expect(
      relativeStartLabel(start, end, DateTime(2026, 10, 5, 11, 20)),
      'ora',
    );
    expect(
      relativeStartLabel(start, end, DateTime(2026, 10, 5, 9, 30)),
      isNull,
    );
    expect(relativeStartLabel(start, end, DateTime(2026, 10, 5, 12)), isNull);
    // Abbreviated in the Today strip (build 315).
    expect(compactRelativeLabel('tra 25 min'), 'tra 25m');
    expect(compactRelativeLabel('tra 1 ora'), 'tra 1h');
    expect(compactRelativeLabel('ora'), 'ora');
  });

  testWidgets('today removes an ended event without a new query', (
    tester,
  ) async {
    var now = DateTime(2026, 10, 5, 10);
    final end = now.add(const Duration(seconds: 5));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayAgendaStrip(
            dayKey: '2026-10-05',
            now: () => now,
            onOpen: () {},
            loadEntries: () async => [
              AgendaEntry(
                instanceId: 'short',
                calendarIds: const ['demo'],
                title: 'Demo',
                start: now,
                end: end,
                allDay: false,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('today-agenda-event-short'));
    expect(row, findsOneWidget);
    now = end;
    await tester.pump(const Duration(seconds: 5));
    expect(row, findsNothing);
  });
  testWidgets('in corso e prossima riunione su righe separate senza link', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayAgendaStrip(
            dayKey: '2026-10-05',
            loadEntries: () async => [
              AgendaEntry(
                instanceId: 'visit',
                calendarIds: const ['clinic'],
                title: 'Visita',
                start: DateTime(2026, 10, 5, 11, 30),
                end: DateTime(2026, 10, 5, 12, 30),
                allDay: false,
              ),
              AgendaEntry(
                instanceId: 'standup',
                calendarIds: const ['kcl'],
                title: 'Stand-up',
                start: DateTime(2026, 10, 5, 12),
                end: DateTime(2026, 10, 5, 12, 30),
                allDay: false,
                meeting: MeetingLink(
                  'Teams',
                  Uri.parse('https://teams.microsoft.com/l/meetup-join/y'),
                ),
              ),
            ],
            onOpen: () {},
            now: () => DateTime(2026, 10, 5, 11, 42),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ora · Visita', findRichText: true), findsOneWidget);
    expect(find.text('tra 18m · Stand-up', findRichText: true), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('11:30')).dx,
      tester.getTopLeft(find.text('12:00')).dx,
    );
    expect(
      tester.getTopLeft(find.text('12:00')).dy,
      greaterThan(tester.getBottomLeft(find.text('11:30')).dy),
    );
    expect(find.byKey(const ValueKey('today-agenda-join')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('la striscia mostra il colore del calendario', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayAgendaStrip(
            dayKey: '2026-10-05',
            loadEntries: () async => [
              AgendaEntry(
                instanceId: 'tng',
                calendarIds: const ['kcl'],
                title: 'TNG',
                start: DateTime(2026, 10, 5, 15),
                end: DateTime(2026, 10, 5, 16),
                allDay: false,
              ),
            ],
            onOpen: () {},
            now: () => DateTime(2026, 10, 5, 9),
            colorOf: (_) => const Color(0xff8e24aa),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dot = tester.widget<Container>(
      find.byKey(const ValueKey('today-agenda-dot-tng')),
    );
    expect((dot.decoration! as BoxDecoration).color, const Color(0xff8e24aa));
  });

  testWidgets(
    'la striscia mostra il conto alla rovescia senza pulsante Teams',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TodayAgendaStrip(
              dayKey: '2026-10-05',
              loadEntries: () async => [
                AgendaEntry(
                  instanceId: 'tng',
                  calendarIds: const ['kcl'],
                  title: 'TNG',
                  start: DateTime(2026, 10, 5, 11),
                  end: DateTime(2026, 10, 5, 12),
                  allDay: false,
                  meeting: MeetingLink(
                    'Teams',
                    Uri.parse('https://teams.microsoft.com/l/meetup-join/x'),
                  ),
                ),
              ],
              onOpen: () {},
              now: () => DateTime(2026, 10, 5, 10, 40),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('11:00'), findsOneWidget);
      expect(find.text('tra 20m · TNG', findRichText: true), findsOneWidget);
      expect(find.byKey(const ValueKey('today-agenda-join')), findsNothing);
      expect(find.text('Teams'), findsNothing);
      // The minute timer stops with the widget.
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('la striscia di Oggi mostra solo gli impegni che restano', (
    tester,
  ) async {
    final entries = [
      AgendaEntry(
        instanceId: 'past',
        calendarIds: const ['kcl'],
        title: 'Già fatta',
        start: DateTime(2026, 10, 5, 8),
        end: DateTime(2026, 10, 5, 9),
        allDay: false,
      ),
      AgendaEntry(
        instanceId: 'next',
        calendarIds: const ['kcl'],
        title: 'TNG',
        start: DateTime(2026, 10, 5, 11),
        end: DateTime(2026, 10, 5, 12),
        allDay: false,
      ),
      AgendaEntry(
        instanceId: 'holiday',
        calendarIds: const ['kcl'],
        title: 'Festa',
        start: DateTime(2026, 10, 5),
        end: DateTime(2026, 10, 6),
        allDay: true,
      ),
      AgendaEntry(
        instanceId: 'task:x',
        calendarIds: const [AgendaEntry.tasksCalendarId],
        title: 'Attività',
        start: DateTime(2026, 10, 5),
        end: DateTime(2026, 10, 6),
        allDay: true,
        taskId: 'x',
      ),
    ];
    var opened = 0;
    Future<void> pump(List<AgendaEntry> list) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayAgendaStrip(
            key: UniqueKey(),
            dayKey: '2026-10-05',
            loadEntries: () async => list,
            onOpen: () => opened++,
            now: () => DateTime(2026, 10, 5, 10),
          ),
        ),
      ),
    );
    await pump(entries);
    await tester.pumpAndSettle();
    // Within the hour: how soon, on the next appointment (build 221).
    expect(find.text('tra 1h · TNG', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('today-agenda-join')), findsNothing);
    // All-day count as a compact icon on the right while rows are shown.
    expect(find.byKey(const ValueKey('today-agenda-allday')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('today-agenda-allday')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('today-agenda-strip')));
    expect(opened, 1);
    await pump(const []);
    await tester.pumpAndSettle();
    // Nothing left today: the strip disappears (build 349).
    expect(find.byKey(const ValueKey('today-agenda-strip')), findsNothing);
    await pump([entries[2]]);
    await tester.pumpAndSettle();
    expect(
      find.text('1 tutto il giorno · nessun altro impegno'),
      findsOneWidget,
    );
  });

  testWidgets('barra Oggi su schermo stretto, testo grande e molti impegni', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Column(
              children: [
                TodayAgendaStrip(
                  dayKey: '2026-10-05',
                  now: () => DateTime(2026, 10, 5, 9),
                  onOpen: () {},
                  colorOf: (_) => Colors.blue,
                  loadEntries: () async => [
                    for (var i = 0; i < 5; i++)
                      AgendaEntry(
                        instanceId: '$i',
                        calendarIds: const ['synthetic'],
                        title:
                            'Appuntamento sintetico con titolo molto lungo numero $i',
                        start: DateTime(2026, 10, 5, 11 + i),
                        end: DateTime(2026, 10, 5, 12 + i),
                        allDay: false,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('+3'), findsOneWidget);
    expect(find.byKey(const ValueKey('today-agenda-event-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('today-agenda-event-2')), findsNothing);
    // Two one-line rows even at text scale 1.5 (build 315).
    expect(
      tester.getSize(find.byKey(const ValueKey('today-agenda-strip'))).height,
      lessThan(90),
    );
  });
}
