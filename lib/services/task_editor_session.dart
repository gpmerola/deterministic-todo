import '../data/editor_drafts.dart';
import '../data/local/database.dart';
import '../data/task_repository.dart';
import 'agenda_tasks.dart';
import 'calendar_service.dart';
import 'evening_routine.dart';

/// One editor session. All reads stay local, export is explicit.
final class TaskEditorSession {
  TaskEditorSession(TaskRepository repository) : _db = repository.db;
  final AppDatabase _db;
  late final drafts = EditorDrafts(_db);
  late final links = AgendaTaskLinks(_db);
  late final routine = EveningRoutine(_db);
  Stream<List<OutboxEntry>> pending(String id) => (_db.select(
    _db.outboxEntries,
  )..where((r) => r.entityId.equals(id))).watch();
  Future<Task> reload(String id) =>
      (_db.select(_db.tasks)..where((row) => row.id.equals(id))).getSingle();
  Future<CalendarExportResult> export(Task saved) =>
      CalendarService(_db).exportTask(saved);
}
