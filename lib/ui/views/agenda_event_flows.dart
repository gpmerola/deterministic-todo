import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/editor_drafts.dart';
import '../../data/sync/synced_settings.dart';
import '../../domain/agenda.dart';
import '../../domain/clock.dart';
import '../../domain/task.dart' show CivilDate;
import '../../features/semble/semble.dart';
import '../../services/agenda_marks.dart';
import '../../services/agenda_service.dart';
import '../../services/agenda_web_service.dart' show AgendaQueueBusy;
import '../../services/error_reporting.dart';
import '../display_dates.dart';
import 'agenda_event_editor.dart';
import 'agenda_event_sheet.dart';

/// `#RRGGBB` or `#AARRGGBB` from the calendar provider.
Color? parseCalendarColor(String? hex) {
  if (hex == null) return null;
  final digits = hex.replaceFirst('#', '');
  final value = int.tryParse(digits, radix: 16);
  if (value == null) return null;
  return switch (digits.length) {
    6 => Color(0xff000000 | value),
    8 => Color(value),
    _ => null,
  };
}

/// Detail, create, edit and delete of Agenda events, shared by every view
/// and by the universal search. Each write is explicit and confirmed where
/// it removes data.
class AgendaEventFlows {
  const AgendaEventFlows({
    required this.service,
    required this.calendars,
    required this.hidden,
    required this.zone,
    this.onOpenTask,
    this.onCreateTask,
    this.onChanged,
  });

  /// Creates a Todo task (title, date, notes) shown in the Agenda; the shell
  /// owns the repository.
  final Future<void> Function(String title, CivilDate date, String notes)?
  onCreateTask;

  final VoidCallback? onChanged;
  final AgendaService service;
  final List<AgendaCalendar> calendars;
  final Set<String> hidden;
  final String? zone;

  /// Opens a Todo task flagged for the Agenda in its editor.
  final Future<void> Function(String taskId)? onOpenTask;

  AgendaCalendar? calendarOf(AgendaEntry entry) =>
      calendars.where((c) => c.id == entry.calendarIds.first).firstOrNull;

  /// Editable here only in a writable calendar and when the user organises
  /// it: changing someone else's invitation would be overwritten by its sync.
  bool editable(AgendaEntry entry) =>
      service.canWrite &&
      (calendarOf(entry)?.writable ?? false) &&
      entry.isOrganizer;

  /// In Todo's own calendar (see [AgendaService.localCalendar]).
  bool localOnly(AgendaEntry entry) => calendarOf(entry)?.localOnly ?? false;

  static const _pendingLocalCalendar = AgendaCalendar(
    id: 'todo-local-pending',
    name: AgendaService.localCalendarName,
    accountName: AgendaService.localAccountName,
    writable: true,
    localOnly: true,
  );

  static const _busyMessage =
      'Il telefono la sta già applicando: riprova tra poco.';

