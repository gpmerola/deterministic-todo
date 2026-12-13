import 'dart:async';

import '../../domain/clock.dart';
import '../../services/diagnostic_log_service.dart';
import '../../services/platform_runtime_native.dart'
    if (dart.library.js_interop) '../../services/platform_runtime_web.dart';
import 'database.dart';

enum DatabaseIntegrity {
  ok,
  failed,

  /// Not run: the Web build keeps SQLite in the browser's storage, where
  /// `PRAGMA quick_check` on the whole file is not available cheaply.
  skipped,
}

/// The local database did not pass `PRAGMA quick_check`: a backup taken now
/// could replace good copies with a damaged one.
final class DatabaseIntegrityException implements Exception {
  const DatabaseIntegrityException();
  @override
  String toString() => 'DatabaseIntegrityException';
}

typedef IntegrityCheck = Future<DatabaseIntegrity> Function(AppDatabase db);

/// `PRAGMA quick_check` on native platforms; explicitly skipped on the Web.
/// The rows returned by SQLite are only counted, never stored or logged.
Future<DatabaseIntegrity> quickCheck(AppDatabase db) async {
  if (isWebPlatform) return DatabaseIntegrity.skipped;
  try {
    final rows = await db.customSelect('PRAGMA quick_check').get();
    final ok =
        rows.length == 1 &&
        rows.single.data.values.length == 1 &&
        rows.single.data.values.single == 'ok';
    return ok ? DatabaseIntegrity.ok : DatabaseIntegrity.failed;
  } on Object {
    // A file SQLite cannot even walk is not one to copy over good backups.
    return DatabaseIntegrity.failed;
  }
}

/// The one place for backup trust (build 380): the integrity gate in front
/// of every automatic copy (local encrypted file and cloud), the manual
/// check of Salute dati and the date of the last verified copy shown next to
/// Backup in the Settings.
abstract final class BackupIntegrityGate {
  static const okAtKey = 'db_integrity_ok_at';
  static const failedAtKey = 'db_integrity_failed_at';
  static const verifiedCopyKey = 'backup_verified_saved_at';

  /// Creation time of the newest copy read back and compared after writing,
  /// or validated in an import preview. Null before the first one.
  static Stream<DateTime?> watchVerifiedCopy(AppDatabase db) =>
      (db.select(db.appSettings)
            ..where((row) => row.key.equals(verifiedCopyKey)))
          .watchSingleOrNull()
          .map((row) => DateTime.tryParse(row?.value ?? ''))
          .distinct();

  /// Records [savedAt] unless a newer verified copy is already known.
  static Future<void> recordVerifiedCopy(AppDatabase db, DateTime savedAt) =>
      db.transaction(() async {
        final previous = await (db.select(
          db.appSettings,
        )..where((row) => row.key.equals(verifiedCopyKey))).getSingleOrNull();
        final last = DateTime.tryParse(previous?.value ?? '');
        if (last != null && !savedAt.isAfter(last)) return;
        await db
            .into(db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion.insert(
                key: verifiedCopyKey,
                value: savedAt.toUtc().toIso8601String(),
              ),
            );
      });

  /// Throws [DatabaseIntegrityException] when the check fails, before
  /// anything is exported, written or rotated. [purpose] is a fixed
  /// identifier (`auto_backup`, `cloud_backup`).
  static Future<void> ensure(
    AppDatabase db, {
    required String purpose,
    IntegrityCheck check = quickCheck,
    DateTime Function() now = AppClock.nowUtc,
  }) async {
    final timer = Stopwatch()..start();
    final result = await check(db);
    if (result == DatabaseIntegrity.skipped) return;
    final at = now().toUtc().toIso8601String();
    final ok = result == DatabaseIntegrity.ok;
    try {
      await db
          .into(db.appSettings)
          .insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: ok ? okAtKey : failedAtKey,
              value: at,
            ),
          );
    } on Object {
      // A damaged file may refuse the write: the outcome below still holds.
    }
    if (ok) return;
    unawaited(
      DiagnosticLogService.instance.event(
        'db_integrity_failed',
        level: 'error',
        fields: {'phase': purpose, 'duration_ms': timer.elapsedMilliseconds},
      ),
    );
    throw const DatabaseIntegrityException();
  }

  /// The same check on request (Salute dati, «Verifica ora»): records the
  /// outcome like [ensure] and returns it instead of throwing. No copy is
  /// created or rotated.
  static Future<DatabaseIntegrity> verifyNow(
    AppDatabase db, {
    IntegrityCheck check = quickCheck,
    DateTime Function() now = AppClock.nowUtc,
  }) async {
    DatabaseIntegrity? seen;
    try {
      await ensure(
        db,
        purpose: 'manual_check',
        check: (db) async => seen = await check(db),
        now: now,
      );
    } on DatabaseIntegrityException {
      return DatabaseIntegrity.failed;
    }
    return seen ?? DatabaseIntegrity.skipped;
  }

  /// For Salute dati: null when no check has run yet (always on the Web).
  static Future<({DateTime? okAt, DateTime? failedAt})> status(
    AppDatabase db,
  ) async {
    final rows = await (db.select(
      db.appSettings,
    )..where((row) => row.key.isIn([okAtKey, failedAtKey]))).get();
    DateTime? read(String key) => DateTime.tryParse(
      rows.where((row) => row.key == key).firstOrNull?.value ?? '',
    );
    return (okAt: read(okAtKey), failedAt: read(failedAtKey));
  }

  /// True when the newest check found a problem.
  static bool failing(({DateTime? okAt, DateTime? failedAt}) status) =>
      status.failedAt != null &&
      (status.okAt == null || !status.failedAt!.isBefore(status.okAt!));
}
