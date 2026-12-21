import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/domain/task_series.dart';
import 'package:deterministic_todo/services/export_service.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regressions of build 400: a recurring series never ends in silence.
void main() {
  late AppDatabase db;
  late TaskRepository repo;
  late DateTime now;

  Future<Task> get(String id) =>
      (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingle();
  Future<List<Task>> open() async => [
    for (final t in await db.select(db.tasks).get())
      if (t.deletedAt == null && t.status != 'completed') t,
  ];
  Future<List<String?>> openDates() async => [
    for (final t in await open()) t.showDate,
  ];
  Future<void> move(Task task, String date, {String? recurrence}) =>
      repo.updateDetails(
        task,
        title: task.title,
        showDate: date,
        recurrence: recurrence ?? task.recurrence,
      );

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);
  setUp(() {
    now = DateTime(2026, 12, 21, 10);
    AppClock.source = () => now = now.add(const Duration(seconds: 1));
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = TaskRepository(db, deviceId: 'phone');
  });
  tearDown(() async {
    AppClock.reset();
    await db.close();
  });

  test('tomorrow\'s occurrence done today: the series goes on', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-21',
      recurrence: 'calendar:day:1',
    );
    expect('${await repo.setCompleted(await get(id), true)}', '2026-12-22');
    await move((await open()).single, '2026-12-21');
    final next = await repo.setCompleted((await open()).single, true);
    expect('$next', '2026-12-23');
    expect(await openDates(), ['2026-12-23']);
  });

  test('an occurrence moved back a week still has a successor', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-14',
      recurrence: 'calendar:week:1',
    );
    await repo.setCompleted(await get(id), true);
    final generated = (await open()).single;
    await move(
      generated,
      '${CivilDate.parse(generated.showDate!).addDays(-7)}',
    );
    final next = await repo.setCompleted((await open()).single, true);
    expect(await openDates(), ['$next']);
  });

  test('«dopo il completamento» done twice in a day keeps its date', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-21',
      recurrence: 'afterCompletion:day:3',
    );
    await repo.setCompleted(await get(id), true);
    for (var i = 0; i < 3; i++) {
      final next = await repo.setCompleted((await open()).single, true);
      expect('$next', '2026-12-24');
      expect(await openDates(), ['2026-12-24']);
    }
    final keys = [
      for (final t in await db.select(db.tasks).get()) t.occurrenceKey,
    ];
    expect(keys.toSet().length, keys.length);
  });

  test('complete and undo, twice: one open occurrence', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-21',
      recurrence: 'calendar:week:1',
    );
    for (var i = 0; i < 3; i++) {
      await repo.setCompleted(await get(id), true);
      expect(await openDates(), ['2026-12-28']);
      await repo.undoCompletion(await get(id));
      expect(await openDates(), ['2026-12-21']);
    }
  });

  test('a stale, trashed or completed row creates nothing', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-21',
      recurrence: 'calendar:week:1',
    );
    final stale = await get(id);
    await repo.setCompleted(stale, true);
    expect(await repo.setCompleted(stale, true), isNull);
    expect(await openDates(), ['2026-12-28']);
    final next = (await open()).single;
    await repo.softDelete(next);
    expect(await repo.setCompleted(next, true), isNull);
    expect(await open(), isEmpty);
  });

  test('a repetition of a newer app is refused, not dropped', () async {
    final id = await repo.create('Synthetic', showDate: '2026-12-21');
    await (db.update(db.tasks)..where((t) => t.id.equals(id))).write(
      const TasksCompanion(recurrence: Value('calendar:quarter:1')),
    );
    expect(RecurrenceRule.decode('calendar:quarter:1'), isNull);
    await expectLater(
      repo.setCompleted(await get(id), true),
      throwsA(isA<UnknownRecurrenceException>()),
    );
    expect((await get(id)).status, isNot('completed'));
  });

  test('a series on the 31st survives emptying the trash', () async {
    now = DateTime(2026, 1, 31, 10);
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-01-31',
      recurrence: 'calendar:month:1',
    );
    await repo.setCompleted(await get(id), true);
    expect(await openDates(), ['2026-02-28']);
    await repo.softDelete(await get(id));
    await repo.purgeLocalTrash();
    now = DateTime(2026, 2, 28, 10);
    expect(
      '${await repo.setCompleted((await open()).single, true)}',
      '2026-03-31',
    );
  });

  test('a new rule repeats from the date chosen with it', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-03',
      recurrence: 'calendar:week:1',
    );
    await repo.setCompleted(await get(id), true);
    await move(
      (await open()).single,
      '2026-12-28',
      recurrence: 'calendar:month:1',
    );
    final task = (await open()).single;
    expect(repo.series.labelDate(task), '2026-12-28');
    expect('${await repo.setCompleted(task, true)}', '2027-01-28');
  });

  test('one occurrence moved elsewhere leaves the day of the series', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-20',
      recurrence: 'calendar:month:1',
    );
    await repo.setCompleted(await get(id), true);
    await move((await open()).single, '2027-01-25');
    final moved = (await open()).single;
    expect(repo.series.labelDate(moved), '2026-12-20');
    now = DateTime(2027, 1, 25, 10);
    expect('${await repo.setCompleted(moved, true)}', '2027-02-20');
  });

  test('a repetition added again never collides with a past date', () async {
    final id = await repo.create(
      'Synthetic',
      showDate: '2026-12-21',
      recurrence: 'calendar:day:1',
    );
    await repo.setCompleted(await get(id), true);
    final next = (await open()).single;
    await repo.updateDetails(next, title: next.title, showDate: '2026-12-21');
    await move(await get(next.id), '2026-12-21', recurrence: 'calendar:day:1');
    expect((await get(next.id)).occurrenceKey, '2026-12-21#2');
    expect(
      '${await repo.setCompleted(await get(next.id), true)}',
      '2026-12-22',
    );
  });

  group('interrupted series', () {
    /// What builds up to 399 left behind: completed, no successor.
    Future<String> interrupted(String recurrence) async {
      final id = await repo.create(
        'Synthetic',
        showDate: '2026-12-07',
        recurrence: recurrence,
      );
      final done = DateTime(2026, 12, 8, 9).microsecondsSinceEpoch;
      await (db.update(db.tasks)..where((t) => t.id.equals(id))).write(
        TasksCompanion(
          status: const Value('completed'),
          completedAt: Value(done),
        ),
      );
      return id;
    }

    test('listed, resumed once from today on', () async {
      final id = await interrupted('calendar:week:1');
      final item = (await repo.interruptedSeries()).single;
      expect(item.seriesId, id);
      expect('${item.next}', '2026-12-21');
      expect('${await repo.resumeSeries(id)}', '2026-12-21');
      expect(await repo.resumeSeries(id), isNull);
      expect(await openDates(), ['2026-12-21']);
      expect(await repo.interruptedSeries(), isEmpty);
    });

    test('after completion: today when the date is past', () async {
      final id = await interrupted('afterCompletion:day:3');
      expect('${await repo.resumeSeries(id)}', '2026-12-21');
    });

    test('declared over: hidden until completed again', () async {
      await interrupted('calendar:month:1');
      await repo.endSeries((await repo.interruptedSeries()).single);
      expect(await repo.interruptedSeries(), isEmpty);
      expect(await open(), isEmpty);
    });

    test('ended by trashing the open occurrence: never listed', () async {
      final id = await repo.create(
        'Synthetic',
        showDate: '2026-12-21',
        recurrence: 'calendar:week:1',
      );
      await repo.setCompleted(await get(id), true);
      expect(await repo.interruptedSeries(), isEmpty);
      await repo.softDelete((await open()).single);
      expect(await repo.interruptedSeries(), isEmpty);
      await repo.purgeLocalTrash();
      expect(await repo.interruptedSeries(), isEmpty);
    });

    test(
      'an occurrence withdrawn by an undo does not end the series',
      () async {
        final id = await repo.create(
          'Synthetic',
          showDate: '2026-12-21',
          recurrence: 'calendar:week:1',
        );
        await repo.setCompleted(await get(id), true);
        final done = (await get(id)).completedAt;
        await repo.undoCompletion(await get(id));
        // The other device's completion arrives without a next occurrence.
        await (db.update(db.tasks)..where((t) => t.id.equals(id))).write(
          TasksCompanion(
            status: const Value('completed'),
            completedAt: Value(done),
          ),
        );
        expect((await repo.interruptedSeries()).single.seriesId, id);
        expect('${await repo.resumeSeries(id)}', '2026-12-28');
        expect(await openDates(), ['2026-12-28']);
      },
    );

    test('ended by removing the repetition: never listed', () async {
      final id = await repo.create(
        'Synthetic',
        showDate: '2026-12-21',
        recurrence: 'calendar:week:1',
      );
      await repo.setCompleted(await get(id), true);
      final next = (await open()).single;
      await repo.updateDetails(next, title: next.title, showDate: '2026-12-28');
      await repo.setCompleted((await open()).single, true);
      expect(await repo.interruptedSeries(), isEmpty);
    });
  });

  test(
    'the backup carries the day of a series, never over a known one',
    () async {
      const key = '${TaskSeries.settingPrefix}s1';
      await repo.series.write(
        's1',
        const TaskSeries(
          anchor: CivilDate(2026, 1, 31),
          rule: 'calendar:month:1',
        ),
      );
      final json = await ExportService(db).exportJson();
      expect(json, contains(key));
      final target = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(target.close);
      await ExportService(target).importValidated(json);
      final other = TaskRepository(target, deviceId: 'other');
      expect('${(await other.series.read('s1'))!.anchor}', '2026-01-31');
      await other.series.write(
        's1',
        const TaskSeries(
          anchor: CivilDate(2026, 5, 9),
          rule: 'calendar:month:1',
        ),
      );
      await ExportService(target).importValidated(json);
      expect('${(await other.series.read('s1'))!.anchor}', '2026-05-09');
    },
  );
}
