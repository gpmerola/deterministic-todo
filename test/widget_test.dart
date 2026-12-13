import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/sync_service.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/link_syntax.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/ui/display_dates.dart';
import 'package:deterministic_todo/ui/linked_text.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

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

    final settingsSize = tester.getSize(find.byTooltip('Impostazioni'));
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
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pump();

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

  testWidgets('il desktop mostra il dettaglio laterale opzionale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Apri dettaglio');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Apri dettaglio'));
    await tester.pumpAndSettle();
    expect(find.text('Dettagli'), findsOneWidget);
    expect(find.byTooltip('Chiudi dettagli'), findsOneWidget);
    expect(find.byKey(const ValueKey('task-editor-title')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('task-editor-title')),
      'Dettaglio modificato',
    );
    await tester.tap(find.byKey(const ValueKey('task-editor-title')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Dettaglio modificato'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Dettagli'), findsNothing);
    expect(find.byKey(const ValueKey('task-editor-title')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
    await tester.pump();
  });

  testWidgets('il sync non ricrea il pannello né sovrascrive una bozza web', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final id = await repository.create('Titolo iniziale');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Titolo iniziale'));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('task-editor-title'));
    await tester.enterText(field, 'Bozza ancora in scrittura');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.updateDetails(task, title: 'Titolo remoto');
    await tester.pump();

    expect(find.text('Dettagli'), findsOneWidget);
    expect(
      tester.widget<TextField>(field).controller!.text,
      'Bozza ancora in scrittura',
    );
    expect(find.byKey(ValueKey('desktop-inline-editor-$id')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('l editor ignora tutte le vecchie scorciatoie globali', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Modifica senza interruzioni');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Modifica senza interruzioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('task-editor-title')));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();

    expect(find.byKey(const ValueKey('mobile-quick-add-field')), findsNothing);
    expect(find.text('Cerca attività, progetti e link'), findsNothing);
    expect(find.byKey(const ValueKey('task-editor-title')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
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

  testWidgets('i link Todoist mostrano la parola senza URL esteso', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: LinkedText('[Tracker](https://example.com/path)')),
      ),
    );

    expect(find.text('Tracker'), findsOneWidget);
    expect(find.textContaining('https://example.com'), findsNothing);
  });

  testWidgets('il Cestino nelle Impostazioni ripristina le attività', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final id = await repository.create('Da recuperare');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.softDelete(task);
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cestino'));
    await tester.pumpAndSettle();

    expect(find.text('Da recuperare'), findsOneWidget);
    await tester.tap(find.byTooltip('Ripristina').first);
    await tester.pumpAndSettle();
    expect(find.text('Cestino vuoto'), findsOneWidget);
    expect(find.text('Svuota'), findsNothing);
    expect(
      (await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(id))).getSingle()).deletedAt,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il Cestino può essere svuotato definitivamente', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final id = await repository.create('Da svuotare');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.softDelete(task);
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cestino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Svuota'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Svuota cestino'));
    await tester.pumpAndSettle();

    expect(find.text('Cestino vuoto'), findsOneWidget);
    expect(find.text('Svuota'), findsNothing);
    expect(await db.select(db.tasks).get(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('Impostazioni permette di ripulire le attività senza data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final undatedId = await repository.create('Inbox da ripulire');
    await repository.create(
      'Attività pianificata',
      status: TaskStatus.available,
      showDate: CivilDate.fromDateTime(DateTime.now()).toString(),
    );
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Senza data'));
    await tester.pumpAndSettle();

    expect(find.text('Inbox da ripulire'), findsOneWidget);
    expect(find.text('Attività pianificata'), findsNothing);
    await tester.tap(find.byTooltip('Rimuovi attività senza data'));
    await tester.pumpAndSettle();
    expect(find.text('Nessuna attività senza data'), findsOneWidget);
    expect(find.text('Senza data (0)'), findsNothing);
    expect(
      (await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(undatedId))).getSingle()).deletedAt,
      isNotNull,
    );
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Inbox da ripulire'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('la descrizione Todoist appare sotto il titolo con link puliti', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final id = await repository.create('Update PhD');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.updateDetails(
      task,
      title: task.title,
      notes: 'Methods paper [Paper1](https://example.com/paper)',
    );
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('Update PhD'), findsOneWidget);
    expect(find.textContaining('Methods paper Paper1'), findsOneWidget);
    expect(find.textContaining('https://example.com'), findsNothing);
    await tester.tap(find.text('Update PhD'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Paper1'), findsNothing);
    expect(find.byTooltip('Modifica descrizione'), findsOneWidget);
    await tester.tap(find.byTooltip('Modifica descrizione'));
    await tester.pumpAndSettle();
    final description = tester.widget<TextField>(
      find.byKey(const ValueKey('task-editor-description')),
    );
    expect(description.controller!.text, contains('Paper1'));
    expect(find.textContaining('https://example.com'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  test('l anteprima della descrizione elimina solo le righe vuote', () {
    expect(notesPreview(null), isNull);
    expect(notesPreview('  \n \n'), isNull);
    expect(
      notesPreview('Latte  \n\n\n- pane\n  - uova'),
      'Latte\n- pane\n  - uova',
    );
  });

  testWidgets('una descrizione su più righe è visibile oltre la prima', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final id = await repository.create('Spesa');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.updateDetails(
      task,
      title: task.title,
      notes: 'Latte\n\n- pane\n- uova\n- caffè',
    );
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    final preview = tester.widget<RichText>(
      find.descendant(
        of: find.byType(TaskTile),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().startsWith('Latte'),
        ),
      ),
    );
    expect(preview.maxLines, notesPreviewLines);
    expect(preview.text.toPlainText(), 'Latte\n- pane\n- uova\n- caffè');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('lo swipe nel cestino offre Annulla e ripristina la task', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Non eliminarmi');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.drag(find.text('Non eliminarmi'), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.text('Spostata nel cestino'), findsOneWidget);
    expect(find.text('Annulla'), findsOneWidget);

    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Non eliminarmi'), findsOneWidget);
    expect((await db.select(db.tasks).getSingle()).deletedAt, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('lo swipe nel cestino si salva prima che la riga si chiuda', (
    tester,
  ) async {
    // Build 273: the write waited for the 260 ms row resize.
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final id = await repository.create('Cestinami');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.drag(find.text('Cestinami'), const Offset(-700, 0));
    // The swipe movement is 220 ms; the resize that follows lasts 260 ms.
    await tester.pump(const Duration(milliseconds: 230));
    await tester.pump(const Duration(milliseconds: 30));
    expect((await db.select(db.tasks).getSingle()).deletedAt, isNotNull);
    // Still closing: the lists keep the row until onDismissed.
    final row = find.byKey(ValueKey('dismiss-$id'));
    expect(row, findsOneWidget);
    expect(find.text('Spostata nel cestino'), findsNothing);
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(find.text('Spostata nel cestino'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('un link e-mail mostra solo il nome', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LinkedText(
            'Scrivere a [Segreteria KCL](mailto:synthetic@example.invalid)',
          ),
        ),
      ),
    );
    expect(find.textContaining('Segreteria KCL'), findsOneWidget);
    expect(find.textContaining('mailto'), findsNothing);
    expect(find.textContaining('['), findsNothing);
    expect(
      markdownToPlainText('[Segreteria KCL](mailto:synthetic@example.invalid)'),
      'Segreteria KCL',
    );
  });

  testWidgets('l annuncio con Undo scompare automaticamente', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Annuncio temporaneo');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.drag(find.text('Annuncio temporaneo'), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.text('Spostata nel cestino'), findsOneWidget);
    expect(find.byTooltip('Chiudi'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Spostata nel cestino'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il pulsante Chiudi rimuove subito un avviso', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Chiudi annuncio');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.drag(find.text('Chiudi annuncio'), const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(find.text('Spostata nel cestino'), findsOneWidget);
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(find.text('Spostata nel cestino'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('lo swipe elimina solo verso sinistra oltre una soglia lunga', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Swipe sicuro');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    final dismissible = tester.widget<Dismissible>(find.byType(Dismissible));
    expect(dismissible.direction, DismissDirection.endToStart);
    expect(
      dismissible.dismissThresholds[DismissDirection.endToStart],
      greaterThanOrEqualTo(0.7),
    );
    expect(
      dismissible.movementDuration,
      greaterThanOrEqualTo(const Duration(milliseconds: 200)),
    );
    expect(
      dismissible.resizeDuration,
      greaterThanOrEqualTo(const Duration(milliseconds: 220)),
    );
    await tester.drag(find.text('Swipe sicuro'), const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(find.text('Swipe sicuro'), findsOneWidget);

    expect((await db.select(db.tasks).getSingle()).deletedAt, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('lo swipe iniziato sulla spunta non muove né elimina la task', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Spunta protetta');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('completion-no-swipe-zone'))),
    );
    await gesture.moveBy(const Offset(-500, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('Spunta protetta'), findsOneWidget);
    expect(find.text('Spostata nel cestino'), findsNothing);
    expect((await db.select(db.tasks).getSingle()).deletedAt, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il composer mobile crea dal foglio inferiore', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      'Visita domani',
    );
    await tester.pump();
    final composer = tester.widget<TextField>(
      find.byKey(const ValueKey('mobile-quick-add-field')),
    );
    expect(composer.decoration?.helperText, isNotNull);
    expect(composer.decoration?.helperText, isNot(contains('Pianificata')));
    await tester.tap(find.byKey(const ValueKey('mobile-quick-add-submit')));
    await tester.pumpAndSettle();

    final task = (await db.select(db.tasks).get()).single;
    expect(task.title, 'Visita');
    expect(task.showDate, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il composer desktop usa una riga e Invio crea la task', (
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

    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('mobile-quick-add-field')),
    );
    expect(field.maxLines, 1);
    await tester.enterText(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      'Creata con invio',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    final created = await db.select(db.tasks).getSingle();
    expect(created.title, 'Creata con invio');
    expect(created.showDate, CivilDate.fromDateTime(DateTime.now()).toString());
    expect(created.status, TaskStatus.available.name);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('la pressione lunga manda una task nel Cestino con Undo', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Elimina intuitivamente');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    // Rows carry no ⋮ any more (build 346).
    expect(find.byTooltip('Azioni attività'), findsNothing);
    await tester.longPress(find.text('Elimina intuitivamente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cestino').last);
    await tester.pump();
    expect((await db.select(db.tasks).getSingle()).deletedAt, isNotNull);
    expect(find.text('Annulla'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il composer mobile appare al primo frame senza attendere I/O', (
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

    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .focusNode
          .hasFocus,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('ricorrenza e priorità sono riconoscibili nella lista', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create(
      'Report settimanale',
      showDate: '2026-08-09',
      recurrence: 'calendar:week:1',
      priority: 4,
    );

    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.textContaining('ogni domenica'), findsOneWidget);
    expect(find.textContaining('Mostra'), findsNothing);
    final checkbox = tester.widget<Checkbox>(find.byType(Checkbox).first);
    expect(checkbox.side!.color, Colors.red);
    final surface = tester.widget<AnimatedContainer>(
      find.byKey(
        ValueKey('task-surface-${(await db.select(db.tasks).getSingle()).id}'),
      ),
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect((decoration.border! as Border).left.width, 3);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('le attività sono ordinate automaticamente per priorità', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('P4', priority: 1);
    await repository.create('P1', priority: 4);
    await repository.create('P2', priority: 3);
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('P1')).dy,
      lessThan(tester.getTopLeft(find.text('P2')).dy),
    );
    expect(
      tester.getTopLeft(find.text('P2')).dy,
      lessThan(tester.getTopLeft(find.text('P4')).dy),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('Progetti naviga da elenco minimale al dettaglio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final projectId = await repository.createProject('Casa');
    await repository.create('Pulizie', projectId: projectId);
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Progetti'));
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('I miei progetti'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip('Nuovo progetto'),
      ),
      findsOneWidget,
    );
    expect(find.text('Casa'), findsOneWidget);
    expect(find.text('Pulizie'), findsNothing);
    expect(find.textContaining('1 attività'), findsNothing);

    await tester.tap(find.text('Casa'));
    await tester.pumpAndSettle();
    expect(find.text('Pulizie'), findsOneWidget);
    expect(find.text('Senza sezione'), findsNothing);
    expect(find.byKey(const ValueKey('back-to-projects')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('I miei progetti'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byTooltip('Nuovo progetto'),
      ),
      findsOneWidget,
    );
    expect(find.text('Pulizie'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('nei progetti Aggiungi usa lo stesso composer rapido', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final projectId = await repository.createProject('Casa');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Progetti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casa'));
    await tester.pumpAndSettle();
    expect(find.text('Aggiungi'), findsNothing);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Casa'), findsOneWidget);
    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byTooltip('Progetto: Casa'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      'Test',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mobile-quick-add-submit')));
    await tester.pumpAndSettle();
    final created = await db.select(db.tasks).getSingle();
    expect(created.projectId, projectId);
    expect(created.sectionId, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  });

  testWidgets(
    'il menu progetto consente spostamento ed eliminazione con Undo',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = TaskRepository(db, deviceId: 'test-device');
      final firstId = await repository.createProject('Primo');
      await repository.createProject('Secondo');
      await tester.pumpWidget(TodoApp(repository: repository));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progetti'));
      await tester.pumpAndSettle();

      // Build 380: no permanent ⋮; a long press opens the actions.
      expect(find.byKey(ValueKey('project-actions-$firstId')), findsNothing);
      await tester.longPress(find.text('Primo'));
      await tester.pumpAndSettle();
      expect(find.text('Rinomina'), findsOneWidget);
      expect(find.text('Sposta giù'), findsNothing);
      expect(find.text('Elimina'), findsOneWidget);
      await tester.tap(find.text('Riordina'));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(ValueKey('drag-$firstId'))),
      );
      await tester.pump();
      await gesture.moveBy(const Offset(0, 25));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 60));
      await tester.pumpAndSettle();
      await gesture.up();
      await tester.pumpAndSettle();
      final ordered = await (db.select(
        db.projects,
      )..orderBy([(row) => OrderingTerm(expression: row.position)])).get();
      expect(ordered.last.id, firstId);
      await tester.tap(find.byKey(const ValueKey('reorder-done')));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Primo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elimina'));
      await tester.pumpAndSettle();
      expect(find.textContaining('eliminato'), findsOneWidget);
      expect(find.text('Annulla'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('Primo'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await db.close();
    },
  );

  testWidgets('chiudendo la tastiera il composer mobile si chiude subito', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      findsOneWidget,
    );

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-quick-add-field')), findsNothing);
    await db.close();
  });

  testWidgets('il composer non segue gli assestamenti della tastiera', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pumpAndSettle();

    Padding composerPadding() => tester.widget<Padding>(
      find.byKey(const ValueKey('mobile-quick-add-keyboard-padding')),
    );
    expect((composerPadding().padding as EdgeInsets).bottom, 312);

    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pump();
    expect((composerPadding().padding as EdgeInsets).bottom, 312);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il composer aggiunge subito una descrizione opzionale', (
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

    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-quick-add-notes')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('mobile-quick-add-field')),
      'Leggi articolo',
    );
    await tester.enterText(
      find.byKey(const ValueKey('mobile-quick-add-notes-field')),
      'Concentrati sui metodi',
    );
    await tester.tap(find.byKey(const ValueKey('mobile-quick-add-priority')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.ancestor(
        of: find.text('P1'),
        matching: find.byType(CheckedPopupMenuItem<int>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-quick-add-submit')));
    await tester.pumpAndSettle();

    final task = await db.select(db.tasks).getSingle();
    expect(task.notes, 'Concentrati sui metodi');
    expect(task.priority, 4);

    await tester.tap(find.byTooltip('Nuova attività'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Nessuna priorità'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il completamento si salva al tocco e la riga anima come prima', (
    tester,
  ) async {
    // Build 271: the write used to wait for the animation, and quitting
    // Chrome within about 0.4 s lost the completion.
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final taskId = await repository.create('Animami');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox).first);
    await tester.pump(const Duration(milliseconds: 50));
    expect((await db.select(db.tasks).getSingle()).status, 'completed');
    await tester.pump();
    // SQLite has the completion; the row is still shown, checked, open.
    final collapse = find.byKey(ValueKey('completion-collapse-$taskId'));
    expect(collapse, findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
    expect(tester.widget<AnimatedAlign>(collapse).heightFactor, 1);
    expect(find.byType(AnimatedSlide), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    expect(collapse, findsOneWidget);
    expect(tester.widget<AnimatedAlign>(collapse).heightFactor, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(collapse, findsOneWidget);

    await tester.pumpAndSettle();
    expect(collapse, findsNothing);
    expect((await db.select(db.tasks).getSingle()).status, 'completed');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('l Undo del completamento dura meno della cancellazione', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Completa rapidamente');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox).first);
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('Attività completata'), findsOneWidget);
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).duration,
      const Duration(seconds: 2),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('una ricorrenza completata annuncia la prossima data', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final today = CivilDate.fromDateTime(DateTime.now());
    await repository.create(
      'Ricorrenza annunciata',
      status: TaskStatus.available,
      showDate: today.toString(),
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      ).encode(),
    );
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Checkbox).first);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump();

    final next = today.addDays(1);
    // Build 380: the year only outside the current one.
    final expected = DateFormat(
      next.year == today.year ? 'EEEE d MMMM' : 'EEEE d MMMM yyyy',
      'it',
    ).format(next.asLocalDate);
    expect(find.text('Completata · prossima: $expected'), findsOneWidget);
    expect(find.byTooltip('Chiudi'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('i vecchi riferimenti restano accessibili come attività', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create(
      'Vecchio riferimento',
      notes: 'Nota conservata',
      itemKind: 'reference',
    );
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    expect(find.text('Riferimenti'), findsNothing);
    expect(find.text('Vecchio riferimento'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);
    expect(find.text('Progetti'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets(
    'una descrizione lunga allarga il foglio e resta tutta visibile',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = TaskRepository(db, deviceId: 'test-device');
      final notes = List.generate(
        10,
        (index) => 'Riga ${index + 1}',
      ).join('\n');
      await repository.create('Descrizione lunga', notes: notes);
      await tester.pumpWidget(TodoApp(repository: repository));
      await tester.pumpAndSettle();

      final preview = find.textContaining('Riga 1').first;
      expect(
        tester
            .widget<RichText>(
              find
                  .descendant(of: preview, matching: find.byType(RichText))
                  .first,
            )
            .maxLines,
        6,
      );
      await tester.tap(find.text('Descrizione lunga'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('task-editor-description')),
      );
      expect(field.maxLines, isNull);
      expect(tester.getSize(find.byType(TaskEditor)).height, greaterThan(460));
      expect(
        tester
            .getSize(find.byKey(const ValueKey('task-editor-description')))
            .height,
        greaterThan(200),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await db.close();
    },
  );

  testWidgets('la modifica attività usa un foglio inferiore compatto', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Apri editor');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Apri editor'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('task-editor-title')), findsOneWidget);
    // Build 380: Salva appears only after a change.
    expect(find.byKey(const ValueKey('task-editor-save')), findsNothing);
    expect(find.text('Ora'), findsNothing);
    expect(find.text('Stato'), findsNothing);
    expect(find.text('Scadenza'), findsNothing);
    expect(find.text('Nessun progetto'), findsOneWidget);
    expect(find.text('Note'), findsNothing);
    expect(
      tester.getSize(find.byType(TaskEditor)).height,
      lessThanOrEqualTo(460),
    );
    await tester.enterText(
      find.byKey(const ValueKey('task-editor-title')),
      'Editor confermato con Invio',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(
      (await db.select(db.tasks).getSingle()).title,
      'Editor confermato con Invio',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('Oggi non dichiara vuoto prima che SQLite risponda', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(TodoApp(repository: repository));

    // First frame: the stream has not emitted yet.
    expect(find.text('Nessuna attività'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Nessuna attività'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('Data nell editor riprogramma e salva l attività', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Riprogramma attività');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Riprogramma attività'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InputChip, 'Senza data'));
    // Until the dialog transition ends, a day cell near the screen centre
    // does not receive taps: the outcome depended on today's date.
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final target = DateTime(
      now.year,
      now.month,
      now.day == daysInMonth ? now.day - 1 : now.day + 1,
    );
    await tester.tap(find.text('${target.day}').last);
    await tester.tap(find.text('OK'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('task-editor-save')));
    await tester.pump(const Duration(milliseconds: 300));

    final saved = await db.select(db.tasks).getSingle();
    expect(saved.showDate, CivilDate.fromDateTime(target).toString());
    expect(
      saved.status,
      target.isAfter(DateTime(now.year, now.month, now.day))
          ? TaskStatus.scheduled.name
          : TaskStatus.available.name,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('domani nell editor riprogramma e viene rimosso dal titolo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await repository.create('Riprogramma attività');
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Riprogramma attività'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('task-editor-title')),
      'Riprogramma attività domani',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('task-editor-save')));
    await tester.pump(const Duration(milliseconds: 300));

    final saved = await db.select(db.tasks).getSingle();
    expect(saved.title, 'Riprogramma attività');
    expect(
      saved.showDate,
      CivilDate.fromDateTime(
        DateTime.now().add(const Duration(days: 1)),
      ).toString(),
    );
    expect(saved.status, TaskStatus.scheduled.name);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('un progetto chiamato Inbox si converte solo esplicitamente', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    final inboxId = await repository.createProject('Inbox');
    await repository.create('Dal contenitore Inbox', projectId: inboxId);
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();

    // The name alone no longer changes behaviour: it is an ordinary project.
    expect(find.text('Dal contenitore Inbox'), findsNothing);
    await tester.tap(find.text('Progetti'));
    await tester.pumpAndSettle();
    expect(find.text('Inbox'), findsOneWidget);

    await tester.longPress(find.text('Inbox'));
    await tester.pumpAndSettle();
    expect(find.text('Sposta in Inbox'), findsNothing);
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('confirm-delete-project-with-tasks')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nessun progetto'), findsOneWidget);

    await tester.tap(find.text('Oggi'));
    await tester.pumpAndSettle();
    expect(find.text('Dal contenitore Inbox'), findsOneWidget);
    final task = await db.select(db.tasks).getSingle();
    expect(task.projectId, isNull);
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

    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pump();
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
    expect(find.text('Dati locali'), findsOneWidget);
    expect(find.text('Ultimo backup'), findsOneWidget);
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
