import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:deterministic_todo/data/sync/task_fingerprints.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Content is always synthetic; models PostgREST paging, uniqueness and CAS.
class SyntheticSyncServer {
  final tables = <String, Map<String, Map<String, dynamic>>>{
    'tasks': {},
    'projects': {},
    'project_sections': {},
    'purged_entities': {},
  };
  final receipts = <String, Map<String, dynamic>>{};
  int pageCap = 200;
  int writes = 0;

  /// Every HTTP request, including RPC and receipts.
  int requests = 0;
  int receiptBatches = 0;
  int pages = 0;

  /// Calls of `replace_agenda_snapshot_v1` (the web Calendar copy).
  int agendaSnapshots = 0;

  /// `table?columns` of every GET, in order.
  final selects = <String>[];
  bool fingerprints = false;
  bool overview = false;

  /// Serves the v2 (content) RPCs too; otherwise they answer PGRST202.
  bool contentFingerprints = false;
  int overviewReads = 0;
  int fingerprintReads = 0;
  bool failReceipt = false;
  final loseResponse = <String>{};

  /// Row ID → SQLSTATE returned by a synthetic constraint rejection.
  final rejectWrite = <String, String>{};

  /// Largest `id=in.(...)` list accepted, modelling proxy URL limits.
  int maxInIds = 150;
  int inReads = 0;
  Future<void> Function(String table, String id)? beforeWrite;
  Future<void> Function(String table)? beforeRead;

  /// Called with the last path segment (table or RPC) of every request.
  void Function(String name)? onRequest;

  /// Serves `user_preferences` (build 352); otherwise answers "table
  /// missing" like a server without the migration.
  bool preferences = false;
  int preferenceRequests = 0;

  /// Next reads of `user_preferences` answered with a server error.
  int preferenceFailures = 0;

  /// The overview carries `preferences_updated_at` (build 366, migration
  /// 202612100001).
  bool overviewPreferences = false;

  /// Serves `apply_agenda_snapshot_delta_v1` (build 367).
  bool agendaDelta = false;
  int agendaDeltas = 0;
  String? agendaDigest;
  Map<dynamic, dynamic>? lastAgendaDelta;
  final preferenceRows = <String, Map<String, dynamic>>{};
  int _preferenceClock = 0;

  /// Simulated round trip added to every request.
  Duration latency = Duration.zero;

  /// When set, every request waits for it before being answered.
  Future<void>? hold;

  List<Map<String, String>> taskFingerprints({
    int version = taskFingerprintV1,
  }) {
    final signatures = <String, StringBuffer>{};
    final rows = tables['tasks']!.values.toList()
      ..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
    for (final row in rows) {
      final bucket = (row['id'] as String).substring(0, 2);
      signatures
          .putIfAbsent(bucket, StringBuffer.new)
          .write(taskRowSignature(row, version));
    }
    return [
      for (final e in signatures.entries)
        {
          'bucket': e.key,
          'fingerprint': sha256
              .convert(utf8.encode(e.value.toString()))
              .toString(),
        },
    ];
  }

  String tableDigest(String table) {
    final rows = tables[table]!.values.toList();
    final values = [
      for (final row in rows)
        table == 'purged_entities'
            ? 'purged:${row['entity_type']}:${row['entity_id']};'
            : '${row['id']}:${row['logical_version']}:${row['device_id']};',
    ]..sort();
    return sha256.convert(utf8.encode(values.join())).toString();
  }

