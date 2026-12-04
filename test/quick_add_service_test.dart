import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/services/quick_add_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'creation preserves sections and links, and remembers no project',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = TaskRepository(db, deviceId: 'synthetic');
      final project = await repository.createProject('Progetto A');
      final other = await repository.createProject('Progetto B');
      final section = await repository.createProjectSection(
        project,
        'Sezione sintetica',
      );
      final service = QuickAddService(repository);
      await service.refresh();
      await service.create((
        text: 'Leggi domani',
        notes: 'https://example.com',
        priority: 2,
        projectId: project,
        sectionId: section,
      ), projects: service.projects);
      final first = await db.select(db.tasks).getSingle();
      expect(first.sectionId, section);
      expect(first.notes, contains('https://example.com'));
      await service.create((
        text: 'Rivedi #Progetto B p1 ogni giorno',
        notes: '',
        priority: 1,
        projectId: project,
        sectionId: section,
      ), projects: service.projects);
      final second = (await db.select(db.tasks).get()).singleWhere(
        (t) => t.title == 'Rivedi',
      );
      expect(second.projectId, other);
      expect(second.sectionId, isNull);
      expect(second.priority, 4);
      expect(second.recurrence, isNotNull);
      // Build 356: without a project the task has none, whatever was used
      // before, and no preference is stored for the next opening.
      await service.create((
        text: 'Senza progetto',
        notes: '',
        priority: 1,
        projectId: null,
        sectionId: null,
      ), projects: service.projects);
      final third = (await db.select(db.tasks).get()).singleWhere(
        (t) => t.title == 'Senza progetto',
      );
      expect(third.projectId, isNull);
      expect(third.sectionId, isNull);
      final stored = await (db.select(
        db.appSettings,
      )..where((row) => row.key.equals('last_quick_project'))).get();
      expect(stored, isEmpty);
      final fresh = QuickAddService(repository);
      await fresh.refresh();
      expect(fresh.projects, hasLength(2));
    },
  );
}
