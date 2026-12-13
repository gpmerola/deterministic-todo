part of 'sync_service.dart';

/// Outbox upload and acknowledgement (split from SyncService, build 382).
extension _SyncUpload on SyncService {
  /// Uploads the outbox, parents before tasks, with one acknowledgement per
  /// entity. Rejected or conflicting entities are added to [isolated] and do
  /// not stop the others.
  Future<({int uploaded, int rebased, Set<String> rejectedCodes})>
  _uploadOutbox(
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
      for (final group in groups) {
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
    for (
      var start = 0;
      start < receipts.length;
      start += SyncService.receiptBatchSize
    ) {
      await _requests.send(
        client
            .from('sync_operations')
            .upsert(
              receipts.skip(start).take(SyncService.receiptBatchSize).toList(),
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
        if (rows.isNotEmpty) await mergeRemoteBatch(db, table, rows, _requests);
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
}
