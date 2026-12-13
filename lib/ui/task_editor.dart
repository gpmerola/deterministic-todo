part of '../main.dart';

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    required this.task,
    required this.repository,
    this.embedded = false,
    this.onSaved,
    this.onDeleted,
    super.key,
  });

  final Task task;
  final TaskRepository repository;
  final bool embedded;
  final ValueChanged<Task>? onSaved;
  final VoidCallback? onDeleted;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  late final LinkTextEditingController title =
      LinkTextEditingController.fromMarkdown(
        widget.task.title,
        highlightSmartDates: true,
      );
  late final LinkTextEditingController notes =
      LinkTextEditingController.fromMarkdown(widget.task.notes);
  late final TextEditingController showDate = TextEditingController(
    text: widget.task.showDate,
  );
  late String recurrence = widget.task.recurrence ?? 'none';
  late String? projectId = widget.task.projectId;
  late String? projectSectionId = widget.task.sectionId;
  late int priority = widget.task.priority;
  bool dateExplicitlyCleared = false;

  /// Local "Mostra in agenda" flag; see AgendaTaskLinks.
  bool showInAgenda = false;
  late final agendaLinks = AgendaTaskLinks(widget.repository.db);
  bool saving = false;
  bool editingNotes = false;
  final notesFocus = FocusNode();
  late final activeProjects = widget.repository.activeProjects().watch();

  String? _sectionProject;
  Stream<List<ProjectSection>>? _sections;
  Stream<List<ProjectSection>>? get _sectionsForProject {
    final id = projectId;
    if (_sectionProject != id) {
      _sectionProject = id;
      _sections = id == null
          ? null
          : widget.repository.activeSections(id).watch();
    }
    return _sections;
  }

  bool allowClose = false;
  late Task baseline = widget.task;
  late final drafts = EditorDrafts(widget.repository.db);
  bool draftRestored = false;
  bool restoringDraft = false;
  Timer? draftTimer;
  Future<void> draftWork = Future.value();

  void _scheduleDraft() {
    draftTimer?.cancel();
    if (saving || restoringDraft || allowClose) return;
    draftTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(preserveDraft());
    });
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _scheduleDraft();
  }

  bool get _longNotes =>
      notes.text.length > 120 || '\n'.allMatches(notes.text).length >= 3;

  void _onEditorTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    notesFocus.addListener(_onEditorTextChanged);
    // Shared since build 366: the web Calendar shows flagged tasks too.
    if (isAndroidPlatform || kIsWeb) {
      unawaited(
        agendaLinks.isShown(widget.task).then((shown) {
          if (mounted) setState(() => showInAgenda = shown);
        }),
      );
    }
    title.addListener(_onEditorTextChanged);
    notes.addListener(_onEditorTextChanged);
    showDate.addListener(_onEditorTextChanged);
    unawaited(
      _restoreDraft().catchError((Object error) {
        // A corrupt draft must not block the editor, but losing it should
        // be visible in diagnostics: type only, never its text.
        return DiagnosticLogService.instance.event(
          'editor_draft_restore_failed',
          level: 'warning',
          fields: {'error_type': error.runtimeType.toString()},
        );
      }),
    );
  }

  Future<void> _restoreDraft() async {
    final draft = await drafts.read(widget.task.id);
    if (!mounted || draft == null || !_matchesTask(baseline)) return;
    // Read every field before touching the editor: a draft of the wrong
    // shape must leave it untouched instead of half restored.
    final ({
      Task baseline,
      String title,
      String? notes,
      String date,
      String recurrence,
      int priority,
      String? projectId,
      String? sectionId,
      bool dateCleared,
    })
    value;
    try {
      value = (
        baseline: Task.fromJson(
          Map<String, dynamic>.from(draft['baseline'] as Map),
        ),
        title: draft['title'] as String,
        notes: draft['notes'] as String?,
        date: draft['date'] as String? ?? '',
        recurrence: draft['recurrence'] as String,
        priority: draft['priority'] as int,
        projectId: draft['projectId'] as String?,
        sectionId: draft['sectionId'] as String?,
        dateCleared: draft['dateCleared'] == true,
      );
    } on Object {
      // Unreadable: it would fail on every opening and is useless anyway.
      await drafts.remove(widget.task.id);
      rethrow;
    }
    restoringDraft = true;
    try {
      setState(() {
        baseline = value.baseline;
        title.replaceMarkdown(value.title);
        notes.replaceMarkdown(value.notes);
        showDate.text = value.date;
        recurrence = value.recurrence;
        priority = value.priority;
        projectId = value.projectId;
        projectSectionId = value.sectionId;
        dateExplicitlyCleared = value.dateCleared;
        draftRestored = true;
      });
    } finally {
      // Otherwise later edits would never be saved as a draft again.
      restoringDraft = false;
    }
  }

  Future<bool> preserveDraft() async {
    draftTimer?.cancel();
    if (saving) return false;
    try {
      if (_matchesTask(baseline)) {
        await (draftWork = draftWork.then(
          (_) => drafts.remove(widget.task.id),
        ));
      } else {
        final value = <String, dynamic>{
          'schema': 1,
          'baseline': baseline.toJson(),
          'title': title.toMarkdown(),
          'notes': notes.toMarkdown(),
          'date': showDate.text,
          'recurrence': recurrence,
          'priority': priority,
          'projectId': projectId,
          'sectionId': projectSectionId,
          'dateCleared': dateExplicitlyCleared,
        };
        await (draftWork = draftWork.then(
          (_) => drafts.write(widget.task.id, value),
        ));
      }
      return true;
    } on Object {
      draftWork = Future.value();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Impossibile conservare la bozza. L’editor resta aperto.',
            ),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _closeWithDraft() async {
    if (!await preserveDraft() || !mounted) return;
    setState(() => allowClose = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  bool _matchesTask(Task task) =>
      !dateExplicitlyCleared &&
      title.toMarkdown() == task.title &&
      notes.toMarkdown().trim() == (task.notes ?? '').trim() &&
      showDate.text == (task.showDate ?? '') &&
      recurrence == (task.recurrence ?? 'none') &&
      projectId == task.projectId &&
      projectSectionId == task.sectionId &&
      priority == task.priority;

  @override
  void didUpdateWidget(covariant TaskEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.task.id != widget.task.id ||
        oldWidget.task.updatedAt == widget.task.updatedAt ||
        !_matchesTask(oldWidget.task) ||
        saving) {
      return;
    }
    baseline = widget.task;
    title.replaceMarkdown(widget.task.title);
    notes.replaceMarkdown(widget.task.notes);
    showDate.text = widget.task.showDate ?? '';
    recurrence = widget.task.recurrence ?? 'none';
    projectId = widget.task.projectId;
    projectSectionId = widget.task.sectionId;
    priority = widget.task.priority;
  }

  @override
  void dispose() {
    draftTimer?.cancel();
    title.dispose();
    notesFocus.dispose();
    notes.dispose();
    showDate.dispose();
    super.dispose();
  }

  Future<Task> _save() async {
    final elapsed = Stopwatch()..start();
    final hasSmartSyntax = const QuickAddParser()
        .recognizedSyntax(title.text)
        .isNotEmpty;
    if (hasSmartSyntax) {
      final parsed = parsePlannedQuickTask(title.text);
      title.text = parsed.title;
      if (!dateExplicitlyCleared && parsed.showDate != null) {
        showDate.text = parsed.showDate.toString();
      }
      if (parsed.recurrence != null) recurrence = parsed.recurrence!;
    }
    final plannedDate = plannedEditorDate(showDate.text);
    await widget.repository.updateDetails(
      baseline,
      title: title.toMarkdown(),
      notes: notes.text.trim().isEmpty ? null : notes.toMarkdown().trim(),
      showDate: plannedDate?.toString(),
      recurrence: recurrence == 'none' ? null : recurrence,
      priority: priority,
      projectId: projectId,
      sectionId: projectSectionId,
      updateProject: true,
    );
    final refreshed = await (widget.repository.db.select(
      widget.repository.db.tasks,
    )..where((row) => row.id.equals(widget.task.id))).getSingle();
    elapsed.stop();
    unawaited(
      DiagnosticLogService.instance.event(
        'interaction_latency',
        fields: {
          'interaction': 'task_edit_save',
          'outcome': 'success',
          'duration_ms': elapsed.elapsedMilliseconds,
        },
      ),
    );
    return refreshed;
  }

  Future<void> _commit() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final saved = await _save();
      baseline = saved;
      await draftWork;
      await drafts.remove(widget.task.id);
      if (!mounted) return;
      setState(() => allowClose = true);
      if (widget.embedded) {
        widget.onSaved?.call(saved);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message.toString()), showCloseIcon: true),
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Salvataggio non riuscito. Il testo resta nell’editor.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  KeyEventResult _submitTitleFromKeyboard(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter) ||
        HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    unawaited(_commit());
    return KeyEventResult.handled;
  }

  Future<void> _saveAndExportToCalendar() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final saved = await _save();
      final result = await CalendarService(
        widget.repository.db,
      ).exportTask(saved);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      baseline = saved;
      await draftWork;
      await drafts.remove(widget.task.id);
      if (!mounted) return;
      setState(() => allowClose = true);
      if (widget.embedded) {
        widget.onSaved?.call(saved);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text('Aggiunta a ${result.calendarName}'),
          showCloseIcon: true,
        ),
      );
    } on Object catch (error) {
      if (!mounted) return;
      final message = error is FormatException
          ? error.message.toString()
          : 'Impossibile aggiungere al calendario.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message), showCloseIcon: true));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.embedded || allowClose,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_closeWithDraft());
    },
    child: AnimatedPadding(
      duration: const Duration(milliseconds: 40),
      padding: EdgeInsets.only(
        bottom:
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          // Compact (460 px) for a short description; a long one gets most
          // of the screen: 460 px left about three lines of it visible.
          maxHeight: widget.embedded
              ? double.infinity
              : _longNotes
              ? (MediaQuery.sizeOf(context).height * 0.85).clamp(
                  460.0,
                  double.infinity,
                )
              : 460,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Focus(
                        key: const ValueKey('task-editor-title-keyboard'),
                        onKeyEvent: _submitTitleFromKeyboard,
                        child: TextField(
                          key: const ValueKey('task-editor-title'),
                          controller: title,
                          contextMenuBuilder: (context, state) =>
                              _linkMenu(title, state),
                          autofocus: !widget.embedded,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _commit(),
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            hintText: 'Cosa devi fare?',
                            prefixIcon: const Icon(Icons.check_circle_outline),
                            suffixIcon: notesFocus.hasFocus
                                ? null
                                : _linkButton(title),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _compactActions(),
                      EveningRoutineToggle(
                        db: widget.repository.db,
                        task: widget.task,
                      ),
                      const SizedBox(height: 8),
                      _notesField(),
                      if (draftRestored)
                        const Text(
                          'Bozza ripresa · non ancora salvata nell’attività',
                        ),
                      _projectFields(),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: StreamBuilder<List<OutboxEntry>>(
                      stream:
                          (widget.repository.db.select(
                                widget.repository.db.outboxEntries,
                              )..where(
                                (r) => r.entityId.equals(widget.task.id),
                              ))
                              .watch(),
                      builder: (context, snapshot) {
                        final pending = snapshot.data ?? [];
                        final conflict = pending.any(
                          (e) =>
                              e.lastError == 'intent_conflict' ||
                              e.lastError == 'purged_entity' ||
                              e.lastError == 'server_rejected',
                        );
                        final rejected = pending.any(
                          (e) => e.lastError == 'server_rejected',
                        );
                        final scheme = Theme.of(context).colorScheme;
                        // Nothing to say when everything is saved and sent
                        // (build 347): the line appears only while an edit
                        // waits for the server or needs a choice.
                        if (pending.isEmpty) return const SizedBox.shrink();
                        void history() => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ActivityHistoryView(
                              repository: widget.repository,
                              entityId: widget.task.id,
                            ),
                          ),
                        );
                        if (!conflict) {
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: IconButton(
                              tooltip:
                                  'Salvato sul dispositivo · da sincronizzare',
                              onPressed: history,
                              icon: const Icon(
                                Icons.cloud_upload_outlined,
                                size: 18,
                              ),
                            ),
                          );
                        }
                        return TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.error,
                          ),
                          icon: const Icon(Icons.sync_problem, size: 16),
                          label: Text(
                            rejected
                                ? 'Salvato sul dispositivo · rifiutato dal server'
                                : 'Serve una scelta · apri storico',
                          ),
                          onPressed: history,
                        );
                      },
                    ),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('task-editor-save'),
                    onPressed: saving ? null : _commit,
                    icon: const Icon(Icons.check),
                    label: Text(saving ? 'Salvataggio' : 'Salva'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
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
          // One date control: the chip shows it, its × removes it. A
          // separate "Senza data" chip beside "4 ott ×" read as two dates
          // (UI review, build 218).
          Expanded(
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: ActionChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(_compactDateLabel()),
                onPressed: _pickShowDate,
              ),
            ),
          ),
          // Also when the title implies a date ("domani"): × keeps the
          // task undated instead.
          if (showDate.text.isNotEmpty ||
              (!dateExplicitlyCleared && _titleImpliesDate))
            IconButton(
              key: const ValueKey('task-editor-no-date'),
              tooltip: 'Rimuovi data',
              visualDensity: VisualDensity.compact,
              onPressed: _clearShowDate,
              icon: const Icon(Icons.close, size: 18),
            ),
          taskPriorityMenu(
            effectivePriority: priority,
            onSelected: (v) => setState(() => priority = v),
          ),
          PopupMenuButton<String>(
            tooltip: 'Ripetizione',
            icon: Icon(
              Icons.repeat,
              color: recurrence == 'none'
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(context).colorScheme.primary,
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
                setState(() => recurrence = picked);
              }
            },
            itemBuilder: (context) => [
              for (final value in values)
                PopupMenuItem(
                  value: value,
                  child: Text(
                    value == 'none'
                        ? 'Mai'
                        : recurrenceSmartLabel(value, showDate.text),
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
              if (value == 'calendar') _saveAndExportToCalendar();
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

  Future<void> _deleteTask() async {
    if (saving) return;
    setState(() => saving = true);
    draftTimer?.cancel();
    try {
      await draftWork;
      await widget.repository.softDelete(widget.task);
      await drafts.remove(widget.task.id);
      if (mounted) setState(() => allowClose = true);
      if (!mounted) return;
      AppUndo.show(
        context,
        message: 'Spostata nel cestino',
        undo: () => widget.repository.restore(widget.task),
      );
      if (widget.embedded) {
        widget.onDeleted?.call();
      } else {
        Navigator.pop(context);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _notesField() {
    final linked = notes.links.isNotEmpty;
    final preview = linked && !editingNotes;
    if (preview) {
      void edit() {
        setState(() => editingNotes = true);
        notesFocus.requestFocus();
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: edit,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: LinkedText(
                  notes.toMarkdown(),
                  onHold: (index) {
                    final ordered = [...notes.links]
                      ..sort((a, b) => a.start.compareTo(b.start));
                    if (index < ordered.length) {
                      _manageLink(notes, ordered[index]);
                    }
                  },
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Modifica descrizione',
            icon: const Icon(Icons.edit_outlined),
            onPressed: edit,
          ),
        ],
      );
    }
    return TextField(
      key: const ValueKey('task-editor-description'),
      focusNode: notesFocus,
      controller: notes,
      contextMenuBuilder: (context, state) => _linkMenu(notes, state),
      minLines: 1,
      maxLines: null,
      decoration: InputDecoration(
        hintText: 'Aggiungi una descrizione o incolla un link…',
        border: InputBorder.none,
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (notesFocus.hasFocus) _linkButton(notes),
            if (linked)
              IconButton(
                tooltip: 'Fine modifica descrizione',
                icon: const Icon(Icons.check),
                onPressed: () {
                  notesFocus.unfocus();
                  notes.selection = TextSelection.collapsed(
                    offset: notes.text.length,
                  );
                  setState(() => editingNotes = false);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleAgenda() async {
    final next = !showInAgenda;
    await agendaLinks.setShown(widget.task, next);
    if (!mounted) return;
    setState(() => showInAgenda = next);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          next && showDate.text.isEmpty
              ? 'Compare nel Calendario quando avrà una data.'
              : next
              ? widget.task.seriesId != null
                    ? 'Tutta la serie compare nel Calendario.'
                    : 'L\'attività compare nel Calendario.'
              : 'Tolta dal Calendario.',
        ),
      ),
    );
  }

  /// The title carries date syntax that saving would apply (see [_save]).
  bool get _titleImpliesDate =>
      const QuickAddParser().recognizedSyntax(title.text).isNotEmpty &&
      parsePlannedQuickTask(title.text).showDate != null;

  String _compactDateLabel() {
    if (showDate.text.isEmpty) return 'Senza data';
    try {
      return taskDateLabel(CivilDate.parse(showDate.text), compact: true);
    } on FormatException {
      return 'Data';
    }
  }

  void _clearShowDate() {
    setState(() {
      showDate.clear();
      dateExplicitlyCleared = true;
    });
  }

  Future<void> _pickShowDate() async {
    final current = showDate.text.isEmpty
        ? AppClock.now()
        : CivilDate.parse(showDate.text).asLocalDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() {
        showDate.text = CivilDate.fromDateTime(picked).toString();
        dateExplicitlyCleared = false;
      });
    }
  }

  TextLink? _at(LinkTextEditingController c) => c.links
      .where(
        (l) =>
            c.selection.isValid &&
            c.selection.start < l.end &&
            c.selection.end >= l.start,
      )
      .firstOrNull;
  Widget _linkButton(LinkTextEditingController c) {
    final link = _at(c);
    return IconButton(
      tooltip: link == null ? 'Aggiungi link' : 'Gestisci link',
      icon: const Icon(Icons.link),
      onPressed: () =>
          link == null ? _addLinkToSelection(c) : _manageLink(c, link),
    );
  }

  Widget _linkMenu(LinkTextEditingController c, EditableTextState state) {
    final link = _at(c);
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: [
        if (link != null)
          for (final action in ['Modifica link', 'Copia link', 'Rimuovi link'])
            ContextMenuButtonItem(
              label: action,
              onPressed: () {
                state.hideToolbar();
                _manageLink(c, link, action);
              },
            ),
        ...state.contextMenuButtonItems,
      ],
    );
  }

  Future<void> _manageLink(
    LinkTextEditingController c,
    TextLink link, [
    String? action,
  ]) async {
    action ??= await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final a in ['Modifica link', 'Copia link', 'Rimuovi link'])
              ListTile(title: Text(a), onTap: () => Navigator.pop(ctx, a)),
          ],
        ),
      ),
    );
    if (!mounted || action == null || !c.links.contains(link)) return;
    if (action == 'Copia link') {
      await Clipboard.setData(ClipboardData(text: link.url));
      return;
    }
    if (action == 'Rimuovi link') {
      setState(() => c.removeLink(link));
      return;
    }
    final value = await showDialog<({String url, String label})>(
      context: context,
      builder: (_) => TaskLinkDialog(
        initialUrl: link.url,
        selectedText: c.text.substring(link.start, link.end),
      ),
    );
    if (value == null || !mounted || !c.links.contains(link)) return;
    c.selection = TextSelection(baseOffset: link.start, extentOffset: link.end);
    c.insertLink(value.url, label: value.label);
  }

  Future<void> _addLinkToSelection(LinkTextEditingController controller) async {
    final value = await showDialog<({String url, String label})>(
      context: context,
      builder: (_) => TaskLinkDialog(selectedText: controller.selectedText),
    );
    if (value == null || !mounted) return;
    if (!controller.insertLink(value.url, label: value.label)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Inserisci un indirizzo valido.'),
          showCloseIcon: true,
        ),
      );
    } else {
      setState(() {});
    }
  }

  Widget _projectFields() => StreamBuilder<List<Project>>(
    stream: activeProjects,
    builder: (context, projectSnapshot) => StreamBuilder<List<ProjectSection>>(
      stream: _sectionsForProject,
      builder: (context, sectionSnapshot) {
        final projects = projectSnapshot.data ?? const <Project>[];
        final sections = (sectionSnapshot.data ?? const <ProjectSection>[])
            .where((item) => item.projectId == projectId && !item.isArchived)
            .toList();
        final project = projects.where((p) => p.id == projectId).firstOrNull;
        return Row(
          children: [
            Expanded(
              child: taskProjectMenu(
                availableProjects: projects,
                effectiveProject: project?.id,
                onSelected: (v) => setState(() {
                  final next = v.isEmpty ? null : v;
                  if (next != projectId) projectSectionId = null;
                  projectId = next;
                }),
              ),
            ),
            if (project != null && sections.isNotEmpty) ...[
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  key: ValueKey((projectId, projectSectionId)),
                  isExpanded: true,
                  initialValue:
                      sections.any((item) => item.id == projectSectionId)
                      ? projectSectionId
                      : null,
                  decoration: const InputDecoration(labelText: 'Sezione'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Nessuna')),
                    for (final section in sections)
                      DropdownMenuItem(
                        value: section.id,
                        child: Text(section.name),
                      ),
                  ],
                  onChanged: projectId == null
                      ? null
                      : (value) => setState(() => projectSectionId = value),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}
