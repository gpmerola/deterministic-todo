import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/expected_server_migrations.g.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/agent_proposal.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/services/agent_proposals.dart';
import 'package:deterministic_todo/ui/agent_proposals_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

// Synthetic proposals only: no Supabase, no real agent, no real content.
final class _FakeRemote implements AgentProposalRemote {
  List<Map<String, dynamic>>? rows = [];
  final decisions = <String, String>{};
  var failDecide = false;

  @override
  Future<List<Map<String, dynamic>>?> pending() async => rows == null
      ? null
      : [
          for (final row in rows!)
            if (!decisions.containsKey(row['id'])) row,
        ];

  @override
  Future<String> decide(String id, String decision) async {
    if (failDecide) throw Exception('offline');
    return decisions.putIfAbsent(id, () => decision);
  }

  @override
  void subscribe(void Function() onChange) {}

  @override
  Future<void> unsubscribe() async {}
}

Map<String, dynamic> _row(
  String id,
  String kind,
  String taskId, [
  Map<String, Object?> fields = const {},
  String? reason,
]) => {
  'id': id,
  'agent_label': 'Claude',
  'kind': kind,
  'task_id': taskId,
  'fields': fields,
  'reason': reason,
  'created_at': '2026-12-13T20:00:00Z',
};

const _newTask = '00000000-0000-4000-8000-0000000000e1';

