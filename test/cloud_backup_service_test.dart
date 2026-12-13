import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local/integrity_check.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart' show SettingsView;
import 'package:deterministic_todo/services/auto_backup_service.dart';
import 'package:deterministic_todo/services/cloud_backup_service.dart';
import 'package:deterministic_todo/services/export_service.dart';
import 'package:deterministic_todo/ui/cloud_backup_sheet.dart';
import 'package:deterministic_todo/ui/shell/app_update_flow.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// In-memory stand-in for the table and RPC; the SQL itself is covered by
/// tools/sql-tests/todo_cloud_backups.mjs (pruning, RLS, validation).
class _FakeRemote implements CloudBackupRemote {
  bool signedIn = true;
  bool fail = false;
  int saves = 0, hashReads = 0;
  final rows = <({CloudBackupEntry entry, String hash, String content})>[];

  @override
  bool get available => signedIn;

  void _check() {
    if (fail) throw StateError('synthetic offline');
  }

  @override
  Future<String?> latestHash() async {
    _check();
    hashReads++;
    return rows.isEmpty ? null : rows.first.hash;
  }

  @override
  Future<String> save({
    required String content,
    required String hash,
    required int size,
    required String deviceId,
  }) async {
    _check();
    saves++;
    if (rows.isNotEmpty && rows.first.hash == hash) return 'unchanged';
    rows.insert(0, (
      entry: CloudBackupEntry(
        id: 'copy-$saves',
        savedAt: DateTime.utc(2026, 11, 19, 12, saves),
        sizeBytes: size,
        deviceId: deviceId,
      ),
      hash: hash,
      content: content,
    ));
    if (rows.length > CloudBackupService.keep) rows.removeLast();
    return 'saved';
  }

  @override
  Future<List<CloudBackupEntry>> list() async {
    _check();
    return [for (final r in rows) r.entry];
  }

  @override
  Future<String> content(String id) async {
    _check();
    return rows.firstWhere((r) => r.entry.id == id).content;
  }
}

