import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/sync_service.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sync_server.dart';

const _user = '00000000-0000-4000-8000-000000000001';

Map<String, dynamic> _task(String id) => {
  'id': id,
  'user_id': _user,
  'title': 'Sintetica',
  'notes': null,
  'item_kind': 'task',
  'status': 'inbox',
  'show_date': null,
  'priority': 4,
  'project_id': null,
  'section_id': null,
  'position': 1024,
  'recurrence': null,
  'series_id': null,
  'occurrence_key': null,
  'created_at': 1,
  'updated_at': 2,
  'completed_at': null,
  'deleted_at': null,
  'logical_version': 3,
  'device_id': 'd0000000-0000-4000-8000-000000000001',
};

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  test(
    'diverged buckets are downloaded in parallel and all rows arrive',
    () async {
      final server = SyntheticSyncServer()
        ..fingerprints = true
        ..overview = true
        ..contentFingerprints = true;
      // Eight rows in eight different buckets, as after several edits made
      // on another device while this phone was in background.
      final ids = [
        for (final prefix in ['10', '23', '37', '4a', '5c', '6e', '81', '9f'])
          '$prefix${'0' * 6}-0000-4000-8000-000000000001',
      ];
      for (final id in ids) {
        server.tables['tasks']![id] = _task(id);
      }
      var inFlight = 0;
      var maxInFlight = 0;
      server.beforeRead = (table) async {
        if (table != 'tasks') return;
        inFlight++;
        if (inFlight > maxInFlight) maxInFlight = inFlight;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        inFlight--;
      };
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final sync = SyncService(db, await server.client());

      await sync.sync();

      final local = await db.select(db.tasks).get();
      expect(local.map((t) => t.id).toSet(), ids.toSet());
      // More than one bucket request was on the wire at the same time, and
      // never more than the configured limit.
      expect(maxInFlight, greaterThan(1));
      expect(
        maxInFlight,
        lessThanOrEqualTo(SyncService.bucketFetchConcurrency),
      );
      await sync.dispose();
      await db.close();
    },
  );
}
