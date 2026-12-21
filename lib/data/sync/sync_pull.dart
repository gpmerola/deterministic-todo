import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/clock.dart';
import '../local/database.dart';
import 'paged_remote.dart';
import 'purge_batch_merge.dart';
import 'remote_batch_merge.dart';
import 'remote_latency.dart';
import 'sync_overview.dart';
import 'sync_request_scope.dart';
import 'sync_status.dart';
import 'task_fingerprints.dart';

/// The coordinator owns lifecycle, cancellations and visible state.
/// This worker only reads and merges one scoped set of remote changes.
final class SyncPull {
  SyncPull(this.db, this.client, this._requests);
  final AppDatabase db;
  final SupabaseClient client;
  final SyncRequestScope _requests;
  static const bucketFetchConcurrency = 6;

  /// Complete pull: overview, projects, changed task buckets, alignment and
  /// purges. [enter] records and reports each stage.
  Future<({int remoteRows, int? divergedBuckets})> run({
    required Duration? timeout,
    required Future<String?> Function() deviceId,
    required DateTime? Function() openedAt,
    required DateTime Function() clock,
    required void Function(RemoteLatencySamples) report,
    required void Function(SyncAlignment) onAlignment,
    required void Function(({DateTime? at})?) onPreferences,
    required void Function(SyncStage stage, int remoteRows) enter,
  }) async {
    var remoteCount = 0;
    int? divergedBuckets;

    enter(SyncStage.overview, remoteCount);
    // A connection that died while the device slept can hang without an
    // error. The first check gives up early and retries; after a failure the
    // normal limit applies, so a slow server still completes.
    onPreferences(null);
    final overview = await SyncOverview.fetch(
      client,
      _requests,
      timeout: timeout,
    );
    onPreferences(overview?.preferences);
    final repair = await needsRemoteNullRepair(db);
    enter(SyncStage.projects, remoteCount);
    await _syncProjects(repair ? null : overview);
    enter(SyncStage.taskPull, remoteCount);
    // v2 fingerprints include content, so a row diverged at an equal
    // version changes its bucket. v1 servers compare stamps only and
    // need a complete pull (repair) to rewrite such rows.
    final changed = repair
        ? null
        : await changedTaskBuckets(
            db,
            client,
            _requests,
            fingerprints: overview?.tasks,
            version: overview?.taskVersion ?? taskFingerprintV1,
          );
    final buckets = changed?.buckets;
    final latency = RemoteLatencySamples(
      await deviceId(),
      openedAt: openedAt(),
    );
    final behind = <String, String>{};
    Future<void> merge(List<Map<String, dynamic>> page) async {
      final arrivedAt = clock();
      enter(SyncStage.taskMerge, remoteCount);
      final newer = <Map<String, dynamic>>[];
      await mergeRemoteBatch(
        db,
        'tasks',
        page,
        _requests,
        newer: newer,
        behind: behind,
      );
      latency.add(newer, arrivedAt);
      remoteCount += page.length;
      enter(SyncStage.taskPull, remoteCount);
    }

    if (buckets == null) {
      // Complete pull: streamed page by page.
      await for (final page in remotePages(client, 'tasks', scope: _requests)) {
        await merge(page);
      }
    } else {
      // Each diverged bucket holds a handful of rows: fetch several at once
      // instead of one round trip after another (build 346), then merge in
      // bucket order on the single database writer.
      for (var i = 0; i < buckets.length; i += bucketFetchConcurrency) {
        final group = buckets.skip(i).take(bucketFetchConcurrency);
        final fetched = await Future.wait([
          for (final bucket in group)
            remotePages(
              client,
              'tasks',
              scope: _requests,
              idPrefix: bucket,
            ).toList(),
        ]);
        for (final pages in fetched) {
          for (final page in pages) {
            await merge(page);
          }
        }
      }
    }
    report(latency);
    await _adoptServerRows('tasks', behind);
    if (repair) await markRemoteNullRepaired(db);
    if (changed != null) {
      divergedBuckets = await unresolvedTaskBuckets(
        db,
        changed.remote,
        changed.buckets,
        _requests,
        version: changed.version,
      );
      onAlignment(
        SyncAlignment(
          divergedBuckets,
          checkedAt: AppClock.nowUtc(),
          contentChecked: changed.version >= taskFingerprintV2,
        ),
      );
    } else if (repair && overview != null) {
      // After the complete pull, measure every server bucket once.
      divergedBuckets = await unresolvedTaskBuckets(
        db,
        overview.tasks,
        [for (final item in overview.tasks) (item as Map)['bucket'] as String],
        _requests,
        version: overview.taskVersion,
      );
      onAlignment(
        SyncAlignment(
          divergedBuckets,
          checkedAt: AppClock.nowUtc(),
          contentChecked: overview.taskVersion >= taskFingerprintV2,
          repaired: true,
        ),
      );
    }
    enter(SyncStage.purgePull, remoteCount);
    if (overview == null ||
        !await overview.matches(db, 'purged_entities', _requests)) {
      await purges();
    }
    return (remoteRows: remoteCount, divergedBuckets: divergedBuckets);
  }

