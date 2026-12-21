part of 'task_editor.dart';

/// Date, recurrence, priority, project and agenda controls of the task
/// editor (build 380: split out of task_editor.dart).
extension _TaskEditorPlanning on _TaskEditorState {
  /// The day a rule repeats from: the series' own for the rule it already
  /// has, the date being edited for a new one.
  String? _labelDate(String rule) => widget.repository.series.labelDate(
    baseline,
    recurrence: rule,
    showDate: showDate.text,
  );

  Widget _compactActions() {
    const basic = <String>[
      'none',
      'calendar:day:1',
      'calendar:week:1',
      'calendar:month:1',
    ];
    const extra = [
      'afterCompletion:day:1',
      'afterCompletion:week:1',
      'afterCompletion:month:1',
    ];
    final values = [...basic, if (!basic.contains(recurrence)) recurrence];
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          // One date control: the chip shows it, its × removes it (inside
          // the chip since build 380; before, a separate button beside it).
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: InputChip(
                  key: const ValueKey('task-editor-date'),
                  avatar: const Icon(Icons.calendar_today_outlined, size: 18),
                  label: Text(_compactDateLabel()),
                  onPressed: _pickShowDate,
                  // Also when the title implies a date ("domani"): × keeps
                  // the task undated instead.
                  onDeleted:
                      showDate.text.isNotEmpty ||
                          (!dateExplicitlyCleared && _titleImpliesDate)
                      ? _clearShowDate
                      : null,
                  deleteButtonTooltipMessage: 'Rimuovi data',
                  deleteIcon: const Icon(
                    Icons.close,
                    key: ValueKey('task-editor-no-date'),
                    size: 16,
                  ),
                ),
              ),
            ),
          ),
          taskPriorityMenu(
            effectivePriority: priority,
            onSelected: (v) => _set(() => priority = v),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('task-editor-recurrence'),
            tooltip: 'Ripetizione',
            // The rule beside the icon once set (build 380): "Ogni lunedì"
            // without opening the menu.
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.repeat,
                    color: recurrence == 'none'
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(context).colorScheme.primary,
                  ),
                  if (recurrence != 'none') ...[
                    const SizedBox(width: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 110),
                      child: Text(
                        recurrenceSmartLabel(
                          recurrence,
                          _labelDate(recurrence),
                        ),
                        key: const ValueKey('task-editor-recurrence-label'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: Theme.of(context).colorScheme.primary,
                            ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            onSelected: (value) async {
              final picked = value == 'custom'
                  ? await showModalBottomSheet<String>(
                      context: context,
                      builder: (ctx) => SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final v in extra)
                              ListTile(
                                title: Text(
                                  recurrenceSmartLabel(v, showDate.text),
                                ),
                                onTap: () => Navigator.pop(ctx, v),
                              ),
                          ],
                        ),
                      ),
                    )
                  : value;
              if (mounted && picked != null) {
                _set(() => recurrence = picked);
              }
            },
            itemBuilder: (context) => [
              for (final value in values)
                PopupMenuItem(
                  value: value,
                  child: Text(
                    value == 'none'
                        ? 'Mai'
                        : recurrenceSmartLabel(value, _labelDate(value)),
                  ),
                ),
              const PopupMenuItem(
                value: 'custom',
                child: Text('Personalizzata'),
              ),
            ],
          ),
          PopupMenuButton<String>(
            tooltip: 'Altre azioni',
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'delete') unawaited(_deleteTask());
              if (value == 'calendar') _commit(exportToCalendar: true);
              if (value == 'agenda') unawaited(_toggleAgenda());
              if (value == 'history') {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ActivityHistoryView(
                      repository: widget.repository,
                      entityId: widget.task.id,
                    ),
                  ),
                );
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'history',
                child: Text('Storico attività'),
              ),
              if (isAndroidPlatform || kIsWeb)
                CheckedPopupMenuItem(
                  key: const ValueKey('task-show-in-agenda'),
                  value: 'agenda',
                  checked: showInAgenda,
                  child: const Text('Mostra nel Calendario'),
                ),
              if (isAndroidPlatform)
                const PopupMenuItem(
                  value: 'calendar',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.event_available_outlined),
                    title: Text('Aggiungi a Google Calendar'),
                  ),
                ),
              const PopupMenuDivider(),
              PopupMenuItem(
                key: const ValueKey('task-editor-delete'),
                value: 'delete',
                enabled: !saving,
                child: Text(
                  'Cestino',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ),
          if (!widget.embedded)
            IconButton(
              tooltip: 'Chiudi',
              visualDensity: VisualDensity.compact,
              onPressed: saving ? null : _closeWithDraft,
              icon: const Icon(Icons.keyboard_arrow_down),
            ),
        ],
      ),
    );
  }
}
