part of 'database.dart';

/// A row whose only news is who wrote it and when is not a change of content:
/// the server's confirmation of a local edit used to add one more snapshot.
const _stampColumns = {'user_id', 'updated_at', 'logical_version', 'device_id'};

/// SQLite triggers cover local edits, imports, deletes and remote writes alike.
/// This archive is private application data, never part of diagnostic log export.
Future<void> _installRevisionTriggers(AppDatabase db) async {
  await db.customStatement(
    'CREATE INDEX IF NOT EXISTS revisions_entity_idx ON '
    'activity_revisions(entity_type, entity_id, sequence DESC)',
  );
  await db.customStatement(
    'CREATE INDEX IF NOT EXISTS revisions_time_idx ON '
    'activity_revisions(recorded_at)',
  );
  for (final table in <TableInfo<Table, DataClass>>[
    db.tasks,
    db.projects,
    db.projectSections,
  ]) {
    final name = table.actualTableName;
    String snapshot(String alias, {bool content = false}) =>
        'json_object(${table.$columns.where((column) => !content || !_stampColumns.contains(column.$name)).map((column) => "'${column.$name}', $alias.\"${column.$name}\"").join(', ')})';
    for (final operation in ['INSERT', 'UPDATE', 'DELETE']) {
      final before = operation == 'INSERT' ? 'NULL' : snapshot('OLD');
      final after = operation == 'DELETE' ? 'NULL' : snapshot('NEW');
      final alias = operation == 'DELETE' ? 'OLD' : 'NEW';
      final condition = operation == 'UPDATE'
          ? 'WHEN ${snapshot('OLD', content: true)} != '
                '${snapshot('NEW', content: true)}'
          : '';
      await db.customStatement('''
        CREATE TRIGGER IF NOT EXISTS ${name}_history_${operation.toLowerCase()}
        AFTER $operation ON "$name" $condition
        BEGIN
          INSERT INTO activity_revisions
            (entity_type, entity_id, operation, source, recorded_at, before_json, after_json)
          VALUES ('$name', $alias.id, '${operation.toLowerCase()}',
            COALESCE((SELECT value FROM local_state WHERE key = '_revision_source'), 'local_write'),
            CAST((julianday('now') - 2440587.5) * 86400000000 AS INTEGER),
            $before, $after);
        END
      ''');
    }
  }
}

extension RevisionAccess on AppDatabase {
  Future<T> withRevisionSource<T>(String source, Future<T> Function() body) =>
      transaction(() async {
        final prior = await readState('_revision_source');
        await writeState('_revision_source', source);
        try {
          return await body();
        } finally {
          if (prior == null) {
            await removeState('_revision_source');
          } else {
            await writeState('_revision_source', prior);
          }
        }
      });

  Future<void> recordSyncRevision({
    required String entityId,
    String entityType = 'tasks',
    required String source,
    required Map<String, dynamic>? before,
    required Map<String, dynamic>? after,
    required List<String> operationIds,
  }) async {
    final eventKey = jsonEncode([
      source,
      entityId,
      operationIds,
      before?['logical_version'],
      before?['device_id'],
      after?['logical_version'],
      after?['device_id'],
    ]);
    await into(activityRevisions).insert(
      ActivityRevisionsCompanion.insert(
        entityType: entityType,
        entityId: entityId,
        operation: 'sync',
        source: source,
        recordedAt: AppClock.nowUtc().microsecondsSinceEpoch,
        beforeJson: Value(before == null ? null : jsonEncode(before)),
        afterJson: Value(after == null ? null : jsonEncode(after)),
        operationIds: Value(jsonEncode(operationIds)),
        eventKey: Value(eventKey),
      ),
      mode: InsertMode.insertOrIgnore,
    );
    // The attempt only had to survive until its outcome was known: the
    // accepted entry holds the same two snapshots.
    if (source == 'sync_accepted') {
      await (delete(activityRevisions)..where(
            (row) =>
                row.entityId.equals(entityId) &
                row.source.equals('sync_attempt') &
                row.operationIds.equals(jsonEncode(operationIds)),
          ))
          .go();
    }
  }
}