  Future<void> _syncProjects(SyncOverview? overview) async {
    for (final table in ['projects', 'project_sections']) {
      if (overview == null) {
        // Old server or repair: every row, as before build 363.
        final behind = <String, String>{};
        await for (final page in remotePages(client, table, scope: _requests)) {
          await mergeRemoteBatch(db, table, page, _requests, behind: behind);
        }
        await _adoptServerRows(table, behind);
        continue;
      }
      if (await overview.matches(db, table, _requests)) continue;
      await _pullChangedRows(table);
    }
  }

  /// Build 363: a differing digest downloads only the version stamps, then
  /// the full rows whose stamp differs from the local one. Equivalent to the
  /// full pull it replaces: an equal stamp means the same row (the digest
  /// assumes it too), a local row with a higher version wins the merge
  /// anyway, and a remote absence never deletes anything locally.
  Future<void> _pullChangedRows(String table) async {
    final local = <String, String>{
      for (final row
          in await db
              .customSelect(
                'SELECT id, logical_version, device_id FROM "$table"',
              )
              .get())
        row.read<String>('id'):
            '${row.read<int>('logical_version')}:'
            '${row.readNullable<String>('device_id')}',
    };
    final changed = <String>[];
    await for (final page in remotePages(
      client,
      table,
      scope: _requests,
      columns: 'id,logical_version,device_id',
    )) {
      for (final row in page) {
        final id = row['id'] as String;
        if (local[id] != '${row['logical_version']}:${row['device_id']}') {
          changed.add(id);
        }
      }
    }
    final behind = <String, String>{};
    await _fetchRows(
      table,
      changed,
      (rows) => mergeRemoteBatch(db, table, rows, _requests, behind: behind),
    );
    await _adoptServerRows(table, behind);
  }

  /// Local rows ahead of the server with nothing left to send: the server
  /// never saw that version and never will, so its row is the shared one.
  /// Read again before adopting it: the first copy may predate an upload.
  /// The replaced content stays in the local history.
  Future<void> _adoptServerRows(String table, Map<String, String> behind) =>
      _fetchRows(
        table,
        behind.keys.toList(),
        (rows) => mergeRemoteBatch(db, table, rows, _requests, adopt: behind),
      );

  Future<void> _fetchRows(
    String table,
    List<String> ids,
    Future<void> Function(List<Map<String, dynamic>> rows) merge,
  ) async {
    for (var start = 0; start < ids.length; start += syncIdBatchSize) {
      final batch = ids.skip(start).take(syncIdBatchSize).toList();
      final rows = await _requests.send(
        client.from(table).select().inFilter('id', batch),
      );
      await merge([for (final row in rows) Map<String, dynamic>.from(row)]);
    }
  }

  Future<void> projects({
    required Set<String> projectIds,
    required Set<String> sectionIds,
  }) async {
    for (final group in {
      'projects': projectIds,
      'project_sections': sectionIds,
    }.entries) {
      await _fetchRows(
        group.key,
        group.value.toList(),
        (rows) => mergeRemoteBatch(db, group.key, rows, _requests),
      );
    }
  }

  /// Older servers remain usable, but cannot perform the new safe purge.
  Future<void> purges() async {
    try {
      await for (final page in remotePages(
        client,
        'purged_entities',
        scope: _requests,
        // Only what the merge reads (build 363): no owner or timestamp.
        columns: 'id,entity_type,entity_id',
      )) {
        await mergePurgeBatch(db, page, _requests);
      }
    } on PostgrestException catch (e) {
      if (!const {'42P01', 'PGRST205'}.contains(e.code)) rethrow;
    }
  }
}
