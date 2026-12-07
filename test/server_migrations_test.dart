import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/expected_server_migrations.g.dart';
import 'package:deterministic_todo/data/sync/server_migrations.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  const expected = {'202601010001_a.sql': 'aa', '202601010002_b.sql': 'bb'};
  List<Map<String, Object?>> rows(Map<String, String> source) => [
    for (final entry in source.entries)
      {'name': entry.key, 'sha256': entry.value, 'applied_at': '2026-12-06'},
  ];

  test('a server with every expected migration is up to date', () {
    final status = compareServerMigrations(
      rows({...expected, '202501010001_older.sql': 'zz'}),
      expected: expected,
    );
    expect(status.ok, isTrue);
    expect(status.missing, isEmpty);
    expect(status.different, isEmpty);
    expect(status.label, 'Aggiornate (3 migrazioni)');
  });

  test('missing and different migrations are named, in order', () {
    final one = compareServerMigrations(
      rows({'202601010001_a.sql': 'aa'}),
      expected: expected,
    );
    expect(one.ok, isFalse);
    expect(one.missing, ['202601010002_b.sql']);
    expect(one.label, 'Manca 1 aggiornamento: 202601010002');

    final none = compareServerMigrations(const [], expected: expected);
    expect(none.missing, expected.keys);
    expect(none.label, 'Mancano 2 aggiornamenti: 202601010001, 202601010002');

    final changed = compareServerMigrations(
      rows({'202601010001_a.sql': 'aa', '202601010002_b.sql': 'other'}),
      expected: expected,
    );
    expect(changed.ok, isFalse);
    expect(changed.missing, isEmpty);
    expect(changed.different, ['202601010002_b.sql']);
    expect(changed.label, '1 con contenuto diverso: 202601010002');
  });

  test('malformed rows are ignored and a missing registry is not ok', () {
    final status = compareServerMigrations([
      {'name': 1, 'sha256': 'aa'},
      {'name': '202601010001_a.sql'},
    ], expected: expected);
    expect(status.registered, 0);
    expect(status.missing, expected.keys);
    const absent = ServerMigrationStatus(registryInstalled: false);
    expect(absent.ok, isFalse);
    expect(absent.label, 'Registro non installato: impossibile verificare');
  });

  test('the generated manifest lists the registry and sorted names', () {
    final names = expectedServerMigrations.keys.toList();
    expect(names, contains('202612060002_schema_migrations.sql'));
    expect(names, [...names]..sort());
    for (final hash in expectedServerMigrations.values) {
      expect(hash, matches(RegExp(r'^[0-9a-f]{64}$')));
    }
  });

  testWidgets('Salute dati shows the server row only when it has an answer', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = TaskRepository(db, deviceId: 'test-device');
    var reads = 0;
    Future<void> show(Future<ServerMigrationStatus?> Function()? reader) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataHealthView(
              key: UniqueKey(),
              repository: repository,
              serverMigrations: reader,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
    }

    const key = ValueKey('health-server-migrations');
    await show(null);
    expect(find.byKey(key, skipOffstage: false), findsNothing);

    await show(() async {
      reads++;
      return null;
    });
    expect(find.byKey(key, skipOffstage: false), findsNothing);

    await show(() async {
      reads++;
      return compareServerMigrations(
        rows({'202601010001_a.sql': 'aa'}),
        expected: expected,
      );
    });
    expect(find.byKey(key, skipOffstage: false), findsOneWidget);
    expect(
      find.text('Manca 1 aggiornamento: 202601010002', skipOffstage: false),
      findsOneWidget,
    );
    // One read per opening, never repeated by rebuilds.
    await tester.pump(const Duration(seconds: 1));
    expect(reads, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
