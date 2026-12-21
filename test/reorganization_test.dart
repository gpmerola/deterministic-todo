import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local_settings.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/ai_settings.dart';
import 'package:deterministic_todo/services/reorganization.dart';
import 'package:deterministic_todo/services/reorganization_cost.dart';
import 'package:deterministic_todo/ui/reorganization_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late TaskRepository repo;
  late Task task;
  late Project project;
  late AiClient client;
  late List<http.Request> calls;
  late String reply;
  setUp(() async {
    AppClock.source = () => DateTime(2027, 3, 1, 12);
    addTearDown(AppClock.reset);
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = TaskRepository(db, deviceId: 'test');
    await repo.create('Bozza', notes: 'private-note', showDate: '2027-04-01');
    await repo.createProject('Test project');
    task = await db.select(db.tasks).getSingle();
    project = await repo.activeProjects().getSingle();
    calls = [];
    reply = '{"items":[{"id":0,"title":"Titolo nuovo","priority":4}]}';
    client = AiClient(
      AiSettings(),
      client: MockClient((request) async {
        calls.add(request);
        return http.Response(
          jsonEncode({
            'usage': {
              'prompt_tokens': 10000,
              'prompt_cache_hit_tokens': 1000,
              'completion_tokens': 2000,
            },
            'choices': [
              {
                'message': {'content': reply},
              },
            ],
          }),
          200,
        );
      }),
    );
    await client.settings.save(AiProvider.deepseek, 'synthetic');
  });
  tearDown(() => db.close());

  test(
    'three civil months include day one and projects, exclude end and waiting',
    () async {
      const start = CivilDate(2027, 3, 1);
      await repo.create('First', showDate: '2027-03-01');
      await repo.create('Last', showDate: '2027-05-31', projectId: project.id);
      await repo.create('Outside', showDate: '2027-06-01');
      await repo.create(
        'Waiting',
        showDate: '2027-04-02',
        status: TaskStatus.waiting,
      );
      await repo.create('Inbox');
      await repo.create('Later project', projectId: project.id);
      expect((await repo.reviewWindow(start)).map((t) => t.title), [
        'Inbox',
        'First',
        'Bozza',
        'Last',
      ]);
      expect(
        Reorganization(
          [task],
          [],
          start: const CivilDate(2027, 11, 30),
        ).last.toString(),
        '2028-02-28',
      );
    },
  );

  test(
    'dates only within horizon, never on series, field approval preserves priority',
    () async {
      for (final date in ['2027-02-28', '2027-06-01', '2027-04-31']) {
        reply = '{"items":[{"id":0,"date":"$date"}]}';
        await expectLater(
          Reorganization([task], []).suggest(client),
          throwsFormatException,
        );
      }
      reply =
          '{"items":[{"id":0,"date":"2027-05-31","priority":4,"why":"Giornata libera"}]}';
      await repo.create(
        'Daily',
        showDate: '2027-03-05',
        recurrence: everyDayRecurrence,
      );
      final daily = (await db.select(db.tasks).get()).firstWhere(
        (t) => t.title == 'Daily',
      );
      await expectLater(
        Reorganization([daily], []).suggest(client),
        throwsFormatException,
      );
      final batch = Reorganization([task], []);
      final edit = (await batch.suggest(client)).single;
      expect(batch.reasons[task.id], 'Giornata libera');
      await repo.applyReviewedEdits([
        (
          task: task,
          date: edit.date,
          title: null,
          priority: null,
          project: null,
        ),
      ]);
      final row = (await db.select(db.tasks).get()).firstWhere(
        (t) => t.id == task.id,
      );
      expect(row.showDate, '2027-05-31');
      expect(row.priority, 1);
      expect(row.notes, task.notes);
    },
  );

  test('Flash UTC pricing includes cache and weekend', () {
    expect(
      flashCost(DateTime.utc(2026, 12, 21, 1), 10000, 2000),
      closeTo(0.0054, 1e-10),
    );
    expect(
      flashCost(DateTime.utc(2026, 12, 21, 4), 10000, 2000),
      closeTo(0.0027, 1e-10),
    );
    expect(
      flashCost(DateTime.utc(2026, 12, 20, 6), 10000, 2000, cached: 1000),
      closeTo(0.002553, 1e-10),
    );
  });

  test(
    'one call for 120 tasks, usage replaces forecast even on invalid content',
    () async {
      final local = LocalSettings(db);
      final costs = ReorganizationCosts(local);
      final batch = Reorganization(
        List.generate(120, (i) => task.copyWith(id: 'row$i')),
        [],
        costs: costs,
      );
      expect(batch.meter.estimate(), greaterThan(0));
      reply = 'bad';
      await expectLater(batch.suggest(client), throwsFormatException);
      expect(calls.length, 1);
      final row = (await costs.watch().first).single;
      expect(row['measured'], true);
      expect(row['count'], 120);
      expect(row['input'], 10000);
      expect(row['cached'], 1000);
      expect(
        row['usd'],
        closeTo(flashCost(AppClock.nowUtc(), 10000, 2000, cached: 1000), 1e-10),
      );
      expect(
        await local.read(ReorganizationCosts.key),
        isNot(contains('Bozza')),
      );
    },
  );

  test('unreported usage retains an estimate and history is bounded', () async {
    final costs = ReorganizationCosts(LocalSettings(db));
    final meter = ReorganizationMeter(2, 'example', costs);
    await meter.start();
    await meter.finish({});
    expect((await costs.watch().first).single['measured'], false);
    for (var i = 1; i <= 100; i++) {
      await costs.record(
        AppClock.nowUtc().add(Duration(seconds: i)),
        i,
        10,
        20,
      );
    }
    expect(await costs.watch().first, hasLength(100));
  });

  test('no other provider or extra fields can be used', () async {
    final batch = Reorganization([task], []);
    await client.settings.save(AiProvider.anthropic, 'synthetic');
    await expectLater(batch.suggest(client), throwsA(isA<AiException>()));
    expect(calls, isEmpty);
    await client.settings.save(AiProvider.deepseek, 'synthetic');
    for (final invalid in [
      '{"id":0,"date":"tomorrow"}',
      '{"id":0,"project":0}',
      '{"id":0,"priority":5}',
      '{"id":1}',
      '{"id":0},{"id":0}',
      '{"id":0,"title":""}',
    ]) {
      reply = '{"items":[$invalid]}';
      await expectLater(batch.suggest(client), throwsFormatException);
    }
    expect(await db.select(db.tasks).getSingle(), task);
  });

  test('a stale decision rejects every field and project choice', () async {
    reply = '{"items":[{"id":0,"project":0,"priority":3}]}';
    final changes = await Reorganization([task], [project]).suggest(client);
    expect(changes.single.project, project);
    await repo.updateDetails(task, title: 'Manual');
    await expectLater(repo.applyReviewedEdits(changes), throwsStateError);
    final current = await db.select(db.tasks).getSingle();
    expect(current.projectId, isNull);
    expect(current.title, 'Manual');
    expect(current.priority, 1);
  });

  test('project alone keeps title, date, notes and priority', () async {
    await repo.applyReviewedEdits([
      (task: task, date: null, title: null, priority: null, project: project),
    ]);
    final current = await db.select(db.tasks).getSingle();
    expect(current.projectId, project.id);
    expect(current.notes, task.notes);
    expect(current.showDate, task.showDate);
    expect(current.priority, task.priority);
    expect(current.title, task.title);
  });

  testWidgets('preview then independent opt-in for title only', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReorganizationButton(
            repository: repo,
            tasks: [task],
            client: client,
          ),
        ),
      ),
    );
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('Riorganizzazione suggerita');
    await tap('Seleziona il trimestre');
    await tap('Anteprima (1)');
    expect(calls, isEmpty);
    await tap('Invia a DeepSeek');
    expect(calls.single.url.host, 'api.deepseek.com');
    final messages = (jsonDecode(calls.single.body) as Map)['messages'] as List;
    final message = (messages.last as Map)['content'] as String;
    final sent = jsonDecode(message) as Map;
    expect(sent['tasks'], [
      {
        'id': 0,
        'title': 'Bozza',
        'priority': 1,
        'date': task.showDate,
        'fixed': false,
        'assigned': false,
      },
    ]);
    expect(sent['projects'], isEmpty);
    expect(message, isNot(contains('private-note')));
    expect(find.text('Applica modifiche (0)'), findsOneWidget);
    await tap('Titolo');
    await tester.runAsync(() async {
      await tester.tap(find.text('Applica modifiche (1)'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    final current = (await tester.runAsync(
      () => db.select(db.tasks).getSingle(),
    ))!;
    expect(current.title, 'Titolo nuovo');
    expect(current.priority, 1);
    expect(current.notes, task.notes);
    expect(current.showDate, task.showDate);
  });
}
