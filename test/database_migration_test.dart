import 'dart:convert';
import 'dart:io';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local/database_connection_native.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test(
    'schema 7 keeps synced projects clean and queues legacy changes once',
    () async {
      final directory = await Directory.systemTemp.createTemp('todo-db-v7-');
      final file = File('${directory.path}/todo.sqlite');
      final initial = AppDatabase.forTesting(NativeDatabase(file));
      final repo = TaskRepository(initial, deviceId: 'fixture');
      final syncedId = await repo.createProject('Sincronizzato sintetico');
      final pendingId = await repo.createProject('Locale sintetico');
      final sectionId = await repo.createProjectSection(
        pendingId,
        'Sezione sintetica',
      );
      await initial.customStatement('DELETE FROM outbox_entries');
      final synced = await (initial.select(
        initial.projects,
      )..where((p) => p.id.equals(syncedId))).getSingle();
      await initial
          .into(initial.appSettings)
          .insert(
            AppSettingsCompanion.insert(
              key: 'sync_project:$syncedId',
              value: '${synced.logicalVersion}:${synced.deviceId}',
            ),
          );
      await initial.close();
      final legacy = sqlite.sqlite3.open(file.path);
      for (final table in ['projects', 'project_sections']) {
        for (final op in ['insert', 'update']) {
          legacy.execute('DROP TRIGGER ${table}_intent_$op');
        }
      }
      legacy.execute('PRAGMA user_version = 7');
      legacy.close();
      var upgraded = AppDatabase.forTesting(NativeDatabase(file));
      final pending = await upgraded.select(upgraded.outboxEntries).get();
      expect(pending.map((e) => e.entityId).toSet(), {pendingId, sectionId});
      expect(
        pending.every(
          (e) =>
              (jsonDecode(e.payload) as Map<String, dynamic>)['kind'] ==
              'legacy',
        ),
        isTrue,
      );
      await upgraded.close();
      upgraded = AppDatabase.forTesting(NativeDatabase(file));
      expect(await upgraded.select(upgraded.outboxEntries).get(), hasLength(2));
      await upgraded.close();
      await directory.delete(recursive: true);
    },
  );

  test('schema 12 separa lo stato locale dalle preferenze', () async {
    final directory = await Directory.systemTemp.createTemp('todo-db-state-');
    final file = File('${directory.path}/todo.sqlite');
    addTearDown(() => directory.delete(recursive: true));
    final before = AppDatabase.forTesting(NativeDatabase(file));
    await before.select(before.appSettings).get();
    await before.close();
    // Back to what build 399 stored.
    sqlite.sqlite3.open(file.path)
      ..execute('DROP TABLE local_state')
      ..execute(
        "INSERT OR REPLACE INTO app_settings VALUES ('device_id', 'd'), "
        "('agenda_hidden:k', 'x'), ('sync_lamport_counter', '41'), "
        "('purged:tasks:t1', '1'), ('editor_draft:t2', '{}'), "
        "('prefsync_cursor', '2026-12-01T00:00:00Z')",
      )
      ..execute('PRAGMA user_version = 11')
      ..close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect(
      [for (final row in await db.select(db.appSettings).get()) row.key]
        ..sort(),
      containsAll(['agenda_hidden:k', 'device_id']),
    );
    expect([
      for (final row in await db.select(db.appSettings).get()) row.key,
    ], isNot(contains('sync_lamport_counter')));
    expect(await db.observedLamport(), 41);
    expect(await db.isPurged('tasks', 't1'), isTrue);
    expect(await db.readState('editor_draft:t2'), '{}');
    expect(await db.readState('prefsync_cursor'), isNull);
  });

  test(
    'un blocco breve di un altro processo non impedisce di aprire',
    () async {
      final raw = sqlite.sqlite3.openInMemory();
      addTearDown(raw.close);
      configureNativeConnection(raw);
      expect(
        raw.select('PRAGMA busy_timeout').single.values.single,
        databaseBusyTimeout.inMilliseconds,
      );
    },
  );

  test('riprende una migrazione versione 2 rimasta a metà', () async {
    final directory = await Directory.systemTemp.createTemp(
      'todo-db-migration-',
    );
    final file = File('${directory.path}/todo.sqlite');
    final legacy = sqlite.sqlite3.open(file.path);
    legacy.execute('''
      CREATE TABLE tasks (
        id TEXT NOT NULL PRIMARY KEY,
        user_id TEXT NULL,
        title TEXT NOT NULL,
        notes TEXT NULL,
        status TEXT NOT NULL,
        show_date TEXT NULL,
        due_date TEXT NULL,
        time_minutes INTEGER NULL,
        time_zone TEXT NULL,
        position INTEGER NOT NULL,
        recurrence TEXT NULL,
        series_id TEXT NULL,
        occurrence_key TEXT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        completed_at INTEGER NULL,
        deleted_at INTEGER NULL,
        logical_version INTEGER NOT NULL DEFAULT 1,
        device_id TEXT NOT NULL,
        UNIQUE (series_id, occurrence_key)
      )
    ''');
    legacy.execute('''
      CREATE TABLE outbox_entries (
        operation_id TEXT NOT NULL PRIMARY KEY,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT NULL
      )
    ''');
    legacy.execute('''
      CREATE TABLE app_settings (
        key TEXT NOT NULL PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    legacy.execute('PRAGMA user_version = 2');
    legacy.execute(
      'ALTER TABLE tasks ADD COLUMN priority INTEGER NOT NULL DEFAULT 1',
    );
    legacy.execute('ALTER TABLE tasks ADD COLUMN project_id TEXT NULL');
    legacy.close();

    final database = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(() async {
      await database.close();
      await directory.delete(recursive: true);
    });

    expect(await database.select(database.tasks).get(), isEmpty);
    expect(await database.select(database.projects).get(), isEmpty);
    expect(await database.select(database.projectSections).get(), isEmpty);
    final version = await database
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 12);
    final columns = await database
        .customSelect('PRAGMA table_info(tasks)')
        .get();
    expect(
      columns.any((row) => row.read<String>('name') == 'item_kind'),
      isTrue,
    );
    final indexes = await database
        .customSelect("PRAGMA index_list('tasks')")
        .get();
    expect(
      indexes.any((row) => row.read<String>('name') == 'tasks_kind_order_idx'),
      isFalse,
    );
  });

  test('rimuove l indice riferimenti da un database versione 5', () async {
    final directory = await Directory.systemTemp.createTemp(
      'todo-db-v5-migration-',
    );
    final file = File('${directory.path}/todo.sqlite');
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    await initial.select(initial.tasks).get();
    await initial.close();

    final versionFive = sqlite.sqlite3.open(file.path);
    versionFive.execute(
      'CREATE INDEX tasks_kind_order_idx '
      'ON tasks (item_kind, deleted_at, position, created_at, id)',
    );
    versionFive.execute('PRAGMA user_version = 5');
    versionFive.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(() async {
      await upgraded.close();
      await directory.delete(recursive: true);
    });
    await upgraded.select(upgraded.tasks).get();
    final indexes = await upgraded
        .customSelect("PRAGMA index_list('tasks')")
        .get();
    expect(
      indexes.any((row) => row.read<String>('name') == 'tasks_kind_order_idx'),
      isFalse,
    );
  });

  test('schema 11 drops due_date and keeps history triggers working', () async {
    final directory = await Directory.systemTemp.createTemp('todo-db-v10-');
    final file = File('${directory.path}/todo.sqlite');
    final initial = AppDatabase.forTesting(NativeDatabase(file));
    final id = await TaskRepository(
      initial,
      deviceId: 'fixture',
    ).create('Attività sintetica', showDate: '2026-09-27');
    await initial.close();

    // Rebuild the version 10 shape: column, index and a trigger naming it.
    final legacy = sqlite.sqlite3.open(file.path);
    for (final op in ['insert', 'update', 'delete']) {
      legacy.execute('DROP TRIGGER tasks_history_$op');
    }
    legacy.execute('DROP INDEX tasks_dates_idx');
    legacy.execute('ALTER TABLE tasks ADD COLUMN due_date TEXT NULL');
    legacy.execute(
      'CREATE INDEX tasks_dates_idx ON tasks (deleted_at, show_date, due_date)',
    );
    legacy.execute(
      'CREATE TRIGGER tasks_history_update AFTER UPDATE ON tasks BEGIN '
      'INSERT INTO activity_revisions '
      '(entity_type, entity_id, operation, source, recorded_at, after_json) '
      "VALUES ('tasks', NEW.id, 'update', 'local_write', 0, "
      "json_object('due_date', NEW.due_date)); END",
    );
    legacy.execute("UPDATE tasks SET due_date = '2026-10-01'");
    legacy.execute('PRAGMA user_version = 10');
    legacy.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(() async {
      await upgraded.close();
      await directory.delete(recursive: true);
    });
    final columns = await upgraded
        .customSelect('PRAGMA table_info(tasks)')
        .map((row) => row.read<String>('name'))
        .get();
    expect(columns, isNot(contains('due_date')));
    final task = await upgraded.select(upgraded.tasks).getSingle();
    expect((task.id, task.showDate), (id, '2026-09-27'));
    final indexColumns = await upgraded
        .customSelect("PRAGMA index_info('tasks_dates_idx')")
        .map((row) => row.read<String>('name'))
        .get();
    expect(indexColumns, ['deleted_at', 'show_date']);

    await upgraded.customStatement("UPDATE tasks SET title = 'Rinominata'");
    final revision =
        await (upgraded.select(upgraded.activityRevisions)
              ..orderBy([(r) => OrderingTerm.desc(r.sequence)])
              ..limit(1))
            .getSingle();
    expect(revision.afterJson, contains('Rinominata'));
    expect(revision.afterJson, isNot(contains('due_date')));
  });
}
