import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/link_inventory.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/ui/link_inventory_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'service names resolve hidden URL aliases without changing project counts',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, deviceId: 'fixture');
      final p = await repo.createProject('Demo');
      await repo.create(
        'Documento',
        projectId: p,
        notes: '[Apri](https://docs.google.com/document/d/demo)',
      );
      await repo.create(
        'Chat',
        notes: '[Apri](https://chat.openai.com/c/demo)',
      );
      expect(
        (await repo.watchSearch(text: 'Google Docs').first).single.title,
        'Documento',
      );
      expect((await repo.watchSearch(text: 'GPT').first).single.title, 'Chat');
      expect(await repo.watchProjectCounts().first, {p: 1});
    },
  );

  testWidgets('guided changes preserve offsets and skip individual links', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, deviceId: 'fixture');
    await repo.create(
      'Documenti',
      notes:
          '[Uno](https://claude.ai/a) https://claude.ai/b https://claude.ai/c https://example.org',
    );
    await tester.pumpWidget(MaterialApp(home: LinkInventoryView(repo)));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Claude');
    await tap('Sostituzione guidata');
    expect(find.text('Claude · 1 di 3'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('link-url')),
      'https://example.org/longer',
    );
    await tap('Sostituisci e continua');
    await tap('Salta');
    expect(find.text('Claude · 3 di 3'), findsOneWidget);
    await tap('Esci');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(home: LinkInventoryView(repo)));
    await tester.pumpAndSettle();
    await tap('Riprendi sostituzione');
    expect(find.text('Claude · 3 di 3'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('link-url')),
      'https://example.org/new',
    );
    await tap('Sostituisci e continua');
    expect(
      (await db.select(db.tasks).getSingle()).notes,
      '[Uno](https://example.org/longer) https://claude.ai/b https://example.org/new https://example.org',
    );
    await tap('Sostituzione guidata');
    await tap('Esci');
    expect(find.text('1 link'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  test(
    'detects actual hosts and product paths, not labels or deceptive suffixes',
    () {
      const source = LinkSource(
        '1',
        LinkField.notes,
        '[Claude](https://chat.openai.com/x) https://CLAUDE.ai/a '
            '(www.amazon.co.uk/a). https://docs.google.com/document/d/1 '
            'https://docs.google.com/spreadsheets/d/2 https://gemini.google.com/app '
            'https://claude.ai.example.org [mail](mailto:a@example.org)',
        '',
        '',
        false,
      );
      final links = source.links().toList();
      expect(links.map((e) => e.service), [
        'ChatGPT',
        'Claude',
        'Amazon',
        'Google Docs',
        'Google Sheets',
        'Gemini',
        'claude.ai.example.org',
      ]);
      expect(
        links[2].replace('https://example.org', ''),
        contains('(https://example.org).'),
      );
    },
  );

  test(
    'one occurrence per edit, stale field blocked, other fields preserved',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, deviceId: 'test');
      final p = await repo.createProject('Demo https://chatgpt.com');
      final s = await repo.createProjectSection(p, 'https://amzn.eu/x');
      const link = '[Test](https://claude.ai/a)';
      await repo.create(
        'Prova https://example.org',
        projectId: p,
        sectionId: s,
        notes: '$link e $link',
        status: TaskStatus.completed,
      );
      expect(await repo.watchSearch(text: 'Claude').first, hasLength(1));
      final initial = await repo.watchLinks().first;
      expect(initial, hasLength(5));
      final last = initial.lastWhere((l) => l.source.field == LinkField.notes);
      expect(last.source.completed, isTrue);
      expect(
        await repo.replaceLink(last, 'https://gemini.google.com', 'Test'),
        isTrue,
      );
      expect(await repo.replaceLink(last, 'https://example.com', ''), isFalse);
      final task = await db.select(db.tasks).getSingle();
      expect(task.notes, '$link e [Test](https://gemini.google.com)');
      expect(task.status, 'completed');
      expect(task.projectId, p);
      expect(task.sectionId, s);
      for (final field in [
        LinkField.project,
        LinkField.section,
        LinkField.title,
      ]) {
        expect(
          await repo.replaceLink(
            initial.singleWhere((l) => l.source.field == field),
            'https://example.net',
            '',
          ),
          isTrue,
        );
      }
      expect(
        (await repo.watchLinks().first).where(
          (l) => l.service == 'example.net',
        ),
        hasLength(3),
      );
      await repo.softDelete(task);
      expect(await repo.watchLinks().first, hasLength(2));
    },
  );

  testWidgets(
    'search, filter completed and replace without leaving the service',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, deviceId: 'test');
      await repo.create('Attività', notes: '[Apri](https://claude.ai/chat/x)');
      await repo.create(
        'Altro',
        notes: 'https://claude.ai/y',
        status: TaskStatus.completed,
      );
      await tester.pumpWidget(MaterialApp(home: LinkInventoryView(repo)));
      await tester.pumpAndSettle();
      expect(find.text('2 link'), findsOneWidget);
      await tester.tap(find.byTooltip('Filtri link'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckedPopupMenuItem<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claude'));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('1 servizio'), findsOneWidget);
      await tester.tap(find.text('Claude'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('1 servizio'), findsOneWidget);
      await tester.tap(find.text('Claude'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'attivita');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sostituisci link'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('link-url')),
        'https://chatgpt.com/c/x',
      );
      await tester.tap(find.text('Sostituisci'));
      await tester.pumpAndSettle();
      expect(find.text('0 link'), findsNothing);
      expect(
        (await db.select(db.tasks).get())
            .firstWhere((t) => t.title == 'Attività')
            .notes,
        '[Apri](https://chatgpt.com/c/x)',
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets(
    'stesso URL in una riga, sostituito ovunque, annullabile e ritorno ai servizi (build 380)',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, deviceId: 'test');
      await repo.create(
        'Prima',
        notes: 'https://claude.ai/a e ancora https://claude.ai/a',
      );
      await repo.create('Seconda', notes: '[Chat](https://claude.ai/a)');
      await tester.pumpWidget(MaterialApp(home: LinkInventoryView(repo)));
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.tap(find.text('Claude'));
      await tester.pumpAndSettle();
      expect(find.text('Claude · 3 volte'), findsOneWidget);
      expect(find.byTooltip('Mostra URL completo'), findsNothing);
      await tester.longPress(find.text('Prima'));
      await tester.pumpAndSettle();
      expect(find.text('https://claude.ai/a'), findsOneWidget);
      // Build 381: the grouped row lists where the address is.
      expect(find.text('In 3 punti'), findsOneWidget);
      expect(find.byKey(const ValueKey('link-place-2')), findsOneWidget);
      expect(find.text('Seconda'), findsWidgets);
      await tester.tap(find.text('Chiudi'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sostituisci ovunque'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('link-url')),
        'https://example.org/b',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      Future<List<String?>> notes() async => [
        for (final t in await db.select(db.tasks).get()) t.notes,
      ];
      expect(await notes(), [
        'https://example.org/b e ancora https://example.org/b',
        '[Chat](https://example.org/b)',
      ]);
      // Claude has no links left: back to the services.
      expect(find.text('1 servizio'), findsOneWidget);
      expect(find.text('Link sostituiti in 2 testi'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(await notes(), [
        'https://claude.ai/a e ancora https://claude.ai/a',
        '[Chat](https://claude.ai/a)',
      ]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  test('ricerca e Link per servizio usano la stessa lista (build 380)', () {
    for (final service in knownWebServices) {
      for (final alias in service.aliases) {
        expect(serviceUrlTerms(alias), service.urlTerms, reason: alias);
      }
      for (final term in service.urlTerms) {
        expect(
          linkService(
            Uri.parse('https://${term.endsWith('/') ? term : '$term/'}x'),
          ),
          service.name,
          reason: term,
        );
      }
    }
  });
}
