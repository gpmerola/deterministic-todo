import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/views/agenda_weeks_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tenere premuto un giorno crea un evento in quella data '
      '(build 380)', (tester) async {
    CivilDate? opened;
    CivilDate? created;
    const day = CivilDate(2026, 12, 15);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 60,
            height: 90,
            child: AgendaDayCell(
              date: day,
              today: const CivilDate(2026, 12, 13),
              entries: const [],
              colors: const {},
              onDay: (d) => opened = d,
              onCreateOnDay: (d) => created = d,
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.byKey(const ValueKey('agenda-day-2026-12-15')));
    expect(created, day);
    expect(opened, isNull);
    await tester.tap(find.byKey(const ValueKey('agenda-day-2026-12-15')));
    await tester.pumpAndSettle();
    expect(opened, day);
  });
}
