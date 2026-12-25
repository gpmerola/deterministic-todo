import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/email_draft.dart';

/// Reply drafts on the server (docs/architecture/EMAIL_TASKS.md).
abstract interface class EmailDraftRemote {
  /// Null when the task has no draft, or the migration is not applied.
  Future<EmailDraft?> read(String taskId);

  /// Reserves the draft for one send; false when someone already did.
  Future<bool> claim(String taskId);

  /// [sent] after Google accepted it, otherwise ready again.
  Future<void> finish(String taskId, {required bool sent});
}

final class SupabaseEmailDraftRemote implements EmailDraftRemote {
  SupabaseEmailDraftRemote(this.client);
  final SupabaseClient client;

  @override
  Future<EmailDraft?> read(String taskId) async {
    if (client.auth.currentUser == null) return null;
    try {
      final row = await client
          .from('email_drafts')
          .select()
          .eq('task_id', taskId)
          .maybeSingle();
      return row == null ? null : EmailDraft.fromRow(row);
    } on PostgrestException catch (error) {
      if (const {'PGRST205', '42P01'}.contains(error.code)) return null;
      rethrow;
    }
  }

  @override
  Future<bool> claim(String taskId) =>
      client.rpc<bool>('email_draft_claim_v1', params: {'p_task_id': taskId});

  @override
  Future<void> finish(String taskId, {required bool sent}) => client.rpc<bool>(
    'email_draft_finish_v1',
    params: {'p_task_id': taskId, 'p_status': sent ? 'sent' : 'ready'},
  );
}

enum EmailReplyFailure {
  noAccess('Accesso a Gmail non concesso.'),
  notFound('Conversazione non trovata: controlla di aver scelto il tuo Gmail.'),
  alreadySent('Questa risposta è già stata inviata o è in corso di invio.'),
  incomplete('Completa i punti $emailPlaceholder prima di inviare.'),
  notSent('Non inviata. Controlla la rete e riprova.'),
  uncertain(
    'Google non ha confermato. Controlla la posta inviata prima di riprovare.',
  );

  const EmailReplyFailure(this.message);
  final String message;
}

final class EmailReplyException implements Exception {
  const EmailReplyException(this.failure);
  final EmailReplyFailure failure;
  @override
  String toString() => failure.message;
}

/// What the confirmation must say, read from Gmail just before sending.
final class EmailReplyCheck {
  const EmailReplyCheck._(this._token, this._read, {required this.newer});
  final String _token;

  /// Messages the user has seen through the draft: marked as read after the
  /// send. A later message stays unread.
  final List<String> _read;

  /// Another message arrived after the one being answered.
  final bool newer;
}

/// Sends a reply from this phone, only from a tap: nothing here runs at
/// start, in background or on a timer, and nothing is retried. The AI script
/// has read-only access to Gmail and cannot reach this code.
final class EmailReplies {
  EmailReplies(
    this.remote, {
    http.Client? client,
    this.accessToken,
    this.rewrite,
    this.aiEnabled,
  }) : _client = client ?? http.Client();

  final EmailDraftRemote remote;
  final http.Client _client;

  /// Asks Google for access, showing its consent page when needed. Null
  /// where replies can only be read and copied (the web).
  final Future<String?> Function()? accessToken;

  /// The draft rewritten around a short note of the user; null where no AI
  /// key can be kept (the web).
  final Future<String> Function(String draft, String note)? rewrite;

  /// The switch «Funzioni AI»; null where nothing can be rewritten.
  final Future<bool> Function()? aiEnabled;

  bool get canSend => accessToken != null;

  static const _gmail = 'https://gmail.googleapis.com/gmail/v1/users/me';
  static const timeout = Duration(seconds: 30);