  static void _say(BuildContext context, String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(text)));
  }

  /// Detail sheet of an occurrence (or the task editor), then the action.
  /// True when something may have changed (edit, delete, linked task).
  Future<bool> show(BuildContext context, AgendaEntry entry) async {
    if (entry.isTask) {
      await onOpenTask?.call(entry.taskId!);
      return true;
    }
    if (entry.isSembleBooking) {
      await showSembleBookingSheet(context, entry);
      return false;
    }
    final calendar = calendarOf(entry);
    final overlaps = await _overlapsOf(entry);
    if (!context.mounted) return false;
    final dna = SembleLayer.shared.visitDna(entry);
    final action = await AgendaEventSheet(
      entry: entry,
      calendarName: calendar == null
          ? ''
          : !calendars.any(
                  (other) =>
                      other.id != calendar.id &&
                      other.name.trim().toLowerCase() ==
                          calendar.name.trim().toLowerCase(),
                ) ||
                calendar.accountName.isEmpty ||
                calendar.accountName == calendar.name
          ? calendar.name
          : '${calendar.name} · ${calendar.accountName}',
      editable: editable(entry),
      zoneLabel: zone,
      color: parseCalendarColor(calendar?.colorHex),
      canCreateTasks: onCreateTask != null,
      canOpenInCalendar: service.canOpenInSystem,
      localOnly: localOnly(entry),
      canCopyInTodo: service.canCopyInTodo,
      overlaps: overlaps,
      canSembleBlock: _canSembleBlock(entry),
      sembleIgnored: _sembleIgnored(entry),
      missedBefore: dna?.missed ?? const [],
      missed: dna?.marked,
    ).show(context);
    if (!context.mounted || action == null) return false;
    return perform(context, entry, action);
  }

  /// Long press: the frequent actions in a short menu, without the detail
  /// sheet (build 221). True when something may have changed.
  Future<bool> quickActions(BuildContext context, AgendaEntry entry) async {
    if (entry.isTask || entry.isSembleBooking) return show(context, entry);
    final meeting = entry.meeting;
    final maps = agendaMapsUri(entry.location);
    final canEdit = editable(entry);
    final local = localOnly(entry);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        Widget item(
          String value,
          IconData icon,
          String label, {
          Color? color,
        }) => ListTile(
          key: ValueKey('agenda-quick-$value'),
          leading: Icon(icon, color: color),
          title: Text(label, style: TextStyle(color: color)),
          onTap: () => Navigator.pop(sheetContext, value),
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  entry.title.isEmpty ? '(senza titolo)' : entry.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (meeting != null)
                item(
                  'join',
                  Icons.videocam_outlined,
                  'Partecipa · ${meeting.provider}',
                ),
              if (maps != null)
                item('maps', Icons.place_outlined, 'Apri in Google Maps'),
              if (onCreateTask != null)
                item(
                  'linkedTask',
                  Icons.playlist_add,
                  'Crea attività collegata',
                ),
              if (canEdit)
                item(
                  'edit',
                  Icons.edit_outlined,
                  local ? 'Modifica' : 'Modifica nel calendario',
                ),
              if (canEdit)
                item(
                  'delete',
                  Icons.delete_outline,
                  local ? 'Elimina' : 'Elimina dal calendario',
                  color: theme.colorScheme.error,
                ),
              if (!local && service.canCopyInTodo)
                item('editInTodo', Icons.edit_note, 'Modifica solo in Todo'),
              if (!local)
                item('hide', Icons.visibility_off_outlined, 'Nascondi in Todo'),
              item('details', Icons.info_outline, 'Dettagli'),
            ],
          ),
        );
      },
    );
    if (choice == null || !context.mounted) return false;
    if (choice == 'join') {
      await launchUrl(meeting!.url, mode: LaunchMode.externalApplication);
      return false;
    }
    if (choice == 'maps') {
      await launchUrl(maps!, mode: LaunchMode.externalApplication);
      return false;
    }
    if (choice == 'details') return show(context, entry);
    final action = AgendaEventAction.values.asNameMap()[choice];
    if (action == null) return false;
    return perform(context, entry, action);
  }

  /// Runs one action of the detail sheet or of the quick menu.
  /// Not a visit, one day, timed and inside bookable Semble time: the
  /// amber-edged events (build 301). The whole event is blocked; once it
  /// is, the time is no longer bookable and the button goes away.
  bool _canSembleBlock(AgendaEntry entry) {
    final layer = SembleLayer.shared;
    // A block is a direct Semble call, so the browser can send it too
    // (build 326): no phone event is written.
    if (!layer.canBlock) return false;
    if (entry.allDay || entry.isTask) return false;
    if (sembleBlockFor(entry.start, entry.end) == null) return false;
    return layer.overlapsFor(CivilDate.fromDateTime(entry.start), [
      entry,
    ]).isNotEmpty;
  }

  /// Whether the user removed the amber edge of [entry] (build 307); null
  /// when it is not in bookable Semble time at all.
  bool? _sembleIgnored(AgendaEntry entry) {
    final layer = SembleLayer.shared;
    if (entry.allDay || entry.isTask) return null;
    final inSemble = layer.overlapsFor(CivilDate.fromDateTime(entry.start), [
      entry,
    ], includeIgnored: true).isNotEmpty;
    return inSemble ? layer.isIgnored(entry) : null;
  }

  Future<bool> perform(
    BuildContext context,
    AgendaEntry entry,
    AgendaEventAction action,
  ) async {
    switch (action) {
      case AgendaEventAction.sembleBlock:
        try {
          await createSembleBlock(context, start: entry.start, end: entry.end);
        } on Object catch (error) {
          if (context.mounted) {
            _say(
              context,
              error is SembleException
                  ? 'Blocco non creato: ${error.message}'
                  : 'Blocco non creato: riprova.',
            );
          }
          return false;
        }
      case AgendaEventAction.mark:
      case AgendaEventAction.unmark:
        final settings = SyncedSettings.forDatabase(service.database);
        await AgendaMarks.setMarked(
          settings,
          entry,
          action == AgendaEventAction.mark,
        );
      case AgendaEventAction.sembleIgnore:
      case AgendaEventAction.sembleUnignore:
        await SembleLayer.shared.setIgnored(
          entry,
          action == AgendaEventAction.sembleIgnore,
        );
      case AgendaEventAction.missed:
      case AgendaEventAction.attended:
        await SembleLayer.shared.markDna(
          entry,
          action == AgendaEventAction.missed,
        );
      case AgendaEventAction.edit:
        await edit(context, entry);
      case AgendaEventAction.delete:
        await delete(context, entry);
      case AgendaEventAction.hide:
        await hide(context, entry);
      case AgendaEventAction.editInTodo:
        await editInTodo(context, entry);
      case AgendaEventAction.linkedTask:
        final choice = await showModalBottomSheet<AgendaEventAction>(
          context: context,
          showDragHandle: true,
          builder: (sheet) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Crea attività collegata',
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
                ListTile(
                  key: const ValueKey('agenda-sheet-prepare'),
                  title: const Text('Preparare (giorno prima)'),
                  onTap: () =>
                      Navigator.pop(sheet, AgendaEventAction.prepareTask),
                ),
                ListTile(
                  key: const ValueKey('agenda-sheet-follow-up'),
                  title: const Text('Follow-up (giorno dopo)'),
                  onTap: () =>
                      Navigator.pop(sheet, AgendaEventAction.followUpTask),
                ),
              ],
            ),
          ),
        );
        if (choice == null || !context.mounted) return false;
        return perform(context, entry, choice);
      case AgendaEventAction.prepareTask:
      case AgendaEventAction.followUpTask:
        final followUp = action == AgendaEventAction.followUpTask;
        final label = entry.allDay
            ? dayOfLabel(entry.start)
            : '${dayOfLabel(entry.start)} ${clockLabel(entry.start)}';
        final task = linkedTaskFor(
          entry,
          followUp: followUp,
          eventLabel: '${entry.title} · $label',
        );
        try {
          await onCreateTask!(task.title, task.date, task.notes);
          if (context.mounted) {
            _say(
              context,
              '«${task.title}» per '
              '${relativeDayLabel(task.date).toLowerCase()}.',
            );
          }
        } catch (error) {
          reportCaughtError('calendar_event_create_task', error);
          if (context.mounted) _say(context, 'Impossibile creare l\'attività.');
        }
      case AgendaEventAction.openInCalendar:
        try {
          await service.openEvent(entry.instanceId);
        } catch (error) {
          reportCaughtError('calendar_event_open', error);
          if (context.mounted) _say(context, 'Impossibile aprire l\'evento.');
        }
    }
    return action != AgendaEventAction.openInCalendar;
  }

  /// Timed events of the same day that clash with [entry]; empty when the
  /// day cannot be read (the sheet still opens).
  Future<List<AgendaEntry>> _overlapsOf(AgendaEntry entry) async {
    if (entry.allDay || entry.isTask) return const [];
    try {
      final day = (await service.agendaDays(
        CivilDate.fromDateTime(entry.start),
        1,
      )).firstOrNull;
      return agendaOverlaps(day?.entries ?? const [])[entry.instanceId] ??
          const [];
    } catch (error) {
      reportCaughtError('calendar_event_overlaps', error);
      return const [];
    }
  }

  /// Opens the form and writes the event into the chosen phone calendar.
  /// True once the event was saved.
  Future<bool> create(
    BuildContext context, {
    DateTime? start,
    DateTime? end,
    String? title,
    String? location,
  }) async {
    if (!service.canWrite) return false;
    final writable = [
      for (final calendar in calendars)
        if (calendar.writable) calendar,
      // Todo's own calendar is offered before it exists and created only
      // when an event is saved into it.
      if (service.canCopyInTodo && !calendars.any((c) => c.localOnly))
        _pendingLocalCalendar,
    ];
    final initialCalendar = defaultEventCalendar(
      calendars,
      await service.lastEventCalendar(),
      hidden: hidden,
    );
    final sembleBlock = SembleLayer.shared.canBlock;
    if (!context.mounted) return false;
    final now = AppClock.now();
    final draft = await Navigator.of(context).push<AgendaEventDraft>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AgendaEventEditor(
          calendars: writable,
          drafts: EditorDrafts(service.database),
          draftId: 'agenda:new',
          writesViaPhone: service.writesViaPhone,
          loadTimeZones: service.canOpenInSystem ? service.timeZones : null,
          resolveTimeZone: service.canOpenInSystem
              ? service.resolveTimeZone
              : null,
          onSave: (draft) async {
            final target = draft.calendarId == _pendingLocalCalendar.id
                ? await service.localCalendar()
                : null;
            await service.createEvent(
              target == null ? draft : draft.inCalendar(target.id),
            );
          },
          initialStart:
              start ?? DateTime(now.year, now.month, now.day, now.hour + 1),
          initialEnd: end,
          prefill: title == null || start == null || end == null
              ? null
              : AgendaEventDraft(
                  calendarId: initialCalendar ?? '',
                  title: title,
                  start: start,
                  end: end,
                  location: location,
                ),
          initialCalendarId: initialCalendar,
          zoneLabel: zone,
          onSembleBlock: sembleBlock
              ? (start, end, {bool available = false}) => createSembleBlock(
                  context,
                  start: start,
                  end: end,
                  available: available,
                )
              : null,
        ),
      ),
    );
    if (draft == null) return false;
    if (!context.mounted) return true;
    final target = calendars.where((c) => c.id == draft.calendarId).firstOrNull;
    if (sembleBlock && !hidden.contains(draft.calendarId)) {
      final saved = AgendaEntry(
        instanceId: 'semble-offer',
        calendarIds: [draft.calendarId],
        title: '',
        start: draft.start,
        end: draft.end,
        allDay: draft.allDay,
      );
      if (_canSembleBlock(saved)) {
        // In bookable Semble time: offer the block at once (build 303).
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            key: const ValueKey('agenda-offer-semble-block'),
            content: Text(
              'Evento salvato in ${target?.name ?? 'calendario'}. Cade in '
              'una disponibilità Semble.',
            ),
            duration: const Duration(seconds: 10),
            persist: false,
            action: SnackBarAction(
              label: 'Blocca in Semble',
              onPressed: () => unawaited(
                perform(context, saved, AgendaEventAction.sembleBlock),
              ),
            ),
          ),
        );
        return true;
      }
    }
    if (!context.mounted) return true;
    if (service.writesViaPhone) {
      _say(
        context,
        "Inviato al telefono. Comparirà in ${target?.name ?? 'calendario'} appena lo applica.",
      );
    } else if (hidden.contains(draft.calendarId)) {
      _say(
        context,
        "Evento salvato in ${target?.name ?? 'calendario'}, nascosto nel Calendario.",
      );
    }
    return true;
  }

  Future<void> edit(BuildContext context, AgendaEntry entry) async {
    final series = entry.recurring
        ? await askSeriesScope(context, delete: false)
        : false;
    if (series == null || !context.mounted) return;
    final AgendaEventDraft? existing;
    try {
      existing = await service.draftFor(entry.instanceId);
    } catch (error) {
      reportCaughtError('calendar_event_read', error);
      if (context.mounted) _say(context, 'Impossibile leggere l\'evento.');
      return;
    }
    if (!context.mounted) return;
    if (existing == null) {
      _say(context, 'L\'evento non esiste più.');
      return;
    }
    final draft = await Navigator.of(context).push<AgendaEventDraft>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AgendaEventEditor(
          calendars: [?calendarOf(entry)],
          drafts: EditorDrafts(service.database),
          draftId: 'agenda:edit:${entry.instanceId}:$series',
          writesViaPhone: service.writesViaPhone,
          loadTimeZones: service.canOpenInSystem ? service.timeZones : null,
          resolveTimeZone: service.canOpenInSystem
              ? service.resolveTimeZone
              : null,
          onSave: (draft) =>
              service.updateEvent(entry.instanceId, draft, series: series),
          initialStart: existing!.start,
          existing: existing,
          zoneLabel: zone,
          // Notes are not mirrored to the web: the phone keeps its own.
          notesEditable: !service.writesViaPhone,
        ),
      ),
    );
    if (draft == null || !context.mounted) return;
    if (service.writesViaPhone) _say(context, 'Modifica inviata al telefono.');
  }

  Future<void> delete(BuildContext context, AgendaEntry entry) async {
    final bool? series;
    if (entry.recurring) {
      series = await askSeriesScope(context, delete: true);
    } else {
      series =
          await confirmDelete(context, entry.title, localOnly: localOnly(entry))
          ? false
          : null;
    }
    if (series == null || !context.mounted) return;
    try {
      await service.deleteEvent(entry.instanceId, series: series);
      if (context.mounted) {
        _say(
          context,
          service.writesViaPhone
              ? 'Eliminazione inviata al telefono.'
              : series
              ? 'Serie eliminata.'
              : 'Evento eliminato.',
        );
      }
    } on AgendaQueueBusy {
      if (context.mounted) _say(context, _busyMessage);
    } catch (error) {
      reportCaughtError('calendar_event_delete', error);
      if (context.mounted) _say(context, 'Impossibile eliminare l\'evento.');
    }
  }

  /// Hides [entry] in Todo only: its calendar and account keep it. A
  /// recurring event can be hidden with every event of the same title.
  Future<void> hide(BuildContext context, AgendaEntry entry) async {
    final series = entry.recurring ? await askHideScope(context) : false;
    if (series == null || !context.mounted) return;
    try {
      await service.hideEvent(entry, series: series);
      if (context.mounted) {
        final messenger = ScaffoldMessenger.of(context);
        messenger.clearSnackBars();
        messenger.showSnackBar(
          SnackBar(
            persist: false,
            duration: const Duration(seconds: 6),
            showCloseIcon: true,
            content: Text('${series ? 'Serie nascosta' : 'Nascosto'} in Todo.'),
            action: SnackBarAction(
              label: 'Annulla',
              onPressed: () async {
                try {
                  await service.showHiddenEvent(
                    series ? agendaTitleKey(entry.title) : entry.key,
                  );
                  onChanged?.call();
                } catch (error) {
                  reportCaughtError('calendar_event_unhide', error);
                  if (context.mounted) {
                    _say(
                      context,
                      'Impossibile ripristinare: riprova da Calendari.',
                    );
                  }
                }
              },
            ),
          ),
        );
      }
    } catch (error) {
      reportCaughtError('calendar_event_hide', error);
      if (context.mounted) _say(context, 'Impossibile nascondere l\'evento.');
    }
  }

  /// "Modifica solo in Todo": the occurrence is copied into Todo's own
  /// calendar with the user's changes and the original is hidden here.
  /// Nothing is written to the original calendar or its account.
  Future<void> editInTodo(BuildContext context, AgendaEntry entry) async {
    final AgendaEventDraft? original;
    final AgendaCalendar? target;
    try {
      original = await service.draftFor(entry.instanceId);
      target = original == null ? null : await service.localCalendar();
    } catch (error) {
      reportCaughtError('calendar_copy_prepare', error);
      if (context.mounted) _say(context, 'Impossibile preparare la copia.');
      return;
    }
    if (!context.mounted) return;
    if (original == null || target == null) {
      _say(context, 'L\'evento non esiste più.');
      return;
    }
    // The meeting link survives in the notes even when the original kept
    // it only in its URL field.
    final link = entry.meeting?.url.toString();
    final notes = original.notes ?? '';
    final draft = await Navigator.of(context).push<AgendaEventDraft>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AgendaEventEditor(
          heading: 'Modifica solo in Todo',
          drafts: EditorDrafts(service.database),
          draftId: 'agenda:copy:${entry.instanceId}',
          writesViaPhone: service.writesViaPhone,
          loadTimeZones: service.canOpenInSystem ? service.timeZones : null,
          resolveTimeZone: service.canOpenInSystem
              ? service.resolveTimeZone
              : null,
          onSave: (draft) => service.copyInTodo(entry, draft),
          calendars: [target!],
          initialStart: original!.start,
          initialCalendarId: target.id,
          prefill: AgendaEventDraft(
            calendarId: target.id,
            title: original.title,
            start: original.start,
            end: original.end,
            allDay: original.allDay,
            location: original.location,
            notes: link == null || notes.contains(link)
                ? notes
                : [notes, link].where((part) => part.isNotEmpty).join('\n\n'),
          ),
          zoneLabel: zone,
        ),
      ),
    );
    if (draft == null || !context.mounted) return;
    try {
      if (context.mounted) {
        _say(
          context,
          'Copia salvata in Todo; l\'originale resta nel suo calendario, '
          'nascosto qui.',
        );
      }
    } catch (error) {
      reportCaughtError('calendar_copy_save', error);
      // Class and platform code only: the draft carries the user's text.
      if (context.mounted) _say(context, 'Impossibile salvare la copia.');
    }
  }
}

