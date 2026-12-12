import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/markdown_export.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'portable archive preserves links, dates, sections, UTF8 and unique paths',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, deviceId: 'synthetic');
      final project = await repo.createProject('../Caffè / prova');
      await repo.createProject('Caffè / prova');
      final section = await repo.createProjectSection(project, 'Idee');
      await repo.create(
        'Prova 🟢',
        projectId: project,
        sectionId: section,
        showDate: '2027-01-03',
        notes: '[pagina](https://example.org)\nriga due',
        priority: 4,
      );
      await repo.create('Fatta', status: TaskStatus.completed);
      await repo.create('rimossa');
      await repo.softDelete(
        (await db.select(db.tasks).get()).firstWhere(
          (t) => t.title == 'rimossa',
        ),
      );
      final archive = ZipDecoder().decodeBytes(
        await exportMarkdown(db),
        verify: true,
      );
      final files = {
        for (final f in archive.files)
          f.name: utf8.decode(f.content as List<int>),
      };
      expect(files.length, 5);
      expect(files.keys.any((name) => name.contains('..')), false);
      expect(files['Inbox.md'], contains('[x] Fatta'));
      expect(files.values.join(), isNot(contains('rimossa')));
      final path = files.keys.singleWhere((name) => name.endsWith('Idee.md'));
      expect(files['Indice.md'], contains(path));
      for (final part in [
        'Prova 🟢',
        '2027-01-03',
        'P1',
        '[pagina](https://example.org)',
        'riga due',
      ]) {
        expect(files[path], contains(part));
      }
    },
  );
}
