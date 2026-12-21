import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/preference_sync.dart';
import 'package:deterministic_todo/data/sync/synced_settings.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sync_server.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  test('shared preferences never cross database boundaries', () async {
    final previous = SyncedSettings.shared;
    final a = AppDatabase.forTesting(NativeDatabase.memory());
    final b = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() async {
      SyncedSettings.shared = previous;
      await a.close();
      await b.close();
    });
    final shared = SyncedSettings.shared = SyncedSettings(a);
    expect(SyncedSettings.forDatabase(a), same(shared));
    final other = SyncedSettings.forDatabase(b);
    await other.write('agenda_hidden:k1', 'hidden');
    expect(await shared.read('agenda_hidden:k1'), isNull);
    expect(await other.read('agenda_hidden:k1'), 'hidden');
  });

  late SyntheticSyncServer server;
  setUp(() => server = SyntheticSyncServer()..preferences = true);

  Future<(AppDatabase, SyncedSettings, PreferenceSync)> device(
    String id, {
    required int Function() now,
  }) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final settings = SyncedSettings(
      db,
      clock: () => DateTime.fromMillisecondsSinceEpoch(now()),
    );
    final sync = PreferenceSync(
      db,
      await server.client(),
      settings,
      deviceId: () async => id,
    );
    return (db, settings, sync);
  }

  test(
    'timestamp shared across pages drains before the next timestamp',
    () async {
      final (db, settings, sync) = await device('phone', now: () => 1000);
      addTearDown(db.close);
      for (var i = 1002; i >= 0; i--) {
        final key = 'agenda_hidden:${i.toString().padLeft(4, '0')}';
        server.preferenceRows[key] = {
          'key': key,
          'value': 'hidden',
          'changed_at': 10,
          'deleted': false,
          'updated_at': i == 1002
              ? '2026-03-02T00:00:00Z'
              : '2026-03-01T00:00:00Z',
        };
      }
      await sync.sync();
      expect((await settings.readPrefix('agenda_hidden:')).length, 1003);
      expect(
        await settings.read(PreferenceSync.cursorKey),
        '2026-03-02T00:00:00Z',
      );
    },
  );

  test('a hidden event and its removal reach the other device', () async {
    var clock = 1000;
    final (dbA, a, syncA) = await device('phone', now: () => clock);
    final (dbB, b, syncB) = await device('web', now: () => clock);

    await a.write('agenda_hidden:k1', '{"key":"k1"}');
    await syncA.sync();
    await syncB.sync();
    expect(await b.read('agenda_hidden:k1'), '{"key":"k1"}');

    // Removed on the web later: the phone follows.
    clock = 2000;
    await b.write('agenda_hidden:k1', null);
    await syncB.sync();
    await syncA.sync();
    expect(await a.read('agenda_hidden:k1'), isNull);
    expect(await a.pending(), isEmpty);
    await dbA.close();
    await dbB.close();
  });

  test('the newest change wins whichever device syncs last', () async {
    var clock = 1000;
    final (dbA, a, syncA) = await device('phone', now: () => clock);
    final (dbB, b, syncB) = await device('web', now: () => clock);

    await a.write('evening_routine:t', '1'); // at 1000, not yet sent
    clock = 3000;
    await b.write('evening_routine:t', null); // at 3000, newer
    await syncB.sync();
    await syncA.sync(); // the older phone change is refused, then read back
    expect(await a.read('evening_routine:t'), isNull);
    expect(server.preferenceRows['evening_routine:t']!['deleted'], isTrue);
    await dbA.close();
    await dbB.close();
  });

  test('values saved before the sync existed are uploaded once', () async {
    final (db, settings, sync) = await device('phone', now: () => 5000);
    await db
        .into(db.appSettings)
        .insert(
          AppSettingsCompanion.insert(key: 'evening_routine:s', value: '1'),
        );
    // Not a shared preference: stays on this device.
    await db
        .into(db.appSettings)
        .insert(
          AppSettingsCompanion.insert(key: 'agenda_view_mode', value: 'x'),
        );
    await sync.sync();
    expect(server.preferenceRows.keys, ['evening_routine:s']);
    expect(await settings.pending(), isEmpty);
    await db.close();
  });

  test('without the table everything stays local and quiet', () async {
    server.preferences = false;
    final (db, settings, sync) = await device('phone', now: () => 1);
    await settings.write('evening_routine:x', '1');
    await sync.sync();
    expect(sync.available, isFalse);
    final before = server.preferenceRequests;
    await sync.sync();
    expect(server.preferenceRequests, before, reason: 'no retry this session');
    expect(await settings.read('evening_routine:x'), '1');
    await db.close();
  });
}
