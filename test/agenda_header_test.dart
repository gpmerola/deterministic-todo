import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
            onMonth: (_) {},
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
    expect(find.byKey(const ValueKey('agenda-choose-calendars')), findsNothing);
    expect(find.textContaining('/'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agenda-more')));
    await tester.pumpAndSettle();
    expect(find.text('Calendari e filtri'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda-choose-calendars')));
    await tester.pumpAndSettle();
    expect(chosen, 1);
    await tester.tap(find.byKey(const ValueKey('agenda-mode')));
    await tester.pumpAndSettle();
    for (final removed in ['threeWeeks', 'month', 'list']) {
      expect(find.byKey(ValueKey('agenda-mode-$removed')), findsNothing);
    }
    expect(find.byKey(const ValueKey('agenda-mode-fourWeeks')), findsWidgets);
  });
}
