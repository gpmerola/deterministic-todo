import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/agent_proposal.dart';
import '../domain/ai_proposal.dart';
import '../domain/clock.dart';
import '../domain/link_syntax.dart';
import '../domain/task.dart';
import '../services/diagnostic_log_service.dart';
import 'agent_proposals_view.dart';
import 'app_style.dart';
import 'app_undo.dart';
import 'completion_hold.dart';
import 'display_dates.dart';
import 'linked_text.dart';
import 'notice.dart';
import 'priority_color.dart';
import 'task_editor.dart';
import 'views/projects_view.dart';

/// Lines of description shown in lists: all of them, up to 20 (user request,
/// build 426; 6 from build 324). The editor always shows all of it.
const notesPreviewLines = 20;

/// Description as shown in lists: blank lines and trailing spaces removed, so
/// the preview lines carry content. The stored notes are never changed.
String? notesPreview(String? notes) {
  final lines = (notes ?? '')
      .split('\n')
      .map((line) => line.trimRight())
      .where((line) => line.trim().isNotEmpty);
  final preview = lines.join('\n');
  return preview.isEmpty ? null : preview;
}

class TaskTile extends StatefulWidget {
  const TaskTile({
    required this.task,
    required this.repository,
    this.showDateMetadata = true,
    this.recurrenceAsMark = false,
    this.dense = false,
    this.highlightRemote = false,
    this.onSelected,
    this.onCompleted,
    this.highlight = const [],
    this.project,
    super.key,
  });

  /// The task's project, named with its dot in search results (build 381).
  final Project? project;

  /// Search words emphasised in the title and description (build 380).
  final List<String> highlight;
  final Task task;
  final TaskRepository repository;
  final bool showDateMetadata;

  /// A «↻» beside the title instead of the whole rule on its own line: in
  /// Prossime the heading already gives the day (build 427).
  final bool recurrenceAsMark;
  final bool dense;
  final bool highlightRemote;
  final VoidCallback? onSelected;

  /// After the completion was saved and its row has closed.
  final VoidCallback? onCompleted;

  @override
  State<TaskTile> createState() => _TaskTileState();
}

class _TaskTileState extends State<TaskTile> {
  static const _completionConfirmationDuration = Duration(milliseconds: 200);
  static const _completionCollapseDuration = Duration(milliseconds: 170);

  bool confirmingCompletion = false;
  bool leavingAfterCompletion = false;
  bool deleteThresholdFeedbackSent = false;
  Future<void>? pendingDeletion;

  @override
  void dispose() {
    // Dismissed and removed before onDismissed: never keep a stale row.
    if (pendingDeletion != null) {
      CompletionHold.of(widget.repository).release(widget.task.id);
    }
    super.dispose();
  }

  String? get _seriesDate => widget.repository.series.labelDate(widget.task);