/// A booking read straight from Semble (build 289): read-only, with the
/// way to open Semble itself.
Future<void> showSembleBookingSheet(BuildContext context, AgendaEntry entry) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => Padding(
      key: const ValueKey('semble-booking-sheet'),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.title, style: Theme.of(sheetContext).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(
            '${longDayOfLabel(entry.start)} · '
            '${clockLabel(entry.start)}–${clockLabel(entry.end)}',
          ),
          const SizedBox(height: 12),
          Text(
            entry.isSembleCancelled
                ? 'Prenotazione annullata in Semble: l\'orario è di nuovo '
                      'libero. Resta visibile fino alla sua fine.'
                : 'Prenotazione letta direttamente da Semble, non ancora '
                      'arrivata nel calendario Google. Quando arriva, resta '
                      'solo quella. Il paziente si vede in Semble.',
          ),
          if (SembleLayer.shared.visitDna(entry)?.missed case final days?
              when days.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(missedVisitsLabel(days)),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              onPressed: () {
                Navigator.pop(sheetContext);
                launchUrl(
                  Uri.parse('https://app.semble.io'),
                  mode: LaunchMode.externalApplication,
                ).ignore();
              },
              child: const Text('Apri Semble'),
            ),
          ),
        ],
      ),
    ),
  );
}
