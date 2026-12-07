import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('one page holds undated tasks and history; no sync, two tabs', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = TaskRepository(db, deviceId: 'synthetic');
    await repository.create('Fixture senza data');
    await tester.pumpWidget(
      MaterialApp(
        home: MaintenanceView(
          repository: repository,
          // Asked for a tab that is not offered: opens the first one.
          initial: MaintenanceTab.sync,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Manutenzione'), findsOneWidget);
    expect(find.byKey(const ValueKey('maintenance-tab-sync')), findsNothing);
    expect(find.text('Fixture senza data'), findsOneWidget);
    expect(find.text('1 senza data'), findsOneWidget);
    // Embedded: the sheet's own title and close button are gone.
    expect(find.byTooltip('Chiudi'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('maintenance-tab-history')));
    await tester.pumpAndSettle();
    expect(find.text('Ultimi 90 giorni su questo dispositivo'), findsOneWidget);
    expect(find.byTooltip('Esporta storico'), findsOneWidget);
    // One bar only: the history does not bring its own.
    expect(find.byType(AppBar), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