  /// [url] also locates Realtime; the default host is never reachable.
  Future<SupabaseClient> client({
    String url = 'https://synthetic.invalid',
  }) async {
    final client = SupabaseClient(
      url,
      'synthetic-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: _AbortAware(
        MockClient((request) async {
          requests++;
          http.Response reply(Object? body, [int status = 200]) =>
              http.Response(
                jsonEncode(body),
                status,
                request: request,
                headers: {'content-type': 'application/json'},
              );
          final table = request.url.pathSegments.last;
          onRequest?.call(table);
          if (latency > Duration.zero) await Future<void>.delayed(latency);
          if (hold case final hold?) await hold;
          final v2 = table.endsWith('_v2');
          if (v2 && !contentFingerprints) {
            return reply({'code': 'PGRST202', 'message': 'RPC missing'}, 404);
          }
          final version = v2 ? taskFingerprintV2 : taskFingerprintV1;
          if (table == 'todo_sync_overview_v1' ||
              table == 'todo_sync_overview_v2') {
            if (!overview) {
              return reply({'code': 'PGRST202', 'message': 'RPC missing'}, 404);
            }
            overviewReads++;
            return reply({
              'schema': version,
              'tasks': taskFingerprints(version: version),
              for (final name in [
                'projects',
                'project_sections',
                'purged_entities',
              ])
                name: tableDigest(name),
              if (overviewPreferences && preferences)
                'preferences_updated_at': preferenceRows.isEmpty
                    ? null
                    : (preferenceRows.values
                              .map((r) => r['updated_at'] as String)
                              .toList()
                            ..sort())
                          .last,
            });
          }
          if (table == 'replace_agenda_snapshot_v1') {
            agendaSnapshots++;
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            agendaDigest =
                (body['snapshot'] as Map)['events_digest'] as String?;
            return reply(null);
          }
          if (table == 'apply_agenda_snapshot_delta_v1') {
            if (!agendaDelta) {
              return reply({'code': 'PGRST202', 'message': 'RPC missing'}, 404);
            }
            final snapshot =
                (jsonDecode(request.body) as Map<String, dynamic>)['snapshot']
                    as Map;
            final base = snapshot['base_digest'] as String?;
            if (base == null || base != agendaDigest) return reply(false);
            agendaDeltas++;
            lastAgendaDelta = snapshot;
            agendaDigest = snapshot['events_digest'] as String?;
            return reply(true);
          }
          if (table == 'user_preferences' ||
              table == 'set_user_preference_v1') {
            preferenceRequests++;
            if (preferenceFailures > 0) {
              preferenceFailures--;
              return reply({'code': '57014', 'message': 'synthetic'}, 500);
            }
            if (!preferences) {
              return reply({
                'code': 'PGRST205',
                'message': 'Could not find the table',
              }, 404);
            }
            if (table == 'set_user_preference_v1') {
              final p = jsonDecode(request.body) as Map<String, dynamic>;
              final key = p['pref_key'] as String;
              final at = (p['pref_changed_at'] as num).toInt();
              final stored = preferenceRows[key];
              if (stored != null && (stored['changed_at'] as int) >= at) {
                return reply(false);
              }
              preferenceRows[key] = {
                'key': key,
                'value': p['pref_deleted'] == true ? null : p['pref_value'],
                'deleted': p['pref_deleted'] == true,
                'changed_at': at,
                'updated_at': DateTime.utc(2026)
                    .add(Duration(microseconds: ++_preferenceClock))
                    .toIso8601String(),
              };
              return reply(true);
            }
            final since = request.url.queryParameters['updated_at'];
            final after = request.url.queryParameters['key']?.substring(3);
            final limit = int.parse(request.url.queryParameters['limit']!);
            final rows =
                preferenceRows.values.where((r) {
                  if (since == null) return true;
                  final cmp = (r['updated_at'] as String).compareTo(
                    since.substring(3),
                  );
                  return since.startsWith('eq.')
                      ? cmp == 0 && (r['key'] as String).compareTo(after!) > 0
                      : cmp > 0;
                }).toList()..sort((a, b) {
                  final cmp = (a['updated_at'] as String).compareTo(
                    b['updated_at'] as String,
                  );
                  return cmp == 0
                      ? (a['key'] as String).compareTo(b['key'] as String)
                      : cmp;
                });
            return reply(rows.take(limit).toList());
          }
          if (table == 'todo_task_fingerprints_v1' ||
              table == 'todo_task_fingerprints_v2') {
            if (!fingerprints) {
              return reply({'code': 'PGRST202', 'message': 'RPC missing'}, 404);
            }
            fingerprintReads++;
            return reply(taskFingerprints(version: version));
          }
          if (table == 'sync_operations') {
            if (failReceipt) throw StateError('synthetic receipt failure');
            receiptBatches++;
            for (final raw in jsonDecode(request.body) as List) {
              final row = Map<String, dynamic>.from(raw as Map);
              if (!const {'upsert', 'delete'}.contains(row['operation'])) {
                return reply({
                  'code': '23514',
                  'message': 'invalid operation',
                }, 400);
              }
              receipts[row['operation_id'] as String] =
                  Map<String, dynamic>.from(row as Map);
            }
            return reply([]);
          }
          final data = tables[table];
          if (data == null) {
            throw StateError('Unexpected synthetic endpoint $table');
          }
          final q = request.url.queryParameters;
          final filter = q['id'];
          if (request.method == 'GET') {
            pages++;
            selects.add('$table?${q['select'] ?? '*'}');
            await beforeRead?.call(table);
            var rows = data.values.toList()
              ..sort(
                (a, b) => (a['id'] as String).compareTo(b['id'] as String),
              );
            if (q['order']?.startsWith('id.desc') == true) {
              rows = rows.reversed.toList();
            }
            if (filter?.startsWith('in.(') == true) {
              final ids = filter!
                  .substring(4, filter.length - 1)
                  .split(',')
                  .map((id) => id.replaceAll('"', ''))
                  .toSet();
              if (ids.length > maxInIds) {
                return reply({'message': 'URI too long'}, 414);
              }
              inReads++;
              rows = rows.where((r) => ids.contains(r['id'])).toList();
            }
            if (filter?.startsWith('eq.') == true) {
              rows = rows
                  .where((r) => r['id'] == filter!.substring(3))
                  .toList();
            }
            for (final column in ['series_id', 'occurrence_key']) {
              final wanted = q[column];
              if (wanted == null) continue;
              rows = rows.where((r) => 'eq.${r[column]}' == wanted).toList();
            }
            if (filter?.startsWith('gt.') == true) {
              rows = rows
                  .where(
                    (r) =>
                        (r['id'] as String).compareTo(filter!.substring(3)) > 0,
                  )
                  .toList();
            }
            final filters = request.url.queryParametersAll['id'] ?? [];
            for (final condition in filters) {
              if (condition.startsWith('gte.')) {
                rows = rows
                    .where(
                      (r) =>
                          (r['id'] as String).compareTo(
                            condition.substring(4),
                          ) >=
                          0,
                    )
                    .toList();
              } else if (condition.startsWith('lt.')) {
                rows = rows
                    .where(
                      (r) =>
                          (r['id'] as String).compareTo(
                            condition.substring(3),
                          ) <
                          0,
                    )
                    .toList();
              } else if (condition.startsWith('gt.')) {
                rows = rows
                    .where(
                      (r) =>
                          (r['id'] as String).compareTo(
                            condition.substring(3),
                          ) >
                          0,
                    )
                    .toList();
              }
            }
            final requested = int.tryParse(q['limit'] ?? '') ?? pageCap;
            final columns = q['select'];
            final page = rows.take(requested < pageCap ? requested : pageCap);
            return reply([
              for (final row in page)
                if (columns == null || columns == '*')
                  row
                else
                  {
                    for (final column in columns.split(','))
                      if (row.containsKey(column)) column: row[column],
                  },
            ]);
          }
          final candidate = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          final id = candidate['id'] as String;
          await beforeWrite?.call(table, id);
          final rejection = rejectWrite[id];
          if (rejection != null) {
            return reply({
              'code': rejection,
              'message': 'synthetic rejection',
            }, 400);
          }
          if (request.method == 'POST' && data.containsKey(id)) {
            return reply({'code': '23505', 'message': 'duplicate id'}, 409);
          }
          if (request.method == 'PATCH') {
            final old = data[id];
            if (old == null ||
                q['logical_version'] != 'eq.${old['logical_version']}' ||
                q['device_id'] != 'eq.${old['device_id']}') {
              return reply([]);
            }
          }
          // unique (user_id, series_id, occurrence_key) of the real table.
          if (table == 'tasks' &&
              candidate['series_id'] != null &&
              candidate['occurrence_key'] != null &&
              data.values.any(
                (row) =>
                    row['id'] != id &&
                    row['series_id'] == candidate['series_id'] &&
                    row['occurrence_key'] == candidate['occurrence_key'],
              )) {
            return reply({
              'code': '23505',
              'message':
                  'duplicate key value violates unique constraint '
                  '"tasks_user_id_series_id_occurrence_key_key"',
            }, 409);
          }
          writes++;
          data[id] = candidate;
          if (loseResponse.contains(id)) {
            throw StateError('synthetic response lost');
          }
          return reply([candidate]);
        }),
      ),
    );
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': 'synthetic-token',
        'refresh_token': 'synthetic-refresh',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': '00000000-0000-4000-8000-000000000001',
          'app_metadata': {},
          'user_metadata': {},
          'aud': 'authenticated',
          'created_at': '2026-09-11T00:00:00Z',
        },
      }),
    );
    return client;
  }
}

/// Honours request aborts (and so request timeouts) like the real IO and
/// browser clients; [MockClient] alone ignores them.
class _AbortAware extends http.BaseClient {
  _AbortAware(this._inner);
  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final trigger = request is http.Abortable ? request.abortTrigger : null;
    if (trigger == null) return _inner.send(request);
    return Future.any([
      _inner.send(request),
      trigger.then<http.StreamedResponse>(
        (_) => throw http.RequestAbortedException(request.url),
      ),
    ]);
  }

  @override
  void close() => _inner.close();
}
