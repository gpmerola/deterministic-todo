import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local_settings.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/health_details.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets(
    'Salute dati hosts "Scollega questo dispositivo" (moved from Settings)',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = TaskRepository(db, deviceId: 'test-device');
      var disconnected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataHealthView(
              repository: repository,
              onDisconnect: () async => disconnected++,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('health-disconnect')),
        200,
      );
      await tester.tap(find.byKey(const ValueKey('health-disconnect')));
      await tester.pump();
      expect(disconnected, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await db.close();
    },
  );

  testWidgets('nothing to do: one line, the rest under Dettagli', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await LocalSettings(
      db,
    ).write('last_backup_at', DateTime.utc(2026, 12, 20).toIso8601String());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DataHealthView(repository: repository)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Tutto a posto'), findsOneWidget);
    expect(find.text('Dati locali'), findsNothing);
    expect(find.byIcon(Icons.error_outline), findsNothing);
    await openHealthDetails(tester);
    expect(find.text('Dati locali'), findsOneWidget);
    expect(find.text('Preferenze precedenti'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('interrupted series are reviewed one by one (build 400)', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    for (final title in ['Synthetic resumed', 'Synthetic over']) {
      final id = await repository.create(
        title,
        showDate: '2026-01-05',
        recurrence: 'calendar:week:1',
      );
      // Completed without a successor, as builds up to 399 could leave it.
      await (db.update(db.tasks)..where((t) => t.id.equals(id))).write(
        TasksCompanion(
          status: const Value('completed'),
          completedAt: Value(DateTime(2026, 1, 5).microsecondsSinceEpoch),
        ),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DataHealthView(repository: repository)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final row = find.byKey(const ValueKey('health-interrupted-series'));
    await tester.scrollUntilVisible(row, 200);
    expect(find.text('2 senza una prossima data'), findsOneWidget);
    await tester.tap(find.descendant(of: row, matching: find.text('Rivedi')));
    await tester.pumpAndSettle();

    Finder on(String title, Pattern label) => find.descendant(
      of: find
          .ancestor(of: find.text(title), matching: find.byType(Column))
          .first,
      matching: find.textContaining(label),
    );
    await tester.tap(on('Synthetic resumed', 'Riprendi da'));
    await tester.pumpAndSettle();
    expect(find.text('Synthetic resumed'), findsNothing);
    await tester.tap(on('Synthetic over', 'È conclusa'));
    await tester.pumpAndSettle();
    expect(find.text('Nessuna ricorrenza da controllare.'), findsOneWidget);
    final open = await (db.select(
      db.tasks,
    )..where((t) => t.status.equals('completed').not())).get();
    expect(open.map((t) => t.title), ['Synthetic resumed']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
    await db.close();
  });

  testWidgets('a completion that is not saved gives the row back', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final id = await repository.create('Synthetic', showDate: '2026-01-05');
    await db
        .update(db.tasks)
        .write(const TasksCompanion(recurrence: Value('calendar:quarter:1')));
    final task = await (db.select(
      db.tasks,
    )..where((t) => t.id.equals(id))).getSingle();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [TaskTile(task: task, repository: repository)],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(
      find.text(const UnknownRecurrenceException().toString()),
      findsOneWidget,
    );
    expect(find.text('Synthetic'), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 10));
    await db.close();
  });
}
