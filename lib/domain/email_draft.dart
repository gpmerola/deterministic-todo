/// Reply drafts written by the assistant for a task born from an email.
/// See docs/architecture/EMAIL_TASKS.md.
library;

import 'dart:convert';

import 'agent_proposal.dart';

/// `tasks.external_source` of a task created from an email. The server sets
/// it, never the script.
const emailTaskSource = '${agentSourcePrefix}AI';

/// Line the script writes in the notes of a task with a reply draft
/// (`create_` in tools/email-tasks/Code.js).
const emailDraftReadyNote = 'Bozza di risposta pronta.';

/// No draft was written, but the email can be answered from here.
const emailBlankNote = 'Risposta da scrivere.';
const _blankBody = '[DA COMPLETARE: scrivi la risposta';

/// The request is not only a reply: sending does not close the task.
const emailTaskRemainsNote = 'Dopo la risposta resta da fare.';

bool closesWithReply(String? notes) =>
    !(notes ?? '').contains(emailTaskRemainsNote) &&
    !(notes ?? '').contains(emailBlankNote);

/// Left by the assistant where it lacks a fact: such a reply is not sent.
const emailPlaceholder = '[DA COMPLETARE]';
final _placeholder = RegExp(r'\[\s*da completare', caseSensitive: false);

/// Also «[DA COMPLETARE: la data]», the form the model really writes.
bool isIncompleteReply(String text) => _placeholder.hasMatch(text);

/// The lines of an email task worth reading above its reply: the summary,
/// the deadline and the link. The sender is already in the reply.
String emailSummary(String notes) => notes
    .split('\n')
    .where(
      (l) =>
          l.trim() != emailDraftReadyNote &&
          l.trim() != emailBlankNote &&
          !l.startsWith('Da: '),
    )
    .join('\n')
    .trim();

enum EmailDraftStatus { ready, sending, sent }

final class EmailDraft {
  const EmailDraft({
    required this.taskId,
    required this.threadId,
    required this.messageId,
    required this.to,
    required this.subject,
    required this.body,
    required this.status,
    this.cc = const [],
    this.rfcMessageId,
    this.rfcReferences,
  });

  static EmailDraft? fromRow(Map<String, dynamic> row) {
    final status = EmailDraftStatus.values.asNameMap()[row['status']];
    return switch (row) {
      {
        'task_id': final String taskId,
        'thread_id': final String threadId,
        'message_id': final String messageId,
        'to_address': final String to,
        'subject': final String subject,
        'body': final String body,
      }
          when status != null =>
        EmailDraft(
          taskId: taskId,
          threadId: threadId,
          messageId: messageId,
          to: to,
          subject: subject,
          body: body,
          status: status,
          cc: switch (row['cc_addresses']) {
            final String list => list.split(', '),
            _ => const [],
          },
          rfcMessageId: row['rfc_message_id'] as String?,
          rfcReferences: row['rfc_references'] as String?,
        ),
      _ => null,
    };
  }

  final String taskId;
  final String threadId;

  /// The Gmail message being answered.
  final String messageId;
  final String to;

  /// The other people of the conversation.
  final List<String> cc;
  final String subject;
  final String body;
  final EmailDraftStatus status;

  /// Nothing written yet: only the language to answer in.
  bool get isBlank => body.startsWith(_blankBody);
  final String? rfcMessageId;
  final String? rfcReferences;
}

/// The reply as an RFC 2822 message, base64url as Gmail wants it. Gmail adds
/// the sender. Header values lose any line break: no header can be injected.
String encodeEmailReply(
  EmailDraft draft,
  String body, {
  bool replyAll = false,
}) {
  String header(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();
  final id = header(draft.rfcMessageId ?? '');
  final references = header(draft.rfcReferences ?? id);
  final text = base64.encode(
    utf8.encode(body.replaceAll(RegExp(r'\r?\n'), '\r\n')),
  );
  return base64Url.encode(
    utf8.encode(
      [
        'To: ${header(draft.to)}',
        if (replyAll && draft.cc.isNotEmpty)
          'Cc: ${draft.cc.map(header).join(',\r\n ')}',
        'Subject: ${_encodedWords(header(draft.subject))}',
        if (id.isNotEmpty) 'In-Reply-To: $id',
        if (references.isNotEmpty)
          'References: ${references.replaceAll(' ', '\r\n ')}',
        'MIME-Version: 1.0',
        'Content-Type: text/plain; charset=UTF-8',
        'Content-Transfer-Encoding: base64',
        '',
        for (var i = 0; i < text.length; i += 76)
          text.substring(i, i + 76 > text.length ? text.length : i + 76),
      ].join('\r\n'),
    ),
  );
}

/// RFC 2047: chunks short enough for one encoded word, never splitting a
/// character.
String _encodedWords(String value) {
  if (value.codeUnits.every((unit) => unit >= 32 && unit < 127)) return value;
  final words = <String>[];
  var chunk = <int>[];
  void flush() {
    if (chunk.isNotEmpty) words.add('=?UTF-8?B?${base64.encode(chunk)}?=');
    chunk = <int>[];
  }

  for (final rune in value.runes) {
    final bytes = utf8.encode(String.fromCharCode(rune));
    if (chunk.length + bytes.length > 42) flush();
    chunk.addAll(bytes);
  }
  flush();
  return words.join('\r\n ');
}
