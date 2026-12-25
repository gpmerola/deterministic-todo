import 'package:flutter/material.dart';

import '../domain/ai_proposal.dart';
import '../domain/task.dart';
import '../services/dashboard_journal.dart';
import '../services/dashboard_sheet.dart';
import 'display_dates.dart';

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
  const _Done(this.row);
  final DashboardRow row;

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
          'In DASHBOARD AZIONI lo stato diventa «completato». '
          'Si annulla per 30 giorni dal menu in alto.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        FilledButton(
          key: const ValueKey('dashboard-done'),
          onPressed: () => Navigator.pop(context, note.text),
          child: const Text('Segna come fatto'),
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
  String? working;
  final said = <String, String>{};

  @override
  void initState() {
    super.initState();
    widget.journal.read().then((found) {
      if (mounted) setState(() => entries = found);
    });
  }

  Future<void> _undo(JournalEntry entry) async {
    final id = entry.change.id;
    setState(() => working = id);
    String result;
    try {
      await widget.journal.undo(widget.sheet, entry.taskId, entry.change);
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
        if (found != null && found.isEmpty)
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
