import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/editor_drafts.dart';
import '../data/task_repository.dart';
import '../domain/email_draft.dart';
import '../services/email_replies.dart';
import 'app_style.dart';
import 'confirm_dialog.dart';
import 'notice.dart';

/// The reply the assistant wrote for a task born from an email: the user
/// reads it, corrects it and sends it. Nothing leaves without «Invia» and
/// its confirmation.
class EmailReplyCard extends StatefulWidget {
  const EmailReplyCard({
    required this.taskId,
    required this.repository,
    required this.replies,
    super.key,
  });

  final String taskId;
  final TaskRepository repository;
  final EmailReplies replies;

  @override
  State<EmailReplyCard> createState() => _EmailReplyCardState();
}

class _EmailReplyCardState extends State<EmailReplyCard> {
  EmailReplies get replies => widget.replies;
  late final edits = EditorDrafts(widget.repository.db);
  late final editId = 'email:${widget.taskId}';
  final body = TextEditingController();
  final queue = DraftQueue();
  EmailDraft? draft;
  bool failed = false;
  bool busy = false;
  bool replyAll = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    queue.cancel();
    if (draft?.status == EmailDraftStatus.ready) unawaited(_saveEdit());
    body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final found = await replies.remote.read(widget.taskId);
      final edited = found == null ? null : (await edits.read(editId))?['body'];
      if (!mounted) return;
      setState(() {
        failed = false;
        draft = found;
        if (found != null) body.text = edited is String ? edited : found.body;
      });
    } on Object {
      if (mounted) setState(() => failed = true);
    }
  }

  /// Corrections stay on this device until the reply is sent.
  Future<void> _saveEdit() {
    final text = body.text;
    return queue.enqueue(
      () => edits.persist(editId, text == draft?.body ? null : {'body': text}),
    );
  }

  Future<void> _send() async {
    final current = draft!;
    final all = replyAll && current.cc.isNotEmpty;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => busy = true);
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
          'Dopo l\'invio la conversazione risulterà letta in Gmail.',
        ].join('\n\n'),
        confirm: 'Invia',
        confirmKey: const ValueKey('email-send-confirm'),
      );
      if (!confirmed) return;
      final read = await replies.send(
        current,
        body.text.trim(),
        check,
        replyAll: all,
      );
      queue.cancel();
      await edits.remove(editId);
      messenger.notice(
        read
            ? 'Risposta inviata'
            : 'Risposta inviata, ma l\'email risulta ancora non letta',
      );
    } on EmailReplyException catch (error) {
      messenger.notice(error.failure.message);
    } finally {
      if (mounted) {
        await _load();
        if (mounted) setState(() => busy = false);
      }
    }
  }

  Future<void> _resolve({required bool sent}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => busy = true);
    try {
      await replies.resolve(draft!, sent: sent);
    } on Object {
      messenger.notice('Non salvato. Controlla la rete e riprova.');
    }
    await _load();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final current = draft;
    if (failed) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Bozza di risposta non raggiungibile: riprova'),
        ),
      );
    }
    if (current == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final ready = current.status == EmailDraftStatus.ready;
    return Container(
      key: const ValueKey('email-reply-card'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.aiTask),
        borderRadius: AppRadius.control,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Bozza di risposta', style: theme.textTheme.titleSmall),
          Text(
            'A: ${current.to}\n${current.subject}',
            style: theme.textTheme.bodySmall,
          ),
          if (ready && current.cc.isNotEmpty)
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
          const SizedBox(height: 8),
          if (ready)
            ValueListenableBuilder(
              valueListenable: body,
              builder: (context, value, _) {
                final text = value.text.trim();
                final incomplete = isIncompleteReply(text);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const ValueKey('email-reply-body'),
                      controller: body,
                      enabled: !busy,
                      minLines: 3,
                      maxLines: 14,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) =>
                          queue.schedule(() => unawaited(_saveEdit())),
                      decoration: InputDecoration(
                        border: const OutlineInputBorder(),
                        helperText: incomplete
                            ? 'Completa i punti $emailPlaceholder per inviare'
                            : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (replies.canSend)
                          FilledButton.icon(
                            key: const ValueKey('email-send'),
                            onPressed: busy || text.isEmpty || incomplete
                                ? null
                                : _send,
                            icon: const Icon(Icons.send, size: 18),
                            label: const Text('Invia'),
                          ),
                        TextButton.icon(
                          onPressed: text.isEmpty
                              ? null
                              : () => Clipboard.setData(
                                  ClipboardData(text: text),
                                ),
                          icon: const Icon(Icons.copy, size: 18),
                          label: const Text('Copia'),
                        ),
                      ],
                    ),
                  ],
                );
              },
            )
          else if (current.status == EmailDraftStatus.sent)
            const Text('Risposta inviata.')
          else ...[
            const Text(
              'Invio non confermato. Controlla la posta inviata in Gmail: '
              'la risposta è partita?',
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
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
          ],
        ],
      ),
    );
  }
}