class _InactiveStore implements EncryptedBackupStore {
  @override
  Future<bool> configured() async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('No backup access expected');
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('it');
  });
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  late AppDatabase db;
  late TaskRepository repository;
  late _FakeRemote remote;
  late DateTime now;
  late CloudBackupService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = TaskRepository(db, deviceId: 'device-a');
    remote = _FakeRemote();
    now = DateTime.utc(2026, 11, 19, 9);
    service = CloudBackupService(
      db,
      remote,
      deviceId: 'device-a',
      now: () => now,
    );
  });
  testWidgets('automatic backups share a page with distinct origins', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            repository: repository,
            checkForUpdates: () async => UpdateResult.current,
            showCompleted: () {},
            dailyStepGoal: 5000,
            onDailyStepGoalChanged: (_) async {},
            autoBackup: AutoBackupService(db, store: _InactiveStore()),
            cloudBackup: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Avanzate'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avanzate'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Backup automatici'));
    await tester.pumpAndSettle();
    expect(find.text('Backup nel cloud'), findsNothing);
    await tester.tap(find.text('Backup automatici'));
    await tester.pumpAndSettle();
    // One page, no tabs (build 380): phone copies, then the cloud.
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Attiva e mostra il codice'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('cloud-backup-latest')),
    );
    expect(find.byKey(const ValueKey('cloud-backup-latest')), findsOneWidget);
    expect(remote.saves, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  tearDown(() => db.close());

  Future<String?> setting(String key) async => (await (db.select(
    db.appSettings,
  )..where((r) => r.key.equals(key))).getSingleOrNull())?.value;

  test('a failed integrity check uploads nothing', () async {
    await repository.create('Synthetic one');
    expect(await service.runIfDue(), isTrue);
    await repository.create('Synthetic two');
    now = now.add(CloudBackupService.interval);
    final guarded = CloudBackupService(
      db,
      remote,
      deviceId: 'device-a',
      now: () => now,
      integrity: (_) async => DatabaseIntegrity.failed,
    );
    expect(await guarded.runIfDue(), isFalse);
    expect(
      remote.saves,
      1,
      reason: 'nothing sent, so the server prunes nothing',
    );
    expect(remote.hashReads, 1, reason: 'stopped before any network call');
    expect(remote.rows, hasLength(1));
    expect((await guarded.status()).lastAttemptFailed, isTrue);
    await expectLater(
      guarded.backupNow(),
      throwsA(isA<DatabaseIntegrityException>()),
    );
    expect(remote.saves, 1);
  });

  test('tiered retention RPC with fallback to the first version', () async {
    final calls = <String>[];
    Future<String> applied(String function) async {
      calls.add(function);
      return 'saved';
    }

    expect(await saveCloudBackup(applied), 'saved');
    expect(calls, ['save_todo_cloud_backup_v2']);

    // Migration 202612060001 not applied yet: PostgREST does not know v2.
    for (final code in ['PGRST202', '42883']) {
      calls.clear();
      expect(
        await saveCloudBackup((function) async {
          calls.add(function);
          if (function.endsWith('_v2')) {
            throw PostgrestException(message: 'synthetic', code: code);
          }
          return 'unchanged';
        }),
        'unchanged',
      );
      expect(calls, ['save_todo_cloud_backup_v2', 'save_todo_cloud_backup_v1']);
    }

    // Any other server answer is a real failure: never retried through v1.
    calls.clear();
    await expectLater(
      saveCloudBackup((function) async {
        calls.add(function);
        throw const PostgrestException(message: 'synthetic', code: '22023');
      }),
      throwsA(isA<PostgrestException>()),
    );
    expect(calls, ['save_todo_cloud_backup_v2']);
  });

  test('one copy a day, uploaded only when the content changed', () async {
    await repository.create('Synthetic one');
    expect(await service.runIfDue(), isTrue);
    expect(remote.saves, 1);
    expect(remote.rows.single.entry.deviceId, 'device-a');

    // Same day: nothing at all, not even a read.
    now = now.add(const Duration(hours: 5));
    expect(await service.runIfDue(), isFalse);
    expect(remote.hashReads, 1);

    // Next day, unchanged: one small read, no upload.
    now = now.add(const Duration(days: 1));
    expect(await service.runIfDue(), isFalse);
    expect(remote.hashReads, 2);
    expect(remote.saves, 1);
    expect(await setting(CloudBackupService.lastAtKey), now.toIso8601String());

    // Next day, changed: a second copy.
    await repository.create('Synthetic two');
    now = now.add(const Duration(days: 1));
    expect(await service.runIfDue(), isTrue);
    expect(remote.rows, hasLength(2));
  });

  test('without an account nothing is attempted or recorded', () async {
    remote.signedIn = false;
    expect(await service.runIfDue(), isFalse);
    expect(remote.hashReads, 0);
    expect(await setting(CloudBackupService.attemptAtKey), isNull);
  });

  test('a failure is recorded, retried after hours, then cleared', () async {
    remote.fail = true;
    expect(await service.runIfDue(), isFalse);
    var status = await service.status();
    expect(status.lastAttemptFailed, isTrue);
    expect(status.entries, isNull);

    remote.fail = false;
    now = now.add(const Duration(hours: 1));
    expect(await service.runIfDue(), isFalse, reason: 'waits for the retry');
    expect(remote.hashReads, 0);

    now = now.add(CloudBackupService.retry);
    expect(await service.runIfDue(), isTrue);
    status = await service.status();
    expect(status.lastAttemptFailed, isFalse);
    expect(status.latest!.id, 'copy-1');
    await expectLater(service.backupNow(), completion(isFalse));
    remote.fail = true;
    await expectLater(service.backupNow(), throwsStateError);
  });

  test('a copy restores on another device through the import preview, '
      'byte for byte equal to the local export', () async {
    await repository.create('Synthetic restore');
    await service.backupNow();
    final stored = remote.rows.single;
    // gzip + base64: much smaller than the JSON it carries.
    expect(stored.content.length, lessThan(stored.entry.sizeBytes));

    final other = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(other.close);
    final restoring = CloudBackupService(
      other,
      remote,
      deviceId: 'device-b',
      now: () => now,
    );
    final source = await restoring.read(stored.entry);
    final local = await ExportService(db).exportBackup();
    expect(backupContentHash(source), local.contentHash);
    expect(utf8.encode(source).length, stored.entry.sizeBytes);

    final importer = ExportService(other);
    final preview = await importer.preview(source);
    expect(preview.added, 1);
    // Nothing changes before the explicit import.
    expect(await other.select(other.tasks).get(), isEmpty);
    await importer.importValidated(source);
    expect(
      (await other.select(other.tasks).getSingle()).title,
      'Synthetic restore',
    );
  });

  testWidgets('the sheet shows the newest copy and returns it to restore', (
    tester,
  ) async {
    late CloudBackupEntry newest;
    await tester.runAsync(() async {
      await repository.create('Synthetic sheet');
      await service.backupNow();
      await repository.create('Synthetic sheet two');
      await service.backupNow();
      newest = remote.rows.first.entry;
    });
    Object? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showModalBottomSheet(
              context: context,
              builder: (_) =>
                  CloudBackupSheet(backups: service, deviceId: 'device-a'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cloud-backup-latest')), findsOneWidget);
    expect(find.textContaining('da questo dispositivo'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('cloud-backup-restore-latest')));
    await tester.pumpAndSettle();
    expect(identical(result, newest), isTrue);
  });

  testWidgets('an unreachable server is said plainly', (tester) async {
    remote.fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CloudBackupSheet(backups: service, deviceId: 'device-a'),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('cloud-backup-unavailable')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('cloud-backup-restore-latest')),
      findsNothing,
    );
  });
}
