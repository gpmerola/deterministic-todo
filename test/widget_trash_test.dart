import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TaskRepository setup(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    return repository;
  }

  Future<void> settings(WidgetTester tester, TaskRepository repository) async {
    await tester.pumpWidget(TodoApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Impostazioni'));
    await tester.pumpAndSettle();
  }

  testWidgets('Ripristina la sezione senza toccare il progetto archiviato', (
    tester,
  ) async {
    final repository = setup(tester);
    final db = repository.db;
    final id = await repository.createProject('Attivo');
    await repository.createProjectSection(id, 'Sezione sintetica');
    await repository.createProject('Archiviato');
    final archived = await (db.select(
      db.projects,
    )..where((p) => p.name.equals('Archiviato'))).getSingle();
    await repository.updateProject(archived, isArchived: true);
    await repository.updateProjectSection(
      await db.select(db.projectSections).getSingle(),
      isArchived: true,
    );
    await settings(tester, repository);
    await tester.tap(find.text('Cestino'));
    await tester.pumpAndSettle();
    expect(find.text('Progetti (1)'), findsOneWidget);
    expect(find.text('Sezioni (1)'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(const PageStorageKey('trash-sections')),
        matching: find.byTooltip('Ripristina'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sezioni (1)'), findsNothing);
    expect(find.text('Progetti (1)'), findsOneWidget);
    expect(
      (await db.select(db.projectSections).getSingle()).isArchived,
      isFalse,
    );
    await tester.tap(find.byTooltip('Ripristina'));
    await tester.pumpAndSettle();
    expect(find.text('Cestino vuoto'), findsOneWidget);
    expect(find.text('Svuota'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  testWidgets('il Cestino nelle Impostazioni ripristina le attività', (
    tester,
  ) async {
    final repository = setup(tester);
    final db = repository.db;
    final id = await repository.create('Da recuperare');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.softDelete(task);
    await settings(tester, repository);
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
    final repository = setup(tester);
    final db = repository.db;
    final id = await repository.create('Da svuotare');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.softDelete(task);
    await settings(tester, repository);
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
    final repository = setup(tester);
    final db = repository.db;
    final undatedId = await repository.create('Inbox da ripulire');
    await repository.create(
      'Attività pianificata',
      status: TaskStatus.available,
      showDate: CivilDate.fromDateTime(DateTime.now()).toString(),
    );
    await settings(tester, repository);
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
}
