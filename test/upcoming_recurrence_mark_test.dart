import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('in Prossime la ricorrenza è un segno accanto al titolo '
      '(build 427)', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'synthetic');
    final day = CivilDate.fromDateTime(AppClock.now()).addDays(3).toString();
    await repository.create(
      'Bolletta sintetica',
      status: TaskStatus.available,
      showDate: day,
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.month,
      ).encode(),
    );
    await repository.create(
      'Una volta sola',
      status: TaskStatus.available,
      showDate: day,
    );
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prossime'));
    await tester.pumpAndSettle();
    expect(find.text('Bolletta sintetica'), findsOneWidget);
    expect(find.text('Una volta sola'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-recurrence-mark')), findsOneWidget);
    expect(find.textContaining('del mese'), findsNothing);
    // Screen readers still hear the rule.
    expect(
      find.bySemanticsLabel(RegExp('Ripetizione ogni .* del mese')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });
}
