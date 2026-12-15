import 'package:supabase_flutter/supabase_flutter.dart';

import '../local/database.dart';
import 'sync_request_scope.dart';

/// One entity and its original operation IDs, including superseded edits.
/// Each writer retains its own merge, conflict and acknowledgement rules.
final class VersionedSyncWriter {
  VersionedSyncWriter(
    this.db,
    this.scope,
    this.client,
    this.table,
    this.id,
    List<OutboxEntry> entries,
  ) : ids = [for (final entry in entries) entry.operationId];
  final AppDatabase db;
  final SyncRequestScope scope;
  final SupabaseClient client;
  final String table, id;
  final List<String> ids;

  Future<PostgrestList> read() =>
      scope.send(client.from(table).select().eq('id', id).limit(1));

  /// Never overwrite a row that changed since the last read.
  Future<PostgrestList> write(
    Map<String, dynamic> candidate,
    Map<String, dynamic>? remote,
  ) {
    final query = client.from(table);
    return scope.send(
      remote == null
          ? query.insert(candidate).select()
          : query
                .update(candidate)
                .eq('id', id)
                .eq('logical_version', remote['logical_version'])
                .eq('device_id', remote['device_id'])
                .select(),
    );
  }

  Future<void> record(
    String source,
    Map<String, dynamic>? before,
    Map<String, dynamic> after,
  ) {
    scope.check();
    return db.recordSyncRevision(
      entityId: id,
      entityType: table,
      source: source,
      before: before,
      after: after,
      operationIds: ids,
    );
  }
}
