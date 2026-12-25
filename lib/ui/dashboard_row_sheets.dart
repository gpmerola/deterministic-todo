import 'dart:async';

import 'package:flutter/material.dart';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/ai_proposal.dart';
import '../domain/task.dart';
import '../services/dashboard_journal.dart';
import '../services/dashboard_sheet.dart';
import 'app_undo.dart';
import 'display_dates.dart';

/// The sheet first: [close] runs only once Google confirmed. The old values
/// are kept before writing.
Future<void> updateDashboard(
  ScaffoldMessengerState messenger,
  DashboardSheet sheet,
  TaskRepository repository,
  Task task,
  Future<DashboardChange?> Function(
    DashboardSheet sheet,
    Future<void> Function(DashboardChange change) onChange,
  )
  work, {
  required String message,
  Future<void> Function()? close,
}) async {
  final journal = DashboardJournal(repository);
  // Clears the queue too: the outcome never waits behind «Annullo…».
  void say(Object text) => messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text('$text')));
  DashboardChange? saved;
  final DashboardChange? change;
  try {
    change =
        await work(sheet, (change) async {
          await journal.add(task, change);
          saved = change;
        }) ??
        await journal.last(task.id);
  } on DashboardException catch (error) {
    // Surely not written: nothing to undo.
    if (saved != null && error.failure != DashboardFailure.uncertain) {
      await journal.remove(saved!);
    }
    say(error);
    return;
  }
  if (change == null) await journal.settle(task.id);
  await close?.call();
  messenger.clearSnackBars();
  AppUndo.showOn(
    messenger,
    message: message,
    duration: const Duration(seconds: 10),
    undo: () async {
      say('Annullo…');
      try {
        await journal.undo(
          sheet,
          task.id,
          change,
          proposal: isProposal(task.status),
        );
        say('Annullato: la riga è come prima');
      } on DashboardException catch (error) {
        say('Non annullato. $error');
      }
    },
  );
}

/// After a task born from the sheet is completed: its row closes only if the
/// user says so. Left without an answer, it waits in «Modifiche al foglio».
Future<void> askToCloseRow(
  BuildContext context,
  DashboardSheet sheet,
  TaskRepository repository,
  Task task,
) async {
  final row = DashboardRow.of(task.notes);
  if (row == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final note = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _Done(row, completed: true),
  );
  if (note == null) return;
  if (note == _leaveOpen) return DashboardJournal(repository).settle(task.id);
  await updateDashboard(
    messenger,
    sheet,
    repository,
    task,
    (sheet, onChange) => sheet.done(row, note: note, onChange: onChange),
    message: 'Riga spostata in Chiuse',
  );
}

const _leaveOpen = '\u0000';

/// «Già fatto»: how it went, in a few words or none. Null when left.
Future<String?> showDashboardDone(BuildContext context, DashboardRow row) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _Done(row),
    );

class _Done extends StatefulWidget {
  const _Done(this.row, {this.completed = false});
  final DashboardRow row;

  /// The task is completed already: only the row is in question.
  final bool completed;

  @override
  State<_Done> createState() => _DoneState();
}

class _DoneState extends State<_Done> {
  late final note = TextEditingController(text: widget.row.outcome);

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      24,
      0,
      24,
      16 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.completed) ...[
          const Text('Attività completata. Chiudere anche la riga nel foglio?'),
          const SizedBox(height: 8),
        ],
        Text(widget.row.action, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('dashboard-note'),
          controller: note,
          maxLength: 300,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Com’è andata? Facoltativo',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'In DASHBOARD AZIONI la riga passa dal foglio Aperte a Chiuse. '
          'Si annulla per 30 giorni dal menu in alto.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        FilledButton(
          key: const ValueKey('dashboard-done'),
          onPressed: () => Navigator.pop(context, note.text),
          child: Text(
            widget.completed ? 'Sposta in Chiuse' : 'Segna come fatto',
          ),
        ),
        if (widget.completed)
          TextButton(
            onPressed: () => Navigator.pop(context, _leaveOpen),
            child: const Text('Lascia aperta la riga'),
          ),
      ],
    ),
  );
}

