import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../local/database.dart';
import 'project_sync_writer.dart';
import 'remote_batch_merge.dart';
import 'sync_policy.dart';
import 'sync_request_scope.dart';
import 'sync_status.dart';
import 'task_sync_writer.dart';

/// One upload cycle, bound to its cancellable request scope.
final class SyncUpload {
  SyncUpload(this.db, this.client, this._requests);
  final AppDatabase db;
  final SupabaseClient client;
  final SyncRequestScope _requests;

  static const receiptBatchSize = 200;

  /// Tasks written at the same time (build 400). Each keeps its own version
  /// check on the server; one after another, sixty edits took sixty round
  /// trips.
  static const taskConcurrency = 6;

  /// Runs [action] on every item, [taskConcurrency] at a time. After a
  /// failure nothing new starts, but writes already sent are awaited, so
  /// their acceptance is recorded before the error is reported.
  static Future<void> _inParallel<T>(
    Iterable<T> items,
    Future<void> Function(T item) action,
  ) async {
    final queue = items.iterator;
    (Object, StackTrace)? failure;
    Future<void> worker() async {
      while (failure == null && queue.moveNext()) {
        try {
          await action(queue.current);
        } on Object catch (error, stack) {
          failure ??= (error, stack);
        }
      }
    }

    await Future.wait([for (var i = 0; i < taskConcurrency; i++) worker()]);
    if (failure case (final error, final stack)) {
      Error.throwWithStackTrace(error, stack);
    }
  }

  /// The occurrence whose completion created the one in [group].
  static String? _source(List<OutboxEntry> group) {
    for (final entry in group) {
      final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
      if (payload['after'] case final String source) return source;
    }
    return null;
  }

  static bool _isOpen(Map<String, dynamic>? row) =>
      row != null && row['deleted_at'] == null && row['status'] != 'completed';

  /// Occurrences of one series go out in order, the newest first: if the
  /// cycle stops halfway the server keeps an open occurrence, and the
  /// completion before it is still seen as not sent.
  static List<List<List<OutboxEntry>>> _series(
    Iterable<List<OutboxEntry>> groups,
  ) {
    final byId = {for (final group in groups) group.first.entityId: group};
    final following = <String, List<String>>{};
    final roots = <String>[];
    for (final MapEntry(key: id, value: group) in byId.entries) {
      final source = _source(group);
      if (source == null || !byId.containsKey(source)) {
        roots.add(id);
      } else {
        (following[source] ??= []).add(id);
      }
    }
    List<List<OutboxEntry>> chain(String id) => [
      for (final next in following[id] ?? const <String>[]) ...chain(next),
      byId[id]!,
    ];
    return [for (final id in roots) chain(id)];
  }

  /// Uploads the outbox, parents before tasks, with one acknowledgement per
  /// entity. Rejected or conflicting entities are added to [isolated] and do
  /// not stop the others.
  Future<({int uploaded, int rebased, Set<String> rejectedCodes})> run(
    List<OutboxEntry> entries,
    Set<String> isolated,
    void Function(SyncStage stage) enter,
  ) async {
    var uploadedEntities = 0;
    final rejectedCodes = <String>{};
    var rebasedEntities = 0;
    final grouped = <String, List<OutboxEntry>>{};
    // Parent rows precede tasks, and each entity receives its own acknowledgement.
    for (final entry in entries) {
      grouped
          .putIfAbsent(
            '${isProjectOperation(entry) ? entry.operation : 'tasks'}:${entry.entityId}',
            () => [],
          )
          .add(entry);
    }
    int rank(List<OutboxEntry> group) => group.first.operation == 'projects'
        ? 0
        : group.first.operation == 'project_sections'
        ? 1
        : 2;
    final groups = grouped.values.toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
    final accepted = <({List<OutboxEntry> group, Map<String, dynamic> row})>[];
    try {
      final prefetched = await _prefetchTasks(
        groups
            .where((group) => !isProjectOperation(group.first))
            .map((group) => group.first.entityId),
      );
      Future<void> send(List<OutboxEntry> group) async {
        _requests.check();
        final entry = group.first;
        try {
          Map<String, dynamic> row;
          if (isProjectOperation(entry)) {
            enter(SyncStage.projects);
            row = await ProjectSyncWriter(
              db,
              client,
              scope: _requests,
            ).upload(group);
          } else {
            enter(SyncStage.taskUpload);
            final task = await (db.select(
              db.tasks,
            )..where((r) => r.id.equals(entry.entityId))).getSingleOrNull();
            if (task == null) throw const SyncIntentConflictException();
            try {
              final result = await TaskSyncWriter(db, client, scope: _requests)
                  .upload(
                    task,
                    group,
                    prefetched: prefetched.containsKey(task.id)
                        ? (row: prefetched[task.id])
                        : null,
                    continuesReopened: _isOpen(prefetched[_source(group)]),
                  );
              rebasedEntities += result.retries;
              row = result.row;
            } on PostgrestException catch (error) {
              if (isRecurringOccurrenceConflict(error)) {
                await _reconcileRecurringOccurrence(task);
              }
              rethrow;
            }
          }
          accepted.add((group: group, row: row));
          uploadedEntities++;
        } on PostgrestException catch (error) {
          final String marker;
          if (error.code == 'P0001' &&
              error.message.contains('todo_entity_purged')) {
            marker = 'purged_entity';
          } else if (isEntityRejection(error)) {
            // One invalid row must not stop other uploads or the pull.
            marker = 'server_rejected';
            rejectedCodes.add(error.code!);
          } else {
            rethrow;
          }
          await _markGroup(group, marker, isolated);
        } on SyncIntentConflictException {
          await _markGroup(group, 'intent_conflict', isolated);
        }
      }

      // Projects and sections first, one at a time: tasks refer to them.
      final parents = groups.takeWhile((group) => rank(group) < 2).toList();
      for (final group in parents) {
        await send(group);
      }
      await _inParallel(_series(groups.skip(parents.length)), (chain) async {
        for (final group in chain) {
          await send(group);
        }
      });
    } on Object {
      // Server writes already accepted stay confirmed in the outbox either
      // way; acknowledging them now just avoids re-reading them later.
      if (accepted.isNotEmpty && _requests.isActive) {
        try {
          await _acknowledge(accepted);
        } on Object {
          // The original failure is the one reported.
        }
      }
      rethrow;
    }
    if (accepted.isNotEmpty) {
      enter(SyncStage.receipt);
      await _acknowledge(accepted);
    }
    return (
      uploaded: uploadedEntities,
      rebased: rebasedEntities,
      rejectedCodes: rejectedCodes,
    );
  }

