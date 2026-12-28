import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/synced_settings.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/card_index.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/project_card.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/services/export_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String catalog(Map<String, String> titles) => jsonEncode({
  'until': DateTime.utc(2035).millisecondsSinceEpoch,
  'cards': [
    for (final e in titles.entries) {'doc': e.key, 'title': e.value},
  ],
});

void main() {
  final day = DateTime.utc(2030);
  test('specific words, abbreviations, accents, ambiguity and expiry', () {
    final index = CardIndex.decode(
      catalog({
        'a': 'Mobilità urbana',
        'b': 'Mobilità regionale',
        'c': 'Progetto ABC',
        'd': 'Botanica entro marzo 2030',
        '../bad': 'Invalido',
      }),
    )!;
    List<String> ids(String query) =>
        index.suggest(query, now: day).map((e) => e.card.id).toList();
    expect(ids('Mobilita'), isEmpty);
    expect(ids('mobilita urbana'), ['a']);
    expect(ids('controllare abc'), ['c']);
    expect(ids('controllare botanica'), ['d']);
    expect(
      ids('invalido marzo entro 2030 https://example.org/botanica'),
      isEmpty,
    );
    expect(ids('botanical'), isEmpty);
    expect(index.suggest('botanica', now: DateTime.utc(2035)), isEmpty);
    expect(CardIndex.decode('not json'), isNull);
    expect(CardIndex.decode('[]'), isNull);
  });
  test('best three only, stable order, no duplicate of the manual card', () {
    final index = CardIndex.decode(
      catalog({
        'd': 'Casa blu Z',
        'b': 'Casa blu B',
        'c': 'Casa blu C',
        'a': 'Casa blu A',
        'e': 'Casa blu giardino',
      }),
    )!;
    expect(
      index
          .suggest('Casa blu giardino', now: day, exclude: 'a')
          .map((e) => e.card.id),
      ['e', 'b', 'c'],
    );
  });

  testWidgets('Today without a project uses local titles and reacts to sync', (
    tester,
  ) async {
    AppClock.source = () => day;
    addTearDown(AppClock.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, deviceId: 'synthetic');
    final settings = SyncedSettings(db);
    await repo.create('Ripassare botanica');
    await tester.pumpWidget(
      TodoApp(repository: repo, enablePlatformServices: false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ripassare botanica'));
    await tester.pumpAndSettle();
    expect(find.text('Contesto'), findsNothing);
    final value = catalog({
      'a': 'Botanica generale',
      'b': 'Geologia applicata',
    });
    expect(
      await settings.applyRemote(CardIndex.key, value, deleted: false, at: 1),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('Contesto'), findsOneWidget);
    expect(find.text('Botanica generale'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('task-editor-title')),
      'Esame geologia',
    );
    await tester.pumpAndSettle();
    expect(find.text('Botanica generale'), findsNothing);
    expect(find.text('Geologia applicata'), findsOneWidget);
    expect(
      await ExportService(db).exportJson(),
      isNot(contains('Geologia applicata')),
    );
    expect(
      (await settings.pending()).any((row) => row.key == CardIndex.key),
      isFalse,
    );
    await settings.applyRemote(CardIndex.key, null, deleted: true, at: 2);
    await tester.pumpAndSettle();
    expect(find.text('Contesto'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('manual project card remains the only link for its document', (
    tester,
  ) async {
    AppClock.source = () => day;
    addTearDown(AppClock.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, deviceId: 'synthetic');
    final project = await repo.createProject('Laboratorio');
    await repo.create(
      'Ripassare botanica',
      projectId: project,
      showDate: AppClock.now().toIso8601String().substring(0, 10),
    );
    final settings = SyncedSettings(db);
    await settings.applyRemote(
      CardIndex.key,
      catalog({'a': 'Botanica generale'}),
      deleted: false,
      at: 1,
    );
    await settings.write('${ProjectCard.prefix}$project', '{"doc":"a"}');
    await tester.pumpWidget(
      TodoApp(repository: repo, enablePlatformServices: false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ripassare botanica'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Apri scheda Second Brain'), findsOneWidget);
    expect(find.text('Contesto'), findsNothing);
    await settings.write('${ProjectCard.prefix}$project', null);
    await tester.pumpAndSettle();
    expect(find.text('Botanica generale'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
