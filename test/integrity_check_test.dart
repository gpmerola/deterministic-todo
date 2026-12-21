import 'dart:io';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local/integrity_check.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart' show DataHealthView;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/health_details.dart';

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('it');
  });
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  test('a healthy database passes PRAGMA quick_check', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await TaskRepository(db, deviceId: 'synthetic').create('Synthetic task');
    expect(await quickCheck(db), DatabaseIntegrity.ok);
  });

  test('a damaged file fails the check instead of throwing', () async {
    final directory = await Directory.systemTemp.createTemp('integrity-test-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/synthetic.sqlite');
    var db = AppDatabase.forTesting(NativeDatabase(file));
    final repository = TaskRepository(db, deviceId: 'synthetic');
    for (var i = 0; i < 400; i++) {
      await repository.create('Synthetic task $i with some padding text');
    }
    expect(await quickCheck(db), DatabaseIntegrity.ok);
    await db.close();

    // Overwrite pages in the middle of the file, leaving the header valid.
    final bytes = await file.readAsBytes();
    expect(bytes.length, greaterThan(16 * 4096));
    for (var i = 4096 * 3; i < bytes.length - 4096; i++) {
      bytes[i] = 0x5a;
    }
    await file.writeAsBytes(bytes, flush: true);

    db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect(await quickCheck(db), DatabaseIntegrity.failed);
  });

  group('gate', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('ok records the time and lets the backup go on', () async {
      final at = DateTime.utc(2026, 12, 6, 9);
      await BackupIntegrityGate.ensure(
        db,
        purpose: 'auto_backup',
        now: () => at,
      );
      final status = await BackupIntegrityGate.status(db);
      expect(status.okAt, at);
      expect(status.failedAt, isNull);
      expect(BackupIntegrityGate.failing(status), isFalse);
    });

    test(
      'a failure is recorded and stops the backup; a later ok clears it',
      () async {
        final failedAt = DateTime.utc(2026, 12, 6, 9);
        await expectLater(
          BackupIntegrityGate.ensure(
            db,
            purpose: 'cloud_backup',
            check: (_) async => DatabaseIntegrity.failed,
            now: () => failedAt,
          ),
          throwsA(isA<DatabaseIntegrityException>()),
        );
        var status = await BackupIntegrityGate.status(db);
        expect(status.failedAt, failedAt);
        expect(BackupIntegrityGate.failing(status), isTrue);

        await BackupIntegrityGate.ensure(
          db,
          purpose: 'cloud_backup',
          now: () => failedAt.add(const Duration(days: 1)),
        );
        status = await BackupIntegrityGate.status(db);
        expect(BackupIntegrityGate.failing(status), isFalse);
        expect(
          status.failedAt,
          failedAt,
          reason: 'the incident stays readable',
        );
      },
    );

    test('skipped (the Web) records nothing and never blocks', () async {
      await BackupIntegrityGate.ensure(
        db,
        purpose: 'auto_backup',
        check: (_) async => DatabaseIntegrity.skipped,
      );
      final status = await BackupIntegrityGate.status(db);
      expect(status.okAt, isNull);
      expect(status.failedAt, isNull);
    });
  });

  testWidgets('Salute dati warns when the last check failed', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    Future<void> show() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataHealthView(key: UniqueKey(), repository: repository),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await openHealthDetails(tester);
    }

    const failed = ValueKey('health-integrity-failed');
    const ok = ValueKey('health-integrity-ok');
    await show();
    expect(find.byKey(failed, skipOffstage: false), findsNothing);
    expect(find.byKey(ok, skipOffstage: false), findsNothing);

    await tester.runAsync(
      () => BackupIntegrityGate.ensure(
        db,
        purpose: 'auto_backup',
        now: () => DateTime.utc(2026, 12, 5, 9),
      ),
    );
    await show();
    await tester.scrollUntilVisible(find.byKey(ok), 200);
    expect(find.textContaining('Verificata il'), findsOneWidget);

    await tester.runAsync(() async {
      try {
        await BackupIntegrityGate.ensure(
          db,
          purpose: 'auto_backup',
          check: (_) async => DatabaseIntegrity.failed,
          now: () => DateTime.utc(2026, 12, 6, 9),
        );
      } on DatabaseIntegrityException {
        // Expected.
      }
    });
    await show();
    await tester.scrollUntilVisible(find.byKey(failed), -200);
    expect(find.byKey(ok, skipOffstage: false), findsNothing);
    expect(find.textContaining('nessuna nuova copia'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  group('verifyNow', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('a healthy database is recorded and reported as ok', () async {
      final result = await BackupIntegrityGate.verifyNow(
        db,
        now: () => DateTime.utc(2026, 12, 7, 8),
      );
      expect(result, DatabaseIntegrity.ok);
      final status = await BackupIntegrityGate.status(db);
      expect(status.okAt, DateTime.utc(2026, 12, 7, 8));
      expect(status.failedAt, isNull);
    });

    test('a failure is recorded and returned, never thrown', () async {
      final result = await BackupIntegrityGate.verifyNow(
        db,
        check: (_) async => DatabaseIntegrity.failed,
        now: () => DateTime.utc(2026, 12, 7, 8),
      );
      expect(result, DatabaseIntegrity.failed);
      final status = await BackupIntegrityGate.status(db);
      expect(BackupIntegrityGate.failing(status), isTrue);
    });

    test('skipped records nothing', () async {
      final result = await BackupIntegrityGate.verifyNow(
        db,
        check: (_) async => DatabaseIntegrity.skipped,
      );
      expect(result, DatabaseIntegrity.skipped);
      final status = await BackupIntegrityGate.status(db);
      expect(status.okAt, isNull);
      expect(status.failedAt, isNull);
    });
  });

  testWidgets('Verifica ora runs the check once and shows the outcome', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    var checks = 0;
    var outcome = DatabaseIntegrity.ok;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DataHealthView(
            repository: repository,
            integrityCheck: (_) async {
              checks++;
              return outcome;
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await openHealthDetails(tester);
    const verify = ValueKey('health-integrity-verify');
    const ok = ValueKey('health-integrity-ok');
    const failed = ValueKey('health-integrity-failed');
    expect(checks, 0, reason: 'never on opening');
    expect(find.byKey(ok, skipOffstage: false), findsNothing);

    Future<void> tapVerify() async {
      await tester.scrollUntilVisible(find.byKey(verify), 200);
      await tester.tap(find.byKey(verify));
      // The check, the write of its outcome and the reload are real I/O.
      for (var i = 0; i < 14; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tapVerify();
    expect(checks, 1);
    expect(find.text('Database integro.'), findsOneWidget);
    expect(find.byKey(ok, skipOffstage: false), findsOneWidget);
    // No copy was created by the check.
    final settings = await tester.runAsync(
      () => db.select(db.appSettings).get(),
    );
    final backups = settings!.where((row) => row.key.contains('backup'));
    expect(backups, isEmpty);

    outcome = DatabaseIntegrity.failed;
    await tester.pump(const Duration(seconds: 5));
    await tapVerify();
    expect(checks, 2);
    expect(find.byKey(failed, skipOffstage: false), findsOneWidget);
    expect(find.byKey(ok, skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
  });
}
