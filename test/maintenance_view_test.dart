import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Settings separates history, backup and advanced tools', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = TaskRepository(db, deviceId: 'synthetic');
    var backup = 0, pin = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            repository: repository,
            checkForUpdates: () async {},
            showCompleted: () {},
            onPinCalendar: () => pin++,
            onCalendarBackup: () => backup++,
            dailyStepGoal: 5000,
            onDailyStepGoalChanged: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Manutenzione'), findsNothing);
    await tester.tap(find.text('Storico'));
    await tester.pumpAndSettle();
    expect(find.text('Ultimi 90 giorni su questo dispositivo'), findsOneWidget);
    expect(find.byTooltip('Esporta storico'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Backup'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup'));
    await tester.pumpAndSettle();
    expect(find.text('Esporta CSV'), findsOneWidget);
    await tester.ensureVisible(find.text('Backup del Calendario'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup del Calendario'));
    expect(backup, 1);
    expect(find.text('Aggiungi alla schermata Home'), findsNothing);
    expect(find.text('Salute dati'), findsNothing);
    await tester.scrollUntilVisible(find.text('Avanzate'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avanzate'));
    await tester.pumpAndSettle();
    expect(find.text('Salute dati'), findsOneWidget);
    await tester.ensureVisible(find.text('Aggiungi alla schermata Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi alla schermata Home'));
    expect(pin, 1);
    expect(find.text('Problemi di sincronizzazione'), findsNothing);
    await tester.scrollUntilVisible(find.text('Controlla aggiornamenti'), 200);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Controlla aggiornamenti')).dy,
      greaterThan(
        tester.getTopLeft(find.text('Cancella tutti i dati locali')).dy,
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('only close action preserves the unsaved draft', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = TaskRepository(db, deviceId: 'synthetic');
    await repository.create('Originale');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Originale'));
    await tester.pumpAndSettle();
    expect(find.text('Chiudi'), findsNothing);
    final title = find.byKey(const ValueKey('task-editor-title'));
    await tester.enterText(title, 'Bozza sintetica');
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect((await db.select(db.tasks).getSingle()).title, 'Originale');
    await tester.tap(find.text('Originale'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(title).controller!.text, 'Bozza sintetica');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
