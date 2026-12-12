import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TaskRepository repository;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = TaskRepository(
      db,
      deviceId: '00000000-0000-4000-8000-000000000001',
    );
  });

  tearDown(() => db.close());

  test('creazione offline salva task e outbox nella stessa base', () async {
    final id = await repository.create('  Pagare bolletta  ');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    final outbox = await db.select(db.outboxEntries).get();
    expect(task.title, 'Pagare bolletta');
    expect(task.status, TaskStatus.inbox.name);
    expect(outbox.single.entityId, id);
  });

  test('una modifica usa il massimo Lamport remoto osservato', () async {
    final id = await repository.create('Versione protetta');
    await db
        .into(db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(key: 'sync_lamport_counter', value: '20'),
        );
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();

    await repository.setCompleted(task, true);

    final completed = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    expect(completed.status, TaskStatus.completed.name);
    expect(completed.logicalVersion, 21);
  });

  test('creazione rapida può pianificare una data civile', () async {
    final id = await repository.create(
      'Dentista',
      status: TaskStatus.scheduled,
      showDate: '2026-08-05',
    );
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();

    expect(task.status, TaskStatus.scheduled.name);
    expect(task.showDate, '2026-08-05');
    expect(task.timeMinutes, isNull);
    expect(task.timeZone, isNull);
  });

  test('tombstone resta nel database ma sparisce dalla vista attiva', () async {
    final id = await repository.create('Da eliminare');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.softDelete(task);
    final persisted = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    expect(persisted.deletedAt, isNotNull);
    expect(await repository.watchAll().first, isEmpty);

    await repository.restore(persisted);
    final restored = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    expect(restored.deletedAt, isNull);
    expect(restored.logicalVersion, persisted.logicalVersion + 1);
    expect(await repository.watchAll().first, hasLength(1));
  });

  test(
    'la vista senza data esclude pianificate, completate e cestino',
    () async {
      final undatedId = await repository.create('Inbox storica');
      final projectId = await repository.createProject('Progetto');
      await repository.create('Backlog nel progetto', projectId: projectId);
      await repository.create(
        'Pianificata',
        status: TaskStatus.available,
        showDate: '2026-08-31',
      );
      final completedId = await repository.create('Completata senza data');
      final completed = await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(completedId))).getSingle();
      await repository.setCompleted(completed, true);
      final deletedId = await repository.create('Cestinata senza data');
      final deleted = await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(deletedId))).getSingle();
      await repository.softDelete(deleted);

      final tasks = await repository.watchUndatedActive().first;

      expect(tasks.map((task) => task.id), [undatedId]);
      expect(await repository.watchSettingsCounts().first, (
        trash: 1,
        undated: 1,
      ));
    },
  );

  test('svuota cestino elimina elementi locali e relativo outbox', () async {
    final taskId = await repository.create('Da eliminare definitivamente');
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(taskId))).getSingle();
    await repository.softDelete(task);
    final projectId = await repository.createProject('Progetto archiviato');
    final project = await (db.select(
      db.projects,
    )..where((row) => row.id.equals(projectId))).getSingle();
    await repository.updateProject(project, isArchived: true);

    await repository.purgeLocalTrash();

    expect(await db.select(db.tasks).get(), isEmpty);
    expect(await db.select(db.projects).get(), isEmpty);
    expect(
      await (db.select(
        db.outboxEntries,
      )..where((row) => row.entityId.equals(taskId))).get(),
      isEmpty,
    );
  });

  test('la generazione calendario ripetuta non duplica occorrenze', () async {
    final id = await repository.create('Controllo mensile');
    var task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    await repository.updateDetails(
      task,
      title: task.title,
      showDate: '2024-01-31',
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.month,
      ).encode(),
    );
    task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();
    expect(
      await repository.generateCalendarOccurrences(
        task,
        const CivilDate(2024, 3, 31),
      ),
      2,
    );
    expect(
      await repository.generateCalendarOccurrences(
        task,
        const CivilDate(2024, 3, 31),
      ),
      0,
    );
    final dates =
        (await db.select(db.tasks).get())
            .map((row) => row.showDate)
            .whereType<String>()
            .toList()
          ..sort();
    expect(dates, ['2024-01-31', '2024-02-29', '2024-03-31']);
  });

  test('la stessa occorrenza ha un id uguale su dispositivi diversi', () {
    expect(
      recurringOccurrenceId('series-a', '2026-08-08'),
      recurringOccurrenceId('series-a', '2026-08-08'),
    );
    expect(
      recurringOccurrenceId('series-a', '2026-08-08'),
      isNot(recurringOccurrenceId('series-a', '2026-08-09')),
    );
  });

  test('completare una ricorrenza giornaliera crea il giorno dopo', () async {
    final today = CivilDate.fromDateTime(DateTime.now());
    final id = await repository.create(
      'Vitamine',
      status: TaskStatus.available,
      showDate: today.toString(),
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      ).encode(),
    );
    final current = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();

    final nextDate = await repository.setCompleted(current, true);

    final tasks = await db.select(db.tasks).get();
    expect(tasks, hasLength(2));
    expect(nextDate, today.addDays(1));
    expect(
      tasks
          .singleWhere((task) => task.status != TaskStatus.completed.name)
          .showDate,
      today.addDays(1).toString(),
    );
  });

  test('Undo della ricorrenza ripristina la task senza duplicati', () async {
    final today = CivilDate.fromDateTime(DateTime.now());
    final id = await repository.create(
      'Vitamine',
      status: TaskStatus.available,
      showDate: today.toString(),
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      ).encode(),
    );
    final current = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(id))).getSingle();

    await repository.setCompleted(current, true);
    await repository.undoCompletion(current);

    final active = await repository.watchActive().first;
    expect(active, hasLength(1));
    expect(active.single.id, id);
    expect(active.single.status, TaskStatus.available.name);
  });

  test('completare di nuovo dopo Undo ricrea la prossima occorrenza', () async {
    final today = CivilDate.fromDateTime(DateTime.now());
    final id = await repository.create(
      'Vitamine',
      status: TaskStatus.available,
      showDate: today.toString(),
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      ).encode(),
    );
    Future<Task> row(String id) =>
        (db.select(db.tasks)..where((row) => row.id.equals(id))).getSingle();

    await repository.setCompleted(await row(id), true);
    await repository.undoCompletion(await row(id));
    final next = await repository.setCompleted(await row(id), true);

    expect(next, today.addDays(1));
    final active = await repository.watchActive().first;
    expect(active, hasLength(1));
    expect(active.single.showDate, today.addDays(1).toString());
    expect(active.single.status, isNot(TaskStatus.completed.name));
    expect(await repository.watchTrash().first, isEmpty);
    expect((await repository.watchSettingsCounts().first).trash, 0);
    final intents = await (db.select(
      db.outboxEntries,
    )..where((row) => row.entityId.equals(active.single.id))).get();
    expect(intents.last.operation, 'upsert');
  });

  test('dopo Undo il Cestino non offre un doppione della ricorrenza', () async {
    final today = CivilDate.fromDateTime(DateTime.now());
    final id = await repository.create(
      'Vitamine',
      status: TaskStatus.available,
      showDate: today.toString(),
      recurrence: const RecurrenceRule(
        type: RecurrenceType.calendar,
        unit: RecurrenceUnit.day,
      ).encode(),
    );
    Future<Task> row(String id) =>
        (db.select(db.tasks)..where((row) => row.id.equals(id))).getSingle();

    await repository.setCompleted(await row(id), true);
    final generated = (await repository.watchActive().first).single;
    await repository.undoCompletion(await row(id));

    expect(await repository.watchTrash().first, isEmpty);
    expect((await repository.watchSettingsCounts().first).trash, 0);
    await expectLater(
      repository.restore(await row(generated.id)),
      throwsA(isA<FormatException>()),
    );
    expect(await repository.watchActive().first, hasLength(1));

    // Trashing the only open occurrence is still restorable.
    await repository.softDelete(await row(id));
    final trash = await repository.watchTrash().first;
    expect(trash.map((task) => task.id), contains(id));
    await repository.restore(await row(id));
    expect((await repository.watchActive().first).single.id, id);
  });

  test('le viste attive e completate non caricano record inutili', () async {
    final activeId = await repository.create('Attiva');
    final completedId = await repository.create('Completata');
    final completed = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(completedId))).getSingle();
    await repository.setCompleted(completed, true);

    expect((await repository.watchActive().first).single.id, activeId);
    expect((await repository.watchCompleted().first).single.id, completedId);
  });

  test('la migrazione crea gli indici delle viste principali', () async {
    final indexes = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name LIKE 'tasks_%_idx' ORDER BY name",
        )
        .get();

    expect(
      indexes.map((row) => row.read<String>('name')),
      containsAll(['tasks_dates_idx', 'tasks_status_order_idx']),
    );
  });

  test('crea progetto, sezione e attività nella destinazione scelta', () async {
    final projectId = await repository.createProject('Ricerca', color: 'blue');
    final sectionId = await repository.createProjectSection(projectId, 'Idee');
    final taskId = await repository.create(
      'Nuovo studio',
      projectId: projectId,
      sectionId: sectionId,
    );

    final project = await db.select(db.projects).getSingle();
    final section = await db.select(db.projectSections).getSingle();
    final task = await (db.select(
      db.tasks,
    )..where((row) => row.id.equals(taskId))).getSingle();
    expect(project.color, 'blue');
    expect(section.projectId, project.id);
    expect(task.projectId, project.id);
    expect(task.sectionId, section.id);
  });

  test(
    'multi-row drag preserves relative order and rejects a stale snapshot',
    () async {
      for (final name in ['A', 'B', 'C', 'D']) {
        await repository.createProject(name);
      }
      final snapshot = await repository.activeProjects().get();
      expect(await repository.reorderProjects(snapshot, 0, 2), isTrue);
      expect(await repository.reorderProjects(snapshot, 1, 0), isFalse);
      final updated = await repository.activeProjects().get();
      expect(updated.map((p) => p.name), ['B', 'C', 'A', 'D']);
      expect(updated.last.logicalVersion, snapshot.last.logicalVersion);
      expect(await repository.reorderProjects(updated, 2, 0), isTrue);
      expect((await repository.activeProjects().get()).map((p) => p.name), [
        'A',
        'B',
        'C',
        'D',
      ]);
    },
  );

  test('riordina e archivia progetti e sezioni senza perdere i dati', () async {
    final firstId = await repository.createProject('Primo');
    final secondId = await repository.createProject('Secondo');
    final firstSectionId = await repository.createProjectSection(
      firstId,
      'Prima sezione',
    );
    final secondSectionId = await repository.createProjectSection(
      firstId,
      'Seconda sezione',
    );
    final taskId = await repository.create(
      'Conservami',
      projectId: firstId,
      sectionId: firstSectionId,
    );
    var projects = await db.select(db.projects).get();
    var sections = await db.select(db.projectSections).get();

    await repository.reorderProjects(
      await repository.activeProjects().get(),
      0,
      1,
    );
    await repository.reorderSections(
      await repository.activeSections(firstId).get(),
      0,
      1,
    );
    projects = await db.select(db.projects).get();
    sections = await db.select(db.projectSections).get();
    final first = projects.firstWhere((item) => item.id == firstId);
    final firstSection = sections.firstWhere(
      (item) => item.id == firstSectionId,
    );
    expect(
      first.position,
      greaterThan(projects.firstWhere((item) => item.id == secondId).position),
    );
    expect(
      firstSection.position,
      greaterThan(
        sections.firstWhere((item) => item.id == secondSectionId).position,
      ),
    );
    expect(first.logicalVersion, 2);
    expect(firstSection.logicalVersion, 2);

    await repository.updateProject(first, isArchived: true);
    await repository.updateProjectSection(firstSection, isArchived: true);
    expect(
      (await (db.select(
        db.projects,
      )..where((row) => row.id.equals(firstId))).getSingle()).isArchived,
      isTrue,
    );
    expect(
      (await (db.select(
        db.projectSections,
      )..where((row) => row.id.equals(firstSectionId))).getSingle()).isArchived,
      isTrue,
    );
    expect(
      (await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(taskId))).getSingle()).title,
      'Conservami',
    );
  });

  test('Completate limita il carico e archivia quelle oltre un anno', () async {
    for (var index = 0; index < 205; index++) {
      final id = await repository.create('Completata $index');
      final task = await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(id))).getSingle();
      await repository.setCompleted(task, true);
    }
    expect(await repository.watchCompleted().first, hasLength(200));

    final oldest = (await db.select(db.tasks).get()).first;
    await (db.update(db.tasks)..where((row) => row.id.equals(oldest.id))).write(
      TasksCompanion(
        completedAt: Value(
          DateTime.now()
              .subtract(const Duration(days: 366))
              .toUtc()
              .microsecondsSinceEpoch,
        ),
      ),
    );
    expect(
      await repository.archiveCompletedOlderThan(
        DateTime.now().subtract(const Duration(days: 365)),
      ),
      1,
    );
    expect(
      (await (db.select(
        db.tasks,
      )..where((row) => row.id.equals(oldest.id))).getSingle()).deletedAt,
      isNotNull,
    );
  });

  test(
    'reset locale è atomico e conserva soltanto identità dispositivo',
    () async {
      final projectId = await repository.createProject('Casa');
      await repository.create('Task', projectId: projectId);
      await db
          .into(db.appSettings)
          .insert(
            AppSettingsCompanion.insert(key: 'device_id', value: 'device-test'),
          );
      await db
          .into(db.appSettings)
          .insert(
            AppSettingsCompanion.insert(key: 'temporary', value: 'value'),
          );

      await repository.resetAllLocalData();

      expect(await db.select(db.tasks).get(), isEmpty);
      expect(await db.select(db.projects).get(), isEmpty);
      expect(await db.select(db.projectSections).get(), isEmpty);
      expect(await db.select(db.outboxEntries).get(), isEmpty);
      final settings = await db.select(db.appSettings).get();
      expect(settings.single.key, 'device_id');
    },
  );
}
