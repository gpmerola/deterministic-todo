import '../data/local/database.dart';
import '../data/task_repository.dart';
import '../domain/link_syntax.dart';
import '../domain/quick_add_metadata.dart';
import '../domain/task.dart';
import '../domain/task_planning.dart';

/// Text and choices of one quick-add submission.
typedef QuickAddInput = ({
  String text,
  String notes,
  int priority,
  String? projectId,
  String? sectionId,
  CivilDate? date,
});

/// Owns quick-add persistence and its next-opening cache; never owns UI state.
/// Build 356: no project is remembered between openings. A task gets a
/// project only when the user names one (`#Progetto`, the picker, or adding
/// from inside a project): the old "last project" default silently filed
/// every new task in whatever project was used last.
class QuickAddService {
  QuickAddService(this.repository);
  final TaskRepository repository;
  List<Project> projects = const [];

  Future<void> refresh() async {
    final db = repository.db;
    final all = await db.select(db.projects).get();
    projects = all.where((item) => !item.isArchived).toList();
  }

  Future<void> create(
    QuickAddInput input, {
    required List<Project> projects,
  }) async {
    final metadata = parseQuickAddMetadata(
      input.text,
      defaultPriority: input.priority,
      defaultProjectId: input.projectId,
      projectsByName: {
        for (final project in projects.where((item) => !item.isArchived))
          project.name: project.id,
      },
    );
    final parsed = parsePlannedQuickTask(metadata.text, fallback: input.date);
    final notes = input.notes.trim();
    await repository.create(
      linkifyPlainUrls(parsed.title),
      showDate: parsed.showDate!.toString(),
      notes: notes.isEmpty ? null : linkifyPlainUrls(notes),
      recurrence: parsed.recurrence,
      priority: metadata.priority,
      projectId: metadata.projectId,
      sectionId: metadata.projectId == input.projectId ? input.sectionId : null,
    );
  }
}
