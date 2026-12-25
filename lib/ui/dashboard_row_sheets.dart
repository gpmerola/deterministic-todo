import 'package:flutter/material.dart';

import '../domain/ai_proposal.dart';
import '../domain/task.dart';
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
          'In DASHBOARD AZIONI lo stato diventa «completato».',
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
                'La proposta torna quel giorno.',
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
