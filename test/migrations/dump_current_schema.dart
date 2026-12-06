// Writes the complete SQLite schema (tables, raw indexes and triggers) that a
// fresh install of the current code creates, for `make schema-dump`.
// Not a test: run with SCHEMA_OUT=<directory>; without it nothing happens.
import 'dart:convert';
import 'dart:io';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('dump', () async {
    final out = Platform.environment['SCHEMA_OUT'];
    if (out == null) return;
    final dir = await Directory.systemTemp.createTemp('hist-');
    final file = File('${dir.path}/db.sqlite');
    final db = AppDatabase.forTesting(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    final version = db.schemaVersion;
    await db.close();
    final raw = sqlite.sqlite3.open(file.path);
    final rows = raw.select(
      'SELECT type, name, tbl_name, sql FROM sqlite_master '
      "WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name",
    );
    final settings =
        raw
            .select(
              "SELECT name FROM sqlite_master WHERE name = 'app_settings'",
            )
            .isEmpty
        ? const <Map<String, Object?>>[]
        : [
            for (final row in raw.select(
              'SELECT key, value FROM app_settings ORDER BY key',
            ))
              {'key': row['key'], 'value': row['value']},
          ];
    File('$out/sqlite_schema_v$version.json').writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({
        'schema_version': version,
        'user_version': raw.select('PRAGMA user_version').single.values.single,
        'entities': [
          for (final row in rows) {'type': row['type'], 'name': row['name'], 'table': row['tbl_name'], 'sql': row['sql']},
        ],
        'seed_settings': settings,
      })}\n',
    );
    raw.close();
    await dir.delete(recursive: true);
  });
}
