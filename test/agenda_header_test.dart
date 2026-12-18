import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_calendar_picker.dart';
import 'package:deterministic_todo/ui/views/agenda_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('account switch respects hidden holidays', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AgendaCalendarPicker(
            filter: AgendaFilter(hideHolidays: false),
            calendars: [
              AgendaCalendar(
                id: 'one',
                name: 'Personal',
                accountName: 'Account',
              ),
              AgendaCalendar(
                id: 'two',
                name: 'Holidays',
                accountName: 'Account',
              ),
              // A second account keeps the grouping (build 380).
              AgendaCalendar(id: 'three', name: 'Work', accountName: 'Other'),
            ],
            hidden: {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('Nascondi festività'));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('toggle-account-Account'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    for (final state in [false, true]) {
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Personal'),
            )
            .value,
        state,
      );
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Holidays'),
            )
            .value,
        isFalse,
      );
    }
  });

  testWidgets('compact toolbar keeps one loading line and a tappable month', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaHeader(
            loading: true,
            mode: AgendaViewMode.fourWeeks,
            onMode: (_) {},
            onChoose: () {},
            onSettings: () {},
            onCreate: () {},
            period: 'Ott 2026',
            periodDetails: 'UTC',
            onPickDate: () {},
          ),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.calendar_view_month), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('agenda-pick-date'))).width,
      greaterThanOrEqualTo(48),
    );
  });
  testWidgets('senza icona Oggi né contatore: i calendari sono in Altro', (
    tester,
  ) async {
    var chosen = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaHeader(
            period: 'Ott 2026',
            periodDetails: 'UTC',
            onPickDate: () {},
            loading: false,
            mode: AgendaViewMode.fourWeeks,
            filtered: true,
            onMode: (_) {},
            onChoose: () => chosen++,
          ),
        ),
      ),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const ValueKey('agenda-today')), findsNothing);
    // Build 380: filters are a direct icon, filled while active.
    expect(find.byKey(const ValueKey('agenda-more')), findsNothing);
    expect(find.byIcon(Icons.filter_alt), findsOneWidget);
    expect(find.textContaining('/'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agenda-choose-calendars')));
    await tester.pumpAndSettle();
    expect(chosen, 1);
    await tester.tap(find.byKey(const ValueKey('agenda-mode')));
    await tester.pumpAndSettle();
    for (final removed in ['threeDays', 'week', 'month', 'list']) {
      expect(find.byKey(ValueKey('agenda-mode-$removed')), findsNothing);
    }
    // 2, 3 and 4 weeks only (build 395).
    for (final kept in ['twoWeeks', 'threeWeeks', 'fourWeeks']) {
      expect(find.byKey(ValueKey('agenda-mode-$kept')), findsWidgets);
    }
  });
}
