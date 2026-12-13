import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main({bool resize = true}) {
  testWidgets('drag sections and undo deletion from the editor menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, deviceId: 'synthetic');
    final project = await repo.createProject('Studio');
    final first = await repo.createProjectSection(project, 'Prima');
    final second = await repo.createProjectSection(project, 'Seconda');
    await repo.create(
      'Bozza',
      projectId: project,
      sectionId: second,
      notes: 'Leggi [documento](https://example.org)',
    );
    await tester.pumpWidget(
      TodoApp(repository: repo, enablePlatformServices: false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Progetti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Studio'));
    await tester.pumpAndSettle();
    // Build 380: long press for the actions, then «Riordina» shows handles.
    await tester.longPress(find.byKey(ValueKey('section-name-$first')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Riordina'));
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(ValueKey('drag-$first'))),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 25));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 180));
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect((await repo.activeSections(project).get()).first.id, second);
    await tester.tap(find.byKey(const ValueKey('reorder-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bozza'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Progetto: Studio'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(TaskEditor),
        matching: find.text('Seconda'),
      ),
      findsOneWidget,
    );
    await tester.longPress(find.text('documento').last);
    await tester.pumpAndSettle();
    expect(find.text('Modifica link'), findsOneWidget);
    expect(find.text('Copia link'), findsOneWidget);
    expect(find.text('Rimuovi link'), findsOneWidget);
    await tester.tap(find.text('Rimuovi link'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('task-editor-description')),
          )
          .controller!
          .text,
      'Leggi documento',
    );
    final trash = find.byKey(const ValueKey('task-editor-delete'));
    expect(trash, findsNothing);
    await tester.tap(find.byTooltip('Altre azioni'));
    await tester.pumpAndSettle();
    await tester.tap(trash);
    await tester.pumpAndSettle();
    expect(find.byType(TaskEditor), findsNothing);
    expect(find.text('Bozza'), findsNothing);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Bozza'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  for (final systemBack in [false, true]) {
    testWidgets('project reopens after scrolling, system back=$systemBack', (
      tester,
    ) async {
      if (resize) {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = TaskRepository(db, deviceId: 'synthetic');
      final project = await repository.createProject('Progetto di prova');
      final section = await repository.createProjectSection(
        project,
        'Sezione di prova',
      );
      for (var i = 0; i < 20; i++) {
        await repository.create(
          'Attività sintetica $i',
          projectId: project,
          sectionId: section,
        );
      }
      await tester.pumpWidget(
        TodoApp(repository: repository, enablePlatformServices: false),
      );
      await tester.pump();
      await tester.tap(find.text('Progetti'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progetto di prova'));
      await tester.pumpAndSettle();
      final list = find.byKey(PageStorageKey('project-list-$project'));
      await tester.drag(list, const Offset(0, -350));
      await tester.pumpAndSettle();
      final before = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position
          .pixels;
      expect(before, greaterThan(0));
      if (systemBack) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.byKey(const ValueKey('back-to-projects')));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progetto di prova'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      final after = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position
          .pixels;
      expect(after, closeTo(before, 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    });
  }

  testWidgets(
    'sections and unsectioned group keep independent state across projects',
    (tester) async {
      if (resize) {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = TaskRepository(db, deviceId: 'synthetic');
      final first = await repo.createProject('Primo progetto');
      final second = await repo.createProject('Secondo progetto');
      final a = await repo.createProjectSection(first, 'Sezione A');
      final b = await repo.createProjectSection(first, 'Sezione B');
      final other = await repo.createProjectSection(second, 'Sezione A');
      await repo.create('Attività A', projectId: first, sectionId: a);
      await repo.create('Attività B', projectId: first, sectionId: b);
      await repo.create('Attività libera', projectId: first);
      await repo.create('Altra attività', projectId: second, sectionId: other);
      await tester.pumpWidget(
        TodoApp(repository: repo, enablePlatformServices: false),
      );
      await tester.pump();
      await tester.tap(find.text('Progetti'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Primo progetto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sezione A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Senza sezione'));
      await tester.pumpAndSettle();
      expect(find.text('Attività A'), findsNothing);
      expect(find.text('Attività libera'), findsNothing);
      expect(find.text('Attività B'), findsOneWidget);
      Future<void> back() async {
        await tester.tap(find.byKey(const ValueKey('back-to-projects')));
        await tester.pumpAndSettle();
      }

      await back();
      await tester.tap(find.text('Secondo progetto'));
      await tester.pumpAndSettle();
      expect(find.text('Altra attività'), findsOneWidget);
      await back();
      await tester.tap(find.text('Primo progetto'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.text('Attività A'), findsNothing);
      expect(find.text('Attività libera'), findsNothing);
      expect(find.text('Attività B'), findsOneWidget);
      await tester.tap(find.text('Sezione A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Senza sezione'));
      await tester.pumpAndSettle();
      expect(find.text('Attività A'), findsOneWidget);
      expect(find.text('Attività libera'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    },
  );

  testWidgets(
    'riaprendo un progetto lungo torna allo stesso punto (build 380)',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = TaskRepository(db, deviceId: 'synthetic');
      final project = await repo.createProject('Lungo');
      await repo.createProject('Vuoto');
      for (var i = 0; i < 40; i++) {
        await repo.create('Voce $i', projectId: project);
      }
      await tester.pumpWidget(
        TodoApp(repository: repo, enablePlatformServices: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Progetti'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lungo'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
      await tester.pumpAndSettle();
      final before = tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position
          .pixels;
      expect(before, greaterThan(0));
      await tester.tap(find.byKey(const ValueKey('back-to-projects')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lungo'));
      await tester.pumpAndSettle();
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position
            .pixels,
        before,
      );
      await tester.tap(find.byKey(const ValueKey('back-to-projects')));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await db.close();
    },
  );
}
