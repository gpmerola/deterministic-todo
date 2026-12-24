import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/ai_proposal.dart';
import 'package:deterministic_todo/domain/email_draft.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/ui/completion_hold.dart';
import 'package:deterministic_todo/ui/views/proposals_view.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const _event = 'Appuntamento: 2027-01-12 15:00-15:30 · Visita · Via Roma';

const _brief =
    'Tema: Dati dello studio.\nIn sospeso: Carlo manda i dati.\n'
    'Da chiedere: Quando?\nFonti: 1 conversazione email\nDa: Calendario';

void main() {
  late AppDatabase db;
  late TaskRepository repo;
  setUpAll(() => initializeDateFormatting('it'));
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = TaskRepository(db, deviceId: 'fixture');
  });
  tearDown(() => db.close());

  Future<Task> row(String id) =>
      (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingle();
  Future<Task> propose(String title, {String? notes}) async => row(
    await repo.create(
      title,
      notes: notes,
      status: TaskStatus.proposed,
      externalSource: emailTaskSource,
      externalId: 'aaaaaa1:$title',
    ),
  );
  Future<List<String>> view(String name) async => [
    for (final t in await repo.watchView(view: name, today: '2027-01-10').first)
      t.title,
  ];

  test('a proposal lives only in Proposte until accepted', () async {
    await repo.create('Mia');
    final task = await propose('Pagare');
    expect(await view('today'), ['Mia']);
    expect(await view('proposals'), ['Pagare']);
    expect(await repo.watchProposalCount().first, 1);
    expect((await repo.watchUndatedActive().first).map((t) => t.title), [
      'Mia',
    ]);
    expect((await repo.watchSettingsCounts().first).undated, 1);

    await repo.acceptProposal(task);
    expect(await view('today'), ['Mia', 'Pagare']);
    expect(await view('proposals'), isEmpty);
    await repo.proposeAgain(task);
    expect(await view('proposals'), ['Pagare']);

    // A completed proposal goes back too, not to Oggi.
    await repo.setCompleted(await row(task.id), true);
    await repo.proposeAgain(task);
    expect(await view('proposals'), ['Pagare']);
    expect((await row(task.id)).completedAt, isNull);
  });

  test('refusing and restoring keeps it a proposal', () async {
    final task = await propose('Pagare');
    await repo.softDelete(task);
    expect(await view('proposals'), isEmpty);
    await repo.restore(task);
    expect(await view('proposals'), ['Pagare']);
    expect(await view('today'), isEmpty);
  });

  test('saving a changed proposal accepts it', () async {
    final task = await propose('Pagare');
    await repo.updateDetails(task, title: 'Pagare la bolletta');
    expect((await row(task.id)).status, TaskStatus.inbox.name);
  });

  test('reads only well formed lines', () {
    final event = ProposedEvent.of('Contesto\n$_event')!;
    expect(event.start, DateTime(2027, 1, 12, 15));
    expect(event.end, DateTime(2027, 1, 12, 15, 30));
    expect((event.title, event.location), ('Visita', 'Via Roma'));
    for (final bad in [
      null,
      'Appuntamento: domani',
      _event.replaceFirst('01-12', '02-31'),
      _event.replaceFirst('15:30', '14:30'),
      _event.replaceFirst('15:00', '25:00'),
    ]) {
      expect(ProposedEvent.of(bad), isNull, reason: bad);
    }
    final memory = MemoryUpdate.of(
      'Nuovo testo: Scade il 20.\nAl posto di: Scade il 14.\n'
      '[Apri documento](https://drive.google.com/open?id=abc)',
    )!;
    expect((memory.text, memory.replaces), ('Scade il 20.', 'Scade il 14.'));
    expect(memory.document.toString(), endsWith('id=abc'));
    expect(
      MemoryUpdate.of(
        'Nuovo testo: x\n[Apri documento](https://evil.test/open?id=a)',
      )!.document,
      isNull,
    );
    expect(
      proposalSummary(
        'Contesto\n$_event\n$emailDraftReadyNote\nSecond Brain: x\n[Apri in Gmail](y)\nDa: z',
      ),
      'Contesto',
    );
  });

  test('what expires sooner comes first', () {
    expect(proposalDeadline('Scadenza indicata: 31/02/2027'), isNull);
    expect(proposalDeadline('Scadenza indicata: mercoledì'), isNull);
    expect(
      byDeadline([
        'a',
        'Scadenza indicata: 20/01/2027',
        'b',
        'Scadenza indicata: 07/01/2027',
      ], (n) => n),
      [
        'Scadenza indicata: 07/01/2027',
        'Scadenza indicata: 20/01/2027',
        'a',
        'b',
      ],
    );
  });

  group('cards', () {
    final opened = <String>[];
    Future<void> pump(
      WidgetTester tester, {
      List<String>? busy,
      Future<bool> Function(ProposedEvent)? onAddEvent,
      Future<bool> Function(Uri)? openLink,
    }) async {
      opened.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StreamBuilder<List<Task>>(
              stream: CompletionHold.of(repo).keep(repo.watchProposals()),
              builder: (context, snapshot) => ProposalsView(
                today: const CivilDate(2027, 1, 10),
                tasks: snapshot.data ?? const [],
                repository: repo,
                onOpen: (task) => opened.add(task.title),
                busyWith: (_) async => busy,
                onAddEvent: onAddEvent,
                openLink: openLink,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('accept, change and refuse, each with an undo', (tester) async {
      final task = await propose('Pagare', notes: 'Contesto');
      await pump(tester);
      await tester.tap(find.text('Pagare'));
      expect(opened, ['Pagare']);
      await tester.longPress(find.text('Pagare'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rifiuta'));
      await tester.pumpAndSettle();
      expect(find.text('Pagare'), findsNothing);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aggiungi a Oggi'));
      await tester.pumpAndSettle();
      expect((await row(task.id)).status, TaskStatus.inbox.name);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(isProposal((await row(task.id)).status), isTrue);
      await close(tester);
    });

    testWidgets('the gestures are explained once', (tester) async {
      await propose('Pagare');
      await pump(tester);
      await tester.tap(find.byTooltip('Ho capito'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('proposals-hint')), findsNothing);
      await close(tester);
      await pump(tester);
      expect(find.text('Pagare'), findsOneWidget);
      expect(find.byKey(const ValueKey('proposals-hint')), findsNothing);
      await close(tester);
    });

    testWidgets('an accepted task shows its deadline first', (tester) async {
      for (final (words, line) in [
        ('20/01/2027', 'Entro 20 gen'),
        ('mercoledì', 'Scadenza: mercoledì'),
      ]) {
        final task = await propose(
          'Pagare $words',
          notes: 'Contesto\nScadenza indicata: $words\nDa: x',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TaskTile(task: task, repository: repo),
            ),
          ),
        );
        await tester.pump();
        expect(
          find.textContaining(RegExp('^$line.* · Contesto\$')),
          findsOneWidget,
        );
      }
      await close(tester);
    });

    testWidgets('swipes accept and refuse', (tester) async {
      final a = await propose('Prima');
      final b = await propose('Seconda');
      await pump(tester);
      await tester.drag(find.text('Prima'), const Offset(600, 0));
      await tester.pumpAndSettle();
      expect((await row(a.id)).status, TaskStatus.inbox.name);
      await tester.drag(find.text('Seconda'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect((await row(b.id)).deletedAt, isNotNull);
      expect(find.byType(Card), findsNothing);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('Seconda'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('a long press accepts on a day, and undo clears it', (
      tester,
    ) async {
      final task = await propose(
        'Pagare',
        notes: 'Contesto\nScadenza indicata: 20/01/2027',
      );
      await pump(tester);
      expect(find.text('Entro 20 gen'), findsOneWidget);
      expect(find.textContaining('Scadenza indicata'), findsNothing);
      // 10 January 2027 is a Sunday: Monday is tomorrow, shown once.
      await tester.longPress(find.text('Aggiungi a Oggi'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Lunedì'), findsNothing);
      await tester.tap(find.textContaining('Il giorno della scadenza'));
      await tester.pumpAndSettle();
      expect((await row(task.id)).showDate, '2027-01-20');
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect((await row(task.id)).showDate, isNull);
      expect(isProposal((await row(task.id)).status), isTrue);
      await close(tester);
    });

    testWidgets('a reply is opened, never sent from the list', (tester) async {
      final task = await propose('Rispondere', notes: emailDraftReadyNote);
      await pump(tester);
      await tester.tap(find.text('Vedi bozza'));
      await tester.pumpAndSettle();
      expect(opened, ['Rispondere']);
      expect(isProposal((await row(task.id)).status), isTrue);
      await close(tester);
    });

    testWidgets('an appointment says if the time is free', (tester) async {
      final task = await propose('Segnare', notes: _event);
      var saves = false;
      await pump(tester, busy: ['Riunione'], onAddEvent: (_) async => saves);
      expect(find.textContaining('Occupato: Riunione'), findsOneWidget);
      await tester.tap(find.text('In calendario'));
      await tester.pumpAndSettle();
      expect(
        isProposal((await row(task.id)).status),
        isTrue,
        reason: 'form closed',
      );
      saves = true;
      await tester.tap(find.text('In calendario'));
      await tester.pumpAndSettle();
      expect((await row(task.id)).status, TaskStatus.completed.name);
      await close(tester);
    });

    testWidgets('an unread calendar never looks free', (tester) async {
      await propose('Segnare', notes: _event);
      await pump(tester);
      expect(find.textContaining('15:00-15:30'), findsOneWidget);
      expect(find.textContaining('Libero'), findsNothing);
      await close(tester);
    });

    testWidgets('an update copies the text and opens the document', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      final task = await propose(
        'Aggiornare AREA',
        notes:
            'Nuovo testo: Scade il 20.\n'
            '[Apri documento](https://drive.google.com/open?id=abc)',
      );
      var opens = false;
      await pump(tester, openLink: (_) async => opens);
      await tester.tap(find.text('Copia e apri'));
      await tester.pumpAndSettle();
      expect(copied, 'Scade il 20.');
      expect(
        isProposal((await row(task.id)).status),
        isTrue,
        reason: 'not opened',
      );
      opens = true;
      await tester.tap(find.text('Copia e apri'));
      await tester.pumpAndSettle();
      expect((await row(task.id)).status, TaskStatus.completed.name);
      await close(tester);
    });
  });

  test('a registry row is copied cell by cell, a brief has its parts', () {
    final update = MemoryUpdate.of(
      'Riga nuova.\nRiga di registro: Casa | Tassa pagata | Ricevuta |  | '
      'MANCANTE IN DRIVE | https://x.test/#all/1 | Nota',
    )!;
    expect(update.text, 'Tassa pagata');
    expect(update.row!.split('\t'), hasLength(7));
    expect(update.row!.split('\t')[3], '');
    expect(MemoryUpdate.of('Riga di registro: a | b'), isNull);
    expect(proposalSummary(_brief), 'Dati dello studio.');
    expect(MeetingBrief.of(_brief)!.pending, ['Carlo manda i dati.']);
    expect(MeetingBrief.of('Altro\nTema: x'), isNull);
  });

  testWidgets('a brief is read in place and put away', (tester) async {
    final task = await propose('Riunione', notes: _brief);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProposalsView(
            tasks: [task],
            today: const CivilDate(2027, 1, 10),
            repository: repo,
            onOpen: (_) => fail('the editor stays closed'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Quando?'), findsNothing);
    await tester.tap(find.text('Leggi scheda'));
    await tester.pumpAndSettle();
    expect(find.text('Quando?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('brief-done')));
    await tester.pumpAndSettle();
    expect((await row(task.id)).status, TaskStatus.completed.name);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the section sits beside Oggi and Prossime, with its count', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await db
        .into(db.tasks)
        .insert(
          TasksCompanion.insert(
            id: 'p1',
            title: 'Proposta sintetica',
            status: TaskStatus.proposed.name,
            externalSource: const Value(emailTaskSource),
            position: 1,
            createdAt: 1,
            updatedAt: 1,
            deviceId: 'fixture',
          ),
        );
    await tester.pumpWidget(
      TodoApp(repository: repo, enablePlatformServices: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('Proposta sintetica'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('proposals-icon')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Proposte'));
    await tester.pumpAndSettle();
    expect(find.text('Proposta sintetica'), findsOneWidget);
    await tester.tap(find.text('Proposta sintetica'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('task-editor-save')));
    await tester.pumpAndSettle();
    expect((await row('p1')).status, TaskStatus.inbox.name);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
