import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/local/database.dart';
import '../domain/ai_proposal.dart';
import '../domain/task.dart';
import '../services/dashboard_journal.dart';
import '../services/dashboard_sheet.dart';
import 'display_dates.dart';

/// Content of a bottom sheet, above the keyboard and the system buttons.
class SheetBody extends StatelessWidget {
  const SheetBody({
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(24, 0, 24, 16),
    super.key,
  });
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: padding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

Future<T?> _show<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: builder,
    );

Future<void> _openSheet(DashboardRow row) async {
  try {
    await launchUrl(
      Uri.https('drive.google.com', '/open', {'id': row.sheetId}),
      mode: LaunchMode.externalApplication,
    );
  } on Object {
    // No app to open it: the message on screen still says what to do.
  }
}

/// Says what a tap did, with its «Annulla», then writes in the sheet. Without
/// network nothing more is asked: the line above Proposte says it waits.
Future<void> followDashboard(
  BuildContext context,
  DashboardJournal journal,
  String id, {
  required String message,
  bool details = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  void say(String text, {SnackBarAction? action}) => messenger
    // Clears the queue too: the outcome never waits behind another message.
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 8),
        persist: false,
        action: action,
      ),
    );
  Future<void> write({String? success}) async {
    await journal.flush(ask: true);
    final entry = await journal.entry(id);
    if (entry?.state == JournalState.blocked) {
      say(
        'Foglio non aggiornato. ${entry!.error!.message}',
        action: SnackBarAction(
          label: 'Apri foglio',
          onPressed: () => unawaited(_openSheet(entry.row)),
        ),
      );
    } else if (success != null) {
      say(entry?.error?.message ?? success);
    }
  }

  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 10),
        persist: false,
        content: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(message),
            if (details)
              Builder(
                builder: (bar) => TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(bar).colorScheme.inversePrimary,
                  ),
                  onPressed: () async {
                    messenger.clearSnackBars();
                    final note = await _show<String>(
                      navigator.context,
                      (_) => _Details((journal, id)),
                    );
                    if (note == null) return;
                    await journal.describe(id, note);
                    await write(success: 'Dettagli aggiunti');
                  },
                  child: const Text('Aggiungi dettagli'),
                ),
              ),
          ],
        ),
        action: SnackBarAction(
          label: 'Annulla',
          onPressed: () => unawaited(() async {
            await journal.undo(id);
            await write(success: 'Annullato');
          }()),
        ),
      ),
    );
  await write();
}

class _Details extends StatefulWidget {
  const _Details(this.of);
  final (DashboardJournal, String) of;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  final note = TextEditingController();

  @override
  void initState() {
    super.initState();
    final (journal, id) = widget.of;
    unawaited(
      journal.entry(id).then((entry) {
        if (mounted && note.text.isEmpty) note.text = entry?.note ?? '';
      }),
    );
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetBody(
    children: [
      TextField(
        key: const ValueKey('dashboard-note'),
        controller: note,
        autofocus: true,
        maxLength: 300,
        minLines: 1,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Com’è andata?',
          counterText: '',
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const ValueKey('dashboard-save'),
        onPressed: () => Navigator.pop(context, note.text),
        child: const Text('Salva'),
      ),
    ],
  );
}

/// After a task born from the sheet is completed: its row closes only if the
/// user says so. Left without an answer, it waits above Proposte.
Future<void> askToCloseRow(
  BuildContext context,
  DashboardJournal journal,
  Task task,
) async {
  final row = DashboardRow.of(task.notes);
  if (row == null) return;
  final close = await _show<bool>(
    context,
    (sheet) => SheetBody(
      children: [
        const Text('Attività completata. Chiudere anche la riga nel foglio?'),
        const SizedBox(height: 8),
        Text(row.action, style: Theme.of(sheet).textTheme.titleMedium),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.pop(sheet, true),
          child: const Text('Sposta in Chiuse'),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => Navigator.pop(sheet, false),
          child: const Text('Lascia aperta'),
        ),
      ],
    ),
  );
  if (close == null) return;
  if (!close) return journal.settle(task.id);
  final id = await journal.done(task, row);
  if (!context.mounted) return journal.flush(ask: true);
  await followDashboard(
    context,
    journal,
    id,
    message: 'Riga chiusa',
    details: true,
  );
}

