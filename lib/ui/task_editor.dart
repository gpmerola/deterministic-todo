import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/editor_drafts.dart';
import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/agent_proposal.dart';
import '../domain/ai_proposal.dart';
import '../domain/clock.dart';
import '../domain/email_draft.dart';
import '../domain/quick_add_parser.dart';
import '../domain/task.dart';
import '../domain/task_planning.dart';
import '../services/diagnostic_log_service.dart';
import '../services/email_replies.dart';
import '../services/platform_runtime_native.dart'
    if (dart.library.js_interop) '../services/platform_runtime_web.dart';
import '../services/task_editor_session.dart';
import 'activity_history_view.dart';
import 'agent_proposals_view.dart';
import 'app_undo.dart';
import 'email_reply_card.dart';
import 'evening_routine_toggle.dart';
import 'link_text_editing_controller.dart';
import 'linked_text.dart';
import 'notice.dart';
import 'project_card_link.dart';
import 'shell/app_services_scope.dart';
import 'task_context.dart';
import 'task_controls.dart';
import 'task_link_dialog.dart';

part 'task_editor_details.dart';
part 'task_editor_planning.dart';
part 'task_editor_save.dart';

class TaskEditor extends StatefulWidget {
  const TaskEditor({
    required this.task,
    required this.repository,
    this.embedded = false,
    this.onSaved,
    this.onDeleted,
    this.emailReplies,
    super.key,
  });

  final Task task;
  final TaskRepository repository;
  final bool embedded;
  final ValueChanged<Task>? onSaved;
  final VoidCallback? onDeleted;

  /// Only tests give one; the app's comes from [AppServicesScope].
  final EmailReplies? emailReplies;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

abstract class TaskEditorHandle extends State<TaskEditor> {
  Future<bool> preserveDraft();
}

class _TaskEditorState extends TaskEditorHandle {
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
  late final session = TaskEditorSession(widget.repository);
  late final agendaLinks = session.links;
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
  late final drafts = session.drafts;

  /// Created once: a stream built in [build] re-ran its query at every
  /// keystroke (build 380).
  late final Stream<List<OutboxEntry>> pendingChanges = session.pending(
    widget.task.id,
  );
  late final fromEmail = widget.task.externalSource == emailTaskSource;
  late final emailReplies = fromEmail
      ? widget.emailReplies ??
            context
                .getInheritedWidgetOfExactType<AppServicesScope>()
                ?.services
                .emailReplies
      : null;

  /// A reply is waiting: the editor shows the summary and the reply, the
  /// rest of the task is behind «Dettagli». Known from the note before the
  /// draft is read, so the page does not change shape while it opens.
  late bool replyWaiting =
      emailReplies != null &&
      (widget.task.notes ?? '').contains(emailDraftReadyNote);
  bool showDetails = false;

  /// Not yet accepted: saving accepts it, so the button is always there.
  late final proposal = isProposal(widget.task.status);
  bool get _replyFirst => replyWaiting && !showDetails;
  bool draftRestored = false;
  bool restoringDraft = false;
  final draftQueue = DraftQueue();

  void _scheduleDraft() {
    draftQueue.cancel();
    if (saving || restoringDraft || allowClose) return;
    draftQueue.schedule(() {
      unawaited(preserveDraft());
    });
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _scheduleDraft();
  }

  /// [setState] for the editor's `part` extensions.
  void _set(VoidCallback fn) => setState(fn);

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

