part of 'task_editor.dart';

/// Description, links, show date and project fields of the task editor
/// (build 380: split out of task_editor.dart).
extension _TaskEditorDetails on _TaskEditorState {
  Future<void> _deleteTask() async {
    if (saving) return;
    _set(() => saving = true);
    draftQueue.cancel();
    try {
      await draftQueue.pending;
      await widget.repository.softDelete(widget.task);
      await drafts.remove(widget.task.id);
      if (mounted) _set(() => allowClose = true);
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
      if (mounted) _set(() => saving = false);
    }
  }

  /// What the email said, above the reply.
  Widget _emailSummary() {
    final text = emailSummary(notes.toMarkdown());
    if (text.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: LinkedText(
          text,
          key: const ValueKey('task-editor-email-summary'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _detailsToggle() => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      key: const ValueKey('task-editor-details'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.only(right: 12),
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      onPressed: () => _set(() => showDetails = !showDetails),
      icon: Icon(showDetails ? Icons.expand_less : Icons.expand_more, size: 18),
      label: Text(showDetails ? 'Meno' : 'Data, note e progetto'),
    ),
  );

  /// The reply left and the task is completed. Edits of the task not yet
  /// saved stay as its draft.
  Future<void> _closeAnswered() async {
    if (!widget.embedded) return _closeWithDraft();
    if (await preserveDraft() && mounted) widget.onDeleted?.call();
  }

  Widget _notesField() {
    final linked = notes.links.isNotEmpty;
    final preview = linked && !editingNotes;
    if (preview) {
      void edit() {
        _set(() => editingNotes = true);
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
        hintText: 'Descrizione',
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
                  _set(() => editingNotes = false);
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
    _set(() => showInAgenda = next);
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
      return taskDateLabel(CivilDate.parse(showDate.text));
    } on FormatException {
      return 'Data';
    }
  }

  void _clearShowDate() {
    _set(() {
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
      _set(() {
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
      _set(() => c.removeLink(link));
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
      ScaffoldMessenger.of(context).notice('Inserisci un indirizzo valido.');
    } else {
      _set(() {});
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
                onSelected: (v) => _set(() {
                  final next = v.isEmpty ? null : v;
                  if (next != projectId) projectSectionId = null;
                  projectId = next;
                }),
              ),
            ),
            if (project != null)
              ProjectCardLink(
                db: widget.repository.db,
                projectId: project.id,
                compact: true,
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
                      : (value) => _set(() => projectSectionId = value),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}
