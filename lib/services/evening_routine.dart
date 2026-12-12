import 'package:drift/drift.dart';

import '../data/local/database.dart';
import '../data/sync/synced_settings.dart';

/// Presentation choice, one setting per series. Shared by the user's
/// devices since build 352 through [SyncedSettings]; ordinary JSON backups
/// still carry it.
class EveningRoutine {
  EveningRoutine(this.db);

  static const prefix = 'evening_routine:';
  final AppDatabase db;
  static const defaultMinutes = 18 * 60;
  static const _startKey = 'evening_start_minutes';
  Stream<int> watchStart() =>
      (db.select(
        db.appSettings,
      )..where((r) => r.key.equals(_startKey))).watchSingleOrNull().map((row) {
        final value = int.tryParse(row?.value ?? '');
        return value != null && value >= 0 && value < 1440
            ? value
            : defaultMinutes;
      }).distinct();
  Future<void> setStart(int minutes) async {
    RangeError.checkValueInInterval(minutes, 0, 1439);
    await db
        .into(db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(key: _startKey, value: '$minutes'),
        );
  }

  static String identity(Task task) => task.seriesId ?? task.id;

  Stream<Set<String>> watch() =>
      (db.select(db.appSettings)..where(
            (row) => row.key.like('evening!_routine:%', escapeChar: '!'),
          ))
          .watch()
          .map(
            (rows) => {
              for (final row in rows)
                if (row.value == '1') row.key.substring(prefix.length),
            },
          );

  Future<void> setEnabled(Task task, bool enabled) =>
      _settings.write('$prefix${identity(task)}', enabled ? '1' : null);

  SyncedSettings get _settings {
    final shared = SyncedSettings.shared;
    return shared != null && identical(shared.db, db)
        ? shared
        : SyncedSettings(db);
  }
}
