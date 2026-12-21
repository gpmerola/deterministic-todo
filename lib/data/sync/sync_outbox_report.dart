import 'package:drift/drift.dart';

import '../local/database.dart';

/// What a finished cycle left in the outbox, counted by SQLite: the
/// payloads, with every attempt's snapshots, are never read just to count.
typedef OutboxSummary = ({int pending, int conflicts, int rejected});

Future<OutboxSummary> outboxSummary(AppDatabase db) async {
  final row = await db.customSelect('''
    SELECT COUNT(*) AS pending,
      COUNT(DISTINCT CASE WHEN last_error IN ('intent_conflict', 'purged_entity')
        THEN entity_id END) AS conflicts,
      COUNT(DISTINCT CASE WHEN last_error = 'server_rejected'
        THEN entity_id END) AS rejected
    FROM outbox_entries
  ''').getSingle();
  return (
    pending: row.read<int>('pending'),
    conflicts: row.read<int>('conflicts'),
    rejected: row.read<int>('rejected'),
  );
}

/// Records a failed cycle on the entries it could not send, except those
/// already [isolated] with their own reason. Diagnostic only: a failure here
/// never hides the original one.
Future<void> markFailedAttempt(
  AppDatabase db,
  List<OutboxEntry> entries,
  Set<String> isolated,
  String errorCode,
) async {
  final unmarked = [
    for (final entry in entries)
      if (!isolated.contains(entry.operationId)) entry.operationId,
  ];
  if (unmarked.isEmpty) return;
  final attempts = entries.fold(
    0,
    (most, entry) => entry.attempts > most ? entry.attempts : most,
  );
  try {
    await (db.update(
      db.outboxEntries,
    )..where((row) => row.operationId.isIn(unmarked))).write(
      OutboxEntriesCompanion(
        attempts: Value(attempts + 1),
        lastError: Value(errorCode),
      ),
    );
  } on Object {
    // See above.
  }
}
