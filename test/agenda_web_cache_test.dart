import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/agenda_web_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Build 368: the web reads the copy's events again only when they changed.
void main() {
  test('past 200 queued edits, the newest stay visible in order', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final all = [
      for (var i = 0; i < 250; i++)
        {
          'id': 'request-${i.toString().padLeft(3, '0')}',
          'kind': 'delete',
          'instance_key': 'synthetic-$i',
          'status': 'failed',
          'payload': <String, Object?>{},
          'created_at': DateTime.utc(
            2026,
            12,
            1,
          ).add(Duration(minutes: i)).toIso8601String(),
        },
    ];
    final client = SupabaseClient(
      'https://synthetic.invalid',
      'synthetic-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final query = request.url.queryParameters;
        Object body = [
          {'calendars': <Object?>[], 'updated_at': '2026-12-21T10:00:00Z'},
        ];
        if (request.url.pathSegments.last == 'agenda_requests') {
          final rows = query['order']!.startsWith('created_at.desc')
              ? all.reversed
              : all;
          body = rows.take(int.parse(query['limit']!)).toList();
        }
        return http.Response(
          jsonEncode(body),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': 'synthetic-token',
        'refresh_token': 'synthetic-refresh',
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': {
          'id': '00000000-0000-4000-8000-000000000001',
          'app_metadata': <String, Object?>{},
          'user_metadata': <String, Object?>{},
          'aud': 'authenticated',
          'created_at': '2026-09-11T00:00:00Z',
        },
      }),
    );
    final service = WebAgendaService(db, client);
    expect(await service.access(), AgendaAccess.granted);
    final ids = [for (final item in service.failedRequests) item.id];
    expect(ids, hasLength(200));
    expect(ids.first, 'request-050');
    expect(ids.last, 'request-249');
    await client.dispose();
    await db.close();
  });

  test(
    'search reaches exact matches beyond 400 candidates with equal dates',
    () async {
      final cursors = <String?>[];
      final result = await searchMirroredEvents('casa', const [], (
        after,
        limit,
      ) async {
        cursors.add(after);
        expect(limit, 400);
        return List.generate(
          after == null ? limit : 1,
          (i) => {
            'instance_key': after == null
                ? 'id-${i.toString().padLeft(3, '0')}'
                : 'id-400',
            'title': after == null ? 'cosa' : 'Casa',
            'starts_at': '2027-01-01T11:00:00Z',
            'ends_at': '2027-01-01T12:00:00Z',
          },
        );
      });
      expect(cursors, [null, 'id-399']);
      expect(result.single.instanceId, 'id-400');
    },
  );

  final week = (DateTime.utc(2026, 12, 7), DateTime.utc(2026, 12, 14));
  final next = (DateTime.utc(2026, 12, 14), DateTime.utc(2026, 12, 21));

  test('same digest: no new read; new digest: read again', () async {
    final cache = MirroredEventCache<String>();
    var version = 'a';
    Future<List<String>> load() async => ['event $version'];

    expect(await cache.read('d1', week, load), ['event a']);
    version = 'b';
    // Phone resent the same events, or only calendars/flags changed.
    expect(await cache.read('d1', week, load), ['event a']);
    expect(cache.reads, 1);
    // Another range is read once.
    expect(await cache.read('d1', next, load), ['event b']);
    expect(cache.reads, 2);
    // Events changed (delta or whole copy): everything is read again.
    expect(await cache.read('d2', week, load), ['event b']);
    expect(cache.reads, 3);
  });

  test('a copy from an older phone, without digest, is always read', () async {
    final cache = MirroredEventCache<String>();
    Future<List<String>> load() async => ['x'];
    await cache.read(null, week, load);
    await cache.read(null, week, load);
    expect(cache.reads, 2);
  });

  test('at most a few ranges are kept', () async {
    final cache = MirroredEventCache<int>();
    for (var i = 0; i <= MirroredEventCache.maxRanges; i++) {
      final day = DateTime.utc(2026, 12, 1 + i);
      await cache.read('d', (day, day), () async => [i]);
    }
    final first = DateTime.utc(2026, 12, 1);
    await cache.read('d', (first, first), () async => [-1]);
    expect(cache.reads, MirroredEventCache.maxRanges + 2, reason: 'evicted');
  });
}
