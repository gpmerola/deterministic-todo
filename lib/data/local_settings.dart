import 'local/database.dart';

/// Device-only preferences in `app_settings` (build 381): the one place for
/// reading and writing a single key, instead of the same Drift query copied
/// in every service. Shared preferences go through `SyncedSettings`, which
/// also records the change for the other devices: never write those here.
class LocalSettings {
  const LocalSettings(this.db);

  final AppDatabase db;

  /// The stored value, or null.
  Future<String?> read(String key) async => (await (db.select(
    db.appSettings,
  )..where((row) => row.key.equals(key))).getSingleOrNull())?.value;

  /// The stored value parsed as an instant, or null.
  Future<DateTime?> readInstant(String key) async =>
      DateTime.tryParse(await read(key) ?? '');

  /// The value as it changes; null while absent.
  Stream<String?> watch(String key) =>
      (db.select(db.appSettings)..where((row) => row.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => row?.value)
          .distinct();

  Future<void> write(String key, String value) => db
      .into(db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value),
      );

  Future<void> writeAll(Map<String, String> values) => db.batch(
    (batch) => batch.insertAllOnConflictUpdate(db.appSettings, [
      for (final e in values.entries)
        AppSettingsCompanion.insert(key: e.key, value: e.value),
    ]),
  );

  Future<void> remove(String key) =>
      (db.delete(db.appSettings)..where((row) => row.key.equals(key))).go();
}
