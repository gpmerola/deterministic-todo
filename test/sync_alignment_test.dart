import 'dart:io';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/sync_service.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_server.dart';

typedef _Device = ({
  AppDatabase db,
  TaskRepository repo,
  SyncService sync,
  SupabaseClient client,
});

/// Regressions of build 400: a device ahead of the server only by its stamp
/// comes back to the shared row.
void main() {
  late SyntheticSyncServer server;
  final devices = <_Device>[];

  Future<_Device> device(String id) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final client = await server.client();
    final made = (
      db: db,
      repo: TaskRepository(db, deviceId: id),
      sync: SyncService(db, client),
      client: client,
    );
    devices.add(made);
    return made;
  }

  Future<Task> task(_Device on, String id) =>
      (on.db.select(on.db.tasks)..where((t) => t.id.equals(id))).getSingle();

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);
  setUp(
    () => server = SyntheticSyncServer()
      ..overview = true
      ..contentFingerprints = true,
  );
  tearDown(() async {
    for (final item in devices) {
      await item.sync.dispose();
      await item.client.dispose();
      await item.db.close();
    }
    devices.clear();
  });

  test('completions undone offline never hide a later web edit', () async {
    final phone = await device('phone');
    final web = await device('web');
    final id = await phone.repo.create('Synthetic', showDate: '2026-12-21');
    await phone.sync.sync();
    await web.sync.sync();
    for (var i = 0; i < 2; i++) {
      await phone.repo.setCompleted(await task(phone, id), true);
      await phone.repo.undoCompletion(await task(phone, id));
    }
    await phone.sync.sync();
    await web.repo.updateDetails(
      await task(web, id),
      title: 'Edited on the web',
      showDate: '2026-12-22',
    );
    await web.sync.sync();
    await phone.sync.sync();
    expect((await task(phone, id)).title, 'Edited on the web');
    expect(phone.sync.latest.alignment?.divergedBuckets, anyOf(isNull, 0));
    // The next local edit starts above every version already used.
    final before = (await task(phone, id)).logicalVersion;
    await phone.repo.setCompleted(await task(phone, id), true);
    expect((await task(phone, id)).logicalVersion, greaterThan(before));
  });

  test(
    'a row left ahead by an older build is adopted from the server',
    () async {
      final phone = await device('phone');
      final web = await device('web');
      final id = await phone.repo.create('Synthetic', showDate: '2026-12-21');
      await phone.sync.sync();
      await web.sync.sync();
      // Nothing queued, higher stamp: the state builds up to 399 could leave.
      await (phone.db.update(phone.db.tasks)..where((t) => t.id.equals(id)))
          .write(const TasksCompanion(logicalVersion: Value(40)));
      await web.repo.updateDetails(
        await task(web, id),
        title: 'Edited on the web',
        showDate: '2026-12-22',
      );
      await web.sync.sync();
      await phone.sync.sync();
      expect((await task(phone, id)).title, 'Edited on the web');
      expect(await phone.db.observedLamport(), greaterThanOrEqualTo(40));
    },
  );

  test('a pending edit is never replaced by an older server row', () async {
    final phone = await device('phone');
    final id = await phone.repo.create('Synthetic', showDate: '2026-12-21');
    await phone.sync.sync();
    server.beforeWrite = (_, _) async => throw const SocketException('down');
    await phone.repo.updateDetails(
      await task(phone, id),
      title: 'Local edit',
      showDate: '2026-12-21',
    );
    await phone.sync.sync();
    expect((await task(phone, id)).title, 'Local edit');
    server.beforeWrite = null;
    await phone.sync.sync();
    expect(server.tables['tasks']![id]!['title'], 'Local edit');
  });

  for (final days in [1, 3]) {
    test('$days days brought forward offline, completed on the web', () async {
      final phone = await device('phone');
      final web = await device('web');
      final id = await phone.repo.create(
        'Synthetic',
        showDate: '2026-12-20',
        recurrence: everyDayRecurrence,
      );
      await phone.sync.sync();
      await web.sync.sync();
      await web.repo.setCompleted(await task(web, id), true);
      await web.sync.sync();
      for (var day = 1; day <= days; day++) {
        await phone.repo.maintainDailyTasks('2026-12-${20 + day}').first;
      }
      for (var i = 0; i < 2; i++) {
        await phone.sync.sync();
        await web.sync.sync();
      }
      final row = server.tables['tasks']![id]!;
      for (final side in [phone, web]) {
        final local = await task(side, id);
        expect(local.status, row['status']);
        expect(local.showDate, row['show_date']);
        expect(local.logicalVersion, row['logical_version']);
      }
      expect(row['status'], 'completed');
    });
  }

  for (final phoneFirst in [true, false]) {
    test('completion undone on the phone, made offline on the web '
        '(phone first: $phoneFirst): the series goes on', () async {
      final phone = await device('phone');
      final web = await device('web');
      final id = await phone.repo.create(
        'Synthetic',
        showDate: '2026-12-21',
        recurrence: 'calendar:week:1',
      );
      await phone.sync.sync();
      await web.sync.sync();
      await phone.repo.setCompleted(await task(phone, id), true);
      await phone.sync.sync();
      // The web has not seen it, and completes the same occurrence.
      final next = await web.repo.setCompleted(await task(web, id), true);
      await phone.repo.undoCompletion(await task(phone, id));
      final order = phoneFirst ? [phone, web] : [web, phone];
      for (var i = 0; i < 3; i++) {
        for (final side in order) {
          await side.sync.sync();
        }
      }
      for (final side in order) {
        expect(await side.db.select(side.db.outboxEntries).get(), isEmpty);
        final open = [
          for (final t in await side.db.select(side.db.tasks).get())
            if (t.deletedAt == null && t.status != 'completed') t.showDate,
        ];
        expect(open, phoneFirst ? ['$next'] : ['2026-12-21']);
      }
    });
  }

  test('a series ended on the phone stays ended', () async {
    final phone = await device('phone');
    final web = await device('web');
    final id = await phone.repo.create(
      'Synthetic',
      showDate: '2026-12-21',
      recurrence: 'calendar:week:1',
    );
    await phone.sync.sync();
    await web.sync.sync();
    await phone.repo.setCompleted(await task(phone, id), true);
    final next = (await phone.db.select(phone.db.tasks).get()).singleWhere(
      (t) => t.id != id,
    );
    await phone.repo.softDelete(next);
    await web.repo.setCompleted(await task(web, id), true);
    for (final side in [phone, web, phone, web]) {
      await side.sync.sync();
    }
    for (final side in [phone, web]) {
      expect((await task(side, next.id)).deletedAt, isNotNull);
    }
  });

  test('sixty edits go out in parallel and all are confirmed', () async {
    final phone = await device('phone');
    final project = await phone.repo.createProject('Synthetic');
    for (var i = 0; i < 60; i++) {
      await phone.repo.create('t$i', projectId: project);
    }
    await phone.sync.sync();
    var running = 0;
    var most = 0;
    server.beforeWrite = (_, _) async {
      if (++running > most) most = running;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      running--;
    };
    await phone.repo.moveProjectToInbox(
      await phone.repo.activeProjects().getSingle(),
    );
    await phone.sync.sync();
    expect(most, inInclusiveRange(2, 6));
    expect(await phone.db.select(phone.db.outboxEntries).get(), isEmpty);
    expect(
      server.tables['tasks']!.values.map((row) => row['project_id']).toSet(),
      {null},
    );
  });

  test('an accepted edit leaves two history rows, not four', () async {
    final phone = await device('phone');
    final id = await phone.repo.create('Synthetic');
    await phone.sync.sync();
    Future<int> count() async =>
        (await phone.db.select(phone.db.activityRevisions).get()).length;
    final before = await count();
    await phone.repo.updateDetails(await task(phone, id), title: 'Edited');
    await phone.sync.sync();
    expect(await count() - before, 2);
  });

  test('preferences are read again after a first failure', () async {
    server.preferences = true;
    server.preferenceRows['agenda_filter_flags'] = {
      'key': 'agenda_filter_flags',
      'value': {
        'words': ['x'],
      },
      'deleted': false,
      'changed_at': 5,
      'updated_at': '2026-12-21T10:00:00.000001+00:00',
    };
    final phone = await device('phone');
    phone.sync.preferences.retryDelay = const Duration(milliseconds: 20);
    server.preferenceFailures = 3;
    await phone.sync.sync();
    for (var i = 0; i < 100; i++) {
      if (await phone.sync.preferences.settings.read('agenda_filter_flags') !=
          null) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(server.preferenceFailures, 0);
    expect(
      await phone.sync.preferences.settings.read('agenda_filter_flags'),
      isNotNull,
    );
  });
}
