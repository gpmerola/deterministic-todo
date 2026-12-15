import '../data/local/integrity_check.dart';
import '../data/local_settings.dart';
import 'export_service.dart';

/// One in-flight operation per destination. Manual backups bypass scheduling.
final class BackupSchedule {
  Future<bool>? _active;
  Future<bool> run(Future<bool> Function() action) =>
      _active ??= action().whenComplete(() {
        _active = null;
      });

  static bool due(
    DateTime now,
    DateTime? last,
    DateTime? attempt, {
    required Duration interval,
    required Duration retry,
  }) {
    if (last != null && now.difference(last) < interval) return false;
    return attempt == null ||
        (last != null && !attempt.isAfter(last)) ||
        now.difference(attempt) >= retry;
  }
}

extension BackupSettings on LocalSettings {
  Future<bool> backupDue(
    DateTime now,
    String lastKey,
    String attemptKey,
    Duration interval,
    Duration retry,
  ) async => BackupSchedule.due(
    now,
    await readInstant(lastKey),
    await readInstant(attemptKey),
    interval: interval,
    retry: retry,
  );

  Future<void> recordFailure(String key, DateTime at) async {
    try {
      await write(key, at.toIso8601String());
    } on Object {
      // A failed database must not hide the original backup error.
    }
  }

  /// A damaged database must never replace a good copy.
  Future<EncodedBackup> checkedExport(
    String purpose,
    IntegrityCheck check,
    DateTime now,
  ) async {
    await BackupIntegrityGate.ensure(
      db,
      purpose: purpose,
      check: check,
      now: () => now,
    );
    return ExportService(db).exportBackup();
  }
}
