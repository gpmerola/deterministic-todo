import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/sync_service.dart';
import 'package:deterministic_todo/data/sync/task_sync_writer.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_server.dart';

/// Random sequences with fixed seeds (build 400). A failure prints its seed
/// and the steps, so it can be replayed and turned into a regression.
/// `GENERATIVE_SEEDS=500 flutter test test/generative_sync_test.dart` widens
/// the search.
final _seeds =
    int.tryParse(Platform.environment['GENERATIVE_SEEDS'] ?? '') ?? 25;

const _rules = [
  'calendar:day:1',
  'calendar:week:1',
  'calendar:week:2',
  'calendar:month:1',
  'calendar:monthLastWeekday:1',
  'afterCompletion:day:1',
  'afterCompletion:day:3',
];

class _Device {
  _Device(this.name, this.db, this.client)
    : repo = TaskRepository(db, deviceId: name),
      sync = SyncService(db, client);

  static Future<_Device> open(String name, SyntheticSyncServer server) async =>
      _Device(
        name,
        AppDatabase.forTesting(NativeDatabase.memory()),
        await server.client(),
      );

  final String name;
  final AppDatabase db;
  final SupabaseClient client;
  final TaskRepository repo;
  final SyncService sync;

  /// By creation, never by id: ids are random, a seed must repeat itself.
  Future<List<Task>> rows() =>
      (db.select(db.tasks)..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.title),
            (t) => OrderingTerm.asc(t.occurrenceKey),
          ]))
          .get();

  Future<void> close() async {
    await sync.dispose();
    await client.dispose();
    await db.close();
  }
}

