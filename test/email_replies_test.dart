import 'dart:convert';
import 'dart:io';

import 'package:deterministic_todo/data/editor_drafts.dart';
import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/email_draft.dart';
import 'package:deterministic_todo/services/email_replies.dart';
import 'package:deterministic_todo/ui/app_style.dart';
import 'package:deterministic_todo/ui/email_reply_card.dart';
import 'package:deterministic_todo/ui/task_widgets.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

// Synthetic drafts and a fake Gmail: nothing leaves this machine.
EmailDraft _draft({
  EmailDraftStatus status = EmailDraftStatus.ready,
  String body = 'Cara Anna, va bene.',
  String subject = 'Re: Riunione',
  String? references,
  List<String> cc = const [],
}) => EmailDraft(
  taskId: 't1',
  threadId: 'aaaaaa1',
  messageId: 'bbbbbb1',
  to: 'anna@example.test',
  subject: subject,
  body: body,
  status: status,
  cc: cc,
  rfcMessageId: '<x@example.test>',
  rfcReferences: references,
);

final class _Remote implements EmailDraftRemote {
  _Remote(this.draft);
  EmailDraft? draft;
  final calls = <String>[];
  bool failFinish = false;

  void _set(EmailDraftStatus status) =>
      draft = _draft(status: status, body: draft!.body, cc: draft!.cc);

  @override
  Future<EmailDraft?> read(String taskId) async => draft;

  @override
  Future<bool> claim(String taskId) async {
    calls.add('claim');
    if (draft!.status != EmailDraftStatus.ready) return false;
    _set(EmailDraftStatus.sending);
    return true;
  }

  @override
  Future<void> finish(String taskId, {required bool sent}) async {
    calls.add('finish:$sent');
    if (failFinish) throw Exception('offline');
    _set(sent ? EmailDraftStatus.sent : EmailDraftStatus.ready);
  }
}

final class _Gmail {
  final requests = <http.Request>[];
  List<Map<String, Object>> messages = [
    {
      'id': 'bbbbbb0',
      'labelIds': ['SENT'],
    },
    {
      'id': 'bbbbbb1',
      'labelIds': ['INBOX', 'UNREAD'],
    },
  ];
  Object sendAnswer = 200;
  int modifyCode = 204;

  Iterable<http.Request> on(String path) =>
      requests.where((r) => r.url.path.endsWith(path));

  late final client = MockClient((request) async {
    requests.add(request);
    expect(request.url.host, 'gmail.googleapis.com');
    if (request.url.path.endsWith('/messages/send')) {
      final answer = sendAnswer;
      if (answer is int) return http.Response('{}', answer);
      throw answer;
    }
    if (request.url.path.endsWith('/batchModify')) {
      return http.Response('', modifyCode);
    }
    return http.Response(jsonEncode({'messages': messages}), 200);
  });
}

EmailReplies _service(_Remote remote, _Gmail gmail, {String? token = 'tok'}) =>
    EmailReplies(remote, client: gmail.client, accessToken: () async => token);

Matcher _fails(EmailReplyFailure failure) => throwsA(
  isA<EmailReplyException>().having((e) => e.failure, 'failure', failure),
);

