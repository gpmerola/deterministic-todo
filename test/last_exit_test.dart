import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/services/last_exit.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/health_details.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  setUp(LastExitMonitor.reset);
  tearDown(LastExitMonitor.reset);

  test('parses reason, time and status; rejects incomplete records', () {
    final exit = LastExit.fromMap({
      'reason': 'anr',
      'timestamp': 1796500000000,
      'status': 0,
    })!;
    expect(exit.reason, 'anr');
    expect(
      exit.at,
      DateTime.fromMillisecondsSinceEpoch(1796500000000, isUtc: true),
    );
    expect(exit.abnormal, isTrue);
    expect(exit.label, 'App bloccata (non rispondeva)');
    expect(LastExit.fromMap(null), isNull);
    expect(LastExit.fromMap({'reason': 'crash'}), isNull);
    expect(LastExit.fromMap({'reason': 4, 'timestamp': 1}), isNull);
    expect(LastExit.fromMap({'reason': 'crash', 'timestamp': 0}), isNull);
    expect(
      LastExit.fromMap({'reason': 'user_requested', 'timestamp': 5})!.abnormal,
      isFalse,
    );
    expect(
      LastExit.fromMap({'reason': 'future_reason', 'timestamp': 5})!.label,
      'Chiusa dal sistema',
    );
  });

  test('each exit is logged once across restarts and read once', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final events = <Map<String, Object?>>[];
    var reads = 0;
    Future<Map<Object?, Object?>?> read() async {
      reads++;
      return {'reason': 'crash', 'timestamp': 1796500000000, 'status': 1};
    }

    Future<void> log(
      String name, {
      String level = 'info',
      Map<String, Object?> fields = const {},
    }) async => events.add({'event': name, 'level': level, ...fields});

    await LastExitMonitor.record(db, read: read, log: log);
    await LastExitMonitor.record(db, read: read, log: log);
    expect(reads, 1, reason: 'one platform call per process');
    expect(events.single, {
      'event': 'last_exit',
      'level': 'warning',
      'exit_reason': 'crash',
      'exit_at': '2026-12-05T19:46:40.000Z',
      'exit_status': 1,
    });
    expect(LastExitMonitor.latest.value?.reason, 'crash');

    // New process, same Android record: shown again, not logged again.
    LastExitMonitor.reset();
    await LastExitMonitor.record(db, read: read, log: log);
    expect(reads, 2);
    expect(events, hasLength(1));
    expect(LastExitMonitor.latest.value?.reason, 'crash');
  });

  test('no record and a failing channel are silent', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await LastExitMonitor.record(db, read: () async => null);
    expect(LastExitMonitor.latest.value, isNull);
    LastExitMonitor.reset();
    await LastExitMonitor.record(db, read: () async => throw StateError('x'));
    expect(LastExitMonitor.latest.value, isNull);
  });

  testWidgets('Salute dati shows the last exit only when known', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'test-device');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DataHealthView(repository: repository)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await openHealthDetails(tester);
    const key = ValueKey('health-last-exit');
    expect(find.byKey(key, skipOffstage: false), findsNothing);
    LastExitMonitor.latest.value = LastExit(
      reason: 'low_memory',
      at: DateTime.utc(2026, 12, 4, 10, 26),
    );
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(key), 200);
    expect(
      find.textContaining('Chiusa da Android per poca memoria'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });
}
