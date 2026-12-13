part of '../main.dart';

/// Saving, calendar export and deletion of the task editor (build 380:
/// split out of task_editor.dart).
extension _TaskEditorSave on _TaskEditorState {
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
    _set(() => saving = true);
    try {
      final saved = await _save();
      baseline = saved;
      await draftWork;
      await drafts.remove(widget.task.id);
      if (!mounted) return;
      _set(() => allowClose = true);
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
      if (mounted) _set(() => saving = false);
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
    _set(() => saving = true);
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
      _set(() => allowClose = true);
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
      if (mounted) _set(() => saving = false);
    }
  }
}
