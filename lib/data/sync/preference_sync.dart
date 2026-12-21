import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/diagnostic_log_service.dart';
import '../local/database.dart';
import 'synced_settings.dart';

/// Sends and receives [SyncedSettings] through `public.user_preferences`
/// (migration 202611300001, build 352). Absent table: everything stays
/// local, as before, and the next app start tries again.
class PreferenceSync {
  PreferenceSync(this.db, this.client, this.settings, {this.deviceId});

  final AppDatabase db;
  final SupabaseClient client;
  final SyncedSettings settings;
  final Future<String?> Function()? deviceId;

  static const table = 'user_preferences';
  static const cursorKey = 'prefsync_cursor';
  static const pageSize = 500;

  /// False after the server said the table or function does not exist.
  bool available = true;
  bool _adopted = false;
  RealtimeChannel? _channel;
  Future<void>? _running;
  bool _again = false;
  Timer? _debounce;
  bool _skipNextPull = false;

  /// Sync knowing from the overview when the server's preferences last
  /// changed (build 366): when the read cursor already covers [latest] the
  /// read is skipped, one request less per foreground. Pending local changes
  /// are still sent. Later runs (live channel, local edits) read as usual.
  Future<void> syncKnowing(({DateTime? at}) latest) async {
    if (await upToDate(latest.at)) _skipNextPull = true;
    return sync();
  }

  /// The cursor already covers the server's latest change [at].
  Future<bool> upToDate(DateTime? at) async {
    if (at == null) return true;
    final cursor = DateTime.tryParse(await settings.read(cursorKey) ?? '');
    return cursor != null && !at.isAfter(cursor);
  }

  /// Pull then push; overlapping calls join and run once more at the end.
  Future<void> sync() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    final run = _syncLoop().whenComplete(() => _running = null);
    return _running = run;
  }

  /// Local change: send soon, grouping quick successive taps.
  void schedule() {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => unawaited(sync()),
    );
  }

  Future<void> _syncLoop() async {
    do {
      _again = false;
      if (!available || client.auth.currentUser == null) return;
      try {
        if (!_adopted) {
          _adopted = true;
          await settings.adoptUnsyncedValues();
        }
        final skip = _skipNextPull;
        _skipNextPull = false;
        final pulled = skip ? 0 : await _pull();
        final pushed = await _push();
        _log({
          'pulled': pulled,
          'pushed': pushed,
          'available': true,
          'pull_skipped': skip,
        });
      } on PostgrestException catch (error) {
        if (_missing(error)) {
          available = false;
          _log({'available': false});
          return;
        }
        rethrow;
      }
    } while (_again);
  }

  /// Counts only, never keys or values.
  static void _log(Map<String, Object> fields) => unawaited(
    DiagnosticLogService.instance.event('preference_sync', fields: fields),
  );

  Future<int> _pull() async {
    var cursor = await settings.read(cursorKey);
    // A full page may split a timestamp. Drain its remaining keys before
    // committing the timestamp, so a crash replays an incomplete group.
    String? afterKey;
    final changed = <String>{};
    while (true) {
      var query = client
          .from(table)
          .select('key,value,deleted,changed_at,updated_at');
      if (afterKey != null) {
        query = query.eq('updated_at', cursor!).gt('key', afterKey);
      } else if (cursor != null) {
        query = query.gt('updated_at', cursor);
      }
      final rows = await query.order('updated_at').order('key').limit(pageSize);
      for (final row in rows) {
        final key = row['key'] as String;
        final value = row['value'];
        if (await settings.applyRemote(
          key,
          value == null ? null : decodeValue(value),
          deleted: row['deleted'] == true,
          at: (row['changed_at'] as num).toInt(),
        )) {
          changed.add(key);
        }
        cursor = row['updated_at'] as String;
      }
      if (rows.length == pageSize) {
        afterKey = rows.last['key'] as String;
        continue;
      }
      if (cursor != null) {
        await db
            .into(db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion.insert(key: cursorKey, value: cursor),
            );
      }
      if (afterKey == null) break;
      afterKey = null;
    }
    if (changed.isNotEmpty) SyncedSettings.remoteChanges.value = changed;
    return changed.length;
  }

  Future<int> _push() async {
    final pending = await settings.pending();
    if (pending.isEmpty) return 0;
    final device = await deviceId?.call() ?? 'unknown';
    for (final change in pending) {
      await client.rpc<bool>(
        'set_user_preference_v1',
        params: {
          'pref_key': change.key,
          'pref_value': change.deleted ? null : encodeValue(change.value!),
          'pref_deleted': change.deleted,
          'pref_changed_at': change.at,
          'pref_device': device,
        },
      );
      // Stored, or refused as older: either way nothing more to send; a
      // newer remote value arrives with the next read.
      await settings.markSent(change.key, change.at);
    }
    // Our own writes come back through the cursor and are ignored as
    // already applied (same time), so no extra read is needed here.
    return pending.length;
  }

  /// Live updates while the app is in the foreground and the table exists.
  void subscribe() {
    final user = client.auth.currentUser;
    if (_channel != null || user == null || !available) return;
    _channel = client.channel('prefs-${user.id}')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: user.id,
        ),
        callback: (_) => schedule(),
      )
      ..subscribe();
  }

  Future<void> unsubscribe() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) await client.removeChannel(channel);
  }

  Future<void> dispose() async {
    _debounce?.cancel();
    await unsubscribe();
  }

  /// Values are strings locally; JSON on the server keeps them readable.
  static Object encodeValue(String value) {
    try {
      return jsonDecode(value) as Object;
    } on FormatException {
      return value;
    }
  }

  static String decodeValue(Object value) =>
      value is String ? value : jsonEncode(value);

  static bool _missing(PostgrestException error) =>
      error.code == 'PGRST202' || // function not found
      error.code == 'PGRST205' || // table not in schema cache
      error.code == '42P01' || // undefined table
      error.code == '42883'; // undefined function
}