  /// Receipts in bulk, then one local transaction that removes exactly the
  /// captured operation IDs and merges the accepted rows.
  Future<void> _acknowledge(
    List<({List<OutboxEntry> group, Map<String, dynamic> row})> accepted,
  ) async {
    final receipts = [
      for (final item in accepted)
        for (final op in item.group)
          {
            'operation_id': op.operationId,
            'entity_id': op.entityId,
            'operation': isProjectOperation(op) ? 'upsert' : op.operation,
            'payload': syncReceipt(op),
          },
    ];
    for (var start = 0; start < receipts.length; start += receiptBatchSize) {
      await _requests.send(
        client
            .from('sync_operations')
            .upsert(
              receipts.skip(start).take(receiptBatchSize).toList(),
              onConflict: 'operation_id',
              ignoreDuplicates: true,
            ),
      );
    }
    _requests.check();
    await db.transaction(() async {
      _requests.check();
      await (db.delete(db.outboxEntries)..where(
            (r) => r.operationId.isIn(
              receipts.map((receipt) => receipt['operation_id'] as String),
            ),
          ))
          .go();
      for (final table in const ['projects', 'project_sections', 'tasks']) {
        final rows = [
          for (final item in accepted)
            if ((isProjectOperation(item.group.first)
                    ? item.group.first.operation
                    : 'tasks') ==
                table)
              item.row,
        ];
        if (rows.isNotEmpty) {
          await mergeRemoteBatch(
            db,
            table,
            rows,
            _requests,
            acknowledged: true,
          );
        }
      }
    });
  }

  Future<void> _markGroup(
    List<OutboxEntry> group,
    String marker,
    Set<String> isolated,
  ) async {
    final ids = group.map((e) => e.operationId).toList();
    isolated.addAll(ids);
    await (db.update(db.outboxEntries)..where((r) => r.operationId.isIn(ids)))
        .write(OutboxEntriesCompanion(lastError: Value(marker)));
  }

  /// Remote rows for the task groups of this cycle, `null` when absent.
  /// One request per [syncIdBatchSize] entities instead of one per entity.
  Future<Map<String, Map<String, dynamic>?>> _prefetchTasks(
    Iterable<String> ids,
  ) async {
    final pending = ids.toSet().toList();
    final result = <String, Map<String, dynamic>?>{};
    for (var start = 0; start < pending.length; start += syncIdBatchSize) {
      final batch = pending.skip(start).take(syncIdBatchSize).toList();
      final rows = await _requests.send(
        client.from('tasks').select().inFilter('id', batch),
      );
      for (final id in batch) {
        result[id] = null;
      }
      for (final row in rows) {
        result[row['id'] as String] = Map<String, dynamic>.from(row);
      }
    }
    return result;
  }

  Future<bool> _reconcileRecurringOccurrence(Task local) async {
    final seriesId = local.seriesId;
    final occurrenceKey = local.occurrenceKey;
    if (seriesId == null || occurrenceKey == null) return false;

    final rows = await _requests.send(
      client
          .from('tasks')
          .select()
          .eq('series_id', seriesId)
          .eq('occurrence_key', occurrenceKey)
          .limit(1),
    );
    if (rows.isEmpty) return false;
    final remote = Map<String, dynamic>.from(rows.first);
    final remoteId = remote['id'] as String;
    if (remoteId == local.id) return false;

    await db.recordSyncRevision(
      entityId: local.id,
      source: 'sync_conflict',
      before: remote,
      after: taskToRemote(local, client.auth.currentUser!.id),
      operationIds:
          (await (db.select(
                db.outboxEntries,
              )..where((row) => row.entityId.equals(local.id))).get())
              .map((row) => row.operationId)
              .toList(),
    );
    throw const SyncIntentConflictException();
  }
}
