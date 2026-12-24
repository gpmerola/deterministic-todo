import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/local/database.dart';
import '../../data/task_repository.dart';
import '../../domain/ai_proposal.dart';
import '../../domain/email_draft.dart';
import '../../domain/task.dart';
import '../app_style.dart';
import '../app_undo.dart';
import '../display_dates.dart';

/// «Proposte»: everything the assistant suggests, apart from the user's own
/// tasks. Nothing here counts as a task until it is accepted.
class ProposalsView extends StatelessWidget {
  const ProposalsView({
    required this.tasks,
    required this.repository,
    required this.onOpen,
    this.busyWith,
    this.onAddEvent,
    this.openLink,
    super.key,
  });

  final List<Task> tasks;
  final TaskRepository repository;

  /// Opens the editor: the way to change a proposal or to answer.
  final ValueChanged<Task> onOpen;

  /// Titles of the appointments at that time; null when unknown.
  final Future<List<String>?> Function(ProposedEvent event)? busyWith;

  /// Opens the filled-in event form; true once the event was saved.
  final Future<bool> Function(ProposedEvent event)? onAddEvent;
  final Future<bool> Function(Uri link)? openLink;

  @override
  Widget build(BuildContext context) => ListView.builder(
    key: const PageStorageKey('proposals-list'),
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
    itemCount: tasks.length,
    itemBuilder: (context, index) => _ProposalCard(
      key: ValueKey('proposal-${tasks[index].id}'),
      task: tasks[index],
      view: this,
    ),
  );
}

class _ProposalCard extends StatefulWidget {
  const _ProposalCard({required this.task, required this.view, super.key});
  final Task task;
  final ProposalsView view;

  @override
  State<_ProposalCard> createState() => _ProposalCardState();
}

class _ProposalCardState extends State<_ProposalCard> {
  Task get task => widget.task;
  TaskRepository get repository => widget.view.repository;
  late ProposedEvent? event = ProposedEvent.of(task.notes);
  late Future<List<String>?>? busy = _busy();
  bool working = false;

  Future<List<String>?>? _busy() {
    final found = event;
    // An unreadable calendar says nothing, never «Libero».
    return found == null
        ? null
        : widget.view.busyWith?.call(found).catchError((Object _) => null);
  }

  @override
  void didUpdateWidget(covariant _ProposalCard old) {
    super.didUpdateWidget(old);
    if (old.task.notes == task.notes) return;
    event = ProposedEvent.of(task.notes);
    busy = _busy();
  }

  Future<void> _run(Future<void> Function() work) async {
    if (working) return;
    setState(() => working = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> _refuse() => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final (item, store) = (task, repository);
    await store.softDelete(item);
    AppUndo.showOn(
      messenger,
      message: 'Rifiutata',
      undo: () => store.restore(item),
    );
  });

