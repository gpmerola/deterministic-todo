import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/synced_settings.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/project_card.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/today_menu.dart';

const link = 'https://docs.google.com/document/d/test_123-abc/edit';

void main() {
  test(
    'only valid Docs links survive, without account or sharing parameters',
    () {
      final card = ProjectCard.fromLink(' $link?usp=sharing#heading=h.test ')!;
      expect(card.uri.toString(), link);
      expect(ProjectCard.decode(card.encode())!.uri, card.uri);
      expect(
        ProjectCard.fromLink(link.replaceFirst('/d/', '/u/1/d/'))!.id,
        card.id,
      );
      for (final bad in [
        link.replaceFirst('https', 'http'),
        link.replaceFirst('.com', '.com.example.org'),
        link.replaceFirst('.com', '.com@example.org'),
        link.replaceFirst('/document', '/spreadsheets'),
        link.replaceFirst('/d/', '/d/e/'),
        'https://docs.google.com/document/d//edit',
        'javascript:alert(1)',
      ]) {
        expect(ProjectCard.fromLink(bad), isNull, reason: bad);
      }
      for (final raw in ['{', 'null', '{"doc":"../redirect"}', '{"doc":3}']) {
        expect(ProjectCard.decode(raw), isNull);
      }
    },
  );

  testWidgets('link, open editor, replace remotely and unlink from project', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, deviceId: 'synthetic');
    final project = await repo.createProject('Studio');
    await repo.create('Bozza', projectId: project);
    final key = '${ProjectCard.prefix}$project';
    final settings = SyncedSettings.forDatabase(db);
    final menu = find.byKey(ValueKey('project-actions-$project'));
    const label = 'Apri scheda Second Brain';
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      TodoApp(repository: repo, enablePlatformServices: false),
    );
    await tester.pumpAndSettle();
    await openProjects(tester);
    await tester.pumpAndSettle();
    await tap(find.text('Studio'));
    expect(find.text(label), findsNothing);
    await tap(menu);
    await tap(find.text('Scheda Second Brain'));
    await tester.enterText(find.byType(TextFormField), 'https://example.org');
    await tap(find.text('Collega'));
    expect(await settings.read(key), isNull);
    await tester.enterText(find.byType(TextFormField), '$link?usp=sharing');
    await tap(find.text('Collega'));
    expect(find.text(label), findsOneWidget);
    final change = (await settings.pending()).singleWhere(
      (row) => row.key == key,
    );
    expect(ProjectCard.decode(change.value)!.uri.toString(), link);
    await tap(find.text('Bozza'));
    expect(find.byTooltip(label), findsOneWidget);
    expect(
      await settings.applyRemote(key, null, deleted: true, at: change.at - 1),
      isFalse,
    );
    expect(
      await settings.applyRemote(key, null, deleted: true, at: change.at + 1),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip(label), findsNothing);
    await settings.write(key, change.value);
    await tester.pumpAndSettle();
    expect(find.byTooltip(label), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(menu);
    await tap(find.text('Scheda Second Brain'));
    await tap(find.text('Scollega'));
    expect(find.text(label), findsNothing);
    expect(
      (await settings.pending()).singleWhere((row) => row.key == key).deleted,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
