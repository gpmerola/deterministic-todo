import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/sync_service.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/ui/display_dates.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/health_details.dart';
import 'support/today_menu.dart';

void main() {
  test('la descrizione accessibile non dipende solo dal colore', () {
    final task = Task(
      id: 'task-a',
      title: 'Vitamine',
      itemKind: 'task',
      status: TaskStatus.available.name,
      showDate: '2026-08-08',
      priority: 4,
      position: 1,
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      ).encode(),
      createdAt: 1,
      updatedAt: 1,
      logicalVersion: 1,
      deviceId: 'device-a',
    );

    expect(taskAccessibilityLabel(task), contains('Priorità P1'));
    expect(taskAccessibilityLabel(task), contains('Ripetizione ogni giorno'));
    expect(taskAccessibilityLabel(task), contains('Data 2026-08-08'));
  });

  testWidgets('target tattili e semantica restano accessibili', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create(
      'Prioritaria',
      status: TaskStatus.available,
      showDate: '2026-08-08',
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      ).encode(),
      priority: 4,
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
        child: TodoApp(repository: repository),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final settingsSize = tester.getSize(find.byTooltip('Altro'));
    expect(settingsSize.width, greaterThanOrEqualTo(48));
    expect(settingsSize.height, greaterThanOrEqualTo(48));
    final taskSemantics = tester.getSemantics(find.byType(TaskTile));
    expect(taskSemantics.label, contains('Priorità P1'));
    expect(taskSemantics.label, contains('Ripetizione ogni giorno'));
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('creazione rapida con Invio aggiorna Inbox', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      'Comprare il pane',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Comprare il pane'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('Oggi esclude il backlog non pianificato dei progetti', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final projectId = await repository.createProject('Lavoro');
    await repository.create('Backlog progetto', projectId: projectId);
    await repository.create('Inbox personale');

    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('Backlog progetto'), findsNothing);
    expect(find.text('Inbox personale'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('Oggi separa visivamente attività arretrate e correnti', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final today = CivilDate.fromDateTime(DateTime.now());
    await repository.create(
      'Task arretrata',
      status: TaskStatus.available,
      showDate: today.addDays(-1).toString(),
    );
    await repository.create(
      'Task odierna',
      status: TaskStatus.available,
      showDate: today.toString(),
    );
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    final overdueHeader = find.byKey(const ValueKey('today-group-overdue'));
    final currentHeader = find.byKey(const ValueKey('today-group-current'));
    expect(overdueHeader, findsOneWidget);
    expect(currentHeader, findsOneWidget);
    expect(
      tester.getTopLeft(overdueHeader).dy,
      lessThan(tester.getTopLeft(find.text('Task arretrata')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Task arretrata')).dy,
      lessThan(tester.getTopLeft(currentHeader).dy),
    );
    expect(
      tester.getTopLeft(currentHeader).dy,
      lessThan(tester.getTopLeft(find.text('Task odierna')).dy),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('Impostazioni è raggiungibile su uno schermo Android', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('Oggi'), findsWidgets);
    expect(find.text('Inbox'), findsNothing);
    expect(find.text('In attesa'), findsNothing);
    expect(find.text('Progetti'), findsOneWidget);
    expect(find.text('Completate'), findsNothing);
    await openSettingsFromToday(tester);
    await tester.pumpAndSettle();

    expect(find.text('Privacy'), findsNothing);
    expect(find.text('Attività completate'), findsOneWidget);
    // Advanced tools are folded.
    await tester.scrollUntilVisible(find.text('Avanzate'), 300);
    await tester.pumpAndSettle();
    expect(find.text('Avanzate'), findsOneWidget);
    expect(find.text('Importa da Todoist'), findsNothing);
    expect(find.byTooltip('Indietro'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('Chrome largo usa una navigazione desktop minimale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');

    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Inbox'), findsNothing);
    expect(find.text('In attesa'), findsNothing);
    expect(find.text('Oggi'), findsWidgets);
    expect(find.text('Prossime'), findsOneWidget);
    expect(find.text('Progetti'), findsOneWidget);
    expect(find.byTooltip('Nuova attività'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('la ricerca tratta + e > come testo senza creare attività', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cerca'));
    await tester.pumpAndSettle();
    expect(find.text('Cerca attività, progetti e link'), findsOneWidget);
    expect(find.byTooltip('Link per servizio'), findsOneWidget);
    expect(find.byTooltip('Cancella ricerca'), findsNothing);
    for (final text in ['+ Report domani', '>']) {
      await tester.enterText(find.byType(EditableText).first, text);
      await tester.pumpAndSettle();
      expect(find.text('Nessuna attività trovata.'), findsOneWidget);
      expect(find.byTooltip('Cancella ricerca'), findsOneWidget);
    }
    expect(await db.select(db.tasks).get(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
    await tester.pump();
  });

  testWidgets('i risultati della ricerca mostrano il progetto (build 381)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final project = await repository.createProject('Clinica');
    final taskId = await repository.create('Referto Rossi', projectId: project);
    await repository.create('Referto senza progetto');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cerca'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'referto');
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('task-project-dot-$taskId')), findsOneWidget);
    expect(find.textContaining('Clinica'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
    await tester.pump();
  });

  testWidgets('le transizioni UI sono brevi e non coinvolgono il composer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');

    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    final pageMotion = tester.widget<AnimatedSwitcher>(
      find.byKey(const ValueKey('page-motion')),
    );
    final titleMotion = tester.widget<AnimatedSwitcher>(
      find.byKey(const ValueKey('appbar-title-motion')),
    );
    expect(
      pageMotion.duration,
      lessThanOrEqualTo(const Duration(milliseconds: 150)),
    );
    expect(
      titleMotion.duration,
      lessThanOrEqualTo(const Duration(milliseconds: 120)),
    );

    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets(
    'Prossime mostra una timeline senza quadratini e indica i giorni vuoti',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = TaskRepository(db, deviceId: 'test-device');
      final tomorrow = CivilDate.fromDateTime(
        DateTime.now().add(const Duration(days: 1)),
      ).toString();
      await repository.create(
        'Attività domani',
        status: TaskStatus.scheduled,
        showDate: tomorrow,
      );
      await tester.pumpWidget(TodoApp(repository: repository));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prossime'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Tutte'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Attività domani'), findsOneWidget);
      expect(find.textContaining(' → '), findsOneWidget);
      expect(find.byKey(const ValueKey('jump-to-future-date')), findsOneWidget);
      // An icon in the app bar since build 351, not a row above the list.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byKey(const ValueKey('jump-to-future-date')),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Vai a data'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await db.close();
    },
  );

  testWidgets('indietro Android torna alla vista precedente senza uscire', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Prossime'));
    await tester.pump();
    expect(find.byKey(const ValueKey('jump-to-future-date')), findsOneWidget);
    await tester.tap(find.text('Progetti'));
    await tester.pump();
    expect(find.text('Nessun progetto'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();

    expect(find.byKey(const ValueKey('jump-to-future-date')), findsOneWidget);
    expect(find.text('Nessun progetto'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Oggi'), findsWidgets);
    expect(find.byKey(const ValueKey('jump-to-future-date')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('Impostazioni espone Salute dati senza clutter nella home', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Diagnostica'), findsNothing);

    await openSettingsFromToday(tester);
    await tester.pumpAndSettle();
    // Folded with the other rarely used tools (build 342).
    await tester.scrollUntilVisible(find.text('Avanzate'), 300);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avanzate'));
    await tester.pumpAndSettle();
    expect(find.text('Diagnostica'), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DataHealthView(repository: repository)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Modifiche in attesa'), findsNothing);
    // Never backed up: the only line that asks for something.
    expect(find.text('Ultimo backup'), findsOneWidget);
    expect(find.text('Dati locali'), findsNothing);
    await openHealthDetails(tester);
    expect(find.text('Dati locali'), findsOneWidget);
    expect(find.text('Allineamento con il server'), findsOneWidget);
    expect(find.text('Non ancora verificato'), findsOneWidget);
    expect(find.text('Riscarica tutto dal server'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await db.close();
  });

  test(
    'etichetta di allineamento: gruppi, solo versioni, riparazione',
    () async {
      await initializeDateFormatting('it');
      final at = DateTime.utc(2026, 10, 12, 9);
      final time = momentLabel(at);
      expect(
        syncAlignmentLabel(
          SyncAlignment(0, checkedAt: at, contentChecked: true),
        ),
        'Allineato · $time',
      );
      expect(
        syncAlignmentLabel(
          SyncAlignment(1, checkedAt: at, contentChecked: false),
        ),
        '1 gruppo diverso dal server · $time · solo versioni',
      );
      expect(
        syncAlignmentLabel(
          SyncAlignment(3, checkedAt: at, contentChecked: true, repaired: true),
        ),
        '3 gruppi diversi dal server · $time · dopo download completo',
      );
    },
  );

  testWidgets('rosso di marca solo per il +, accento distinto dagli errori', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    for (final theme in [app.theme!, app.darkTheme!]) {
      expect(theme.floatingActionButtonTheme.backgroundColor, TodoApp.brandRed);
      // Plain actions must not look like errors (UI review, build 218).
      final primary = HSLColor.fromColor(theme.colorScheme.primary).hue;
      final error = HSLColor.fromColor(theme.colorScheme.error).hue;
      expect((primary - error).abs(), greaterThan(60));
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });
}