  Future<void> _setCompleted(bool completed) async {
    if (confirmingCompletion || leavingAfterCompletion) return;
    final elapsed = Stopwatch()..start();
    if (!completed) {
      await widget.repository.setCompleted(widget.task, false);
      elapsed.stop();
      return;
    }
    final onCompleted = widget.onCompleted;
    setState(() => confirmingCompletion = true);
    unawaited(HapticFeedback.lightImpact());
    // Written at the tap: quitting right after it must not lose it (build
    // 271). The lists keep this row until the animation ends.
    final hold = CompletionHold.of(widget.repository)..hold(widget.task);
    final CivilDate? nextDate;
    try {
      final write = widget.repository.setCompleted(widget.task, true)..ignore();
      // Keep the check visible without moving the row. Only after the user
      // has perceived the confirmation do the surrounding rows close the gap.
      await Future<void>.delayed(_completionConfirmationDuration);
      if (mounted) setState(() => leavingAfterCompletion = true);
      await Future<void>.delayed(_completionCollapseDuration);
      nextDate = await write;
    } on Object catch (error) {
      // Not saved: the row comes back as it was, and can be tried again.
      if (mounted) {
        setState(() {
          confirmingCompletion = false;
          leavingAfterCompletion = false;
        });
        ScaffoldMessenger.of(context).notice(
          error is UnknownRecurrenceException
              ? '$error'
              : 'Completamento non salvato. Riprova.',
        );
      }
      return;
    } finally {
      hold.release(widget.task.id);
    }
    elapsed.stop();
    unawaited(
      DiagnosticLogService.instance.event(
        'interaction_latency',
        fields: {
          'interaction': 'task_complete',
          'outcome': 'success',
          'duration_ms': elapsed.elapsedMilliseconds,
        },
      ),
    );
    if (mounted) {
      AppUndo.show(
        context,
        message: nextDate == null
            ? 'Attività completata'
            : 'Completata · prossima: ${longDayLabel(nextDate).toLowerCase()}',
        undo: () => widget.repository.undoCompletion(widget.task),
        duration: const Duration(seconds: 2),
      );
    }
    onCompleted?.call();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: taskAccessibilityLabel(widget.task, seriesDate: _seriesDate),
    child: ClipRect(
      child: AnimatedAlign(
        key: ValueKey('completion-collapse-${widget.task.id}'),
        duration: _completionCollapseDuration,
        curve: Curves.easeInOutCubic,
        alignment: Alignment.topCenter,
        heightFactor: leavingAfterCompletion ? 0 : 1,
        child: Dismissible(
          key: ValueKey('dismiss-${widget.task.id}'),
          direction: DismissDirection.endToStart,
          dismissThresholds: const {DismissDirection.endToStart: 0.72},
          movementDuration: const Duration(milliseconds: 220),
          resizeDuration: const Duration(milliseconds: 260),
          background: const SizedBox.shrink(),
          secondaryBackground: Container(
            color: Theme.of(context).colorScheme.errorContainer,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 22),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Text(
                  'Cestino',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          onUpdate: (details) {
            if (details.progress >= 0.72 && !deleteThresholdFeedbackSent) {
              deleteThresholdFeedbackSent = true;
              unawaited(HapticFeedback.mediumImpact());
            } else if (details.progress < 0.12) {
              deleteThresholdFeedbackSent = false;
            }
          },
          // Written when the swipe ends, before the row closes (build 273);
          // the lists keep the row until then, as for completion.
          confirmDismiss: (_) async {
            CompletionHold.of(widget.repository).hold(widget.task);
            pendingDeletion = widget.repository.softDelete(widget.task);
            return true;
          },
          onDismissed: (_) {
            final deletion =
                pendingDeletion ?? widget.repository.softDelete(widget.task);
            CompletionHold.of(widget.repository).release(widget.task.id);
            if (!context.mounted) return;
            AppUndo.show(
              context,
              message: 'Spostata nel cestino',
              undo: () async {
                await deletion;
                await widget.repository.restore(widget.task);
              },
            );
            unawaited(deletion);
          },
          child: AnimatedContainer(
            key: ValueKey('task-surface-${widget.task.id}'),
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: widget.highlightRemote
                  ? Theme.of(
                      context,
                    ).colorScheme.primaryContainer.withValues(alpha: 0.55)
                  : widget.task.priority == 1
                  ? Colors.transparent
                  : priorityColor(
                      widget.task.priority,
                    ).withValues(alpha: 0.035),
              borderRadius: AppRadius.row,
            ),
            // In front, so the band never moves the text (build 407).
            foregroundDecoration: BoxDecoration(
              // The assistant's colour wins the band; the circle keeps the
              // priority colour.
              border: agentOriginLabel(widget.task.externalSource) != null
                  ? const Border(
                      left: BorderSide(color: AppColors.aiTask, width: 5),
                    )
                  : widget.task.priority == 1
                  ? null
                  : Border(
                      left: BorderSide(
                        color: priorityColor(widget.task.priority),
                        width: 3,
                      ),
                    ),
              borderRadius: AppRadius.row,
            ),
            child: Material(
              type: MaterialType.transparency,
              borderRadius: AppRadius.row,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onSecondaryTapDown: (details) =>
                    _showDesktopMenu(details.globalPosition),
                child: Theme(
                  key: ValueKey('task-row-feedback-${widget.task.id}'),
                  data: Theme.of(context).copyWith(
                    highlightColor: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.07),
                    splashColor: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.035),
                    hoverColor: Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.025),
                  ),
                  child: ListTile(
                    dense:
                        widget.dense || MediaQuery.sizeOf(context).width >= 900,
                    visualDensity:
                        widget.dense || MediaQuery.sizeOf(context).width >= 900
                        ? const VisualDensity(vertical: -2)
                        : null,
                    leading: GestureDetector(
                      key: const ValueKey('completion-no-swipe-zone'),
                      behavior: HitTestBehavior.opaque,
                      // A horizontal gesture that starts on the completion target
                      // belongs to this control, never to the parent Dismissible.
                      onHorizontalDragStart: (_) {},
                      child: Semantics(
                        label:
                            'Completa ${markdownToPlainText(widget.task.title)}',
                        child: Checkbox(
                          key: const ValueKey('task-checkbox'),
                          value:
                              confirmingCompletion ||
                              widget.task.status == TaskStatus.completed.name,
                          onChanged: (value) => _setCompleted(value ?? false),
                          shape: const CircleBorder(),
                          activeColor: Colors.green,
                          checkColor: Colors.white,
                          side: BorderSide(
                            color: priorityColor(widget.task.priority),
                            width: widget.task.priority == 1 ? 1.5 : 2.5,
                          ),
                        ),
                      ),
                    ),
                    title: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 120),
                      curve: Curves.easeOutCubic,
                      style: DefaultTextStyle.of(context).style.copyWith(
                        color: confirmingCompletion
                            ? Theme.of(context).colorScheme.onSurfaceVariant
                            : null,
                        decoration: confirmingCompletion
                            ? TextDecoration.lineThrough
                            : TextDecoration.none,
                      ),
                      child: _title(),
                    ),
                    subtitle: _subtitle(widget.task),
                    // No ⋮ on every row since build 346: long press (or
                    // right click on desktop) opens the same actions.
                    onTap: confirmingCompletion
                        ? null
                        : widget.onSelected ?? _showEditor,
                    onLongPress: confirmingCompletion
                        ? null
                        : () => unawaited(_showMobileMenu()),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _title() {
    final title = LinkedText(widget.task.title, highlight: widget.highlight);
    if (!widget.recurrenceAsMark || widget.task.recurrence == null) {
      return title;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(child: title),
        const SizedBox(width: 6),
        // The row's own label already reads the rule aloud.
        ExcludeSemantics(
          child: Text(
            '↻',
            key: const ValueKey('task-recurrence-mark'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget? _subtitle(Task task) {
    final overdue = overdueLabel(task, CivilDate.fromDateTime(AppClock.now()));
    final metadata = [
      if (overdue == null && widget.showDateMetadata && task.showDate != null)
        shortDayLabel(CivilDate.parse(task.showDate!)),
      if (task.recurrence != null && !widget.recurrenceAsMark)
        '↻ ${recurrenceSmartLabel(task.recurrence, _seriesDate)}',
    ];
    final project = widget.project;
    if (project != null) {
      metadata.insert(0, markdownToPlainText(project.name));
    }
    // Build 385: a task approved from an assistant's proposal always says
    // so, never mistaken for one the user wrote.
    final agent = agentOriginLabel(task.externalSource);
    // Its links and service lines stay in the editor (build 406).
    // The deadline comes first: the end of the line may be cut (build 408).
    final deadline = proposalDeadline(task.notes);
    final words = proposalDeadlineWords(task.notes);
    final notes = notesPreview(
      agent == null
          ? task.notes
          : [
              if (deadline != null)
                'Entro ${shortDayLabel(deadline)}'
              else if (words != null)
                'Scadenza: $words',
              proposalSummary(task.notes, deadline: false),
            ].where((part) => part.isNotEmpty).join(' · '),
    );
    if ((notes == null || notes.isEmpty) &&
        metadata.isEmpty &&
        overdue == null &&
        agent == null) {
      return null;
    }
    final secondaryStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // One line for the mark and the summary (build 406).
        if (agent != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Row(
              children: [
                AgentOriginBadge(agent, key: ValueKey('task-agent-${task.id}')),
                const SizedBox(width: 6),
                if (notes != null)
                  Expanded(
                    child: LinkedText(
                      notes,
                      highlight: widget.highlight,
                      style: secondaryStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          )
        else if (notes != null && notes.isNotEmpty)
          LinkedText(
            notes,
            highlight: widget.highlight,
            style: secondaryStyle,
            maxLines: notesPreviewLines,
            overflow: TextOverflow.ellipsis,
          ),
        if (metadata.isNotEmpty || overdue != null)
          Text.rich(
            TextSpan(
              children: [
                if (overdue != null)
                  TextSpan(
                    text: overdue,
                    style: TextStyle(
                      color: Theme.of(
                        context,
                      ).colorScheme.error.withValues(alpha: 0.85),
                    ),
                  ),
                if (overdue != null && metadata.isNotEmpty)
                  const TextSpan(text: ' · '),
                if (project != null)
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ProjectDot(
                        project.color,
                        size: 8,
                        key: ValueKey('task-project-dot-${task.id}'),
                      ),
                    ),
                  ),
                TextSpan(text: metadata.join(' · ')),
              ],
            ),
            key: overdue == null ? null : ValueKey('task-overdue-${task.id}'),
            style: secondaryStyle,
          ),
      ],
    );
  }

  Future<void> _showEditor() {
    final elapsed = Stopwatch()..start();
    var logged = false;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 45),
        reverseDuration: Duration(milliseconds: 25),
      ),
      builder: (_) {
        if (!logged) {
          logged = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            elapsed.stop();
            unawaited(
              DiagnosticLogService.instance.event(
                'interaction_latency',
                fields: {
                  'interaction': 'editor_open',
                  'outcome': 'visible',
                  'duration_ms': elapsed.elapsedMilliseconds,
                },
              ),
            );
          });
        }
        return TaskEditor(task: widget.task, repository: widget.repository);
      },
    );
  }

  Future<void> _runAction(String action) async {
    if (action == 'edit') return _showEditor();
    if (action == 'complete') {
      await _setCompleted(true);
    } else if (action == 'delete') {
      await widget.repository.softDelete(widget.task);
      if (!mounted) return;
      AppUndo.show(
        context,
        message: 'Spostata nel cestino',
        undo: () => widget.repository.restore(widget.task),
      );
    }
  }

  Future<void> _showDesktopMenu(Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(value: 'edit', child: Text('Modifica')),
        PopupMenuItem(value: 'complete', child: Text('Completa')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'delete', child: Text('Cestino')),
      ],
    );
    if (action != null) await _runAction(action);
  }

  Future<void> _showMobileMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 45),
        reverseDuration: Duration(milliseconds: 25),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Modifica'),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.check_circle_outline),
              title: const Text('Completa'),
              onTap: () => Navigator.pop(context, 'complete'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Cestino'),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action != null) await _runAction(action);
  }
}

/// [seriesDate]: the day the repetition is worded from, when it differs from
/// the date of this occurrence.
String taskAccessibilityLabel(Task task, {String? seriesDate}) {
  final details = <String>[
    markdownToPlainText(task.title),
    task.priority == 1 ? 'Nessuna priorità' : 'Priorità P${5 - task.priority}',
    if (task.showDate != null) 'Data ${task.showDate}',
    if (task.recurrence != null)
      'Ripetizione ${recurrenceSmartLabel(task.recurrence, seriesDate ?? task.showDate)}',
  ];
  return details.join(', ');
}

/// "Ieri", "3 giorni fa", then "dal 27 nov" for an open task whose day has
/// passed (builds 350, 380): how long it has been waiting, without opening
/// it. Null when not overdue.
String? overdueLabel(Task task, CivilDate today) {
  final showDate = task.showDate;
  if (showDate == null || task.status == TaskStatus.completed.name) {
    return null;
  }
  final CivilDate date;
  try {
    date = CivilDate.parse(showDate);
  } on FormatException {
    return null;
  }
  return overdueDayLabel(date, today: today);
}
