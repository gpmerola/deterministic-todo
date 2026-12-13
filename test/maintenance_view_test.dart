import 'dart:async';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/ui/shell/app_update_flow.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  // In the app the Material localisations load the Italian dates.
  setUpAll(() => initializeDateFormatting('it'));
  testWidgets('Settings separates history, backup and advanced tools', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = TaskRepository(db, deviceId: 'synthetic');
    await repository.create('Senza giorno');
    var backup = 0, pin = 0, checks = 0;
    final pending = Completer<UpdateResult>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            repository: repository,
            checkForUpdates: () async {
              checks++;
              if (checks == 1) return pending.future;
              return UpdateResult.current;
            },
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
    expect(find.text('Movimento'), findsNothing);
    expect(find.byKey(const ValueKey('settings-count-trash')), findsNothing);
    expect(
      find.byKey(const ValueKey('settings-count-undated')),
      findsOneWidget,
    );
    final check = find.text('Controlla aggiornamenti');
    expect(check.hitTestable(), findsOneWidget);
    // Build 381: a thin row until something needs attention.
    expect(find.byKey(const ValueKey('settings-update-quiet')), findsOneWidget);
    expect(
      tester.getTopLeft(check).dy,
      lessThan(tester.getTopLeft(find.text('Account')).dy),
    );
    await tester.tap(check);
    await tester.pump();
    expect(find.textContaining('Verifica in corso'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-update-quiet')), findsNothing);
    await tester.tap(check);
    expect(checks, 1);
    pending.complete(UpdateResult.failed);
    await tester.pumpAndSettle();
    expect(find.textContaining('Tocca per riprovare'), findsOneWidget);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(checks, 2);
    expect(find.textContaining('App aggiornata'), findsOneWidget);
    expect(find.byKey(const ValueKey('settings-update-quiet')), findsOneWidget);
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
    await tester.ensureVisible(find.text('Esporta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Esporta'));
    await tester.pumpAndSettle();
    expect(find.text('CSV'), findsOneWidget);
    expect(find.text('JSON'), findsOneWidget);
    expect(find.text('Markdown (ZIP)'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text('CSV'), findsNothing);
    // Import sits next to export (build 380).
    expect(find.text('Importa backup'), findsOneWidget);
    await tester.ensureVisible(find.text('Backup del Calendario'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup del Calendario'));
    expect(backup, 1);
    expect(find.text('Aggiungi alla schermata Home'), findsNothing);
    expect(find.text('Diagnostica'), findsNothing);
    await tester.scrollUntilVisible(find.text('Avanzate'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avanzate'));
    await tester.pumpAndSettle();
    expect(find.text('Diagnostica'), findsOneWidget);
    // Opening Avanzate closed Backup.
    expect(find.text('Backup del Calendario'), findsNothing);
    await tester.ensureVisible(find.text('Aggiungi alla schermata Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aggiungi alla schermata Home'));
    expect(pin, 1);
    await tester.ensureVisible(find.text('Diagnostica'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diagnostica'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Esporta diagnostica'), findsOneWidget);
    expect(find.byType(DataHealthView), findsOneWidget);
    expect(find.text('Problemi di sincronizzazione'), findsNothing);
    await tester.tap(find.text('Cancella dati'));
    await tester.pumpAndSettle();
    expect(find.text('Cancella tutti i dati locali'), findsOneWidget);
    expect(find.text('Importa backup'), findsNothing);
    expect(find.text('Backup automatici'), findsNothing);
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
    const syncLabel = 'Salvato sul dispositivo · da sincronizzare';
    expect(find.text(syncLabel), findsNothing);
    expect(find.byTooltip(syncLabel), findsOneWidget);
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
