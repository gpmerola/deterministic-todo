import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/task.dart' as domain;
import '../local/database.dart';
import 'project_sync_writer.dart';
import 'sync_request_scope.dart';
import 'task_sync_writer.dart';

/// One SQLite transaction and a bounded set of queries per page, not per row.
/// Re-read versions/intents inside the transaction so local edits always win
/// while pending; no pre-network local snapshot is used for the write decision.
/// Rows are written as companions with `nullToAbsent: false`: a data class
/// upsert omits null columns from `DO UPDATE SET`, so a remote cleared date,
/// recurrence or completion would never reach an existing local row. An equal
/// version is re-applied too: the same stamp must mean the same content, and
/// this repairs rows diverged by that omission (unchanged rows record nothing).
/// A lower remote version is normally old news. It is adopted when the server
/// is known to be the truth: with [acknowledged], for rows whose upload just
/// ended there (an edit undone before sending leaves the local version ahead
/// of a server that never changed), or when [adopt] still names the local
/// stamp seen before the row was read again. [behind] collects the skipped
/// ones, so the pull can ask again. Pending local edits win in every case,
/// and the observed counter never goes back.
/// A task whose occurrence is already held here by another id is skipped: the
/// table allows one row per occurrence, and one refused row would undo the
/// page and stop every later pull. The local one stays among the edits to
/// decide, since the server refuses it for the same reason.
/// [newer], when given, receives the written rows that were absent locally or
/// carried a strictly higher version: genuine news, not equal re-applications.
Future<Set<String>> mergeRemoteBatch(
  AppDatabase db,
  String table,
  List<Map<String, dynamic>> rows,
  SyncRequestScope scope, {
  List<Map<String, dynamic>>? newer,
  bool acknowledged = false,
  Map<String, String> adopt = const {},
  Map<String, String>? behind,
}) async {
  if (rows.isEmpty) return {};
  if (!const {'tasks', 'projects', 'project_sections'}.contains(table)) {
    throw ArgumentError('Invalid sync table');
  }
  return db.withRevisionSource('sync_pull', () async {
    scope.check();
    final ids = rows.map((r) => r['id'] as String).toList();
    final encodedIds = Variable(jsonEncode(ids));
    final versions = await db
        .customSelect(
          'SELECT id, logical_version, device_id FROM "$table" '
          'WHERE id IN (SELECT value FROM json_each(?))',
          variables: [encodedIds],
        )
        .get();
    final local = {for (final row in versions) row.read<String>('id'): row};
    final pending = await db
        .customSelect(
          'SELECT entity_id FROM outbox_entries '
          'WHERE entity_id IN (SELECT value FROM json_each(?)) '
          "AND ${table == 'tasks' ? "operation NOT IN ('projects', 'project_sections')" : 'operation = ?'}",
          variables: [encodedIds, if (table != 'tasks') Variable(table)],
        )
        .get();
    final blocked = pending.map((r) => r.read<String>('entity_id')).toSet();
    final markers = await db
        .customSelect(
          'SELECT key FROM local_state WHERE key IN (SELECT value FROM json_each(?))',
          variables: [
            Variable(jsonEncode(ids.map((id) => 'purged:$table:$id').toList())),
          ],
        )
        .get();
    final purged = markers.map((r) => r.read<String>('key')).toSet();
    final taken = table == 'tasks'
        ? await _occurrencesHeldByOthers(db, rows)
        : const <String>{};
    final changed = <Map<String, dynamic>>[];
    final news = <Map<String, dynamic>>[];
    var highest = 0;
    for (final raw in rows) {
      final id = raw['id'] as String;
      final counter = raw['logical_version'] as int;
      if (counter > highest) highest = counter;
      if (blocked.contains(id) ||
          taken.contains(id) ||
          purged.contains('purged:$table:$id')) {
        continue;
      }
      final old = local[id];
      final order = old == null
          ? 1
          : domain.LogicalVersion(
              counter,
              raw['device_id'] as String,
            ).compareTo(
              domain.LogicalVersion(
                old.read<int>('logical_version'),
                old.read<String>('device_id'),
              ),
            );
      if (order < 0) {
        final version = old!.read<int>('logical_version');
        final stamp = '$version:${old.read<String>('device_id')}';
        if (!acknowledged && adopt[id] != stamp) {
          behind?[id] = stamp;
          continue;
        }
        if (version > highest) highest = version;
      }
      changed.add(raw);
      if (order > 0) news.add(raw);
    }
    await db.observeLamport(highest);
    scope.check();
    if (changed.isNotEmpty) {
      Map<String, dynamic> projectJson(Map<String, dynamic> raw) => {
        for (final e in normalizeProject(raw).entries)
          e.key.replaceAllMapped(
            RegExp('_([a-z])'),
            (m) => m[1]!.toUpperCase(),
          ): e.value,
      };
      await db.batch((batch) {
        if (table == 'tasks') {
          batch.insertAllOnConflictUpdate(
            db.tasks,
            changed.map((r) => taskFromRemote(r).toCompanion(false)),
          );
        } else if (table == 'projects') {
          batch.insertAllOnConflictUpdate(
            db.projects,
            changed.map(
              (r) => Project.fromJson(projectJson(r)).toCompanion(false),
            ),
          );
        } else {
          batch.insertAllOnConflictUpdate(
            db.projectSections,
            changed.map(
              (r) => ProjectSection.fromJson(projectJson(r)).toCompanion(false),
            ),
          );
        }
      });
    }
    scope.check();
    newer?.addAll(news);
    return changed.map((r) => r['id'] as String).toSet();
  });
}

/// Ids among [rows] whose (series, occurrence) belongs here to another id.
Future<Set<String>> _occurrencesHeldByOthers(
  AppDatabase db,
  List<Map<String, dynamic>> rows,
) async {
  final keyed = [
    for (final row in rows)
      if (row['series_id'] != null && row['occurrence_key'] != null)
        [row['id'], row['series_id'], row['occurrence_key']],
  ];
  if (keyed.isEmpty) return const {};
  final found = await db
      .customSelect(
        "SELECT json_extract(r.value, '\$[0]') AS id FROM json_each(?) r "
        "JOIN tasks t ON t.series_id = json_extract(r.value, '\$[1]') "
        "AND t.occurrence_key = json_extract(r.value, '\$[2]') "
        "AND t.id <> json_extract(r.value, '\$[0]')",
        variables: [Variable(jsonEncode(keyed))],
      )
      .get();
  return {for (final row in found) row.read<String>('id')};
}

/// Set on a fresh database and after the first complete pull of build 246.
/// Until then, rows merged by older builds may hold stale values where the
/// server had cleared a column, at the same version and device.
const remoteNullRepairKey = 'sync_repair:remote_nulls_v1';

Future<bool> needsRemoteNullRepair(AppDatabase db) async =>
    await db.readState(remoteNullRepairKey) == null;

Future<void> markRemoteNullRepaired(AppDatabase db) =>
    db.writeState(remoteNullRepairKey, '1');
