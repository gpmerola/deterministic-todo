import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/link_syntax.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/ui/linked_text.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    expect(find.text('Cerca'), findsNothing);
    expect(find.byKey(const ValueKey('task-editor-title')), findsOneWidget);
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
    // Every line, up to 20 (build 426).
    expect(notesPreviewLines, 20);
    expect(preview.maxLines, notesPreviewLines);
    expect(preview.text.toPlainText(), 'Latte\n- pane\n- uova\n- caffè');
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
    expect(find.text('Prossime'), findsOneWidget);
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
        notesPreviewLines,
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
}
