import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/views/agenda_weeks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  for (final weeks in [2, 3, 4]) {
    testWidgets('$weeks weeks expose failed read and recovers with retry', (
      tester,
    ) async {
      final requests = <(CivilDate, int)>[];
      var fail = true, calls = 0;
      Future<List<AgendaDay>> load(CivilDate first, int count) async {
        requests.add((first, count));
        calls++;
        if (fail) throw StateError('synthetic failure');
        return [];
      }

      final today = CivilDate(2026, 10, 13);
      final Widget view = AgendaWeeksView(
        today: today,
        revision: 0,
        weekCount: weeks,
        loadDays: load,
        peekDays: (_, _) => null,
        colors: const {},
        onOpenDay: (_) {},
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: view)));
      await tester.pumpAndSettle();
      expect(
        find.text('Calendario non aggiornato: lettura non riuscita.'),
        findsOneWidget,
      );
      final before = calls;
      fail = false;
      await tester.tap(find.text('Riprova'));
      await tester.pumpAndSettle();
      expect(calls, before + 1);
      for (final (first, count) in requests) {
        expect(first, CivilDate(2026, 10, 12));
        expect(count, weeks * 7);
      }
      expect(find.text('Riprova'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
