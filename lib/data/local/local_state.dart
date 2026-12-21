part of 'database.dart';

/// Keys of `app_settings` that were never preferences: sync bookkeeping,
/// caches and unsaved drafts. Schema 12 moves them to `local_state`, so
/// writing them no longer wakes every listener of a preference.
/// `prefsync_cursor` is not carried over: the next start reads the shared
/// preferences once in full, including keys older builds ignored.
const _localStateKeys = '''
  key IN ('sync_lamport_counter', '_revision_source')
  OR key GLOB 'purged:*' OR key GLOB 'sync_fp:*' OR key GLOB 'sync_repair:*'
  OR key GLOB 'sync_project:*' OR key GLOB 'sync_section:*'
  OR key GLOB 'editor_draft:*'
''';

Future<void> _moveLocalState(AppDatabase db) async {
  await db.customStatement(
    'INSERT OR IGNORE INTO local_state (key, value) '
    'SELECT key, value FROM app_settings WHERE $_localStateKeys',
  );
  await db.customStatement(
    'DELETE FROM app_settings WHERE $_localStateKeys '
    "OR key = 'prefsync_cursor'",
  );
}

/// Every trigger names its columns and the state table in raw SQL: rebuilt
/// from the current schema instead of patched.
Future<void> _reinstallTriggers(AppDatabase db) async {
  for (final table in ['tasks', 'projects', 'project_sections']) {
    for (final operation in ['insert', 'update', 'delete']) {
      for (final kind in ['history', 'intent', 'fingerprint']) {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS ${table}_${kind}_$operation',
        );
      }
    }
  }
  await _installFingerprintCache(db);
  await _installRevisionTriggers(db);
  await _installProjectIntents(db);
}

/// The highest Lamport version seen from any device.
const lamportCounterKey = 'sync_lamport_counter';

/// Device-only working state, never exported, synced or shown.
extension LocalStateAccess on AppDatabase {
  Future<String?> readState(String key) async => (await (select(
    localState,
  )..where((row) => row.key.equals(key))).getSingleOrNull())?.value;

  Future<void> writeState(String key, String value) => into(
    localState,
  ).insertOnConflictUpdate(LocalStateCompanion.insert(key: key, value: value));

  Future<void> removeState(String key) =>
      (delete(localState)..where((row) => row.key.equals(key))).go();

  Future<int> observedLamport() async =>
      int.tryParse(await readState(lamportCounterKey) ?? '') ?? 0;

  /// Raises the observed counter to [version]; never lowers it.
  Future<void> observeLamport(int version) async {
    if (version > await observedLamport()) {
      await writeState(lamportCounterKey, '$version');
    }
  }

  /// The row was permanently deleted on the server: its id is never reused.
  Future<bool> isPurged(String table, String id) async =>
      await readState('purged:$table:$id') != null;
}