Map<String, dynamic> _json(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

void main() {
  setUpAll(() => initializeDateFormatting('it_IT'));

  test('the reply is a threaded message and headers cannot be injected', () {
    final raw = utf8.decode(
      base64Url.decode(
        encodeEmailReply(
          _draft(
            subject: 'Re: Però\r\nBcc: evil@example.test ${'è' * 60}',
            references: '<a@example.test>\r\n <x@example.test>',
          ),
          'Perché no?\nA presto',
        ),
      ),
    );
    final head = raw.substring(0, raw.indexOf('\r\n\r\n'));
    expect(head, contains('To: anna@example.test\r\n'));
    expect(head, contains('In-Reply-To: <x@example.test>'));
    expect(head, contains('References: <a@example.test>\r\n <x@example.test>'));
    expect(head.toLowerCase(), isNot(contains('\nbcc:')));
    final subject = RegExp(r'=\?UTF-8\?B\?([^?]+)\?=').allMatches(head);
    expect(subject.every((m) => m[0]!.length <= 75), isTrue);
    expect(
      utf8.decode([for (final m in subject) ...base64.decode(m[1]!)]),
      startsWith('Re: Però Bcc: evil@example.test è'),
    );
    expect(
      utf8.decode(
        base64.decode(raw.substring(head.length).replaceAll('\r\n', '')),
      ),
      'Perché no?\r\nA presto',
    );
  });

  test('sent once in its conversation, read only after the send', () async {
    final remote = _Remote(_draft());
    final gmail = _Gmail();
    final service = _service(remote, gmail);
    final check = await service.check(remote.draft!);
    expect(check.newer, isFalse);
    expect(gmail.on('/send'), isEmpty);
    expect(gmail.on('/batchModify'), isEmpty);

    expect(await service.send(_draft(), 'Testo', check), isTrue);
    expect(remote.calls, ['claim', 'finish:true']);
    expect(_json(gmail.on('/send').single)['threadId'], 'aaaaaa1');
    expect(gmail.requests.last.url.path, endsWith('/batchModify'));
    expect(_json(gmail.requests.last), {
      'ids': ['bbbbbb0', 'bbbbbb1'],
      'removeLabelIds': ['UNREAD'],
    });
    await expectLater(
      service.send(_draft(), 'Testo', check),
      _fails(EmailReplyFailure.alreadySent),
    );
    expect(gmail.on('/send'), hasLength(1));
  });

  test('a later message is announced and stays unread', () async {
    final remote = _Remote(_draft());
    final gmail = _Gmail()
      ..messages.add({
        'id': 'bbbbbb2',
        'labelIds': ['UNREAD'],
      });
    final service = _service(remote, gmail);
    final check = await service.check(remote.draft!);
    expect(check.newer, isTrue);
    await service.send(remote.draft!, 'Testo', check);
    expect(
      _json(gmail.on('/batchModify').single)['ids'],
      isNot(contains('bbbbbb2')),
    );
  });

  test('refused is ready again, uncertain is never retried', () async {
    for (final (answer, failure, status) in [
      (400, EmailReplyFailure.notSent, EmailDraftStatus.ready),
      (403, EmailReplyFailure.noAccess, EmailDraftStatus.ready),
      (503, EmailReplyFailure.uncertain, EmailDraftStatus.sending),
      (
        const SocketException('lost'),
        EmailReplyFailure.uncertain,
        EmailDraftStatus.sending,
      ),
    ]) {
      final remote = _Remote(_draft());
      final gmail = _Gmail()..sendAnswer = answer;
      final service = _service(remote, gmail);
      final check = await service.check(remote.draft!);
      await expectLater(
        service.send(remote.draft!, 'Testo', check),
        _fails(failure),
      );
      expect(remote.draft!.status, status, reason: '$answer');
      expect(gmail.on('/send'), hasLength(1));
      expect(gmail.on('/batchModify'), isEmpty, reason: 'stays unread');
    }
  });

  test('a lost server answer or label never reports a failed send', () async {
    final remote = _Remote(_draft())..failFinish = true;
    final gmail = _Gmail()..modifyCode = 500;
    final service = _service(remote, gmail);
    final check = await service.check(remote.draft!);
    expect(await service.send(remote.draft!, 'Testo', check), isFalse);
    expect(remote.draft!.status, EmailDraftStatus.sending);
  });

  test('no access or another account: nothing is reserved or sent', () async {
    final remote = _Remote(_draft());
    await expectLater(
      _service(remote, _Gmail(), token: null).check(remote.draft!),
      _fails(EmailReplyFailure.noAccess),
    );
    await expectLater(
      _service(remote, _Gmail()..messages = []).check(remote.draft!),
      _fails(EmailReplyFailure.notFound),
    );
    expect(remote.calls, isEmpty);
  });

  test('an incomplete reply is refused before being reserved', () async {
    final remote = _Remote(_draft());
    final gmail = _Gmail();
    final service = _service(remote, gmail);
    final check = await service.check(remote.draft!);
    for (final text in ['[DA COMPLETARE] data', 'Il [Da completare: data]']) {
      await expectLater(
        service.send(remote.draft!, text, check),
        _fails(EmailReplyFailure.incomplete),
      );
    }
    expect(remote.calls, isEmpty);
    expect(gmail.on('/send'), isEmpty);
  });

  test('sending is reachable only from the card', () {
    final users = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('replies.send('))
        .map((f) => f.path);
    expect(users, ['lib/ui/email_reply_card.dart']);
    final paths = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => f.readAsStringSync().contains('messages/send'))
        .map((f) => f.path);
    expect(paths, ['lib/services/email_replies.dart']);
  });

  group('card', () {
    late AppDatabase db;
    late TaskRepository repository;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repository = TaskRepository(
        db,
        deviceId: '00000000-0000-4000-8000-00000000000a',
      );
    });
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester, EmailReplies replies) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EmailReplyCard(
                taskId: 't1',
                repository: repository,
                replies: replies,
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('sends only after the confirmation', (tester) async {
      final remote = _Remote(_draft());
      final gmail = _Gmail();
      await pump(tester, _service(remote, gmail));
      expect(gmail.requests, isEmpty, reason: 'opening asks Gmail nothing');
      await tester.enterText(
        find.byKey(const ValueKey('email-reply-body')),
        'Testo corretto',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('email-send')));
      await settle(tester);
      expect(find.textContaining('A: anna@example.test'), findsWidgets);
      await tester.tap(find.text('Annulla'));
      await settle(tester);
      expect(gmail.on('/send'), isEmpty);
      expect(find.text('Testo corretto'), findsOneWidget);
      expect(await tester.runAsync(() => EditorDrafts(db).read('email:t1')), {
        'body': 'Testo corretto',
      });

      await tester.tap(find.byKey(const ValueKey('email-send')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('email-send-confirm')));
      await settle(tester);
      final raw = _json(gmail.on('/send').single)['raw'] as String;
      expect(
        utf8.decode(base64Url.decode(raw)),
        endsWith(base64.encode(utf8.encode('Testo corretto'))),
      );
      expect(find.text('Risposta inviata.'), findsOneWidget);
      expect(find.byKey(const ValueKey('email-send')), findsNothing);
      expect(
        await tester.runAsync(() => EditorDrafts(db).read('email:t1')),
        isNull,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('replies to all, or only to the sender', (tester) async {
      for (final all in [true, false]) {
        final remote = _Remote(_draft(cc: ['bea@example.test', 'c@x.test']));
        final gmail = _Gmail();
        await pump(tester, _service(remote, gmail));
        if (!all) {
          await tester.tap(find.byKey(const ValueKey('email-reply-all')));
          await settle(tester);
        }
        await tester.tap(find.byKey(const ValueKey('email-send')));
        await settle(tester);
        expect(
          find.textContaining('Cc: bea@example.test, c@x.test'),
          all ? findsOneWidget : findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('email-send-confirm')));
        await settle(tester);
        final raw = _json(gmail.on('/send').single)['raw'] as String;
        expect(
          utf8
              .decode(base64Url.decode(raw))
              .contains('Cc: bea@example.test,\r\n c@x.test\r\n'),
          all,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      }
    });

    testWidgets('an incomplete reply cannot leave', (tester) async {
      final remote = _Remote(_draft(body: 'Il [DA COMPLETARE: data] va bene'));
      await pump(tester, _service(remote, _Gmail()));
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('email-send')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('an uncertain send asks the user', (tester) async {
      final remote = _Remote(_draft(status: EmailDraftStatus.sending));
      await pump(tester, _service(remote, _Gmail()));
      expect(find.byKey(const ValueKey('email-send')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('email-not-sent')));
      await settle(tester);
      expect(remote.calls, ['finish:false']);
      expect(find.byKey(const ValueKey('email-send')), findsOneWidget);
    });

    testWidgets('on the web it is read and copied, not sent', (tester) async {
      final remote = _Remote(_draft());
      await pump(tester, EmailReplies(remote, client: _Gmail().client));
      expect(find.byKey(const ValueKey('email-send')), findsNothing);
      expect(find.text('Copia'), findsOneWidget);
    });

    testWidgets('the row has its own colour and says AI', (tester) async {
      final id = (await tester.runAsync(
        () => repository.create(
          'Rispondere ad Anna',
          externalSource: emailTaskSource,
          externalId: 'aaaaaa1:bbbbbb1',
        ),
      ));
      expect(id, isNotNull);
      final task = (await tester.runAsync(
        () => db.select(db.tasks).getSingle(),
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TaskTile(task: task, repository: repository),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('da AI'), findsOneWidget);
      final surface = tester.widget<AnimatedContainer>(
        find.byKey(ValueKey('task-surface-${task.id}')),
      );
      final border = (surface.decoration! as BoxDecoration).border! as Border;
      expect(border.left.color, AppColors.aiTask);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}

/// Real database work inside the fake clock of a widget test.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
}
