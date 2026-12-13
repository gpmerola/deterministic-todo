import 'dart:async';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/agent_proposal.dart';
import '../domain/task.dart';

/// «Da approvare» (build 385). Proposals arrive from the agent API in
/// Supabase; approving one applies it here, in SQLite, exactly as if the
/// user had made the change (normal outbox, normal sync), then records the
/// decision. Nothing is applied without a tap on «Approva».
///
/// Reads happen only when asked: once a little after start, on the pull
/// gesture and when Realtime announces a change. No polling.
abstract interface class AgentProposalRemote {
  /// Pending rows, oldest first. Null when the server has no proposals
  /// table yet (migration not applied): the feature then stays hidden.
  Future<List<Map<String, dynamic>>?> pending();

  /// Records the user's decision; returns the stored status.
  Future<String> decide(String id, String decision);

  void subscribe(void Function() onChange);
  Future<void> unsubscribe();
}

final class SupabaseAgentProposalRemote implements AgentProposalRemote {
  SupabaseAgentProposalRemote(this.client);
  final SupabaseClient client;
  RealtimeChannel? _channel;

  @override
  Future<List<Map<String, dynamic>>?> pending() async {
    if (client.auth.currentUser == null) return null;
    try {
      final rows = await client
          .from('agent_proposals')
          .select('id, agent_label, kind, task_id, fields, reason, created_at')
          .eq('status', 'pending')
          .order('created_at')
          .limit(200);
      return List<Map<String, dynamic>>.from(rows);
    } on PostgrestException catch (error) {
      if (const {'PGRST205', '42P01'}.contains(error.code)) return null;
      rethrow;
    }
  }

  @override
  Future<String> decide(String id, String decision) async =>
      await client.rpc<String>(
        'agent_proposal_decide_v1',
        params: {'p_id': id, 'p_decision': decision},
      );

  @override
  void subscribe(void Function() onChange) {
    final user = client.auth.currentUser;
    if (_channel != null || user == null) return;
    _channel = client.channel('agent-proposals-${user.id}')
      ..onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'agent_proposals',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: user.id,
        ),
        callback: (_) => onChange(),
      )
      ..subscribe();
  }

  @override
  Future<void> unsubscribe() async {
    final channel = _channel;
    _channel = null;
    if (channel != null) await client.removeChannel(channel);
  }
}

/// The proposal can no longer be applied as written (the task was deleted,
/// completed meanwhile, …). The message is for the user.
final class AgentProposalConflict implements Exception {
  const AgentProposalConflict(this.message);
  final String message;
  @override
  String toString() => message;
}

class AgentProposalsService extends ChangeNotifier {
  AgentProposalsService(this.repository, this.remote);

  final TaskRepository repository;
  final AgentProposalRemote remote;

  List<AgentProposal> get pending => _pending;
  List<AgentProposal> _pending = const [];

  /// False until the server answers with the proposals table.
  bool get available => _available;
  bool _available = false;

  /// Ids being approved or rejected right now: the buttons wait.
  final Set<String> busy = {};

  Timer? _debounce;
  bool _disposed = false;