/// «Rimanda»: the new day of the row. Null when left.
Future<CivilDate?> showDashboardPostpone(
  BuildContext context,
  DashboardRow row,
  CivilDate today,
) async {
  final chosen = await _show<(CivilDate?,)>(context, (sheet) {
    Widget on(String label, int days) {
      final day = today.addDays(days);
      return ListTile(
        title: Text(label),
        trailing: Text(shortDayLabel(day, today: today)),
        onTap: () => Navigator.pop(sheet, (day,)),
      );
    }

    return SheetBody(
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text('Cambia la data nel foglio. La proposta torna allora.'),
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
    );
  });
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

/// One line above Proposte, only while the sheet needs something.
class DashboardStatus extends StatefulWidget {
  const DashboardStatus({required this.journal, super.key});
  final DashboardJournal journal;

  @override
  State<DashboardStatus> createState() => _DashboardStatusState();
}

class _DashboardStatusState extends State<DashboardStatus> {
  String? text;
  bool alarm = false;

  @override
  void initState() {
    super.initState();
    widget.journal.addListener(_load);
    unawaited(_load());
    unawaited(widget.journal.flush());
  }

  @override
  void dispose() {
    widget.journal.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final entries = await widget.journal.read();
    final pending = (await widget.journal.pending()).length;
    if (!mounted) return;
    final blocked = entries.where((e) => e.state == JournalState.blocked);
    final waiting = entries.where((e) => e.open && e.error != null);
    setState(() {
      alarm = blocked.isNotEmpty;
      text = blocked.isNotEmpty
          ? 'Il foglio non è stato aggiornato: controlla'
          : waiting.any((e) => e.error == DashboardFailure.noAccess)
          ? 'Per aggiornare il foglio serve il permesso di Google'
          : waiting.length == 1
          ? '1 modifica in attesa di arrivare al foglio'
          : waiting.isNotEmpty
          ? '${waiting.length} modifiche in attesa di arrivare al foglio'
          : pending == 1
          ? '1 riga da chiudere nel foglio?'
          : pending > 1
          ? '$pending righe da chiudere nel foglio?'
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final words = text;
    if (words == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: const ValueKey('dashboard-status'),
      dense: true,
      leading: Icon(
        alarm ? Icons.error_outline : Icons.sync,
        color: alarm ? scheme.error : null,
      ),
      title: Text(words),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(showDashboardJournal(context, widget.journal)),
    );
  }
}

/// «Modifiche al foglio»: the last 30 days, each with its «Annulla».
Future<void> showDashboardJournal(
  BuildContext context,
  DashboardJournal journal,
) {
  unawaited(journal.flush(ask: true));
  return _show<void>(context, (_) => _Journal(journal));
}

class _Journal extends StatefulWidget {
  const _Journal(this.journal);
  final DashboardJournal journal;

  @override
  State<_Journal> createState() => _JournalState();
}

class _JournalState extends State<_Journal> {
  List<JournalEntry>? entries;
  List<Task> pending = const [];

  @override
  void initState() {
    super.initState();
    widget.journal.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.journal.removeListener(_load);
    super.dispose();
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
    unawaited(askToCloseRow(shell, widget.journal, task));
  }

  String _line(JournalEntry entry) => switch (entry.state) {
    JournalState.blocked => 'Non aggiornata. ${entry.error!.message}',
    JournalState.undoing => entry.error?.message ?? 'Annullo…',
    JournalState.waiting when entry.error != null => entry.error!.message,
    _ => [
      switch (entry.day) {
        null => 'Già fatto',
        final day => 'Rimandata al ${shortDayLabel(day)}',
      },
      shortDayLabel(CivilDate.fromDateTime(entry.at)),
    ].join(' · '),
  };

  @override
  Widget build(BuildContext context) {
    final found = entries;
    return SheetBody(
      padding: const EdgeInsets.only(bottom: 8),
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
            subtitle: const Text('Completata in Todo, aperta nel foglio'),
            trailing: TextButton(
              onPressed: () => _close(task),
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
            title: Text(entry.row.action),
            subtitle: Text(_line(entry)),
            onTap: entry.state == JournalState.blocked
                ? () => unawaited(_openSheet(entry.row))
                : null,
            trailing: switch (entry.state) {
              JournalState.undoing => null,
              JournalState.blocked => TextButton(
                onPressed: () => unawaited(widget.journal.remove(entry.id)),
                child: const Text('Ho visto'),
              ),
              _ => TextButton(
                onPressed: () => unawaited(() async {
                  await widget.journal.undo(entry.id);
                  await widget.journal.flush(ask: true);
                }()),
                child: const Text('Annulla'),
              ),
            },
          ),
      ],
    );
  }
}
