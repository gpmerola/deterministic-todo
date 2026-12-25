import 'dart:convert';
import 'dart:io';

import 'package:deterministic_todo/data/editor_drafts.dart';
import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/email_draft.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/ai_settings.dart';
import 'package:deterministic_todo/services/email_replies.dart';
import 'package:deterministic_todo/services/email_rewriter.dart';
import 'package:deterministic_todo/ui/app_style.dart';
import 'package:deterministic_todo/ui/email_reply_card.dart';
import 'package:deterministic_todo/ui/task_editor.dart';
import 'package:deterministic_todo/ui/task_widgets.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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

EmailReplies _service(
  _Remote remote,
  _Gmail gmail, {
  String? token = 'tok',
  Future<String> Function(String, String)? rewrite,
  bool aiEnabled = true,
}) => EmailReplies(
  remote,
  client: gmail.client,
  accessToken: () async => token,
  rewrite: rewrite,
  aiEnabled: () async => aiEnabled,
);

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

  test('the note and the draft go to the AI, nothing else', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = AiSettings();
    final sent = <Map<String, dynamic>>[];
    var answer = jsonEncode({'bozza': ' Cara Anna, sì, dopo il 10. '});
    final rewriter = EmailRewriter(
      AiClient(
        settings,
        client: MockClient((request) async {
          sent.add(_json(request));
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': answer},
                  },
                ],
              }),
            ),
            200,
          );
        }),
      ),
    );
    Matcher failsWith(AiFailure failure) =>
        throwsA(isA<AiException>().having((e) => e.failure, 'f', failure));
    await expectLater(
      rewriter.rewrite('Bozza', 'sì'),
      failsWith(AiFailure.noKey),
    );
    expect(sent, isEmpty);

    await settings.save(AiProvider.deepseek, 'sk-test');
    expect(
      await rewriter.rewrite('Il [DA COMPLETARE: data]', 'sì, dopo il 10'),
      'Cara Anna, sì, dopo il 10.',
    );
    final messages = (sent.single['messages'] as List).cast<Map>();
    expect(jsonDecode(messages.last['content'] as String), {
      'bozza': 'Il [DA COMPLETARE: data]',
      'indicazione': 'sì, dopo il 10',
    });
    for (final bad in ['{"bozza": " "}', '{"altro": "x"}', '[]', 'testo']) {
      answer = bad;
      await expectLater(
        rewriter.rewrite('Bozza', 'sì'),
        failsWith(AiFailure.badResponse),
        reason: bad,
      );
    }
  });

  test('the summary leaves out what the reply already shows', () {
    const notes =
        'Chiede di vedersi giovedì.\n$emailDraftReadyNote\n'
        '[Apri in Gmail](https://mail.google.com/x)\nDa: Anna <a@x.test>';
    expect(
      emailSummary(notes),
      'Chiede di vedersi giovedì.\n[Apri in Gmail](https://mail.google.com/x)',
    );
    final script = File('tools/email-tasks/Code.js').readAsStringSync();
    expect(script, contains("'$emailDraftReadyNote'"));
    expect(script, contains("'$emailBlankNote'"));
    expect(script, contains("'$emailTaskRemainsNote'"));
    expect(_draft(body: '[DA COMPLETARE: scrivi la risposta]').isBlank, isTrue);
    expect(script, contains("'[DA COMPLETARE: scrivi la risposta'"));
    expect(script, contains("'Da: ' + mail.from"));
  });

  group('card', () {
    late AppDatabase db;
    late TaskRepository repository;
    late Task task;
    late String editId;
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repository = TaskRepository(
        db,
        deviceId: '00000000-0000-4000-8000-00000000000a',
      );
      await repository.create(
        'Rispondere ad Anna',
        notes:
            'Chiede di vedersi giovedì.\n$emailDraftReadyNote\n'
            'Da: Anna <anna@example.test>',
        externalSource: emailTaskSource,
        externalId: 'aaaaaa1:bbbbbb1',
      );
      task = await db.select(db.tasks).getSingle();
      editId = 'email:${task.id}';
    });
    Future<Task> stored(WidgetTester tester) async =>
        (await tester.runAsync(() => db.select(db.tasks).getSingle()))!;
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester, EmailReplies replies) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EmailReplyCard(
                task: task,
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
      expect(find.textContaining('A: anna@example.test'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await settle(tester);
      expect(gmail.on('/send'), isEmpty);
      expect((await stored(tester)).status, isNot(TaskStatus.completed.name));
      expect(find.text('Testo corretto'), findsOneWidget);
      expect(await tester.runAsync(() => EditorDrafts(db).read(editId)), {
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
        await tester.runAsync(() => EditorDrafts(db).read(editId)),
        isNull,
      );
      expect((await stored(tester)).status, TaskStatus.completed.name);
      expect(find.text('Risposta inviata'), findsOneWidget);
      await tester.tap(find.text('Riapri attività'));
      await settle(tester);
      expect((await stored(tester)).status, isNot(TaskStatus.completed.name));
      expect(gmail.on('/send'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a reply to write is one button, and the task remains', (
      tester,
    ) async {
      const blank = '[DA COMPLETARE: scrivi la risposta, in inglese]';
      for (final notes in [
        'Chiede uno studio.\n$emailBlankNote',
        'Chiede uno studio.\n$emailDraftReadyNote\n$emailTaskRemainsNote',
      ]) {
        await tester.runAsync(() async {
          await (db.update(db.tasks)).write(
            TasksCompanion(
              notes: Value(notes),
              status: const Value('proposed'),
            ),
          );
          task = await db.select(db.tasks).getSingle();
        });
        final toWrite = notes.contains(emailBlankNote);
        final gmail = _Gmail();
        final asked = <String>[];
        await pump(
          tester,
          _service(
            _Remote(_draft(body: toWrite ? blank : 'Certo!')),
            gmail,
            rewrite: (draft, note) async {
              asked.add(draft);
              return 'Sure, Anna.';
            },
          ),
        );
        if (toWrite) {
          expect(find.byKey(const ValueKey('email-send')), findsNothing);
          await tester.tap(find.byKey(const ValueKey('email-write')));
          await settle(tester);
          final send = find.byKey(const ValueKey('email-send'));
          expect(tester.widget<FilledButton>(send).onPressed, isNull);
          await tester.enterText(
            find.byKey(const ValueKey('email-rewrite-note')),
            'sì',
          );
          await tester.tap(find.byKey(const ValueKey('email-rewrite')));
          await settle(tester);
          expect(asked, [blank], reason: 'the language is not lost');
          expect(find.text('Sure, Anna.'), findsOneWidget);
        }
        await tester.tap(find.byKey(const ValueKey('email-send')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('email-send-confirm')));
        await settle(tester);
        expect(gmail.on('/send'), hasLength(1));
        expect((await stored(tester)).status, TaskStatus.inbox.name);
        expect(find.textContaining('resta da fare.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      }
    });

    testWidgets('a reply that did not leave keeps the task', (tester) async {
      for (final answer in [400, 503]) {
        final gmail = _Gmail()..sendAnswer = answer;
        await pump(tester, _service(_Remote(_draft()), gmail));
        await tester.tap(find.byKey(const ValueKey('email-send')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('email-send-confirm')));
        await settle(tester);
        expect(find.byKey(const ValueKey('email-problem')), findsOneWidget);
        expect((await stored(tester)).status, isNot(TaskStatus.completed.name));
        await tester.pumpWidget(const SizedBox());
      }
      // «Sì, è partita», after looking in the sent mail.
      await pump(
        tester,
        _service(_Remote(_draft(status: EmailDraftStatus.sending)), _Gmail()),
      );
      await tester.tap(find.byKey(const ValueKey('email-was-sent')));
      await settle(tester);
      expect((await stored(tester)).status, TaskStatus.completed.name);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('with the AI off the draft can still be sent', (tester) async {
      await pump(
        tester,
        _service(
          _Remote(_draft()),
          _Gmail(),
          rewrite: (_, _) async => '',
          aiEnabled: false,
        ),
      );
      expect(find.byKey(const ValueKey('email-rewrite-note')), findsNothing);
      expect(find.byKey(const ValueKey('email-send')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('two words rewrite the draft and send nothing', (tester) async {
      final asked = <(String, String)>[];
      Object answer = 'Cara Anna, sì, dopo il 10.';
      final gmail = _Gmail();
      const before = 'Cara Anna, [DA COMPLETARE: quando].';
      await pump(
        tester,
        _service(
          _Remote(_draft(body: before)),
          gmail,
          rewrite: (draft, note) async {
            asked.add((draft, note));
            if (answer case final String text) return text;
            throw answer;
          },
        ),
      );
      final note = find.byKey(const ValueKey('email-rewrite-note'));
      final go = find.byKey(const ValueKey('email-rewrite'));
      await tester.tap(go);
      await settle(tester);
      expect(asked, isEmpty, reason: 'nothing to say');

      await tester.enterText(note, 'sì, dopo il 10');
      await tester.tap(go);
      await settle(tester);
      expect(asked, [(before, 'sì, dopo il 10')]);
      expect(find.text('Cara Anna, sì, dopo il 10.'), findsOneWidget);
      expect(gmail.requests, isEmpty);
      final send = tester.widget<FilledButton>(
        find.byKey(const ValueKey('email-send')),
      );
      expect(send.onPressed, isNotNull);

      await tester.tap(find.byKey(const ValueKey('email-rewrite-undo')));
      await settle(tester);
      expect(find.text(before), findsOneWidget);

      answer = const AiException(AiFailure.noKey);
      await tester.enterText(note, 'no');
      await tester.tap(go);
      await settle(tester);
      expect(find.text(before), findsOneWidget);
      expect(find.text('no'), findsOneWidget, reason: 'the note is kept');
      expect(find.text('Aggiungi chiave'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the editor puts the reply first and closes after the send', (
      tester,
    ) async {
      final gmail = _Gmail();
      final replies = _service(_Remote(_draft()), gmail);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => TaskEditor(
                    task: task,
                    repository: repository,
                    emailReplies: replies,
                  ),
                ),
                child: const Text('Apri'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Apri'));
      await settle(tester);
      final date = find.byKey(const ValueKey('task-editor-date'));
      final details = find.byKey(const ValueKey('task-editor-details'));
      expect(find.text('Chiede di vedersi giovedì.'), findsOneWidget);
      expect(date, findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);

      // Opening the details keeps the correction being written.
      await tester.enterText(
        find.byKey(const ValueKey('email-reply-body')),
        'Testo corretto',
      );
      await tester.ensureVisible(details);
      await tester.tap(details);
      await settle(tester);
      expect(date, findsOneWidget);
      expect(find.text('Testo corretto'), findsOneWidget);
      await tester.ensureVisible(details);
      await tester.tap(details);
      await settle(tester);

      final send = find.byKey(const ValueKey('email-send'));
      await tester.ensureVisible(send);
      await tester.tap(send);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('email-send-confirm')));
      await settle(tester);
      await settle(tester);
      expect(gmail.on('/send'), hasLength(1));
      expect(find.byType(TaskEditor), findsNothing);
      expect((await stored(tester)).status, TaskStatus.completed.name);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('replies to all, or only to the sender', (tester) async {
      for (final all in [true, false]) {
        final remote = _Remote(_draft(cc: ['bea@example.test', 'c@x.test']));
        final gmail = _Gmail();
        await pump(tester, _service(remote, gmail));
        expect(find.textContaining('e altri 2'), findsOneWidget);
        if (!all) {
          await tester.tap(find.byKey(const ValueKey('email-recipients')));
          await settle(tester);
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
      expect(find.byTooltip('Copia'), findsOneWidget);
      expect(find.byKey(const ValueKey('email-rewrite-note')), findsNothing);
    });

    testWidgets('the row has its own colour and says AI', (tester) async {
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
      final border =
          (surface.foregroundDecoration! as BoxDecoration).border! as Border;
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
