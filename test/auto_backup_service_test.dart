import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local/integrity_check.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart' show DataHealthView;
import 'package:deterministic_todo/services/auto_backup_service.dart';
import 'package:deterministic_todo/services/export_service.dart';
import 'package:deterministic_todo/ui/auto_backup_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/health_details.dart';

/// In-memory stand-in for the Android channel (encryption is tested on the
/// JVM in TodoBackupTest). Models rotation, the key and a wrong code.
class _FakeStore implements EncryptedBackupStore {
  bool isConfigured = false;
  bool failWrites = false;
  bool corrupt = false;
  bool failList = false;
  int writes = 0;
  final files = <String, Uint8List>{};

  @override
  Future<bool> configured() async => isConfigured;

  @override
  Future<String> setup() async {
    isConfigured = true;
    return 'SYNTHETIC-CODE';
  }

  @override
  Future<void> write(
    String name,
    Uint8List content, {
    required int keep,
  }) async {
    if (!isConfigured) throw PlatformException(code: 'not_configured');
    if (failWrites) throw PlatformException(code: 'backup_failed');
    writes++;
    files[name] = content;
    final names = files.keys.toList()..sort();
    for (final old in names.take(
      names.length > keep ? names.length - keep : 0,
    )) {
      files.remove(old);
    }
  }

  @override
  Future<List<AutoBackupEntry>> list() async {
    if (failList) throw StateError('synthetic');
    return [
      for (final e in files.entries) AutoBackupEntry(e.key, e.value.length),
    ];
  }

  @override
  Future<Uint8List> read(String name) async =>
      corrupt ? Uint8List(0) : files[name]!;