  /// Google's own consent, on Android.
  static Future<String?> androidAccessToken([String? use]) async {
    try {
      return await const MethodChannel(
        'app.deterministic.todo/gmail_access',
      ).invokeMethod<String>('authorize', use);
    } on PlatformException {
      return null;
    }
  }

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  };

  /// First step: access and state of the conversation. Sends nothing.
  Future<EmailReplyCheck> check(EmailDraft draft) async {
    final token = await accessToken?.call();
    if (token == null) {
      throw const EmailReplyException(EmailReplyFailure.noAccess);
    }
    final http.Response response;
    try {
      response = await _client
          .get(
            Uri.parse('$_gmail/threads/${draft.threadId}?format=minimal'),
            headers: _headers(token),
          )
          .timeout(timeout);
    } on Object {
      throw const EmailReplyException(EmailReplyFailure.notSent);
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const EmailReplyException(EmailReplyFailure.noAccess);
    }
    if (response.statusCode == 404) {
      throw const EmailReplyException(EmailReplyFailure.notFound);
    }
    if (response.statusCode != 200) {
      throw const EmailReplyException(EmailReplyFailure.notSent);
    }
    final messages =
        ((jsonDecode(response.body) as Map)['messages'] as List? ?? const [])
            .cast<Map<String, dynamic>>()
            .where(
              (m) => !(m['labelIds'] as List? ?? const []).contains('DRAFT'),
            )
            .map((m) => m['id'] as String)
            .toList();
    final answered = messages.indexOf(draft.messageId);
    if (answered < 0) {
      throw const EmailReplyException(EmailReplyFailure.notFound);
    }
    return EmailReplyCheck._(
      token,
      messages.sublist(0, answered + 1),
      newer: answered < messages.length - 1,
    );
  }

  /// Second step, after the user confirmed. True when the conversation was
  /// also marked as read; a reply that left is never reported as failed.
  Future<bool> send(
    EmailDraft draft,
    String body,
    EmailReplyCheck check, {
    bool replyAll = false,
  }) async {
    if (isIncompleteReply(body)) {
      throw const EmailReplyException(EmailReplyFailure.incomplete);
    }
    final bool claimed;
    try {
      claimed = await remote.claim(draft.taskId);
    } on Object {
      // The server may have reserved it: the card shows the stored state.
      throw const EmailReplyException(EmailReplyFailure.notSent);
    }
    if (!claimed) {
      throw const EmailReplyException(EmailReplyFailure.alreadySent);
    }
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$_gmail/messages/send'),
            headers: _headers(check._token),
            body: jsonEncode({
              'raw': encodeEmailReply(draft, body, replyAll: replyAll),
              'threadId': draft.threadId,
            }),
          )
          .timeout(timeout);
    } on Object {
      throw const EmailReplyException(EmailReplyFailure.uncertain);
    }
    final code = response.statusCode;
    if (code >= 400 && code < 500) {
      // Refused: it certainly did not leave.
      await _finish(draft.taskId, sent: false);
      throw EmailReplyException(
        code == 401 || code == 403
            ? EmailReplyFailure.noAccess
            : EmailReplyFailure.notSent,
      );
    }
    if (code != 200) {
      throw const EmailReplyException(EmailReplyFailure.uncertain);
    }
    await _finish(draft.taskId, sent: true);
    return _markRead(check);
  }

  /// The user looked in the sent mail after an uncertain answer.
  Future<void> resolve(EmailDraft draft, {required bool sent}) =>
      remote.finish(draft.taskId, sent: sent);

  Future<void> _finish(String taskId, {required bool sent}) async {
    try {
      await remote.finish(taskId, sent: sent);
    } on Object {
      // Stays «in invio»: the card asks the user to check, never resends.
    }
  }

  Future<bool> _markRead(EmailReplyCheck check) async {
    try {
      final response = await _client
          .post(
            Uri.parse('$_gmail/messages/batchModify'),
            headers: _headers(check._token),
            body: jsonEncode({
              'ids': check._read,
              'removeLabelIds': ['UNREAD'],
            }),
          )
          .timeout(timeout);
      return response.statusCode >= 200 && response.statusCode < 300;
    } on Object {
      return false;
    }
  }
}
