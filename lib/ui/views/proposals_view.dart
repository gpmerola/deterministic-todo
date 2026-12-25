import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/local/database.dart';
import '../../data/task_repository.dart';
import '../../domain/ai_proposal.dart';
import '../../domain/email_draft.dart';
import '../../domain/task.dart';
import '../../services/dashboard_journal.dart';
import '../../services/dashboard_sheet.dart';
import '../app_style.dart';
import '../app_undo.dart';
import '../completion_hold.dart';
import '../dashboard_row_sheets.dart';
import '../display_dates.dart';
import '../meeting_brief_sheet.dart';

/// «Proposte»: everything the assistant suggests, apart from the user's own
/// tasks. Nothing here counts as a task until it is accepted.
class ProposalsView extends StatelessWidget {
  const ProposalsView({
    required this.tasks,
    required this.today,
    required this.repository,
    required this.onOpen,
    this.busyWith,
    this.onAddEvent,
    this.openLink,
    this.dashboard,
    super.key,
  });

  final List<Task> tasks;
  final CivilDate today;
  final TaskRepository repository;

  /// Opens the editor: the way to change a proposal or to answer.
  final ValueChanged<Task> onOpen;

  /// Titles of the appointments at that time; null when unknown.
  final Future<List<String>?> Function(ProposedEvent event)? busyWith;

  /// Opens the filled-in event form; true once the event was saved.
  final Future<bool> Function(ProposedEvent event)? onAddEvent;
  final Future<bool> Function(Uri link)? openLink;

  /// Null where the sheet cannot be written (the web).
  final DashboardSheet? dashboard;

  @override
  Widget build(BuildContext context) {
    final tasks = byDeadline(this.tasks, (task) => task.notes);
    return ListView.builder(
      key: const PageStorageKey('proposals-list'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: tasks.length + 1,
      itemBuilder: (context, index) => index == 0
          ? _GestureHint(database: repository.db)
          : _ProposalCard(
              key: ValueKey('proposal-${tasks[index - 1].id}'),
              task: tasks[index - 1],
              view: this,
            ),
    );
  }
}

/// Says once per device what cannot be seen: the swipes and the long press.
class _GestureHint extends StatefulWidget {
  const _GestureHint({required this.database});
  final AppDatabase database;