/// «Rimanda»: the new day of the row. Null when left.
Future<CivilDate?> showDashboardPostpone(
  BuildContext context,
  DashboardRow row,
  CivilDate today,
) async {
  final chosen = await showModalBottomSheet<(CivilDate?,)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      Widget on(String label, int days) {
        final day = today.addDays(days);
        return ListTile(
          title: Text(label),
          trailing: Text(shortDayLabel(day, today: today)),
          onTap: () => Navigator.pop(sheet, (day,)),
        );
      }

      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Cambia la data in DASHBOARD AZIONI. '
                'La proposta torna quel giorno. '
                'Si annulla per 30 giorni dal menu in alto.',
                style: Theme.of(sheet).textTheme.bodyMedium,
              ),
            ),
            on('Tra tre giorni', 3),
            on('Tra una settimana', 7),
            on('Tra un mese', 30),
            ListTile(
              title: const Text('Scegli il giorno'),
              trailing: const Icon(Icons.calendar_month_outlined),
              onTap: () => Navigator.pop(sheet, (null,)),
            ),
          ],
        ),
      );
    },
  );
  if (chosen == null) return null;
  if (chosen.$1 != null || !context.mounted) return chosen.$1;
  final first = today.addDays(1).asLocalDate;
  final picked = await showDatePicker(
    context: context,
    initialDate: first,
    firstDate: first,
    lastDate: DateTime(first.year + 10, 12, 31),
  );
  return picked == null ? null : CivilDate.fromDateTime(picked);
}

/// «Modifiche al foglio»: what the app wrote in the last 30 days, each with
/// its «Annulla».
Future<void> showDashboardJournal(
  BuildContext context,
  DashboardJournal journal,
  DashboardSheet sheet,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _Journal(journal, sheet),
);

class _Journal extends StatefulWidget {
  const _Journal(this.journal, this.sheet);
  final DashboardJournal journal;
  final DashboardSheet sheet;

  @override
  State<_Journal> createState() => _JournalState();
}

class _JournalState extends State<_Journal> {
  List<JournalEntry>? entries;
  List<Task> pending = const [];
  String? working;
  final said = <String, String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final found = await widget.journal.read();
    final waiting = await widget.journal.pending();
    if (!mounted) return;
    setState(() {
      entries = found;
      pending = waiting;
    });
  }

  void _close(Task task) {
    final shell = Navigator.of(context).context;
    Navigator.pop(context);
    unawaited(
      askToCloseRow(shell, widget.sheet, widget.journal.repository, task),
    );
  }

  Future<void> _undo(JournalEntry entry) async {
    final id = entry.change.id;
    setState(() => working = id);
    String result;
    try {
      await widget.journal.undo(
        widget.sheet,
        entry.taskId,
        entry.change,
        proposal: entry.proposal,
      );
      result = _undone;
    } on DashboardException catch (error) {
      result = 'Non annullato. $error';
    }
    if (!mounted) return;
    setState(() {
      working = null;
      said[id] = result;
    });
  }

  static const _undone = 'Annullato: la riga è come prima';

  @override
  Widget build(BuildContext context) {
    final found = entries;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Modifiche al foglio',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final task in pending)
          ListTile(
            title: Text(DashboardRow.of(task.notes)!.action),
            subtitle: const Text(
              'Completata in Todo, ancora aperta nel foglio',
            ),
            trailing: TextButton(
              onPressed: working == null ? () => _close(task) : null,
              child: const Text('Chiudi riga'),
            ),
          ),
        if (found != null && found.isEmpty && pending.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text('Nessuna modifica negli ultimi 30 giorni.'),
          ),
        for (final entry in found ?? const <JournalEntry>[])
          ListTile(
            title: Text(entry.change.action),
            subtitle: Text(
              said[entry.change.id] ??
                  [
                    switch (entry.change.postponedTo) {
                      null => 'Già fatto',
                      final day => 'Rimandata al ${shortDayLabel(day)}',
                    },
                    'scritta il '
                        '${shortDayLabel(CivilDate.fromDateTime(entry.at))}',
                  ].join(' · '),
            ),
            trailing: said[entry.change.id] == _undone
                ? const Icon(Icons.check)
                : TextButton(
                    onPressed: working == null ? () => _undo(entry) : null,
                    child: Text(
                      working == entry.change.id ? 'Annullo…' : 'Annulla',
                    ),
                  ),
          ),
      ],
    );
  }
}
