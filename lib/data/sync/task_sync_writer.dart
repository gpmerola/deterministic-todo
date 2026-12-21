import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/clock.dart';
import '../../domain/task_status.dart' show dailyRolloverGuard;
import '../local/database.dart';
import 'sync_request_scope.dart';
import 'versioned_sync_writer.dart';

typedef _PendingTask = ({OutboxEntry entry, Map<String, dynamic> op});

bool _guardHolds(Task remote, Map<String, dynamic> op) {
  if (op['guard'] != dailyRolloverGuard) return true;
  final target = (op['changes'] as Map)['showDate'] as String?;
  final shown = remote.showDate;
  return remote.deletedAt == null &&
      const {'inbox', 'available', 'scheduled'}.contains(remote.status) &&
      target != null &&
      shown != null &&
      shown.compareTo(target) < 0;
}

/// An old outbox has no field-level intent. Never guess and overwrite a server row.
final class SyncIntentConflictException implements Exception {
  const SyncIntentConflictException();
}

final class SyncConcurrentWriteException implements Exception {
  const SyncConcurrentWriteException();
}

Map<String, dynamic> taskToRemote(Task task, String userId) => {
  for (final entry in task.toJson().entries)
    entry.key.replaceAllMapped(
      RegExp('[A-Z]'),
      (m) => '_${m[0]!.toLowerCase()}',
    ): entry.value,
  'user_id': userId,
};

Task taskFromRemote(Map<String, dynamic> row) => Task.fromJson({
  for (final entry in row.entries)
    entry.key.replaceAllMapped(RegExp('_([a-z])'), (m) => m[1]!.toUpperCase()):
        entry.value,
  'itemKind': row['item_kind'] ?? 'task',
  'priority': row['priority'] ?? 1,
  'timeMinutes': null,
  'timeZone': null,
});

const _stamps = {'user_id', 'updated_at', 'logical_version', 'device_id'};
bool _sameContent(Map<String, dynamic> a, Map<String, dynamic> b) => a.keys
    .where((key) => !_stamps.contains(key))
    .every((key) => a[key] == b[key]);

Map<String, dynamic> syncReceipt(OutboxEntry entry) {
  final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
  return {
    'schema': 2,
    'id': entry.entityId,
    'version': payload['version'] ?? payload['logical_version'],
    'kind': payload['kind'] ?? 'legacy',
    'entity_type': payload['table'] ?? 'tasks',
    'changed_fields': (payload['changes'] as Map?)?.keys.toList() ?? [],
  };
}

/// Reads the latest row, applies only captured intent and conditionally writes it.
/// The version predicate is evaluated by Postgres in the same UPDATE statement.
class TaskSyncWriter {
  TaskSyncWriter(this.db, this.client, {SyncRequestScope? scope})
    : scope = scope ?? SyncRequestScope(client);
  final SyncRequestScope scope;
  final AppDatabase db;
  final SupabaseClient client;