  @override
  State<_GestureHint> createState() => _GestureHintState();
}

class _GestureHintState extends State<_GestureHint> {
  static const _key = 'proposals_hint_seen';
  bool shown = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.database.readState(_key).then((seen) {
        if (mounted && seen == null) setState(() => shown = true);
      }, onError: (Object _) {}),
    );
  }

  void _close() {
    setState(() => shown = false);
    unawaited(widget.database.writeState(_key, '1'));
  }

  @override
  Widget build(BuildContext context) {
    if (!shown) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('proposals-hint'),
      padding: const EdgeInsets.only(left: 14),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Scorri a destra per aggiungere a Oggi, a sinistra per rifiutare. '
              'Tieni premuto per scegliere il giorno.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Ho capito',
            onPressed: _close,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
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

  /// Set by a swipe: the list keeps the row until it has slid away.
  CompletionHold? held;

  @override
  void dispose() {
    final hold = held;
    if (hold != null) scheduleMicrotask(() => hold.release(task.id));
    super.dispose();
  }

  Future<bool> _swipe(DismissDirection direction) async {
    if (working) return false;
    held = CompletionHold.of(repository)..hold(task);
    unawaited(HapticFeedback.mediumImpact());
    try {
      direction == DismissDirection.startToEnd
          ? await _accept()
          : await _refuse();
      return true;
    } on Object {
      _swiped(direction); // Not saved: the card slides back.
      rethrow;
    }
  }

  void _swiped(DismissDirection _) {
    held?.release(task.id);
    held = null;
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

  Future<void> _accept({CivilDate? day}) => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final (item, store) = (task, repository);
    final today = widget.view.today;
    await store.acceptProposal(item, day: day);
    AppUndo.showOn(
      messenger,
      message: day == null || day.compareTo(today) <= 0
          ? 'Aggiunta a Oggi'
          : 'Aggiunta: ${shortDayLabel(day, today: today)}',
      undo: () => store.proposeAgain(item),
    );
  });

  /// Everything a proposal allows, for a long press or a right click.
  Future<void> _menu() async {
    final today = widget.view.today;
    final deadline = proposalDeadline(task.notes);
    final monday = today.addDays(8 - today.asLocalDate.weekday);
    final found = event;
    final sheetRow = widget.view.dashboard == null
        ? null
        : DashboardRow.of(task.notes);
    unawaited(HapticFeedback.selectionClick());
    final action = await showModalBottomSheet<Future<void> Function()>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) {
        Widget item(
          IconData icon,
          String label,
          Future<void> Function() work,
        ) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () => Navigator.pop(sheet, work),
        );
        Widget on(IconData icon, String label, CivilDate day) => item(
          icon,
          '$label, ${shortDayLabel(day, today: today)}',
          () => _accept(day: day),
        );
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sheetRow != null) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    sheetRow.action,
                    style: Theme.of(sheet).textTheme.titleMedium,
                  ),
                ),
                item(Icons.done_all, 'Già fatto', () => _done(sheetRow)),
                if (sheetRow.date != null)
                  item(
                    Icons.event_repeat_outlined,
                    'Rimanda',
                    () => _postpone(sheetRow),
                  ),
              ],
              if (found != null && widget.view.onAddEvent != null)
                item(
                  Icons.event_outlined,
                  'In calendario',
                  () => _addEvent(found),
                ),
              item(Icons.check, 'Aggiungi a Oggi', _accept),
              on(Icons.wb_sunny_outlined, 'Domani', today.addDays(1)),
              if (monday != today.addDays(1))
                on(Icons.next_week_outlined, 'Lunedì', monday),
              if (deadline != null && deadline.compareTo(today) > 0)
                on(Icons.flag_outlined, 'Il giorno della scadenza', deadline),
              item(Icons.calendar_month_outlined, 'Scegli il giorno', _pickDay),
              if ((task.notes ?? '').contains(emailBlankNote))
                item(
                  Icons.reply_rounded,
                  'Scrivi una risposta',
                  () async => widget.view.onOpen(task),
                ),
              item(
                Icons.edit_outlined,
                'Modifica',
                () async => widget.view.onOpen(task),
              ),
              item(Icons.close, 'Rifiuta', _refuse),
            ],
          ),
        );
      },
    );
    if (action != null && mounted) await action();
  }

  Future<void> _pickDay() async {
    final first = widget.view.today.asLocalDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: first,
      firstDate: first,
      lastDate: DateTime(first.year + 10, 12, 31),
    );
    if (picked != null && mounted) {
      await _accept(day: CivilDate.fromDateTime(picked));
    }
  }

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
      undo: () => store.proposeAgain(item),
    );
  });

  /// The sheet first: the proposal goes only once Google confirmed.
  Future<void> _update(
    Future<DashboardChange?> Function(
      DashboardSheet sheet,
      Future<void> Function(DashboardChange change) onChange,
    )
    work, {
    required String message,
    required Future<void> Function() close,
  }) => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final sheet = widget.view.dashboard!;
    final (id, journal) = (task.id, DashboardJournal(repository));
    // Clears the queue too: the outcome never waits behind «Annullo…».
    void say(Object text) => messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text('$text')));
    DashboardChange? saved;
    final DashboardChange? change;
    try {
      change =
          await work(sheet, (change) async {
            await journal.add(id, change);
            saved = change;
          }) ??
          await journal.last(id);
    } on DashboardException catch (error) {
      // Surely not written: nothing to undo.
      if (saved != null && error.failure != DashboardFailure.uncertain) {
        await journal.remove(saved!);
      }
      say(error);
      return;
    }
    await close();
    AppUndo.showOn(
      messenger,
      message: message,
      duration: const Duration(seconds: 10),
      undo: () async {
        say('Annullo…');
        try {
          await journal.undo(sheet, id, change);
          say('Annullato: la riga è come prima');
        } on DashboardException catch (error) {
          say('Non annullato. $error');
        }
      },
    );
  });

  Future<void> _done(DashboardRow row) async {
    final note = await showDashboardDone(context, row);
    if (note == null || !mounted) return;
    final (item, store) = (task, repository);
    await _update(
      (sheet, onChange) => sheet.done(row, note: note, onChange: onChange),
      message: 'Fatto: foglio aggiornato',
      close: () => store.setCompleted(item, true),
    );
  }

  Future<void> _postpone(DashboardRow row) async {
    final today = widget.view.today;
    final day = await showDashboardPostpone(context, row, today);
    if (day == null || !mounted) return;
    final (item, store) = (task, repository);
    await _update(
      (sheet, onChange) => sheet.postpone(row, day, onChange: onChange),
      message: 'Rimandata: ${shortDayLabel(day, today: today)}',
      close: () => store.softDelete(item),
    );
  }

  /// «Sollecitare Anna · dal 28 ott» under the words of the row.
  String _rowLine(DashboardRow row) {
    final cut = task.title.indexOf(': ');
    final date = row.date;
    return [
      if (cut > 0 && task.title.startsWith('Sollecitare '))
        task.title.substring(0, cut),
      ?row.outcome,
      if (date != null && date.compareTo(widget.view.today) <= 0)
        'Data: ${shortDayLabel(date, today: widget.view.today)}',
    ].join(' · ');
  }

  Future<void> _read(MeetingBrief brief) => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final (item, store) = (task, repository);
    if (!await showMeetingBrief(context, title: item.title, brief: brief)) {
      return;
    }
    await store.setCompleted(item, true);
    AppUndo.showOn(
      messenger,
      message: 'Scheda tolta',
      label: 'Riapri proposta',
      undo: () => store.proposeAgain(item),
    );
  });

  Future<void> _useMemory(MemoryUpdate update) => _run(() async {
    final messenger = ScaffoldMessenger.of(context);
    final (item, store) = (task, repository);
    await Clipboard.setData(ClipboardData(text: update.row ?? update.text));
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
      message: update.row == null
          ? 'Testo copiato: incollalo nel documento'
          : 'Riga copiata: incollala nel foglio',
      label: 'Riapri proposta',
      undo: () => store.proposeAgain(item),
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
    final sheetRow = widget.view.dashboard == null
        ? null
        : DashboardRow.of(task.notes);
    final summary = sheetRow != null
        ? _rowLine(sheetRow)
        : proposalSummary(
            task.notes,
            deadline: proposalDeadline(task.notes) == null,
          );
    final memory = MemoryUpdate.of(task.notes);
    final brief = MeetingBrief.of(task.notes);
    final found = event;
    final reply = (task.notes ?? '').contains(emailDraftReadyNote);
    final addEvent = found != null && widget.view.onAddEvent != null;
    final deadline = proposalDeadline(task.notes);
    return Dismissible(
      key: ValueKey('proposal-swipe-${task.id}'),
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.4,
        DismissDirection.endToStart: 0.4,
      },
      background: _swipeSide(
        Icons.check,
        'Aggiungi a Oggi',
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      secondaryBackground: _swipeSide(
        Icons.close,
        'Rifiuta',
        scheme.errorContainer,
        scheme.onErrorContainer,
        end: true,
      ),
      confirmDismiss: _swipe,
      onDismissed: _swiped,
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 4),
        elevation: 0,
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.row),
        child: InkWell(
          onTap: working
              ? null
              : brief != null
              ? () => unawaited(_read(brief))
              : sheetRow != null && !reply
              ? _menu
              : () => widget.view.onOpen(task),
          onLongPress: working ? null : _menu,
          onSecondaryTap: working ? null : _menu,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  brief != null
                      ? Icons.groups_outlined
                      : memory?.row != null
                      ? Icons.description_outlined
                      : memory != null
                      ? Icons.menu_book_outlined
                      : isReminder(task.notes)
                      ? Icons.hourglass_empty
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
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              sheetRow?.action ?? task.title,
                              style: theme.textTheme.titleSmall,
                              maxLines: sheetRow == null ? null : 3,
                              overflow: sheetRow == null
                                  ? null
                                  : TextOverflow.ellipsis,
                            ),
                          ),
                          if (deadline != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 8, right: 6),
                              child: Text(
                                'Entro ${shortDayLabel(deadline, today: widget.view.today)}',
                                key: ValueKey('proposal-deadline-${task.id}'),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  // Close or past: the only red on the card.
                                  color:
                                      deadline.compareTo(
                                            widget.view.today.addDays(3),
                                          ) <=
                                          0
                                      ? scheme.error
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (summary.isNotEmpty)
                        Text(
                          summary,
                          style: muted,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (memory != null && sheetRow == null) ...[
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
                      // One button: the rest is a swipe or a long press.
                      Align(
                        alignment: Alignment.centerRight,
                        child: brief != null
                            ? _button(
                                'brief',
                                'Leggi scheda',
                                () => unawaited(_read(brief)),
                              )
                            : sheetRow != null && !reply
                            ? Wrap(
                                children: [
                                  if (sheetRow.date != null)
                                    _button(
                                      'postpone',
                                      'Rimanda',
                                      () => unawaited(_postpone(sheetRow)),
                                    ),
                                  _button(
                                    'done',
                                    'Già fatto',
                                    () => unawaited(_done(sheetRow)),
                                  ),
                                ],
                              )
                            : memory != null
                            ? _button(
                                'accept',
                                'Copia e apri',
                                () => unawaited(_useMemory(memory)),
                              )
                            : reply
                            ? _button(
                                'reply',
                                'Vedi bozza',
                                () => widget.view.onOpen(task),
                              )
                            : addEvent
                            ? _button(
                                'event',
                                'In calendario',
                                () => unawaited(_addEvent(found)),
                              )
                            : _button('accept', 'Aggiungi a Oggi', _accept),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _swipeSide(
    IconData icon,
    String label,
    Color color,
    Color ink, {
    bool end = false,
  }) => Container(
    margin: const EdgeInsets.symmetric(vertical: 4),
    padding: const EdgeInsets.symmetric(horizontal: 22),
    decoration: BoxDecoration(color: color, borderRadius: AppRadius.row),
    alignment: end ? Alignment.centerRight : Alignment.centerLeft,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: ink),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(color: ink)),
      ],
    ),
  );

  Widget _button(String name, String label, VoidCallback action) => TextButton(
    key: ValueKey('proposal-$name-${task.id}'),
    onPressed: working ? null : action,
    onLongPress: working ? null : _menu,
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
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