  Future<void> _accept() => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final (item, store) = (task, repository);
    await store.acceptProposal(item);
    AppUndo.showOn(
      messenger,
      message: 'Aggiunta a Oggi',
      undo: () => store.proposeAgain(item.id),
    );
  });

  Future<void> _addEvent(ProposedEvent found) => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final (item, store) = (task, repository);
    if (!await widget.view.onAddEvent!(found)) return;
    // With a reply still to send the proposal stays.
    if ((item.notes ?? '').contains(emailDraftReadyNote)) return;
    await store.setCompleted(item, true);
    AppUndo.showOn(
      messenger,
      message: 'Aggiunto al calendario',
      label: 'Riapri proposta',
      undo: () => store.proposeAgain(item.id),
    );
  });

  Future<void> _useMemory(MemoryUpdate update) => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final (item, store) = (task, repository);
    await Clipboard.setData(ClipboardData(text: update.text));
    if (update.document case final link?) {
      final open =
          widget.view.openLink ??
          (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!await open(link).catchError((Object _) => false)) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Testo copiato, ma il documento non si apre.'),
          ),
        );
        return;
      }
    }
    await store.setCompleted(item, true);
    AppUndo.showOn(
      messenger,
      message: 'Testo copiato: incollalo nel documento',
      label: 'Riapri proposta',
      undo: () => store.proposeAgain(item.id),
      duration: const Duration(seconds: 10),
    );
  });

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final summary = proposalSummary(task.notes);
    final memory = MemoryUpdate.of(task.notes);
    final found = event;
    final reply = (task.notes ?? '').contains(emailDraftReadyNote);
    final addEvent = found != null && widget.view.onAddEvent != null;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: 0,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.row),
      child: InkWell(
        onTap: working ? null : () => widget.view.onOpen(task),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                memory != null
                    ? Icons.menu_book_outlined
                    : reply
                    ? Icons.reply_rounded
                    : found != null
                    ? Icons.event_outlined
                    : Icons.task_alt,
                color: AppColors.aiTask,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(task.title, style: theme.textTheme.titleSmall),
                    if (summary.isNotEmpty)
                      Text(
                        summary,
                        style: muted,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (memory != null) ...[
                      const SizedBox(height: 4),
                      if (memory.replaces case final old?)
                        Text(
                          old,
                          style: muted?.copyWith(
                            decoration: TextDecoration.lineThrough,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      Text(memory.text, style: theme.textTheme.bodyMedium),
                    ],
                    if (found != null) _eventLine(found, muted),
                    Wrap(
                      alignment: WrapAlignment.end,
                      children: [
                        TextButton(
                          key: ValueKey('proposal-refuse-${task.id}'),
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.onSurfaceVariant,
                          ),
                          onPressed: working ? null : _refuse,
                          child: const Text('Rifiuta'),
                        ),
                        if (reply && addEvent)
                          _button('event', 'In calendario', () {
                            unawaited(_addEvent(found));
                          })
                        else if (reply || addEvent)
                          _button('accept', 'Fra le attività', _accept)
                        else
                          _button(
                            'edit',
                            'Modifica',
                            () => widget.view.onOpen(task),
                          ),
                        if (memory != null)
                          _button(
                            'accept',
                            'Copia e apri',
                            () => unawaited(_useMemory(memory)),
                            strong: true,
                          )
                        else if (reply)
                          _button(
                            'reply',
                            'Vedi bozza',
                            () => widget.view.onOpen(task),
                            strong: true,
                          )
                        else if (addEvent)
                          _button(
                            'event',
                            'In calendario',
                            () => unawaited(_addEvent(found)),
                            strong: true,
                          )
                        else
                          _button('accept', 'Accetta', _accept, strong: true),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(
    String name,
    String label,
    VoidCallback action, {
    bool strong = false,
  }) => TextButton(
    key: ValueKey('proposal-$name-${task.id}'),
    onPressed: working ? null : action,
    child: Text(
      label,
      style: strong ? const TextStyle(fontWeight: FontWeight.w700) : null,
    ),
  );

  Widget _eventLine(ProposedEvent found, TextStyle? muted) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: FutureBuilder<List<String>?>(
      future: busy,
      builder: (context, snapshot) {
        final titles = snapshot.data;
        final day = shortDayLabel(CivilDate.fromDateTime(found.start));
        return Text.rich(
          TextSpan(
            text: '$day, ${_time(found.start)}-${_time(found.end)}',
            children: [
              if (titles != null)
                TextSpan(
                  text: titles.isEmpty
                      ? ' · Libero'
                      : ' · Occupato: ${titles.join(', ')}',
                  style: TextStyle(
                    color: titles.isEmpty
                        ? null
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
            ],
          ),
          key: ValueKey('proposal-when-${task.id}'),
          style: muted,
        );
      },
    ),
  );
}

/// The icon of the section, with how many proposals wait.
class ProposalsIcon extends StatefulWidget {
  const ProposalsIcon({
    required this.repository,
    required this.icon,
    super.key,
  });
  final TaskRepository repository;
  final IconData icon;

  @override
  State<ProposalsIcon> createState() => _ProposalsIconState();
}

class _ProposalsIconState extends State<ProposalsIcon> {
  late final count = widget.repository.watchProposalCount();

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: count,
    builder: (context, snapshot) {
      final waiting = snapshot.data ?? 0;
      return Badge.count(
        count: waiting,
        isLabelVisible: waiting > 0,
        backgroundColor: AppColors.aiTask,
        textColor: const Color(0xff00252b),
        child: Icon(widget.icon),
      );
    },
  );
}