  @override
  Future<bool> preserveDraft() async {
    draftQueue.cancel();
    if (saving) return false;
    try {
      final value = _matchesTask(baseline)
          ? null
          : <String, dynamic>{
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
      await draftQueue.enqueue(() => drafts.persist(widget.task.id, value));
      return true;
    } on Object {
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
    draftQueue.cancel();
    title.dispose();
    notesFocus.dispose();
    notes.dispose();
    showDate.dispose();
    super.dispose();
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
              : _longNotes || replyWaiting
              ? (MediaQuery.sizeOf(context).height * 0.85).clamp(
                  460.0,
                  double.infinity,
                )
              : 460,
        ),
        // Ctrl/Cmd+Invio saves from any field, the description included;
        // Esc keeps closing with the draft preserved (build 380).
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(
              LogicalKeyboardKey.enter,
              control: true,
            ): () =>
                unawaited(_commit()),
            const SingleActivator(LogicalKeyboardKey.enter, meta: true): () =>
                unawaited(_commit()),
            const SingleActivator(
              LogicalKeyboardKey.numpadEnter,
              control: true,
            ): () =>
                unawaited(_commit()),
          },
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
                        // Build 385: where an assistant's task came from.
                        if (agentOriginLabel(widget.task.externalSource)
                            case final agent? when !_replyFirst)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Tooltip(
                                message: fromEmail
                                    ? 'Creata dall\'AI da un\'email ricevuta'
                                    : 'Proposta da $agent e approvata da te in '
                                          '«Da approvare»',
                                child: AgentOriginBadge(
                                  agent,
                                  prefix: fromEmail
                                      ? 'Creata da '
                                      : 'Proposta da ',
                                  key: const ValueKey('task-editor-agent'),
                                ),
                              ),
                            ),
                          ),
                        Focus(
                          key: const ValueKey('task-editor-title-keyboard'),
                          onKeyEvent: _submitTitleFromKeyboard,
                          child: TextField(
                            key: const ValueKey('task-editor-title'),
                            controller: title,
                            contextMenuBuilder: (context, state) =>
                                _linkMenu(title, state),
                            // An email task is opened to be read first.
                            autofocus: !widget.embedded && !fromEmail,
                            minLines: 1,
                            maxLines: 3,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _commit(),
                            textCapitalization: TextCapitalization.sentences,
                            style: _replyFirst
                                ? Theme.of(context).textTheme.titleMedium
                                : null,
                            decoration: InputDecoration(
                              hintText: 'Cosa devi fare?',
                              border: _replyFirst ? InputBorder.none : null,
                              isDense: _replyFirst,
                              suffixIcon: notesFocus.hasFocus || _replyFirst
                                  ? null
                                  : _linkButton(title),
                            ),
                          ),
                        ),
                        if (_replyFirst)
                          _emailSummary()
                        else ...[
                          const SizedBox(height: 6),
                          _compactActions(),
                          EveningRoutineToggle(
                            routine: session.routine,
                            task: widget.task,
                            compatible: recurrence != 'none',
                          ),
                          const SizedBox(height: 8),
                          _notesField(),
                        ],
                        if (emailReplies case final replies?)
                          EmailReplyCard(
                            key: const ValueKey('task-editor-reply'),
                            replies: replies,
                            task: widget.task,
                            repository: widget.repository,
                            onReady: (ready) {
                              if (mounted && ready != replyWaiting) {
                                setState(() => replyWaiting = ready);
                              }
                            },
                            onSent: _closeAnswered,
                          ),
                        if (replyWaiting) _detailsToggle(),
                        if (draftRestored)
                          const Text(
                            'Bozza ripresa · non ancora salvata nell’attività',
                          ),
                        if (!_replyFirst) _projectFields(),
                        if (!_replyFirst)
                          TaskContext(
                            db: widget.repository.db,
                            title: title.text,
                            projectId: projectId,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: StreamBuilder<List<OutboxEntry>>(
                        stream: pendingChanges,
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
                    // Salva only once something changed (build 380); the
                    // arrow beside the actions keeps closing the sheet.
                    if (saving ||
                        !_matchesTask(baseline) ||
                        (proposal && !_replyFirst))
                      FilledButton.icon(
                        key: const ValueKey('task-editor-save'),
                        onPressed: saving ? null : _commit,
                        icon: const Icon(Icons.check),
                        label: Text(
                          saving
                              ? 'Salvataggio'
                              : proposal
                              ? 'Aggiungi'
                              : 'Salva',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
