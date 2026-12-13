import 'package:flutter/material.dart';

import '../data/local/database.dart';
import '../domain/agent_proposal.dart';
import '../domain/task.dart';
import '../services/agent_proposals.dart';
import 'display_dates.dart';

/// «Da approvare» (build 385): what external assistants propose, one card
/// each, with who proposed it and why. Nothing changes until «Approva».

/// The mark of a task that came from an assistant: everywhere it is shown,
/// so it never looks like something the user wrote.
class AgentOriginBadge extends StatelessWidget {
  const AgentOriginBadge(this.label, {this.prefix = 'da ', super.key});
  final String label;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Proposta da $label',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.tertiaryContainer,
          borderRadius: const BorderRadius.all(Radius.circular(6)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.smart_toy_outlined,
                size: 12,
                color: colors.onTertiaryContainer,
              ),
              const SizedBox(width: 3),
              Text(
                '$prefix$label',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onTertiaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A single line above Today's tasks, only while something waits.
class AgentProposalsBanner extends StatelessWidget {
  const AgentProposalsBanner({required this.service, super.key});
  final AgentProposalsService service;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) {
      final count = service.pending.length;
      if (count == 0) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        child: Material(
          color: colors.tertiaryContainer,
          borderRadius: const BorderRadius.all(Radius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            key: const ValueKey('agent-proposals-banner'),
            dense: true,
            textColor: colors.onTertiaryContainer,
            iconColor: colors.onTertiaryContainer,
            leading: const Icon(Icons.smart_toy_outlined),
            title: Text(
              count == 1
                  ? '1 proposta da approvare'
                  : '$count proposte da approvare',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showAgentProposals(context, service),
          ),
        ),
      );
    },
  );
}

Future<void> showAgentProposals(
  BuildContext context,
  AgentProposalsService service,
) {
  final refreshed = service.refresh().catchError((Object _) {});
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => AgentProposalsView(service: service, loading: refreshed),
  );
}

class AgentProposalsView extends StatelessWidget {
  const AgentProposalsView({required this.service, this.loading, super.key});
  final AgentProposalsService service;
  final Future<void>? loading;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: service,
    builder: (context, _) {
      final pending = service.pending;
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text('Da approvare', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Proposte degli assistenti esterni. Nulla cambia finché non '
              'approvi; ciò che approvi resta segnato con il nome di chi '
              "l'ha proposto.",
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (pending.isEmpty)
              FutureBuilder<void>(
                future: loading,
                builder: (context, snapshot) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: snapshot.connectionState == ConnectionState.waiting
                        ? const CircularProgressIndicator()
                        : const Text('Nessuna proposta in attesa'),
                  ),
                ),
              ),
            for (final proposal in pending)
              _ProposalCard(
                key: ValueKey('agent-proposal-${proposal.id}'),
                proposal: proposal,
                service: service,
              ),
          ],
        ),
      );
    },
  );
}

class _ProposalCard extends StatefulWidget {
  const _ProposalCard({
    required this.proposal,
    required this.service,
    super.key,
  });
  final AgentProposal proposal;
  final AgentProposalsService service;

  @override
  State<_ProposalCard> createState() => _ProposalCardState();
}

typedef _Context = ({Task? task, String? project, String? oldProject});

class _ProposalCardState extends State<_ProposalCard> {
  late final Future<_Context> details = _load();

  Future<_Context> _load() async {
    final p = widget.proposal;
    final task = await widget.service.taskOf(p);
    return (
      task: task,
      project: await widget.service.projectName(p.text('project_id')),
      oldProject: await widget.service.projectName(task?.projectId),
    );
  }

  Future<void> _decide(bool approve) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final p = widget.proposal;
    try {
      approve
          ? await widget.service.approve(p)
          : await widget.service.reject(p);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(approve ? 'Approvata' : 'Rifiutata'),
          duration: const Duration(seconds: 2),
        ),
      );
    } on AgentProposalConflict catch (conflict) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Non applicabile: ${conflict.message}. Puoi rifiutarla.',
          ),
          showCloseIcon: true,
        ),
      );
    } on Object {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'Decisione non registrata: controlla la connessione e riprova.',
          ),
          showCloseIcon: true,
        ),
      );
    }
  }

  static String _day(String? date) =>
      date == null ? 'Senza data' : shortDayLabel(CivilDate.parse(date));

  static String _priority(int value) =>
      value <= 1 ? 'Nessuna priorità' : 'P${5 - value}';

  List<String> _lines(_Context c) {
    final p = widget.proposal;
    final task = c.task;
    final lines = <String>[];
    void change(String name, String? before, String after) => lines.add(
      before == null || p.kind == AgentProposalKind.create
          ? '$name: $after'
          : '$name: $before → $after',
    );
    if (p.has('show_date')) {
      change(
        'Giorno',
        task == null ? null : _day(task.showDate),
        _day(p.text('show_date')),
      );
    }
    if (p.has('priority')) {
      change(
        'Priorità',
        task == null ? null : _priority(task.priority),
        _priority(p.priority ?? 1),
      );
    }
    if (p.has('project_id')) {
      change(
        'Progetto',
        task == null ? null : (c.oldProject ?? 'Inbox'),
        p.text('project_id') == null
            ? 'Inbox'
            : (c.project ?? 'progetto non trovato'),
      );
    }
    if (p.has('title') && p.kind == AgentProposalKind.update) {
      lines.add('Nuovo titolo: ${p.text('title')}');
    }
    if (p.has('notes')) {
      final notes = p.text('notes');
      lines.add(
        notes == null || notes.isEmpty ? 'Note: tolte' : 'Note: $notes',
      );
    }
    return lines;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.proposal;
    final theme = Theme.of(context);
    final busy = widget.service.busy.contains(p.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: FutureBuilder<_Context>(
          future: details,
          builder: (context, snapshot) {
            final c =
                snapshot.data ?? (task: null, project: null, oldProject: null);
            final title = p.kind == AgentProposalKind.create
                ? p.text('title')!
                : c.task?.title ??
                      'Attività non presente su questo dispositivo';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AgentOriginBadge(p.agentLabel, prefix: ''),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        p.kind.label,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    Text(_when(p.createdAt), style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 8),
                Text(title, style: theme.textTheme.titleMedium),
                for (final line in _lines(c))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      line,
                      style: theme.textTheme.bodyMedium,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (p.reason != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '«${p.reason}»',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      key: ValueKey('agent-reject-${p.id}'),
                      onPressed: busy ? null : () => _decide(false),
                      child: const Text('Rifiuta'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: ValueKey('agent-approve-${p.id}'),
                      onPressed: busy ? null : () => _decide(true),
                      child: const Text('Approva'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static String _when(DateTime instant) {
    final local = instant.toLocal();
    final day = shortDayLabel(CivilDate.fromDateTime(local));
    final time =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    return '$day $time';
  }
}
