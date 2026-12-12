import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';

import '../data/local/database.dart';
import '../data/local/integrity_check.dart';
import '../domain/clock.dart';
import 'diagnostic_log_service.dart';
import 'export_service.dart';

/// One encrypted automatic backup on this phone.
final class AutoBackupEntry {
  const AutoBackupEntry(this.name, this.size);
  final String name;
  final int size;

  /// UTC instant encoded in the name `todo-YYYYMMDDTHHMMSSZ.tdb`.
  DateTime get savedAt {
    final s = name.substring(5, 21);
    return DateTime.utc(
      int.parse(s.substring(0, 4)),
      int.parse(s.substring(4, 6)),
      int.parse(s.substring(6, 8)),
      int.parse(s.substring(9, 11)),
      int.parse(s.substring(11, 13)),
      int.parse(s.substring(13, 15)),
    );
  }
}

/// Encryption, key and files live on the platform side (Android).
abstract interface class EncryptedBackupStore {
  /// True once [setup] created the data key on this installation.
  Future<bool> configured();

  /// Creates the data key if missing; returns its recovery code.
  Future<String> setup();
  Future<void> write(String name, Uint8List content, {required int keep});
  Future<List<AutoBackupEntry>> list();
  Future<Uint8List> read(String name);

  /// A picked `.tdb` file; [code] is needed for another installation's key.
  Future<Uint8List> decrypt(Uint8List content, {String? code});
}

/// Platform error codes: `key_mismatch`, `invalid_code`, `not_configured`.
final class MethodChannelBackupStore implements EncryptedBackupStore {
  const MethodChannelBackupStore();
  static const _channel = MethodChannel('app.deterministic.todo/backup');

  @override
  Future<bool> configured() async =>
      await _channel.invokeMethod<bool>('status') ?? false;

  @override
  Future<String> setup() async =>
      (await _channel.invokeMethod<String>('setup'))!;

  @override
  Future<void> write(String name, Uint8List content, {required int keep}) =>
      _channel.invokeMethod<int>('write', {
        'name': name,
        'content': content,
        'keep': keep,
      });

  @override
  Future<List<AutoBackupEntry>> list() async => [
    for (final raw in await _channel.invokeListMethod<Map>('list') ?? <Map>[])
      AutoBackupEntry(raw['name'] as String, (raw['size'] as num).toInt()),
  ];

  @override
  Future<Uint8List> read(String name) async =>
      (await _channel.invokeMethod<Uint8List>('read', {'name': name}))!;

  @override
  Future<Uint8List> decrypt(Uint8List content, {String? code}) async =>
      (await _channel.invokeMethod<Uint8List>('decrypt', {
        'content': content,
        'code': ?code,
      }))!;
}

/// File presence is checked on demand, independently of the last content check.
final class AutoBackupStatus {
  const AutoBackupStatus({
    required this.configured,
    required this.files,
    this.checkedAt,
    this.createdAt,
    this.failedAt,
    this.expectedFile,
    this.unavailable = false,
  });
  final bool configured, unavailable;
  final List<AutoBackupEntry> files;
  final DateTime? checkedAt, createdAt, failedAt;
  final String? expectedFile;
  bool get available =>
      !unavailable &&
      files.any(
        (f) => f.size > 0 && (expectedFile == null || f.name == expectedFile),
      );
  bool get lastAttemptFailed =>
      failedAt != null &&
      (checkedAt == null || !failedAt!.isBefore(checkedAt!));
  bool healthy(DateTime now) {
    final age = checkedAt == null ? null : now.toUtc().difference(checkedAt!);
    return configured &&
        available &&
        !lastAttemptFailed &&
        age != null &&
        !age.isNegative &&
        age <= AutoBackupService.interval * 2;
  }
}

/// Weekly encrypted snapshot of the Todo backup JSON 2. After the one-time
/// activation (which reveals the recovery code) it needs no user action.
/// Runs only from existing app start/resume hooks: no timer, job or polling.
/// An unchanged export is not written again, so the kept history spans more
/// weeks; a failure is retried at most once a day and never blocks the UI.
final class AutoBackupService {
  AutoBackupService(
    this.db, {
    this.store = const MethodChannelBackupStore(),
    this.integrity = quickCheck,
    DateTime Function()? now,
  }) : _now = now ?? AppClock.now;

  /// `PRAGMA quick_check` before every copy (build 357); replaceable in
  /// tests.
  final IntegrityCheck integrity;

  static const interval = Duration(days: 7);
  static const retry = Duration(days: 1);
  static const keep = 6;
  static const lastAtKey = 'auto_backup_last_at';
  static const attemptAtKey = 'auto_backup_attempt_at';
  static const hashKey = 'auto_backup_hash';
  static const createdAtKey = 'auto_backup_created_at';
  static const fileKey = 'auto_backup_file';
  static const failedAtKey = 'auto_backup_failed_at';

  final AppDatabase db;
  final EncryptedBackupStore store;
  final DateTime Function() _now;
  Future<bool>? _running;

  /// True when a new file was written.
  Future<bool> runIfDue() => _running ??= _runIfDue().whenComplete(() {
    _running = null;
  });

  Future<bool> _runIfDue() async {
    final now = _now().toUtc();
    final last = await _instant(lastAtKey);
    final attempt = await _instant(attemptAtKey);
    if (last != null && now.difference(last) < interval) return false;
    if (attempt != null &&
        (last == null || attempt.isAfter(last)) &&
        now.difference(attempt) < retry) {
      return false;
    }
    try {
      if (!await store.configured()) return false;
      await _set(attemptAtKey, now.toIso8601String());
      return await backupNow(now: now);
    } on Object catch (error) {
      await _recordFailure(now);
      unawaited(
        DiagnosticLogService.instance.event(
          'auto_backup_failed',
          fields: {'error_type': error.runtimeType.toString()},
        ),
      );
      return false;
    }
  }

