import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:deterministic_todo/ui/views/agenda_weeks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Build 383: the Calendar's pull to refresh fired in no view, because the
/// weeks grid has no vertical scroll and the time grid's sits inside the
/// sideways pages. Every view must answer, and still page sideways.
void main() {
  setUpAll(() => initializeDateFormatting('it'));
  for (final weeks in [2, 3, 4]) {
    testWidgets('$weeks weeks answer the pull at the top and still pages', (
      tester,
    ) async {
      final today = CivilDate(2026, 10, 13);
      Future<List<AgendaDay>> load(CivilDate first, int count) async => [];
      final periods = <CivilDate>[];
      final Widget view = AgendaWeeksView(
        today: today,
        revision: 0,
        weekCount: weeks,
        loadDays: load,
        peekDays: (_, _) => null,
        colors: const {},
        onOpenDay: (_) {},
        onPeriodChanged: periods.add,
      );
      var pulls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RefreshIndicator(
              notificationPredicate: agendaPullPredicate,
              onRefresh: () async => pulls++,
              child: view,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final centre = tester.getCenter(find.byType(Scaffold));
      for (var i = 0; i < 4 && pulls == 0; i++) {
        await tester.flingFrom(centre, const Offset(0, 500), 1500);
        await tester.pumpAndSettle();
      }
      expect(pulls, 1);

      await tester.dragFrom(centre, const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(periods, isNotEmpty);
      expect(tester.takeException(), isNull);
    });
  }
}
