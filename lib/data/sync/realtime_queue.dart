import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/task.dart' show LogicalVersion;
import '../local/database.dart';
import 'realtime_versions.dart';
import 'remote_batch_merge.dart';
import 'sync_policy.dart';
import 'sync_pull.dart';
import 'sync_request_scope.dart';

/// Rows announced by Realtime, grouped for [debounce] and then read once
/// (split from SyncService, build 400). The queue owns no lifecycle: the
/// service decides when a batch may be read and what a failure means.
final class RealtimeQueue {
  RealtimeQueue({required this.debounce, required this.onDue});

  final Duration debounce;

  /// The debounce ended: time to call [pull].
  final void Function() onDue;
  Timer? _timer;

  /// Highest version announced per queued ID; null when an event had none
  /// (for example a delete), which always requires a fetch.
  var _announced = _empty();

  static Map<String, Map<String, LogicalVersion?>> _empty() => {
    'tasks': {},
    'projects': {},
    'project_sections': {},
  };

  void add(
    String table,
    Map<String, dynamic> newRecord,
    Map<String, dynamic> oldRecord,
  ) {
    final id = (newRecord['id'] ?? oldRecord['id']) as String?;
    if (id == null) return;
    final versions = _announced[table]!;
    final next = announcedVersion(newRecord);
    final previous = versions[id];
    if (!versions.containsKey(id)) {
      versions[id] = next;
    } else if (previous != null &&
        (next == null || next.compareTo(previous) > 0)) {
      versions[id] = next;
    }
    cancelTimer();
    _timer = Timer(debounce, onDue);
  }

  void cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void clear() => _announced = _empty();

  /// Reads and merges the queued rows; [onTasks] receives the new
  /// rows of each page and when it arrived.
  Future<Set<String>> pull(
    AppDatabase db,
    SupabaseClient client,
    SyncRequestScope scope, {
    required DateTime Function() clock,
    required void Function(List<Map<String, dynamic>> newer, DateTime at)
    onTasks,
  }) async {
    // Detach the whole batch before the first await. New notifications,
    // even for these same IDs, belong to the next batch.
    final announced = _announced;
    clear();
    final queued = <String, Set<String>>{};
    for (final entry in announced.entries) {
      queued[entry.key] = await realtimeIdsToFetch(
        db,
        entry.key,
        entry.value.keys.toSet(),
        entry.value,
      );
    }
    final changed = <String>{};
    final taskIds = queued['tasks']!.toList();
    for (var start = 0; start < taskIds.length; start += syncIdBatchSize) {
      final rows = await scope.send(
        client
            .from('tasks')
            .select()
            .inFilter('id', taskIds.skip(start).take(syncIdBatchSize).toList()),
      );
      final arrivedAt = clock();
      final newer = <Map<String, dynamic>>[];
      changed.addAll(
        await mergeRemoteBatch(db, 'tasks', rows, scope, newer: newer),
      );
      onTasks(newer, arrivedAt);
    }
    if (queued['projects']!.isNotEmpty ||
        queued['project_sections']!.isNotEmpty) {
      await SyncPull(db, client, scope).projects(
        projectIds: queued['projects']!,
        sectionIds: queued['project_sections']!,
      );
    }
    return changed;
  }
}