  @override
  Future<Uint8List> decrypt(Uint8List content, {String? code}) async {
    if (code != null && code != 'SYNTHETIC-CODE') {
      throw PlatformException(code: 'key_mismatch');
    }
    return content;
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  late AppDatabase db;
  late TaskRepository repo;
  late _FakeStore store;
  var now = DateTime.utc(2026, 10, 12, 9);
  AutoBackupService service() =>
      AutoBackupService(db, store: store, now: () => now);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = TaskRepository(db, deviceId: 'synthetic-device');
    store = _FakeStore();
    now = DateTime.utc(2026, 10, 12, 9);
    await repo.create('Synthetic backup task');
  });
  tearDown(() => db.close());

  test('corrupted readback never advances verified date', () async {
    store.corrupt = true;
    store.isConfigured = true;
    expect(await service().runIfDue(), isFalse);
    expect(await BackupIntegrityGate.watchVerifiedCopy(db).first, isNull);
  });
  test('nothing runs until the user activates backups', () async {
    expect(await service().runIfDue(), isFalse);
    expect(store.writes, 0);
    final attempt =
        await (db.select(db.appSettings)
              ..where((r) => r.key.equals(AutoBackupService.attemptAtKey)))
            .getSingleOrNull();
    expect(attempt, isNull);
  });

  test('activation returns the code and writes the first backup', () async {
    expect(await service().activate(), 'SYNTHETIC-CODE');
    expect(store.files.keys, ['todo-20261012T090000Z.tdb']);
    expect(await BackupIntegrityGate.watchVerifiedCopy(db).first, now);
    await BackupIntegrityGate.recordVerifiedCopy(
      db,
      now.subtract(const Duration(days: 2)),
    );
    expect(await BackupIntegrityGate.watchVerifiedCopy(db).first, now);
  });

  test('a failed integrity check writes nothing and rotates nothing', () async {
    store.isConfigured = true;
    expect(await service().runIfDue(), isTrue);
    final kept = Map.of(store.files);
    await repo.create('Synthetic change after the first copy');
    now = now.add(AutoBackupService.interval);
    final guarded = AutoBackupService(
      db,
      store: store,
      now: () => now,
      integrity: (_) async => DatabaseIntegrity.failed,
    );
    expect(await guarded.runIfDue(), isFalse);
    expect(store.writes, 1, reason: 'no new copy');
    expect(store.files, kept, reason: 'earlier copies are untouched');
    final status = await guarded.status();
    expect(status.lastAttemptFailed, isTrue);
    expect(status.available, isTrue, reason: 'the good copy is still offered');
    expect(
      BackupIntegrityGate.failing(await BackupIntegrityGate.status(db)),
      isTrue,
    );
    await expectLater(
      guarded.backupNow(),
      throwsA(isA<DatabaseIntegrityException>()),
    );
    expect(store.writes, 1);

    // The check passes again: the copy resumes at the next daily retry.
    now = now.add(AutoBackupService.retry);
    expect(await service().runIfDue(), isTrue);
    expect(store.writes, 2);
    expect(
      BackupIntegrityGate.failing(await BackupIntegrityGate.status(db)),
      isFalse,
    );
  });

  test('weekly cadence, unchanged content is not rewritten', () async {
    store.isConfigured = true;
    expect(await service().runIfDue(), isTrue);
    now = now.add(const Duration(days: 6, hours: 23));
    expect(await service().runIfDue(), isFalse);
    expect(store.writes, 1);
    // Due again, but only `exported_at` would differ: no new file.
    now = now.add(const Duration(hours: 2));
    expect(await service().runIfDue(), isFalse);
    expect(store.writes, 1);
    // The check itself counts: the next one is a week later.
    now = now.add(const Duration(days: 1));
    await repo.create('Synthetic change');
    expect(await service().runIfDue(), isFalse);
    now = now.add(const Duration(days: 7));
    expect(await service().runIfDue(), isTrue);
    expect(store.files, hasLength(2));
  });

  test('history keeps the newest six files', () async {
    store.isConfigured = true;
    for (var week = 0; week < 8; week++) {
      await repo.create('Synthetic week $week');
      await service().backupNow(now: now.add(Duration(days: 7 * week)));
    }
    final names = store.files.keys.toList()..sort();
    expect(names, hasLength(AutoBackupService.keep));
    expect(names.first, 'todo-20261026T090000Z.tdb');
  });

  test('a failure is retried at most once a day and never throws', () async {
    store
      ..isConfigured = true
      ..failWrites = true;
    expect(await service().runIfDue(), isFalse);
    store.failWrites = false;
    now = now.add(const Duration(hours: 23));
    expect(await service().runIfDue(), isFalse);
    expect(store.writes, 0);
    now = now.add(const Duration(hours: 2));
    expect(await service().runIfDue(), isTrue);
  });

  test('concurrent triggers (start and resume) write once', () async {
    store.isConfigured = true;
    final backups = service();
    final results = await Future.wait([backups.runIfDue(), backups.runIfDue()]);
    expect(results, [true, true]);
    expect(store.writes, 1);
  });

  test(
    'a backup restores into an empty database through the preview',
    () async {
      store.isConfigured = true;
      final backups = service();
      await backups.backupNow();
      final entry = (await backups.list()).single;
      final source = await backups.read(entry);
      expect((jsonDecode(source) as Map)['format'], 'deterministic_todo');

      final fresh = AppDatabase.forTesting(NativeDatabase.memory());
      final export = ExportService(fresh);
      expect((await export.preview(source)).added, 1);
      await export.importValidated(source);
      expect(
        (await fresh.select(fresh.tasks).getSingle()).title,
        'Synthetic backup task',
      );
      await fresh.close();

      final picked = Uint8List.fromList(utf8.encode(source));
      expect(await backups.decryptFile(picked, code: 'SYNTHETIC-CODE'), source);
      await expectLater(
        backups.decryptFile(picked, code: 'WRONG'),
        throwsA(isA<PlatformException>()),
      );
    },
  );

  test(
    'check date changes without pretending a new copy was created',
    () async {
      final backups = service();
      await backups.activate();
      final created = now;
      now = now.add(const Duration(days: 7));
      await backups.runIfDue();
      final status = await backups.status();
      expect(status.checkedAt, now);
      expect(status.createdAt, created);
      expect(status.available, isTrue);
      expect(status.healthy(now), isTrue);
      expect(store.writes, 1);
    },
  );

  test(
    'missing latest file is unhealthy even when older files remain',
    () async {
      final backups = service();
      await backups.activate();
      await repo.create('Synthetic second');
      now = now.add(const Duration(days: 7));
      await backups.runIfDue();
      store.files.remove(AutoBackupService.fileName(now));
      final status = await backups.status();
      expect(status.files, hasLength(1));
      expect(status.available, isFalse);
      expect(status.healthy(now), isFalse);
      now = now.add(const Duration(seconds: 1));
      await backups.backupNow();
      expect((await backups.status()).healthy(now), isTrue);
    },
  );

  test(
    'failed first backup retains recovery code and explicit failure state',
    () async {
      final backups = service();
      store.failWrites = true;
      expect(await backups.activate(), 'SYNTHETIC-CODE');
      final failed = await backups.status();
      expect(failed.configured, isTrue);
      expect(failed.lastAttemptFailed, isTrue);
      expect(failed.available, isFalse);
      expect(failed.createdAt, isNull);
      store.failWrites = false;
      await backups.backupNow();
      expect((await backups.status()).lastAttemptFailed, isFalse);
    },
  );

  test(
    'unavailable store and future check date cannot report healthy',
    () async {
      final backups = service();
      await backups.activate();
      expect(
        (await backups.status()).healthy(now.subtract(const Duration(days: 1))),
        isFalse,
      );
      store.failList = true;
      final status = await backups.status();
      expect(status.unavailable, isTrue);
      expect(status.available, isFalse);
      expect(status.healthy(now), isFalse);
    },
  );

  testWidgets('first backup failure remains visible in the backup sheet', (
    tester,
  ) async {
    final backups = service();
    store.failWrites = true;
    await backups.activate();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AutoBackupSheet(backups: backups)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ultimo backup non riuscito'), findsOneWidget);
    expect(find.text('Nessun backup ancora'), findsOneWidget);
    expect(find.text('Crea ora'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('health distinguishes recent check from a missing file', (
    tester,
  ) async {
    final backups = service();
    await backups.activate();
    store.files.clear();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DataHealthView(repository: repo, backups: backups),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nessuna copia verificata disponibile'), findsOneWidget);
    expect(
      find.text('Ultima copia non disponibile · usa Crea ora'),
      findsOneWidget,
    );
    // Both ask for something: shown without opening the details.
    expect(find.text('Tutto a posto'), findsNothing);
    await openHealthDetails(tester);
    await tester.scrollUntilVisible(find.text('Ultima copia creata'), 200);
    expect(find.text('Ultimo controllo dei contenuti'), findsOneWidget);
    expect(find.text('Ultima copia creata'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('file names sort chronologically and parse back', () {
    final at = DateTime.utc(2026, 1, 2, 3, 4, 5);
    final name = AutoBackupService.fileName(at);
    expect(name, 'todo-20260102T030405Z.tdb');
    expect(AutoBackupEntry(name, 1).savedAt, at);
  });
}
