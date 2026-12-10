import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/sync_service.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sync_server.dart';

/// Build 366: the overview says when the shared preferences last changed,
/// so a reopening with nothing new skips the separate preference read.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  Future<int> session(AppDatabase db, SyntheticSyncServer server) async {
    final before = server.preferenceRequests;
    final sync = SyncService(db, await server.client());
    await sync.sync();
    // The preference step runs after the check, without being awaited.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await sync.dispose();
    return server.preferenceRequests - before;
  }

  Future<void> remoteWrite(SyntheticSyncServer server, String key) async {
    final other = AppDatabase.forTesting(NativeDatabase.memory());
    final sync = SyncService(other, await server.client());
    await sync.preferences.settings.write(key, '1');
    await sync.preferences.sync();
    await sync.dispose();
    await other.close();
  }

  test('nothing new since the last read: no preference request', () async {
    final server = SyntheticSyncServer()
      ..overview = true
      ..contentFingerprints = true
      ..preferences = true
      ..overviewPreferences = true;
    await remoteWrite(server, 'evening_routine:a');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await session(db, server), 1, reason: 'first read sets the cursor');
    expect(await session(db, server), 0, reason: 'reopening, nothing new');

    await remoteWrite(server, 'evening_routine:b');
    expect(await session(db, server), 1, reason: 'a newer change is read');
    final row = await (db.select(
      db.appSettings,
    )..where((s) => s.key.equals('evening_routine:b'))).getSingleOrNull();
    expect(row?.value, '1');
  });

  test('a server without the migration is read as before', () async {
    final server = SyntheticSyncServer()
      ..overview = true
      ..contentFingerprints = true
      ..preferences = true;
    await remoteWrite(server, 'evening_routine:a');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    expect(await session(db, server), 1);
    expect(await session(db, server), 1);
  });

  test(
    'pending local changes are sent even when the read is skipped',
    () async {
      final server = SyntheticSyncServer()
        ..overview = true
        ..contentFingerprints = true
        ..preferences = true
        ..overviewPreferences = true;
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      expect(await session(db, server), 0, reason: 'no preference anywhere');
      final sync = SyncService(db, await server.client());
      sync.preferences.settings.onLocalChange = null;
      await sync.preferences.settings.write('evening_routine:c', '1');
      await sync.sync();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sync.dispose();
      expect(server.preferenceRows.keys, contains('evening_routine:c'));
    },
  );
}
