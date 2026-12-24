import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/today_menu.dart';

void main() {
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
      await openProjects(tester);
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
}
