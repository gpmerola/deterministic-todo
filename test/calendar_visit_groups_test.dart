import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/calendar_visit_groups.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/views/agenda_colors.dart';
import 'package:deterministic_todo/ui/views/agenda_day_view.dart';
import 'package:deterministic_todo/ui/views/agenda_weeks_view.dart';
import 'package:deterministic_todo/ui/views/calendar_visit_group.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final day = CivilDate(2026, 10, 6);
AgendaEntry visit(
  int minute, {
  String calendar = 'clinic',
  String? title,
  int duration = 15,
  bool allDay = false,
  bool unanswered = false,
  String? taskId,
}) => AgendaEntry(
  instanceId: '$calendar:$minute:${title ?? 'visit'}',
  calendarIds: [calendar],
  title: title ?? 'Visita sintetica $minute',
  start: DateTime(2026, 10, 6, 9, minute),
  end: DateTime(2026, 10, 6, 9, minute + duration),
  allDay: allDay,
  unanswered: unanswered,
  taskId: taskId,
);

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  test('three visits compress without changing objects, IDs or times', () {
    final entries = [visit(0), visit(15), visit(30)];
    final result = calendarVisitItems(entries, day);
    expect(result, hasLength(1));
    expect(result.single.grouped, true);
    expect(result.single.entries, orderedEquals(entries));
    expect(identical(result.single.entries[1], entries[1]), true);
    expect(result.single.end, DateTime(2026, 10, 6, 9, 45));
  });
  test('gaps up to 15 minutes group and preserve original times', () {
    for (final gap in [0, 5, 14, 15]) {
      final entries = [visit(0), visit(15 + gap), visit(30 + gap * 2)];
      final result = calendarVisitItems(entries, day);
      expect(result, hasLength(1));
      expect(result.single.grouped, true);
      expect(result.single.entries, orderedEquals(entries));
      expect(result.single.end, entries.last.end);
    }
  });
  test(
    'gaps over 15 minutes, calendars and unrelated titles separate groups',
    () {
      for (final entries in [
        [visit(0), visit(15), visit(46)],
        [visit(0), visit(15), visit(30, calendar: 'other')],
        [visit(0), visit(15, title: 'Riunione team'), visit(30)],
        [visit(0), visit(15)],
      ]) {
        expect(calendarVisitItems(entries, day).every((i) => !i.grouped), true);
      }
    },
  );
  test('overlaps with other calendars are never hidden by a group', () {
    final entries = [
      visit(0),
      visit(5, duration: 50, calendar: 'other'),
      visit(15),
      visit(30),
      visit(45),
    ];
    expect(calendarVisitItems(entries, day).every((i) => !i.grouped), true);
  });
  test('all-day, tasks, pending requests and unanswered remain individual', () {
    for (final middle in [
      visit(15, allDay: true),
      visit(15, taskId: 'task'),
      visit(15, unanswered: true),
      visit(15, title: 'In attesa · Visita'),
    ]) {
      expect(
        calendarVisitItems([
          visit(0),
          middle,
          visit(30),
        ], day).every((i) => !i.grouped),
        true,
      );
    }
    expect(
      calendarVisitItems([
        visit(0),
        visit(15),
        visit(30),
      ], day.addDays(1)).every((i) => !i.grouped),
      true,
    );
  });
  test(
    'recognises common visit labels without grouping arbitrary meetings',
    () {
      final entries = [
        visit(0, title: 'Follow-up'),
        visit(15, title: 'Consultation'),
        visit(30, title: 'Assessment'),
      ];
      expect(calendarVisitItems(entries, day).single.grouped, true);
    },
  );
  testWidgets('in the multi-week grids a group opens the day, not visits', (
    tester,
  ) async {
    // User request (build 300): the day view expands groups instead.
    final entries = [visit(0), visit(15), visit(30)];
    AgendaEntry? selected;
    CivilDate? openedDay;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 60,
              height: 130,
              child: AgendaDayCell(
                date: day,
                today: day,
                entries: entries,
                colors: const {},
                groupVisits: true,
                onDay: (date) => openedDay = date,
                onOpenEntry: (entry) async {
                  selected = entry;
                },
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CalendarVisitGroup), findsOneWidget);
    await tester.tap(find.byType(CalendarVisitGroup));
    await tester.pumpAndSettle();
    expect(openedDay, day);
    expect(selected, isNull);
    expect(find.text('09:15 – 09:30'), findsNothing);
  });
  testWidgets('day timeline expands groups and opens the original visit', (
    tester,
  ) async {
    final entries = [visit(0), visit(30), visit(60)];
    AgendaEntry? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaDayTimeline(
            day: day,
            today: day,
            loadDays: (_, _) async => [AgendaDay(day, entries)],
            peekDays: (_, _) => [AgendaDay(day, entries)],
            colors: const {},
            onOpen: (entry) async {
              opened = entry;
            },
            onCreate: null,
            now: () => DateTime(2026, 10, 6, 9),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final group = find.byType(CalendarVisitGroup);
    expect(group, findsOneWidget);
    await tester.ensureVisible(group);
    await tester.tap(group);
    await tester.pumpAndSettle();
    await tester.tap(find.text(entries[1].title));
    await tester.pumpAndSettle();
    expect(identical(opened, entries[1]), true);
    expect(opened!.end, DateTime(2026, 10, 6, 9, 45));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ungrouped views retain every visit and overflow counts events', (
    tester,
  ) async {
    final entries = [visit(0), visit(15), visit(30)];
    Future<void> render(bool grouped, double height) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 60,
              height: height,
              child: AgendaDayCell(
                date: day,
                today: day,
                entries: entries,
                colors: const {},
                groupVisits: grouped,
                onDay: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await render(false, 150);
    expect(find.byType(CalendarVisitGroup), findsNothing);
    expect(find.text(entries[1].title), findsOneWidget);
    await render(true, 45);
    expect(find.text('+3'), findsOneWidget);
  });

  testWidgets('in the grids a group is text only, without a green box', (
    tester,
  ) async {
    // User request (build 395): no green box in the 2 to 4 week grids.
    const green = Color(0xff0b8043);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 60,
                height: 130,
                child: AgendaDayCell(
                  date: day,
                  today: day,
                  entries: [visit(0), visit(15), visit(30)],
                  colors: const {'clinic': green},
                  groupVisits: true,
                  onDay: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final group = find.byType(CalendarVisitGroup);
      final scheme = Theme.of(tester.element(group)).colorScheme;
      final box = tester.widget<Container>(
        find.descendant(of: group, matching: find.byType(Container)),
      );
      expect(box.decoration, isNull);
      final paint = tester.widget<CustomPaint>(
        find.descendant(of: group, matching: find.byType(CustomPaint)).first,
      );
      expect(paint.painter, isNull);
      final time = tester.widget<Text>(find.text('09:00–'));
      expect(time.style?.color, agendaAccentText(green, scheme));
      final label = tester.widget<Text>(find.text('3 visite'));
      expect(label.style?.color, scheme.onSurface);
    }
  });

  testWidgets('in the day timeline a group is a single visit block with '
      'a line at every start and end inside', (tester) async {
    // User requests: same green as one visit (build 394), lines (build 395).
    const green = Color(0xff0b8043);
    final entries = [visit(0, duration: 20), visit(30), visit(45)];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaDayTimeline(
            day: day,
            today: day,
            loadDays: (_, _) async => [AgendaDay(day, entries)],
            peekDays: (_, _) => [AgendaDay(day, entries)],
            colors: const {'clinic': green},
            onOpen: (_) async {},
            onCreate: null,
            now: () => DateTime(2026, 10, 6, 9),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final group = find.byType(CalendarVisitGroup);
    final scheme = Theme.of(tester.element(group)).colorScheme;
    final fill = agendaEventFill(green, scheme);
    final box = tester.widget<Container>(
      find.descendant(of: group, matching: find.byType(Container)),
    );
    final decoration = box.decoration! as BoxDecoration;
    expect(decoration.color, fill);
    final border = decoration.border! as Border;
    expect(border.left.color, agendaAccentText(fill, scheme));
    expect(border.left.width, 0.8);
    expect(border.top, border.left);
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: group, matching: find.byType(CustomPaint)).first,
    );
    expect(paint.painter, isA<VisitBoundariesPainter>());
    expect(tester.takeException(), isNull);
  });

  test('boundary lines follow the visits in proportion, without repeats', () {
    // 9:00-9:20, 9:30-9:45, 9:45-10:00: the shared 9:45 is one line.
    final item = CalendarVisitItem([
      visit(0, duration: 20),
      visit(30),
      visit(45),
    ]);
    expect(VisitBoundariesPainter.fractions(item), [20 / 60, 30 / 60, 45 / 60]);
  });
}