void main() {
  test('the feature is archived: off unless a build asks for it', () {
    expect(agentProposalsEnabled, isFalse);
    expect(
      expectedServerMigrations.keys.where((n) => n.contains('agent_proposals')),
      isEmpty,
    );
  });

  setUpAll(() => initializeDateFormatting('it'));

  test('agent origin is read only from the agent: prefix', () {
    expect(agentOriginLabel('agent:Claude'), 'Claude');
    expect(agentOriginLabel('todoist'), isNull);
    expect(agentOriginLabel(null), isNull);
    expect(agentOriginLabel('agent:'), isNull);
    expect(agentSource('Dot'), 'agent:Dot');
  });

  test('rows this version does not understand are never shown', () {
    expect(AgentProposal.fromRow(_row('p', 'task.drop', 't')), isNull);
    expect(
      AgentProposal.fromRow(_row('p', 'task.update', 't', {'user_id': 'x'})),
      isNull,
    );
    expect(AgentProposal.fromRow(_row('p', 'task.create', 't')), isNull);
    expect(
      AgentProposal.fromRow(
        _row('p', 'task.create', 't', {'title': 'x', 'priority': 9}),
      ),
      isNull,
    );
    final ok = AgentProposal.fromRow(
      _row('p', 'task.create', 't', {'title': 'x'}, '  why  '),
    )!;
    expect(ok.reason, 'why');
    expect(ok.kind, AgentProposalKind.create);
  });

  group('service', () {
    late AppDatabase db;
    late TaskRepository repository;
    late _FakeRemote remote;
    late AgentProposalsService service;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repository = TaskRepository(db, deviceId: 'synthetic');
      remote = _FakeRemote();
      service = AgentProposalsService(repository, remote);
    });
    tearDown(() async {
      service.dispose();
      await db.close();
    });

    Future<Task?> task(String id) =>
        (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingleOrNull();

    test('nothing changes until approval; approval marks the origin', () async {
      remote.rows = [
        _row('p1', 'task.create', _newTask, {
          'title': 'Synthetic call back',
          'show_date': '2099-03-01',
          'priority': 4,
        }, 'From a synthetic email'),
      ];
      await service.refresh();
      expect(service.available, isTrue);
      expect(service.pending.single.reason, 'From a synthetic email');
      expect(await task(_newTask), isNull, reason: 'a proposal writes nothing');

      await service.approve(service.pending.single);
      final created = (await task(_newTask))!;
      expect(created.title, 'Synthetic call back');
      expect(created.showDate, '2099-03-01');
      expect(created.priority, 4);
      expect(created.externalSource, 'agent:Claude');
      expect(created.externalId, 'p1');
      expect(
        created.deviceId,
        'synthetic',
        reason: 'applied as the user change',
      );
      expect(remote.decisions, {'p1': 'approved'});
      expect(service.pending, isEmpty);
      // The creation travels with its origin through the normal outbox.
      final outbox = await db.select(db.outboxEntries).get();
      final snapshot =
          (jsonDecode(outbox.single.payload) as Map)['snapshot'] as Map;
      expect(snapshot['externalSource'], 'agent:Claude');

      // Approving again (lost answer, second device) never duplicates.
      await service.apply(AgentProposal.fromRow(remote.rows!.single)!);
      expect(await db.select(db.tasks).get(), hasLength(1));
    });

    test('rejection changes nothing locally', () async {
      final id = await repository.create('Synthetic own task');
      remote.rows = [_row('p2', 'task.complete', id)];
      await service.refresh();
      await service.reject(service.pending.single);
      expect((await task(id))!.status, isNot(TaskStatus.completed.name));
      expect(remote.decisions, {'p2': 'rejected'});
      expect(service.pending, isEmpty);
    });

    test(
      'approved edits apply to the user\'s task without marking it',
      () async {
        final id = await repository.create(
          'Synthetic own task',
          showDate: '2099-01-01',
        );
        remote.rows = [
          _row('p3', 'task.update', id, {
            'show_date': '2099-01-05',
            'title': 'Synthetic renamed',
          }),
          _row('p4', 'task.complete', id),
        ];
        await service.refresh();
        await service.approve(service.pending.first);
        var row = (await task(id))!;
        expect(row.showDate, '2099-01-05');
        expect(row.title, 'Synthetic renamed');
        expect(row.externalSource, isNull, reason: 'still the user own task');
        await service.approve(service.pending.single);
        row = (await task(id))!;
        expect(row.status, TaskStatus.completed.name);
      },
    );

    test('a proposal that no longer fits is refused and stays', () async {
      final id = await repository.create('Synthetic own task');
      final current = (await task(id))!;
      await repository.softDelete(current);
      remote.rows = [
        _row('p5', 'task.update', id, {'title': 'x'}),
        _row('p6', 'task.complete', '00000000-0000-4000-8000-0000000000ff'),
      ];
      await service.refresh();
      for (final proposal in List.of(service.pending)) {
        await expectLater(
          service.approve(proposal),
          throwsA(isA<AgentProposalConflict>()),
        );
      }
      expect(service.pending, hasLength(2));
      expect(remote.decisions, isEmpty);
    });

    test('a decision that cannot be recorded stays pending', () async {
      remote.rows = [
        _row('p7', 'task.create', _newTask, {'title': 'Synthetic'}),
      ];
      await service.refresh();
      remote.failDecide = true;
      await expectLater(
        service.approve(service.pending.single),
        throwsA(isA<Exception>()),
      );
      expect(service.pending, hasLength(1));
      remote.failDecide = false;
      await service.approve(service.pending.single);
      expect(await db.select(db.tasks).get(), hasLength(1));
      expect(service.pending, isEmpty);
    });

    test('without the server table the feature stays hidden', () async {
      remote.rows = null;
      await service.refresh();
      expect(service.available, isFalse);
      expect(service.pending, isEmpty);
    });

    testWidgets('banner, card with who and why, approve with one tap', (
      tester,
    ) async {
      remote.rows = [
        _row('p8', 'task.create', _newTask, {
          'title': 'Synthetic proposal',
          'show_date': '2099-03-01',
        }, 'Synthetic reason'),
      ];
      await tester.runAsync(service.refresh);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AgentProposalsBanner(service: service)),
        ),
      );
      expect(find.text('1 proposta da approvare'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('agent-proposals-banner')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic proposal'), findsOneWidget);
      expect(find.text('Nuova attività'), findsOneWidget);
      expect(find.text('Claude'), findsOneWidget);
      expect(find.text('«Synthetic reason»'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('agent-approve-p8')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.text('Nessuna proposta in attesa'), findsOneWidget);
      expect(
        (await tester.runAsync(() => task(_newTask)))!.externalSource,
        'agent:Claude',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a task from an assistant says so in the list', (tester) async {
      late Task created;
      await tester.runAsync(() async {
        final id = await repository.create(
          'Synthetic from agent',
          externalSource: agentSource('Claude'),
          externalId: 'p9',
        );
        final mine = await repository.create('Synthetic mine');
        created = (await task(id))!;
        expect((await task(mine))!.externalSource, isNull);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TaskTile(task: created, repository: repository),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(ValueKey('task-agent-${created.id}')), findsOneWidget);
      expect(find.text('da Claude'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
