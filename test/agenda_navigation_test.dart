import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_chip.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:deterministic_todo/ui/views/agenda_week_view.dart';
import 'package:deterministic_todo/ui/views/agenda_weeks_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'agenda_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  const first = CivilDate(2026, 10, 5);
  test('orario compatto nelle celle', () {
    expect(compactTime(DateTime(2026, 10, 5, 9)), '9:00');
    expect(compactTime(DateTime(2026, 10, 5, 16, 30)), '16:30');
    expect(compactTime(DateTime(2026, 10, 5, 8, 5)), '8:05');
  });

  testWidgets('mese, ritorno a oggi, cerca e impostazioni dirette', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, const []);
    var searched = 0;
    var settings = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: service,
            today: first,
            onSearch: () => searched++,
            onSettings: () => settings++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda-zone')), findsNothing);
    expect(find.text('Ottobre'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda-pick-date')));
    await tester.pumpAndSettle();
    expect(find.textContaining('UTC+1'), findsWidgets);
    Navigator.of(
      tester.element(find.byType(DatePickerDialog)),
    ).pop(DateTime(2029, 5, 15));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda-day-2029-05-15')), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: service,
            today: first,
            todayRequest: 1,
            onSearch: () => searched++,
            onSettings: () => settings++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda-day-2026-10-05')), findsOneWidget);
    expect(find.text('Aggiungi alla schermata Home'), findsNothing);
    expect(find.text('Backup del Calendario'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agenda-search')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-settings')));
    await tester.pumpAndSettle();
    expect((searched, settings), (1, 1));
  });

  test('mostra il fuso sempre come IANA con lo scarto da UTC', () {
    expect(zoneLabel('Europe/London', 3600), 'Europe/London · UTC+1');
    expect(zoneLabel('Europe/London', 0), 'Europe/London · UTC');
    expect(zoneLabel('Asia/Kolkata', 19800), 'Asia/Kolkata · UTC+5:30');
    expect(zoneLabel('America/New_York', -14400), 'America/New_York · UTC−4');
  });

  testWidgets(
    'each view selected from the menu survives a fresh Calendar instance',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      Future<void> open() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AgendaView(
                service: FakeAgendaService(db, const []),
                today: first,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open();
      for (final mode in AgendaViewMode.values) {
        await tester.tap(find.byKey(const ValueKey('agenda-mode')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('agenda-mode-${mode.name}')));
        await tester.pumpAndSettle();
        await open();
        expect(await FakeAgendaService(db, const []).viewMode(), mode);
        if (mode.gridWeeks > 0) {
          expect(
            tester
                .widget<AgendaWeeksView>(find.byType(AgendaWeeksView))
                .weekCount,
            mode.gridWeeks,
          );
        } else {
          expect(find.byType(AgendaWeekView), findsOneWidget);
        }
      }
    },
  );

  testWidgets('finished events in list retain full text opacity', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    // Keep the fixture within one civil day even when CI runs near midnight.
    final start = DateTime(2026, 10, 5, 10);
    final service = FakeAgendaService(db, [
      event(
        'past',
        'gmail',
        'Evento terminato sintetico',
        start,
        start.add(const Duration(minutes: 15)),
      ),
    ]);
    await service.saveViewMode(AgendaViewMode.twoWeeks);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: service,
            today: CivilDate.fromDateTime(start),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = find.text('Evento terminato sintetico');
    expect(title, findsOneWidget);
    expect(
      tester
          .widgetList<Opacity>(
            find.ancestor(of: title, matching: find.byType(Opacity)),
          )
          .any((widget) => widget.opacity < 1),
      false,
    );
  });

  testWidgets('quattro settimane correnti predefinite, paginazione e Oggi', (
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
      event(
        'k2',
        'kcl',
        'Ward round',
        DateTime(2026, 10, 16, 8, 30),
        DateTime(2026, 10, 16, 9),
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(await service.viewMode(), AgendaViewMode.fourWeeks);
    expect(find.text('Ottobre'), findsOneWidget);
    expect(find.byType(AgendaDayCell), findsNWidgets(28));
    expect(find.byKey(const ValueKey('agenda-day-2026-10-05')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda-day-2026-11-01')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda-day-2026-11-02')), findsNothing);
    await tester.drag(find.byType(PageView).first, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Novembre'), findsOneWidget);
    // No Today button since build 306: a swipe back returns.
    await tester.drag(find.byType(PageView).first, const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Ottobre'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda-mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-mode-twoWeeks')));
    await tester.pumpAndSettle();
    expect(find.text('Ottobre'), findsOneWidget);
    expect(find.text('UTC+1'), findsNothing);
    expect(find.text('Supervisione'), findsOneWidget);
    expect(find.text('Ward round'), findsOneWidget);
    expect(find.text('8:30'), findsOneWidget);
    expect(await service.viewMode(), AgendaViewMode.twoWeeks);

    await tester.tap(find.byKey(const ValueKey('agenda-day-2026-10-05')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda-day-zone')), findsNothing);
  });
}