  /// [prefetched] is the server row read in bulk at the start of the cycle
  /// (`row: null` when absent). It replaces only the first read, and only
  /// without uncertain attempts; CAS still rejects any concurrent change.
  /// [continuesReopened]: this new occurrence follows one that the server
  /// has open again, because another device undid its completion and trashed
  /// the same occurrence. Completed here as well, it must go on.
  Future<({Map<String, dynamic> row, int retries})> upload(
    Task initial,
    List<OutboxEntry> entries, {
    ({Map<String, dynamic>? row})? prefetched,
    bool continuesReopened = false,
  }) async {
    scope.check();
    final userId = scope.userId!;
    // A full snapshot explicitly chosen by the user supersedes every earlier
    // intent, including uncertain attempts. Keep all IDs for the receipt/ack,
    // but only replay the latest replacement and edits made after that choice.
    // Include confirmed replacements in the boundary: a failed receipt must
    // never revive the intents they superseded.
    final recent = <_PendingTask>[];
    for (final entry in entries.reversed) {
      final op = jsonDecode(entry.payload) as Map<String, dynamic>;
      if (op['confirmed'] != true) recent.add((entry: entry, op: op));
      if (op['kind'] == 'replace') break;
    }
    final pending = recent.reversed.toList();
    final operations = pending.map((item) => item.op);
    final writer = VersionedSyncWriter(
      db,
      scope,
      client,
      'tasks',
      initial.id,
      entries,
    );
    Future<Never> conflict(Map<String, dynamic>? remote) async {
      scope.check();
      await writer.record(
        'sync_conflict',
        remote,
        taskToRemote(initial, client.auth.currentUser!.id),
      );
      throw const SyncIntentConflictException();
    }

    final replacement = operations.any((op) => op['kind'] == 'replace');
    final legacy = !replacement && operations.any((op) => op['schema'] != 2);
    var bulkRead = operations.every((op) => op['attempt'] == null)
        ? prefetched
        : null;
    for (var attempt = 0; attempt < 4; attempt++) {
      final Map<String, dynamic>? remote;
      if (bulkRead != null) {
        final row = bulkRead.row;
        remote = row == null ? null : Map<String, dynamic>.from(row);
        bulkRead = null;
      } else {
        final rows = await writer.read();
        remote = rows.isEmpty ? null : Map<String, dynamic>.from(rows.first);
      }
      if (pending.isEmpty) {
        if (remote == null) await conflict(null);
        return (row: remote, retries: attempt);
      }
      // A lost response is not permission to replay an old edit over later changes.
      for (var index = pending.length - 1; index >= 0; index--) {
        final uncertain = pending[index].op['attempt'] as Map?;
        if (uncertain == null) continue;
        if (_sameSnapshot(remote, uncertain['after'])) {
          await _mark([pending[index]], confirmed: true);
          pending.removeAt(index);
        } else if (!_sameSnapshot(remote, uncertain['before'])) {
          await conflict(remote);
        }
      }
      if (pending.isEmpty) return (row: remote!, retries: attempt);
      final creation = operations
          .where((op) => op['kind'] == 'create')
          .firstOrNull;
      if (remote == null && creation == null && !legacy && !replacement) {
        await conflict(remote);
      }
      var base = remote == null
          ? (creation == null
                ? initial
                : Task.fromJson(
                    Map<String, dynamic>.from(creation['snapshot'] as Map),
                  ))
          : taskFromRemote(remote);
      if (legacy && remote != null) {
        if (_sameContent(
          taskToRemote(initial, userId),
          taskToRemote(base, userId),
        )) {
          await _mark(pending, confirmed: true);
          return (row: remote, retries: attempt);
        }
        await conflict(remote);
      }
      if (continuesReopened &&
          remote != null &&
          creation != null &&
          initial.deletedAt == null &&
          base.deletedAt != null &&
          base.status != 'completed') {
        base = Task.fromJson(
          Map<String, dynamic>.from(creation['snapshot'] as Map),
        );
      }
      for (final op in operations) {
        if (op['kind'] == 'replace') {
          base = Task.fromJson(
            Map<String, dynamic>.from(op['snapshot'] as Map),
          );
          continue;
        }
        if (op['kind'] != 'patch') continue;
        if (!_guardHolds(base, op)) continue;
        final patch = Map<String, dynamic>.from(op['changes'] as Map);
        if (base.deletedAt != null && !patch.containsKey('deletedAt')) {
          await conflict(remote);
        }
        base = Task.fromJson({...base.toJson(), ...patch});
      }
      final candidate = taskToRemote(base, userId);
      if (remote != null &&
          _sameContent(
            candidate,
            taskToRemote(taskFromRemote(remote), userId),
          )) {
        await _mark(pending, confirmed: true);
        await writer.record('sync_confirmed', remote, remote);
        return (row: remote, retries: attempt);
      }
      final remoteCounter = remote?['logical_version'] as int? ?? 0;
      candidate['logical_version'] =
          (initial.logicalVersion > remoteCounter
              ? initial.logicalVersion
              : remoteCounter) +
          1;
      candidate['device_id'] = initial.deviceId;
      candidate['updated_at'] = AppClock.nowUtc().microsecondsSinceEpoch;
      // Persist the remote preimage before sending; it survives a process/network failure.
      await writer.record('sync_attempt', remote, candidate);
      await _mark(pending, attempt: {'before': remote, 'after': candidate});
      List<Map<String, dynamic>> written;
      try {
        written = await writer.write(candidate, remote);
      } on PostgrestException catch (error) {
        if (remote != null ||
            error.code != '23505' ||
            error.message.contains('series_id')) {
          rethrow;
        }
        written = [];
      }
      if (written.isEmpty) {
        await _mark(pending);
        continue;
      } // Concurrent write: re-read, never blindly rebase.
      final accepted = Map<String, dynamic>.from(written.single);
      await _mark(pending, confirmed: true);
      await writer.record('sync_accepted', remote, accepted);
      return (row: accepted, retries: attempt);
    }
    throw const SyncConcurrentWriteException();
  }

  Future<void> _mark(
    List<_PendingTask> entries, {
    bool confirmed = false,
    Map<String, dynamic>? attempt,
  }) => db.transaction(() async {
    scope.check();
    for (final (:entry, :op) in entries) {
      final payload = Map<String, dynamic>.of(op)
        ..remove('attempt')
        ..remove('confirmed');
      if (confirmed) payload['confirmed'] = true;
      if (attempt != null) payload['attempt'] = attempt;
      await (db.update(db.outboxEntries)
            ..where((row) => row.operationId.equals(entry.operationId)))
          .write(OutboxEntriesCompanion(payload: Value(jsonEncode(payload))));
    }
  });
}

bool _sameSnapshot(Map<String, dynamic>? row, dynamic other) {
  if (row == null || other == null) return row == null && other == null;
  final expected = Map<String, dynamic>.from(other as Map);
  return expected.keys.every((key) => row[key] == expected[key]);
}