  /// Also used by tests; [now] names the file.
  Future<bool> backupNow({DateTime? now}) async {
    final at = (now ?? _now()).toUtc();
    try {
      return await _backupNow(at);
    } on Object {
      await _recordFailure(at);
      rethrow;
    }
  }

  Future<void> _recordFailure(DateTime at) async {
    try {
      await _set(failedAtKey, at.toIso8601String());
    } on Object {
      // A failed database must not hide the original backup error.
    }
  }

  Future<bool> _backupNow(DateTime now) async {
    // A damaged database must not replace or rotate the copies kept so far.
    await BackupIntegrityGate.ensure(
      db,
      purpose: 'auto_backup',
      check: integrity,
      now: () => now,
    );
    // `exported_at` changes every time; the content hash ignores it.
    final (:bytes, contentHash: hash) = await ExportService(db).exportBackup();
    final previous = await _value(hashKey);
    final files = await store.list();
    final expectedFile = await _value(fileKey);
    final changed =
        previous != hash ||
        !files.any((f) => f.size > 0 && f.name == expectedFile);
    if (changed) {
      await store.write(fileName(now), bytes, keep: keep);
      final copy = await store.read(fileName(now));
      if (!listEquals(copy, bytes)) {
        throw const FormatException('Copia non verificata');
      }
      await recordVerifiedCopy(db, now);
    }
    await db.batch(
      (b) => b.insertAllOnConflictUpdate(db.appSettings, [
        AppSettingsCompanion.insert(
          key: lastAtKey,
          value: now.toIso8601String(),
        ),
        AppSettingsCompanion.insert(key: hashKey, value: hash),
        AppSettingsCompanion.insert(key: failedAtKey, value: ''),
        if (changed) ...[
          AppSettingsCompanion.insert(
            key: createdAtKey,
            value: now.toIso8601String(),
          ),
          AppSettingsCompanion.insert(key: fileKey, value: fileName(now)),
        ],
      ]),
    );
    unawaited(
      DiagnosticLogService.instance.event(
        'auto_backup_completed',
        fields: {'written': changed, 'bytes': bytes.length},
      ),
    );
    return changed;
  }

  /// Decrypted JSON 2 text, to be previewed and imported by [ExportService].
  Future<String> read(AutoBackupEntry entry) async =>
      utf8.decode(await store.read(entry.name));

  /// A `.tdb` file chosen by the user, possibly from another installation.
  Future<String> decryptFile(Uint8List content, {String? code}) async =>
      utf8.decode(await store.decrypt(content, code: code));

  Future<bool> configured() => store.configured();

  /// Idempotent once activated: the existing key's code.
  Future<String> recoveryCode() => store.setup();

  /// One-time activation: returns the recovery code and writes a first backup.
  Future<String> activate() async {
    final code = await store.setup();
    try {
      await backupNow();
    } on Object catch (error) {
      unawaited(
        DiagnosticLogService.instance.event(
          'auto_backup_failed',
          fields: {'error_type': error.runtimeType.toString()},
        ),
      );
    }
    return code;
  }

  Future<AutoBackupStatus> status() async {
    final checked = await _instant(lastAtKey);
    final created = await _instant(createdAtKey);
    final failed = await _instant(failedAtKey);
    final expected = await _value(fileKey);
    try {
      final active = await configured();
      final files = active ? await list() : <AutoBackupEntry>[];
      return AutoBackupStatus(
        configured: active,
        files: files,
        checkedAt: checked,
        createdAt: created ?? (files.isEmpty ? null : files.last.savedAt),
        failedAt: failed,
        expectedFile: expected,
      );
    } on Object {
      return AutoBackupStatus(
        configured: false,
        files: const [],
        checkedAt: checked,
        createdAt: created,
        failedAt: failed,
        expectedFile: expected,
        unavailable: true,
      );
    }
  }

  Future<List<AutoBackupEntry>> list() async =>
      (await store.list())..sort((a, b) => b.name.compareTo(a.name));

  static String fileName(DateTime utc) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'todo-${utc.year.toString().padLeft(4, '0')}${two(utc.month)}'
        '${two(utc.day)}T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}'
        'Z.tdb';
  }

  Future<String?> _value(String key) async => (await (db.select(
    db.appSettings,
  )..where((r) => r.key.equals(key))).getSingleOrNull())?.value;

  Future<DateTime?> _instant(String key) async =>
      DateTime.tryParse(await _value(key) ?? '');

  Future<void> _set(String key, String value) => db
      .into(db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value),
      );
}

const _verifiedKey = 'backup_verified_saved_at';
Stream<DateTime?> watchVerifiedCopy(AppDatabase db) =>
    (db.select(db.appSettings)..where((row) => row.key.equals(_verifiedKey)))
        .watchSingleOrNull()
        .map((row) => DateTime.tryParse(row?.value ?? ''))
        .distinct();
Future<void> recordVerifiedCopy(AppDatabase db, DateTime savedAt) =>
    db.transaction(() async {
      final previous = await (db.select(
        db.appSettings,
      )..where((row) => row.key.equals(_verifiedKey))).getSingleOrNull();
      final last = DateTime.tryParse(previous?.value ?? '');
      if (last != null && !savedAt.isAfter(last)) return;
      await db
          .into(db.appSettings)
          .insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: _verifiedKey,
              value: savedAt.toUtc().toIso8601String(),
            ),
          );
    });
