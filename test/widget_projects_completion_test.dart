import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

void main() {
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
}
