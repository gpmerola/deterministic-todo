import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/views/agenda_event_label.dart';
import 'package:deterministic_todo/ui/views/agenda_week_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  setUp(clearAgendaLabelParagraphs);

  final monday = CivilDate(2026, 10, 12);
  List<AgendaDay> week(String prefix) => [
    for (var d = 0; d < 7; d++)
      AgendaDay(monday.addDays(d), [
        for (var i = 0; i < 6; i++)
          AgendaEntry(
            instanceId: '$prefix-$d-$i',
            calendarIds: const ['a'],
            title: '$prefix evento $i del giorno $d',
            start: DateTime(2026, 10, 12 + d, 8 + 2 * i),
            end: DateTime(2026, 10, 12 + d, 9 + 2 * i),
            allDay: false,
            unanswered: i == 3,
          ),
      ]),
  ];

  Widget page(List<AgendaDay> days) => MaterialApp(
    home: Scaffold(
      body: AgendaWeekPage(
        monday: monday,
        today: CivilDate(2026, 10, 13),
        days: days,
        colors: const {'a': Colors.pink},
        onOpenDay: (_) {},
        onOpen: (_) async {},
        onCreate: null,
        now: () => DateTime(2026, 10, 13, 8),
      ),
    ),
  );

  testWidgets('a page seen again reuses its laid-out paragraphs', (
    tester,
  ) async {
    await tester.pumpWidget(page(week('A')));
    final first = agendaLabelParagraphCount;
    expect(first, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(week('A')));
    expect(agendaLabelParagraphCount, first);
  });

  testWidgets('preparing a page lays out exactly what it will draw', (
    tester,
  ) async {
    late AgendaLabelText text;
    late ColorScheme scheme;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            text = AgendaLabelText.forMaterial(context);
            scheme = Theme.of(context).colorScheme;
            return const SizedBox();
          },
        ),
      ),
    );
    final days = week('B');
    final plan = WeekPagePlan(days, monday, 7);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    for (final date in plan.dates) {
      plan.prepareDay(date, width, text, const {'a': Colors.pink}, scheme);
    }
    final prepared = agendaLabelParagraphCount;
    expect(prepared, greaterThan(0));
    await tester.pumpWidget(page(days));
    // Every paragraph drawn was already laid out: no new entry.
    expect(agendaLabelParagraphCount, prepared);
  });

  testWidgets('the semantics read the time and the whole title', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(page(week('C')));
    // Seven columns of about 109 px: wide blocks show the whole span.
    expect(
      find.bySemanticsLabel(RegExp('^8:00–9:00\nC evento 0 del giorno 0\$')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('the next week is laid out before the swipe reaches it', (
    tester,
  ) async {
    final today = CivilDate(2026, 10, 13);
    List<AgendaDay> days(CivilDate first, int count) => [
      for (var d = 0; d < count; d++)
        AgendaDay(first.addDays(d), [
          for (var i = 0; i < 4; i++)
            AgendaEntry(
              instanceId: '${first.addDays(d)}-$i',
              calendarIds: const ['a'],
              title: 'Settimana ${first.addDays(d)} evento $i',
              start: first.addDays(d).asLocalDate.add(Duration(hours: 9 + i)),
              end: first
                  .addDays(d)
                  .asLocalDate
                  .add(Duration(hours: 9 + i, minutes: 50)),
              allDay: false,
            ),
        ]),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaWeekView(
            today: today,
            revision: 0,
            loadDays: (first, count) async => days(first, count),
            peekDays: days,
            colors: const {'a': Colors.pink},
            onOpenDay: (_) {},
            onOpen: (_) async {},
            now: () => DateTime(2026, 10, 13, 8),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final visible = agendaLabelParagraphCount;
    // Idle time: the neighbours are prepared one day per step.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    final prepared = agendaLabelParagraphCount;
    expect(prepared, greaterThan(visible));
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('agenda-week-day-2026-10-19')),
      findsOneWidget,
    );
    // The page swiped in found every paragraph ready.
    expect(agendaLabelParagraphCount, prepared);
  });
}
