import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/editor_drafts.dart';
import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/ai_proposal.dart';
import '../domain/email_draft.dart';
import '../services/ai_settings.dart';
import '../services/email_replies.dart';
import 'ai_settings_view.dart';
import 'app_style.dart';
import 'app_undo.dart';
import 'confirm_dialog.dart';
import 'notice.dart';

/// The reply the assistant wrote for a task born from an email: the user
/// reads it, corrects it or says in two words what to answer, and sends it.
/// Nothing leaves without «Invia» and its confirmation; a sent reply
/// completes the task.
class EmailReplyCard extends StatefulWidget {
  const EmailReplyCard({
    required this.task,
    required this.repository,
    required this.replies,
    this.onReady,
    this.onSent,
    super.key,
  });

  final Task task;
  final TaskRepository repository;
  final EmailReplies replies;

  /// Whether there is a reply to write, known after each reading.
  final ValueChanged<bool>? onReady;

  /// The reply left and the task is completed: the editor can close.
  final VoidCallback? onSent;

  @override
  State<EmailReplyCard> createState() => _EmailReplyCardState();
}

class _EmailReplyCardState extends State<EmailReplyCard> {
  EmailReplies get replies => widget.replies;
  late final edits = EditorDrafts(widget.repository.db);
  late final editId = 'email:${widget.task.id}';
  final body = TextEditingController();
  final note = TextEditingController();
  final queue = DraftQueue();
  EmailDraft? draft;
  bool loading = true;
  bool failed = false;
  bool busy = false;
  bool rewriting = false;

  /// «Funzioni AI» is on; unknown counts as on.
  bool aiOn = true;
  bool replyAll = true;
  bool showRecipients = false;

  /// A reply still to write stays one button until it is asked for.
  bool writing = false;

  /// The text before the last rewriting, to go back to.
  String? previous;

