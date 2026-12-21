import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/services/ai_settings.dart';
import 'package:deterministic_todo/services/reorganization.dart';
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
      (task: task, title: null, priority: null, project: project),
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
    await tap('Bozza');
    await tap('Anteprima (1)');
    expect(calls, isEmpty);
    await tap('Invia a DeepSeek');
    expect(calls.single.url.host, 'api.deepseek.com');
    final messages = (jsonDecode(calls.single.body) as Map)['messages'] as List;
    final message = (messages.last as Map)['content'] as String;
    expect(jsonDecode(message), {
      'tasks': [
        {'id': 0, 'title': 'Bozza', 'priority': 1},
      ],
      'projects': [],
    });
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
