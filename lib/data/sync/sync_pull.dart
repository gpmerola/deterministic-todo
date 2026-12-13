part of 'sync_service.dart';

/// Full pull, projects, purges and recurring reconciliation (split from
/// SyncService, build 382).
extension _SyncPull on SyncService {
  /// Complete pull: overview, projects, changed task buckets, alignment and
  /// purges. [enter] records and reports each stage.
  Future<({int remoteRows, int? divergedBuckets})> _fullPull(
    void Function(SyncStage stage, int remoteRows) enter,
  ) async {
    var remoteCount = 0;
    int? divergedBuckets;
    _machine.snapshotStarted();
    enter(SyncStage.overview, remoteCount);
    // A connection that died while the device slept can hang without an
    // error. The first check gives up early and retries; after a failure the
    // normal limit applies, so a slow server still completes.
    _overviewPreferences = null;
    final overview = await SyncOverview.fetch(
      client,
      _requests,
      timeout: _machine.consecutiveFailures == 0 ? firstCheckTimeout : null,
    );
    _overviewPreferences = overview?.preferences;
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
      await _deviceId(),
      openedAt: _openedAt,
    );
    Future<void> merge(List<Map<String, dynamic>> page) async {
      final arrivedAt = clock();
      enter(SyncStage.taskMerge, remoteCount);
      final newer = <Map<String, dynamic>>[];
      await mergeRemoteBatch(db, 'tasks', page, _requests, newer: newer);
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
      for (
        var i = 0;
        i < buckets.length;
        i += SyncService.bucketFetchConcurrency
      ) {
        final group = buckets.skip(i).take(SyncService.bucketFetchConcurrency);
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
    _reportLatency(latency, RemoteChangePath.full);
    if (repair) await markRemoteNullRepaired(db);
    if (changed != null) {
      divergedBuckets = await unresolvedTaskBuckets(
        db,
        changed.remote,
        changed.buckets,
        _requests,
        version: changed.version,
      );
      _alignment = SyncAlignment(
        divergedBuckets,
        checkedAt: AppClock.nowUtc(),
        contentChecked: changed.version >= taskFingerprintV2,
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
      _alignment = SyncAlignment(
        divergedBuckets,
        checkedAt: AppClock.nowUtc(),
        contentChecked: overview.taskVersion >= taskFingerprintV2,
        repaired: true,
      );
    }
    enter(SyncStage.purgePull, remoteCount);
    if (overview == null ||
        !await overview.matches(db, 'purged_entities', _requests)) {
      await _pullPurgedEntities();
    }
    return (remoteRows: remoteCount, divergedBuckets: divergedBuckets);
  }

  /// Remote rows for the task groups of this cycle, `null` when absent.
  /// One request per [SyncService.idBatchSize] entities instead of one per entity.
  Future<Map<String, Map<String, dynamic>?>> _prefetchTasks(
    Iterable<String> ids,
  ) async {
    final pending = ids.toSet().toList();
    final result = <String, Map<String, dynamic>?>{};
    for (
      var start = 0;
      start < pending.length;
      start += SyncService.idBatchSize
    ) {
      final batch = pending.skip(start).take(SyncService.idBatchSize).toList();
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

  Future<void> _syncProjects(SyncOverview? overview) async {
    for (final table in ['projects', 'project_sections']) {
      if (overview == null) {
        // Old server or repair: every row, as before build 363.
        await for (final page in remotePages(client, table, scope: _requests)) {
          await mergeRemoteBatch(db, table, page, _requests);
        }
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
    for (
      var start = 0;
      start < changed.length;
      start += SyncService.idBatchSize
    ) {
      final batch = changed.skip(start).take(SyncService.idBatchSize).toList();
      final rows = await _requests.send(
        client.from(table).select().inFilter('id', batch),
      );
      await mergeRemoteBatch(db, table, [
        for (final row in rows) Map<String, dynamic>.from(row),
      ], _requests);
    }
  }

  Future<void> _pullRemoteProjects({
    required Set<String> projectIds,
    required Set<String> sectionIds,
  }) async {
    for (final group in {
      'projects': projectIds,
      'project_sections': sectionIds,
    }.entries) {
      final ids = group.value.toList();
      for (
        var start = 0;
        start < ids.length;
        start += SyncService.idBatchSize
      ) {
        final batch = ids.skip(start).take(SyncService.idBatchSize).toList();
        for (final raw in await _requests.send(
          client.from(group.key).select().inFilter('id', batch),
        )) {
          await _mergeProject(group.key, raw);
        }
      }
    }
  }

  Future<void> _mergeProject(String table, Map<String, dynamic> raw) async {
    await mergeRemoteBatch(db, table, [raw], _requests);
  }

  /// Older servers remain usable, but cannot perform the new safe purge.
  Future<void> _pullPurgedEntities() async {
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