bool _open(Task t) => t.deletedAt == null && t.status != 'completed';
bool _done(Task t) => t.deletedAt == null && t.status == 'completed';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  late DateTime now;
  setUp(() {
    now = DateTime(2026, 1, 29, 10);
    AppClock.source = () => now = now.add(const Duration(milliseconds: 1));
  });
  tearDown(AppClock.reset);

  T pick<T>(Random random, List<T> from) => from[random.nextInt(from.length)];
  String day(Random random, int back, int forward) =>
      '${CivilDate.fromDateTime(now).addDays(random.nextInt(back + forward + 1) - back)}';

  /// One random user action; returns its name for the failure report.
  Future<String> act(
    Random random,
    TaskRepository repo,
    List<Task> all, {
    Set<String?>? ended,
  }) async {
    final open = [...all.where(_open)];
    final done = [...all.where(_done)];
    final trashed = [...all.where((t) => t.deletedAt != null)];
    final roll = random.nextInt(100);
    if (roll < 15 || all.isEmpty) {
      final rule = random.nextBool() ? pick(random, _rules) : null;
      await repo.create(
        'n${random.nextInt(1000)}',
        showDate: day(random, 0, 5),
        recurrence: rule,
      );
      return 'create $rule';
    }
    if (roll < 50 && open.isNotEmpty) {
      final task = pick(random, open);
      final next = await repo.setCompleted(task, true);
      return 'complete ${task.showDate} ${task.recurrence} -> $next';
    }
    if (roll < 62 && done.isNotEmpty) {
      done.sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
      await repo.undoCompletion(done.first);
      return 'undo ${done.first.showDate} ${done.first.recurrence}';
    }
    if (roll < 85 && open.isNotEmpty) {
      final task = pick(random, open);
      final date = day(random, 9, 9);
      final rule = task.recurrence == null || random.nextInt(4) > 0
          ? task.recurrence
          : pick(random, _rules);
      await repo.updateDetails(
        task,
        title: 'e${random.nextInt(1000)}',
        showDate: date,
        recurrence: rule,
      );
      return 'edit ${task.showDate} ${task.recurrence} -> $date $rule';
    }
    if (roll < 90 && open.isNotEmpty) {
      final task = pick(random, open);
      ended?.add(task.seriesId);
      await repo.softDelete(task);
      return 'trash';
    }
    if (roll < 94 && trashed.isNotEmpty) {
      try {
        await repo.restore(pick(random, trashed));
        return 'restore';
      } on FormatException {
        return 'restore refused';
      }
    }
    now = now.add(Duration(hours: 24 * (1 + random.nextInt(4))));
    await repo.maintainDailyTasks('${CivilDate.fromDateTime(now)}').first;
    return 'days pass';
  }

  test('one device: completing a series always leaves a next date', () async {
    for (var seed = 0; seed < _seeds; seed++) {
      now = DateTime(2026, 1, 29, 10);
      final random = Random(seed);
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repo = TaskRepository(db, deviceId: 'phone');
      final steps = <String>[];
      for (var step = 0; step < 60; step++) {
        final before = await db.select(db.tasks).get();
        steps.add(await act(random, repo, before));
        final after = await db.select(db.tasks).get();
        final reason = 'seed $seed: ${steps.join(' | ')}';
        final keys = [
          for (final t in after)
            if (t.seriesId != null && t.occurrenceKey != null)
              '${t.seriesId}/${t.occurrenceKey}',
        ];
        expect(keys.toSet().length, keys.length, reason: reason);
        final completed = [
          for (final t in after)
            if (_done(t) && before.any((old) => old.id == t.id && _open(old)))
              t,
        ];
        for (final t in completed) {
          if (t.recurrence == null) continue;
          expect(
            after.where((o) => o.seriesId == t.seriesId && _open(o)),
            isNotEmpty,
            reason: reason,
          );
        }
        expect(await repo.interruptedSeries(), isEmpty, reason: reason);
      }
      await db.close();
    }
  });

  test(
    'two devices converge through failures and lost replies',
    () async {
      var conflicts = 0;
      var compared = 0;
      var interrupted = 0;
      final closing = <Future<void>>[];
      for (var seed = 0; seed < _seeds; seed++) {
        now = DateTime(2026, 1, 29, 10);
        final random = Random(1000 + seed);
        final ended = <String?>{};
        final server = SyntheticSyncServer()
          ..overview = true
          ..contentFingerprints = true
          ..preferences = true;
        final devices = [
          await _Device.open('phone', server),
          await _Device.open('web', server),
        ];
        final steps = <String>[];
        for (var step = 0; step < 50; step++) {
          final device = pick(random, devices);
          if (random.nextInt(4) > 0) {
            final done = await act(
              random,
              device.repo,
              await device.rows(),
              ended: ended,
            );
            steps.add('${device.name}: $done');
            continue;
          }
          final trouble = random.nextInt(4);
          var writes = 0;
          if (trouble == 0) {
            server.beforeWrite = (_, _) async {
              if (++writes > 1) throw const SocketException('synthetic');
            };
          } else if (trouble == 1) {
            final rows = await device.rows();
            if (rows.isNotEmpty) server.loseResponse.add(pick(random, rows).id);
          }
          await device.sync.sync();
          server.beforeWrite = null;
          server.loseResponse.clear();
          steps.add('${device.name}: sync($trouble)');
        }
        for (var round = 0; round < 3; round++) {
          for (final device in devices) {
            await device.sync.sync();
          }
        }

        final reason = 'seed $seed: ${steps.join(' | ')}';
        final shared = server.tables['tasks']!;
        final keys = [
          for (final row in shared.values)
            if (row['series_id'] != null && row['occurrence_key'] != null)
              '${row['series_id']}/${row['occurrence_key']}',
        ];
        expect(keys.toSet().length, keys.length, reason: reason);
        for (final device in devices) {
          // Only edits that need the user's choice may wait; everything else
          // was sent, and every other row is the shared one.
          final waiting = await device.db.select(device.db.outboxEntries).get();
          expect(
            waiting.map((entry) => entry.lastError).toSet().difference({
              'intent_conflict',
            }),
            isEmpty,
            reason: '${device.name} $reason',
          );
          final undecided = {for (final entry in waiting) entry.entityId};
          conflicts += undecided.length;
          final local = {for (final t in await device.rows()) t.id: t};
          // An occurrence held here by an undecided row cannot come in: the
          // table allows one row for each, and the choice is the user's.
          final held = {
            for (final id in undecided)
              if (local[id]?.occurrenceKey case final key?)
                '${local[id]!.seriesId}/$key',
          };
          final outside = {
            for (final row in shared.values)
              if (!local.containsKey(row['id']) &&
                  held.contains('${row['series_id']}/${row['occurrence_key']}'))
                row['id'],
          };
          expect(
            local.keys.toSet().difference(undecided),
            shared.keys.toSet().difference(undecided).difference(outside),
            reason: '${device.name} $reason',
          );
          // Whatever the two did to it, a series nobody trashed either goes
          // on or is listed in Salute dati: never lost in silence.
          final listed = {
            for (final item in await device.repo.interruptedSeries())
              item.seriesId,
          };
          interrupted += listed.length;
          final waitingSeries = {
            for (final id in undecided) local[id]?.seriesId,
          };
          for (final id in {for (final t in local.values) t.seriesId}) {
            if (id == null || ended.contains(id)) continue;
            if (waitingSeries.contains(id)) continue;
            expect(
              listed.contains(id) ||
                  local.values.any((t) => t.seriesId == id && _open(t)),
              isTrue,
              reason: '${device.name} series $id $reason',
            );
          }
          for (final MapEntry(:key, :value) in local.entries) {
            if (undecided.contains(key)) continue;
            compared++;
            expect(
              jsonEncode(taskFromRemote(shared[key]!).toJson()),
              jsonEncode(
                value
                    .copyWith(userId: Value(shared[key]!['user_id'] as String?))
                    .toJson(),
              ),
              reason: '${device.name} $reason',
            );
          }
          final highest = local.values.fold(
            0,
            (m, t) => max(m, t.logicalVersion),
          );
          expect(
            await device.db.observedLamport(),
            greaterThanOrEqualTo(undecided.isEmpty ? highest : 0),
            reason: '${device.name} $reason',
          );
        }
        // Leaving the live channel of an unreachable host takes seconds.
        closing.addAll([for (final device in devices) device.close()]);
      }
      await Future.wait(closing);
      // Only tangled undos may end up there, not ordinary use.
      expect(interrupted, lessThanOrEqualTo(_seeds ~/ 10));
      // The run must have compared real work, not a pile of conflicts.
      expect(compared, greaterThan(conflicts * 5));
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