  void start({Duration delay = const Duration(seconds: 4)}) {
    _debounce?.cancel();
    _debounce = Timer(delay, () {
      remote.subscribe(_schedule);
      unawaited(refresh().catchError((Object _) {}));
    });
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(refresh().catchError((Object _) {}));
    });
  }

  Future<void> refresh() async {
    final rows = await remote.pending();
    if (_disposed) return;
    _available = rows != null;
    _pending = [
      for (final row in rows ?? const <Map<String, dynamic>>[])
        ?AgentProposal.fromRow(row),
    ];
    notifyListeners();
  }

  /// Applies [proposal] to the local database, then records the decision.
  /// Applying is idempotent (a created task keeps the proposal's id), so a
  /// retry after a lost answer changes nothing twice.
  Future<void> approve(AgentProposal proposal) => _decide(proposal, () async {
    await apply(proposal);
    await remote.decide(proposal.id, 'approved');
  });

  Future<void> reject(AgentProposal proposal) =>
      _decide(proposal, () => remote.decide(proposal.id, 'rejected'));

  Future<void> _decide(
    AgentProposal proposal,
    Future<void> Function() work,
  ) async {
    if (!busy.add(proposal.id)) return;
    notifyListeners();
    try {
      await work();
      _pending = [
        for (final other in _pending)
          if (other.id != proposal.id) other,
      ];
    } finally {
      busy.remove(proposal.id);
      if (!_disposed) notifyListeners();
    }
  }

  Future<Task?> _task(String id) => (repository.db.select(
    repository.db.tasks,
  )..where((row) => row.id.equals(id))).getSingleOrNull();

  /// The task a proposal is about, for showing it (null for a new one or
  /// when it is not on this device).
  Future<Task?> taskOf(AgentProposal proposal) =>
      proposal.kind == AgentProposalKind.create
      ? Future.value()
      : _task(proposal.taskId);

  /// Name of a project for the card, or null when it is not here.
  Future<String?> projectName(String? id) async {
    if (id == null) return null;
    final row = await (repository.db.select(
      repository.db.projects,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    return row?.name;
  }

  Future<String?> _knownProject(String? id) async {
    if (id == null) return null;
    final row = await (repository.db.select(
      repository.db.projects,
    )..where((p) => p.id.equals(id) & p.isArchived.not())).getSingleOrNull();
    if (row == null) {
      throw const AgentProposalConflict('Il progetto proposto non esiste più');
    }
    return id;
  }

  Future<String?> _knownSection(String? id, String? projectId) async {
    if (id == null) return null;
    final row =
        await (repository.db.select(repository.db.projectSections)..where(
              (s) =>
                  s.id.equals(id) &
                  s.isArchived.not() &
                  s.projectId.equalsNullable(projectId),
            ))
            .getSingleOrNull();
    if (row == null) {
      throw const AgentProposalConflict(
        'La sezione proposta non esiste più in quel progetto',
      );
    }
    return id;
  }

  @visibleForTesting
  Future<void> apply(AgentProposal p) async {
    final task = await _task(p.taskId);
    if (p.kind == AgentProposalKind.create) {
      if (task != null) return; // Already approved, here or elsewhere.
      final project = await _knownProject(p.text('project_id'));
      await repository.create(
        p.text('title')!,
        withId: p.taskId,
        notes: p.text('notes'),
        showDate: p.text('show_date'),
        projectId: project,
        sectionId: await _knownSection(p.text('section_id'), project),
        priority: p.priority ?? 1,
        externalSource: agentSource(p.agentLabel),
        externalId: p.id,
      );
      return;
    }
    if (task == null) {
      throw const AgentProposalConflict(
        'L\'attività non è su questo dispositivo',
      );
    }
    final completed = task.status == TaskStatus.completed.name;
    final deleted = task.deletedAt != null;
    switch (p.kind) {
      case AgentProposalKind.create:
        break;
      case AgentProposalKind.update:
        if (deleted || completed) {
          throw const AgentProposalConflict(
            'L\'attività è stata completata o eliminata nel frattempo',
          );
        }
        if (task.recurrence != null && p.has('show_date')) {
          throw const AgentProposalConflict(
            'Il giorno di un\'attività ricorrente si cambia solo dall\'app',
          );
        }
        final moves = p.has('project_id') || p.has('section_id');
        final project = p.has('project_id')
            ? await _knownProject(p.text('project_id'))
            : task.projectId;
        await repository.updateDetails(
          task,
          title: p.text('title') ?? task.title,
          notes: p.has('notes') ? p.text('notes') : task.notes,
          showDate: p.has('show_date') ? p.text('show_date') : task.showDate,
          recurrence: task.recurrence,
          priority: p.priority,
          updateProject: moves,
          projectId: project,
          sectionId: moves
              ? await _knownSection(
                  p.has('section_id') ? p.text('section_id') : null,
                  project,
                )
              : task.sectionId,
        );
      case AgentProposalKind.complete:
        if (deleted) {
          throw const AgentProposalConflict('L\'attività è nel cestino');
        }
        if (!completed) await repository.setCompleted(task, true);
      case AgentProposalKind.reopen:
        if (deleted) {
          throw const AgentProposalConflict('L\'attività è nel cestino');
        }
        if (completed) await repository.undoCompletion(task);
      case AgentProposalKind.delete:
        if (!deleted) await repository.softDelete(task);
      case AgentProposalKind.restore:
        if (deleted) await repository.restore(task);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    unawaited(remote.unsubscribe());
    super.dispose();
  }
}
