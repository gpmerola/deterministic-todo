import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../domain/card_index.dart';
import '../../domain/clock.dart';
import '../../domain/project_card.dart';
import '../local/database.dart';

/// Preferences shared by the user's devices (build 352): hidden Calendar
/// events and filters, removed amber edges, the evening routine.
///
/// Values live in `app_settings` under their own key, as before, so readers
/// do not change. Each write also records, under `prefmeta:<key>`, the
/// client time of the change, whether it is a removal and whether it still
/// has to be sent. [PreferenceSync] sends pending changes and applies remote
/// ones only when newer (last writer wins per key, removals included).
class SyncedSettings {
  SyncedSettings(this.db, {DateTime Function()? clock})
    : _clock = clock ?? AppClock.now;

  final AppDatabase db;
  final DateTime Function() _clock;

  /// The app's instance, set at startup; null in tests that do not need it.
  static SyncedSettings? shared;

  static SyncedSettings forDatabase(AppDatabase database) {
    final current = shared;
    return current != null && identical(current.db, database)
        ? current
        : SyncedSettings(database);
  }

  /// Bumped after remote changes are applied, with the changed keys, so
  /// views that cache these values (Calendar, Semble layer) reload.
  static final remoteChanges = ValueNotifier<Set<String>>(const {});

  /// Called after every local write: schedules a send.
  VoidCallback? onLocalChange;

  static const metaPrefix = 'prefmeta:';

  /// Keys shared between devices. Calendar visibility and colours are not:
  /// calendar ids differ from device to device.
  static const prefixes = [
    'evening_routine:',
    'agenda_hidden:',
    'semble_ignored:',
    'agenda_marked:',
    // «Mostra in agenda» of a task or series (build 366).
    'agenda_task_link:',
    // Calendars shown, by account and name (build 367).
    'agenda_calendar_shown:',
    // First date and rule of a recurring series (build 400).
    'task_series:',
    ProjectCard.prefix,
  ];
  static const exactKeys = {'agenda_filter_flags'};

  static bool isSynced(String key) =>
      exactKeys.contains(key) || prefixes.any(key.startsWith);

  /// Sets [key] to [value], or removes it when [value] is null.
  Future<void> write(String key, String? value) => writeAll({key: value});

  /// Several changes in one transaction and one send.
  Future<void> writeAll(Map<String, String?> changes) async {
    if (changes.isEmpty) return;
    final at = _clock().millisecondsSinceEpoch;
    await db.transaction(() async {
      for (final MapEntry(:key, :value) in changes.entries) {
        assert(isSynced(key), 'not a synced preference: $key');
        await _store(key, value);
        await _meta(key, _Meta(at, value == null, pending: true));
      }
    });
    onLocalChange?.call();
  }

  Future<String?> read(String key) async => (await (db.select(
    db.appSettings,
  )..where((row) => row.key.equals(key))).getSingleOrNull())?.value;

  Stream<String?> watch(String key) =>
      (db.select(db.appSettings)..where((row) => row.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => row?.value)
          .distinct();

  /// Values whose key starts with [prefix].
  Future<Map<String, String>> readPrefix(String prefix) async => {
    for (final row
        in await (db.select(db.appSettings)..where(
              (row) => row.key.like('${_escape(prefix)}%', escapeChar: '!'),
            ))
            .get())
      row.key: row.value,
  };

  /// Keys under [prefix] whose latest change, local or remote, removed them.
  Future<Set<String>> removedWithPrefix(String prefix) async {
    final rows =
        await (db.select(db.appSettings)..where(
              (row) => row.key.like(
                '${_escape('$metaPrefix$prefix')}%',
                escapeChar: '!',
              ),
            ))
            .get();
    return {
      for (final row in rows)
        if (_Meta.parse(row.value)?.deleted ?? false)
          row.key.substring(metaPrefix.length),
    };
  }

  /// Local changes not yet accepted by the server.
  Future<List<PendingPreference>> pending() async {
    final rows =
        await (db.select(db.appSettings)..where(
              (row) => row.key.like('${_escape(metaPrefix)}%', escapeChar: '!'),
            ))
            .get();
    final out = <PendingPreference>[];
    for (final row in rows) {
      final meta = _Meta.parse(row.value);
      if (meta == null || !meta.pending) continue;
      final key = row.key.substring(metaPrefix.length);
      out.add(
        PendingPreference(key, meta.deleted ? null : await read(key), meta.at),
      );
    }
    return out;
  }

  /// The server stored (or refused as older) the change made at [at].
  Future<void> markSent(String key, int at) => db.transaction(() async {
    final meta = await _readMeta(key);
    if (meta != null && meta.at == at && meta.pending) {
      await _meta(key, _Meta(meta.at, meta.deleted, pending: false));
    }
  });

  /// Applies a remote change when it is newer than the local one. Returns
  /// true when something changed here.
  Future<bool> applyRemote(
    String key,
    String? value, {
    required bool deleted,
    required int at,
  }) async {
    // Only the server publishes the card index. Never adopt or upload it.
    if (key != CardIndex.key && !isSynced(key)) return false;
    return db.transaction(() async {
      final meta = await _readMeta(key);
      if (meta != null && meta.at >= at) return false;
      await _store(key, deleted ? null : value);
      await _meta(key, _Meta(at, deleted, pending: false));
      return true;
    });
  }

  /// Marks values written before build 352 (without metadata) as local
  /// changes to send once, so each device contributes what it already has.
  Future<int> adoptUnsyncedValues() async {
    final rows = await db.select(db.appSettings).get();
    final metas = {
      for (final row in rows)
        if (row.key.startsWith(metaPrefix))
          row.key.substring(metaPrefix.length),
    };
    final at = _clock().millisecondsSinceEpoch;
    var adopted = 0;
    await db.transaction(() async {
      for (final row in rows) {
        if (!isSynced(row.key) || metas.contains(row.key)) continue;
        await _meta(row.key, _Meta(at, false, pending: true));
        adopted++;
      }
    });
    if (adopted > 0) onLocalChange?.call();
    return adopted;
  }

  Future<void> _store(String key, String? value) async {
    if (value == null) {
      await (db.delete(
        db.appSettings,
      )..where((row) => row.key.equals(key))).go();
    } else {
      await db
          .into(db.appSettings)
          .insertOnConflictUpdate(
            AppSettingsCompanion.insert(key: key, value: value),
          );
    }
  }

  Future<_Meta?> _readMeta(String key) async =>
      _Meta.parse(await read('$metaPrefix$key'));

  Future<void> _meta(String key, _Meta meta) => db
      .into(db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: '$metaPrefix$key',
          value: jsonEncode(meta.toJson()),
        ),
      );

  static String _escape(String value) =>
      value.replaceAll('!', '!!').replaceAll('%', '!%').replaceAll('_', '!_');
}

/// A local change waiting for the server; [value] is null for a removal.
@immutable
class PendingPreference {
  const PendingPreference(this.key, this.value, this.at);

  final String key;
  final String? value;
  final int at;

  bool get deleted => value == null;
}

class _Meta {
  const _Meta(this.at, this.deleted, {required this.pending});

  final int at;
  final bool deleted;
  final bool pending;

  Map<String, Object> toJson() => {'t': at, 'd': deleted, 'p': pending};

  static _Meta? parse(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      return _Meta(
        (json['t']! as num).toInt(),
        json['d'] == true,
        pending: json['p'] == true,
      );
    } on Object {
      return null;
    }
  }
}