  /// Shown here: a notice would stay hidden behind the editor's sheet.
  String? problem;
  bool missingKey = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_readSwitch());
  }

  @override
  void dispose() {
    queue.cancel();
    if (draft?.status == EmailDraftStatus.ready) unawaited(_saveEdit());
    body.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _readSwitch() async {
    if (replies.rewrite == null) return;
    try {
      final on = await replies.aiEnabled?.call() ?? true;
      if (mounted && on != aiOn) setState(() => aiOn = on);
    } on Object {
      // Only the field for the AI depends on it.
    }
  }

  Future<void> _load() async {
    try {
      final found = await replies.remote.read(widget.task.id);
      final edited = found == null ? null : (await edits.read(editId))?['body'];
      if (!mounted) return;
      setState(() {
        loading = failed = false;
        draft = found;
        final blank = found?.isBlank ?? false;
        if (found != null) {
          body.text = edited is String
              ? edited
              : blank
              ? ''
              : found.body;
        }
        writing = !blank || body.text.trim().isNotEmpty;
      });
      widget.onReady?.call(writing && found?.status == EmailDraftStatus.ready);
    } on Object {
      if (mounted) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
    }
  }

  /// Corrections stay on this device until the reply is sent.
  Future<void> _saveEdit() {
    final text = body.text;
    return queue.enqueue(
      () => edits.persist(
        editId,
        text == draft?.body || (text.isEmpty && (draft?.isBlank ?? false))
            ? null
            : {'body': text},
      ),
    );
  }

  Future<void> _rewrite() async {
    final wish = note.text.trim();
    if (wish.isEmpty || busy) return;
    final before = body.text;
    setState(() {
      busy = rewriting = true;
      missingKey = false;
      problem = null;
    });
    try {
      final text = await replies.rewrite!(
        before.trim().isEmpty ? draft!.body : before,
        wish,
      );
      if (!mounted) return;
      body.text = text;
      note.clear();
      previous = before;
      queue.cancel();
      await _saveEdit();
    } on AiException catch (error) {
      problem = error.message;
      missingKey = error.failure == AiFailure.noKey;
    } on Object {
      problem = 'Bozza non riscritta. Riprova.';
    } finally {
      if (mounted) setState(() => busy = rewriting = false);
    }
  }

  void _undoRewrite() {
    setState(() {
      body.text = previous!;
      previous = null;
    });
    unawaited(_saveEdit());
  }

  /// Asked by the user on 24 December 2026: answering closes the task. It
  /// also runs when the editor was closed while the reply was leaving.
  static Future<void> _complete(
    Task task,
    TaskRepository repository,
    ScaffoldMessengerState messenger, {
    required bool read,
  }) async {
    final unread = read ? '' : ', ma l\'email risulta ancora non letta';
    if (!closesWithReply(task.notes)) {
      // There is still something to do: a proposal moves to Today.
      try {
        if (isProposal(task.status)) await repository.acceptProposal(task);
      } on Object {
        // The proposal stays where it was, which is also true below.
      }
      messenger.notice('Risposta inviata$unread. L\'attività resta da fare.');
      return;
    }
    try {
      await repository.setCompleted(task, true);
    } on Object {
      messenger.notice('Risposta inviata$unread. Attività da completare.');
      return;
    }
    // Not «Annulla»: the reply cannot be called back.
    AppUndo.showOn(
      messenger,
      message: 'Risposta inviata$unread',
      label: 'Riapri attività',
      undo: () => repository.undoCompletion(task),
    );
  }

  Future<void> _send() async {
    final current = draft!;
    final all = replyAll && current.cc.isNotEmpty;
    final messenger = ScaffoldMessenger.of(context);
    final EmailReplyCard(:task, :repository, :onSent) = widget;
    final (store, id) = (edits, editId);
    setState(() {
      busy = true;
      problem = null;
    });
    var sent = false;
    try {
      queue.cancel();
      await _saveEdit(); // Kept whatever happens to the send.
      final check = await replies.check(current);
      if (!mounted) return;
      final confirmed = await confirmAction(
        context,
        title: 'Inviare la risposta?',
        content: [
          'A: ${current.to}',
          if (all) 'Cc: ${current.cc.join(', ')}',
          if (check.newer)
            'Attenzione: nella conversazione c\'è un messaggio più recente.',
        ].join('\n\n'),
        confirm: 'Invia',
        confirmKey: const ValueKey('email-send-confirm'),
      );
      if (!confirmed || !mounted) return;
      final read = await replies.send(
        current,
        body.text.trim(),
        check,
        replyAll: all,
      );
      sent = true;
      queue.cancel();
      await store.remove(id);
      await _complete(task, repository, messenger, read: read);
    } on EmailReplyException catch (error) {
      if (mounted) {
        problem = error.failure.message;
      } else {
        messenger.notice(error.failure.message);
      }
    } finally {
      if (mounted) await _finish(sent ? onSent : null);
    }
  }

  Future<void> _resolve({required bool sent}) async {
    final messenger = ScaffoldMessenger.of(context);
    final EmailReplyCard(:task, :repository, :onSent) = widget;
    setState(() {
      busy = true;
      problem = null;
    });
    var done = false;
    try {
      await replies.resolve(draft!, sent: sent);
      if (sent) await _complete(task, repository, messenger, read: true);
      done = sent;
    } on Object {
      problem = 'Non salvato. Controlla la rete e riprova.';
    }
    if (mounted) await _finish(done ? onSent : null);
  }

  /// Hands over to [close], or shows the state now on the server.
  Future<void> _finish(VoidCallback? close) async {
    if (close != null) return close();
    await _load();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final current = draft;
    if (loading) {
      if (!(widget.task.notes ?? '').contains(emailDraftReadyNote)) {
        return const SizedBox.shrink();
      }
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: LinearProgressIndicator(minHeight: 2, color: AppColors.aiTask),
      );
    }
    if (failed) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Bozza non raggiungibile: riprova'),
        ),
      );
    }
    if (current == null) return const SizedBox.shrink();
    if (!writing && current.status == EmailDraftStatus.ready) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('email-write'),
          onPressed: () {
            setState(() => writing = true);
            widget.onReady?.call(true);
          },
          icon: const Icon(Icons.reply_rounded, size: 18),
          label: const Text('Scrivi una risposta'),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: const ValueKey('email-reply-card'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current.status == EmailDraftStatus.ready)
            ..._editing(current)
          else if (current.status == EmailDraftStatus.sent)
            Text('Risposta inviata.', style: _muted(context))
          else
            ..._uncertain(),
          if (problem case final text?)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                text,
                key: const ValueKey('email-problem'),
                style: TextStyle(color: scheme.error),
              ),
            ),
          if (missingKey)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AiSettingsView(settings: AiSettings()),
                  ),
                ),
                child: const Text('Aggiungi chiave'),
              ),
            ),
        ],
      ),
    );
  }

  TextStyle? _muted(BuildContext context) => Theme.of(context)
      .textTheme
      .bodySmall
      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  List<Widget> _editing(EmailDraft current) => [
    _recipients(current),
    if (showRecipients && current.cc.isNotEmpty)
      CheckboxListTile(
        key: const ValueKey('email-reply-all'),
        value: replyAll,
        onChanged: busy
            ? null
            : (value) => setState(() => replyAll = value ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        title: const Text('Rispondi a tutti'),
        subtitle: Text(current.cc.join(', ')),
      ),
    ValueListenableBuilder(
      valueListenable: body,
      builder: (context, value, _) {
        final text = value.text.trim();
        final incomplete = isIncompleteReply(text);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('email-reply-body'),
              controller: body,
              enabled: !busy,
              minLines: 3,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => queue.schedule(() => unawaited(_saveEdit())),
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                filled: false,
                hintText: 'Scrivi la risposta',
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
                helperText: incomplete
                    ? 'Completa i punti $emailPlaceholder per inviare'
                    : null,
              ),
            ),
            if (replies.rewrite != null && aiOn) ...[
              const SizedBox(height: 8),
              _rewriteField(),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  tooltip: 'Copia',
                  onPressed: text.isEmpty
                      ? null
                      : () => Clipboard.setData(ClipboardData(text: text)),
                  icon: const Icon(Icons.copy, size: 18),
                ),
                if (previous != null)
                  TextButton(
                    key: const ValueKey('email-rewrite-undo'),
                    onPressed: busy ? null : _undoRewrite,
                    child: const Text('Testo di prima'),
                  ),
                const Spacer(),
                if (replies.canSend)
                  FilledButton.icon(
                    key: const ValueKey('email-send'),
                    onPressed: busy || text.isEmpty || incomplete
                        ? null
                        : _send,
                    icon: const Icon(Icons.send, size: 18),
                    label: const Text('Invia'),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  ];

  /// One quiet line; with more people, a tap shows who they are.
  Widget _recipients(EmailDraft current) {
    final others = replyAll ? current.cc.length : 0;
    final line = Text(switch (others) {
      0 => 'A ${current.to}',
      1 => 'A ${current.to} e un altro',
      _ => 'A ${current.to} e altri $others',
    }, style: _muted(context));
    if (current.cc.isEmpty) return line;
    return InkWell(
      key: const ValueKey('email-recipients'),
      onTap: () => setState(() => showRecipients = !showRecipients),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Flexible(child: line),
            Icon(
              showRecipients ? Icons.expand_less : Icons.expand_more,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _rewriteField() => TextField(
    key: const ValueKey('email-rewrite-note'),
    controller: note,
    enabled: !busy,
    minLines: 1,
    maxLines: 3,
    maxLength: 500,
    textInputAction: TextInputAction.send,
    textCapitalization: TextCapitalization.sentences,
    onSubmitted: (_) => unawaited(_rewrite()),
    decoration: InputDecoration(
      counterText: '',
      isDense: true,
      filled: true,
      fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
      border: const OutlineInputBorder(
        borderRadius: AppRadius.control,
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.fromLTRB(12, 14, 0, 14),
      hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      hintText: 'Di\' all\'AI cosa rispondere: «sì, dopo il 10»',
      suffixIcon: rewriting
          ? const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : IconButton(
              key: const ValueKey('email-rewrite'),
              tooltip: 'Riscrivi la bozza',
              onPressed: busy ? null : _rewrite,
              icon: const Icon(Icons.auto_awesome, color: AppColors.aiTask),
            ),
    ),
  );

  List<Widget> _uncertain() => [
    const Text(
      'Invio non confermato. Controlla la posta inviata in Gmail: '
      'la risposta è partita?',
    ),
    Wrap(
      spacing: 8,
      children: [
        TextButton(
          key: const ValueKey('email-was-sent'),
          onPressed: busy ? null : () => _resolve(sent: true),
          child: const Text('Sì, è partita'),
        ),
        TextButton(
          key: const ValueKey('email-not-sent'),
          onPressed: busy ? null : () => _resolve(sent: false),
          child: const Text('No, non è partita'),
        ),
      ],
    ),
  ];
}
