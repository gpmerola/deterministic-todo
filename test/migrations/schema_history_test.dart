// Migration from every historic schema version to the current one.
//
// Two complementary sources, both under `drift_schemas/`:
//  * `drift_schema_vN.json`, the Drift dumps, drive the generated classes in
//    `test/generated_migrations/` and Drift's own SchemaVerifier;
//  * `sqlite/sqlite_schema_vN.json` is the complete SQLite schema a fresh
//    install of version N had, including the indexes and triggers the app
//    creates with raw SQL, which Drift's dump does not know.
// Versions 3 to 10 come from the Git history of `database.dart`; versions 1
// and 2 predate the public history and are reconstructed from the version 3
// upgrade path (`drift_schemas/README.md`).
import 'dart:convert';
import 'dart:io';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../generated_migrations/schema.dart';

const _current = 11;

Map<String, Object?> _dump(int version) =>
    jsonDecode(
          File(
            'drift_schemas/sqlite/sqlite_schema_v$version.json',
          ).readAsStringSync(),
        )
        as Map<String, Object?>;

String _normal(String sql) => sql.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Tables with their columns (order ignored: ALTER TABLE appends), plus
/// every index and trigger with its SQL.
({
  Map<String, Set<String>> tables,
  Map<String, String> indexes,
  Map<String, String> triggers,
})
_shape(sqlite.Database db) {
  final tables = <String, Set<String>>{};
  final indexes = <String, String>{};
  final triggers = <String, String>{};
  for (final row in db.select(
    "SELECT type, name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'",
  )) {
    final name = row['name'] as String;
    switch (row['type']) {
      case 'table':
        tables[name] = {
          for (final column in db.select('PRAGMA table_info("$name")'))
            '${column['name']} ${column['type']} '
                'notnull=${column['notnull']} '
                'default=${column['dflt_value']} pk=${column['pk']}',
        };
      case 'index':
        indexes[name] = _normal(row['sql'] as String);
      case 'trigger':
        triggers[name] = _normal(row['sql'] as String);
    }
  }
  return (tables: tables, indexes: indexes, triggers: triggers);
}

/// A synthetic value for a NOT NULL column without a default.
Object _value(String column, String type, int row) => switch (column) {
  'status' => 'inbox',
  'title' || 'name' => 'Synthetic $row',
  _ => type.toUpperCase().contains('INT') ? row : 'synthetic-$column-$row',
};

void _insert(sqlite.Database db, String table, int row) {
  final columns = <String>[];
  final values = <Object?>[];
  for (final column in db.select('PRAGMA table_info("$table")')) {
    final required = column['notnull'] == 1 && column['dflt_value'] == null;
    if (!required && column['pk'] == 0) continue;
    columns.add('"${column['name']}"');
    values.add(_value(column['name'] as String, column['type'] as String, row));
  }
  db.execute(
    'INSERT INTO "$table" (${columns.join(', ')}) '
    'VALUES (${List.filled(columns.length, '?').join(', ')})',
    values,
  );
}

