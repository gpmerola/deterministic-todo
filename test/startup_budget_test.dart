import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Counts the statements SQLite receives.
class _Counter extends QueryInterceptor {
  int selects = 0;
  int writes = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects++;
    return executor.runSelect(statement, args);
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    writes++;
    return executor.runInsert(statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    writes++;
    return executor.runUpdate(statement, args);
  }

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    writes++;
    return executor.runDelete(statement, args);
  }
}

void main() {
  // Lightness budget (build 380): opening the app on Oggi reads a bounded
  // number of queries, whatever the size of the history, and an idle minute
  // afterwards reads nothing. A new eager query at startup fails here.
  testWidgets('avvio leggero: query limitate e nessun polling a riposo', (
    tester,
  ) async {
    final counter = _Counter();
    final db = AppDatabase.forTesting(
      NativeDatabase.memory().interceptWith(counter),
    );
    final repository = TaskRepository(db, deviceId: 'test-device');
    for (var i = 0; i < 200; i++) {
      await repository.create('Storico $i');
    }
    final project = await repository.createProject('Progetto');
    await repository.create('Nel progetto', projectId: project);
    counter
      ..selects = 0
      ..writes = 0;
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Oggi'), findsWidgets);
    expect(counter.selects, lessThanOrEqualTo(_startupSelectBudget));
    expect(counter.writes, lessThanOrEqualTo(_startupWriteBudget));
    counter.selects = 0;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(counter.selects, 0, reason: 'no polling while idle');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
    await tester.pump(const Duration(milliseconds: 1));
  });
}

/// Measured on build 380, with a margin. Raise it only with a reason in the
/// CHANGELOG.
const _startupSelectBudget = 15; // 7 measured
const _startupWriteBudget = 4; // 2 measured