void main() {
  late SchemaVerifier verifier;
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    verifier = SchemaVerifier(GeneratedHelper());
  });
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  test('there is a dump for every version up to the current one', () {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    expect(
      db.schemaVersion,
      _current,
      reason:
          'schemaVersion changed: run `make schema-dump`, commit '
          'drift_schemas/ and test/generated_migrations/, then update '
          '_current here',
    );
    expect(GeneratedHelper.versions, [for (var v = 1; v <= _current; v++) v]);
    for (var v = 1; v <= _current; v++) {
      expect(File('drift_schemas/drift_schema_v$v.json').existsSync(), isTrue);
      expect(_dump(v)['user_version'], v);
    }
  });

  test('the current code still creates the recorded current schema', () async {
    final directory = await Directory.systemTemp.createTemp('schema-now-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/db.sqlite');
    final db = AppDatabase.forTesting(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final raw = sqlite.sqlite3.open(file.path);
    addTearDown(raw.close);
    final recorded = {
      for (final entity in _dump(_current)['entities']! as List)
        (entity as Map)['name'] as String: _normal(entity['sql'] as String),
    };
    final actual = {
      for (final row in raw.select(
        "SELECT name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'",
      ))
        row['name'] as String: _normal(row['sql'] as String),
    };
    expect(
      actual,
      recorded,
      reason:
          'the schema changed without a new schemaVersion and dump '
          '(`make schema-dump`)',
    );
  });

  group('Drift schema (generated)', () {
    for (var from = 1; from < _current; from++) {
      test('v$from → v$_current', () async {
        final connection = await verifier.startAt(from);
        final db = AppDatabase.forTesting(connection);
        addTearDown(db.close);
        await verifier.migrateAndValidate(db, _current);
      });
    }

    test('a fresh database matches the current dump', () async {
      final connection = await verifier.startAt(_current);
      final db = AppDatabase.forTesting(connection);
      addTearDown(db.close);
      await verifier.migrateAndValidate(db, _current);
    });
  });

  group('complete SQLite schema of a fresh install at each version', () {
    late ({
      Map<String, Set<String>> tables,
      Map<String, String> indexes,
      Map<String, String> triggers,
    })
    fresh;

    setUpAll(() {
      final reference = sqlite.sqlite3.openInMemory();
      final entities = (_dump(_current)['entities']! as List).cast<Map>();
      for (final type in ['table', 'index', 'trigger']) {
        for (final entity in entities.where((e) => e['type'] == type)) {
          reference.execute(entity['sql'] as String);
        }
      }
      fresh = _shape(reference);
      reference.close();
    });

    for (var from = 1; from < _current; from++) {
      test('v$from → v$_current keeps the rows and ends on the same '
          'tables, indexes and triggers', () async {
        final directory = await Directory.systemTemp.createTemp(
          'schema-v$from-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final file = File('${directory.path}/db.sqlite');
        final dump = _dump(from);
        final legacy = sqlite.sqlite3.open(file.path);
        final entities = (dump['entities']! as List)
            .cast<Map<String, Object?>>();
        // Rows first, then the triggers: history and intent triggers of the
        // time are not the subject here, the upgrade is.
        for (final type in ['table', 'index']) {
          for (final entity in entities.where((e) => e['type'] == type)) {
            legacy.execute(entity['sql']! as String);
          }
        }
        final tables = [
          for (final entity in entities.where((e) => e['type'] == 'table'))
            entity['name']! as String,
        ];
        final seeded = <String, int>{};
        for (final table in ['tasks', 'projects', 'project_sections']) {
          if (!tables.contains(table)) continue;
          for (var row = 1; row <= 3; row++) {
            _insert(legacy, table, row);
          }
          seeded[table] = 3;
        }
        for (final setting in (dump['seed_settings']! as List).cast<Map>()) {
          legacy.execute(
            'INSERT INTO app_settings (key, value) VALUES (?, ?)',
            [setting['key'], setting['value']],
          );
        }
        legacy.execute(
          "INSERT INTO app_settings (key, value) VALUES ('device_id', 'synthetic')",
        );
        for (final entity in entities.where((e) => e['type'] == 'trigger')) {
          legacy.execute(entity['sql']! as String);
        }
        legacy.execute('PRAGMA user_version = $from');
        legacy.close();

        var db = AppDatabase.forTesting(NativeDatabase(file));
        final tasks = await db.select(db.tasks).get();
        expect(tasks.map((task) => task.title).toSet(), {
          'Synthetic 1',
          'Synthetic 2',
          'Synthetic 3',
        });
        expect(tasks.every((task) => task.itemKind == 'task'), isTrue);
        expect(tasks.every((task) => task.priority == 1), isTrue);
        expect(
          await db.select(db.projects).get(),
          hasLength(seeded['projects'] ?? 0),
        );
        expect(
          await db.select(db.projectSections).get(),
          hasLength(seeded['project_sections'] ?? 0),
        );
        final device = await (db.select(
          db.appSettings,
        )..where((row) => row.key.equals('device_id'))).getSingle();
        expect(device.value, 'synthetic');
        await db.close();

        // Opening again is a no-op: the upgrade ran once and left version 11.
        db = AppDatabase.forTesting(NativeDatabase(file));
        expect(await db.select(db.tasks).get(), hasLength(3));
        await db.close();

        final raw = sqlite.sqlite3.open(file.path);
        addTearDown(raw.close);
        expect(
          raw.select('PRAGMA user_version').single.values.single,
          _current,
        );
        expect(raw.select('PRAGMA quick_check').single.values.single, 'ok');
        final migrated = _shape(raw);
        expect(migrated.tables, fresh.tables, reason: 'tables and columns');
        expect(migrated.indexes, fresh.indexes, reason: 'indexes');
        expect(migrated.triggers, fresh.triggers, reason: 'triggers');
      });
    }
  });
}
