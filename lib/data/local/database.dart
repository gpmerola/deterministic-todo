import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/clock.dart';
import 'database_connection_native.dart'
    if (dart.library.js_interop) 'database_connection_web.dart';

part 'database.g.dart';
part 'revision_schema.dart';
part 'project_intents.dart';
part 'fingerprint_cache_schema.dart';
part 'local_state.dart';

class Tasks extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get title => text().withLength(min: 1)();
  TextColumn get notes => text().nullable()();
  TextColumn get itemKind => text().withDefault(const Constant('task'))();
  TextColumn get status => text()();
  TextColumn get showDate => text().nullable()();
  IntColumn get timeMinutes => integer().nullable()();
  TextColumn get timeZone => text().nullable()();
  IntColumn get priority => integer().withDefault(const Constant(1))();
  TextColumn get projectId => text().nullable()();
  TextColumn get sectionId => text().nullable()();
  TextColumn get externalSource => text().nullable()();
  TextColumn get externalId => text().nullable()();
  IntColumn get position => integer()();
  TextColumn get recurrence => text().nullable()();
  TextColumn get seriesId => text().nullable()();
  TextColumn get occurrenceKey => text().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get completedAt => integer().nullable()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get logicalVersion => integer().withDefault(const Constant(1))();
  TextColumn get deviceId => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {seriesId, occurrenceKey},
  ];
}

class Projects extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get name => text().withLength(min: 1)();
  TextColumn get color => text().nullable()();
  TextColumn get parentId => text().nullable()();
  IntColumn get position => integer()();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  TextColumn get externalSource => text().nullable()();
  TextColumn get externalId => text().nullable()();
  IntColumn get logicalVersion => integer().withDefault(const Constant(1))();
  TextColumn get deviceId => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class ProjectSections extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get projectId => text()();
  TextColumn get name => text().withLength(min: 1)();
  IntColumn get position => integer()();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  TextColumn get externalSource => text().nullable()();
  TextColumn get externalId => text().nullable()();
  IntColumn get logicalVersion => integer().withDefault(const Constant(1))();
  TextColumn get deviceId => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class OutboxEntries extends Table {
  TextColumn get operationId => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get payload => text()();
  IntColumn get createdAt => integer()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {operationId};
}

class ActivityRevisions extends Table {
  IntColumn get sequence => integer().autoIncrement()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()();
  TextColumn get source => text()();
  IntColumn get recordedAt => integer()();
  TextColumn get beforeJson => text().nullable()();
  TextColumn get afterJson => text().nullable()();
  TextColumn get operationIds => text().withDefault(const Constant('[]'))();
  TextColumn get eventKey => text().nullable().unique()();
}

class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// See `local_state.dart`: what the device needs to work, not what the user
/// chose (`app_settings`).
@DataClassName('LocalStateEntry')
class LocalState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Tasks,
    Projects,
    ProjectSections,
    OutboxEntries,
    AppSettings,
    LocalState,
    ActivityRevisions,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 12;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await _createPerformanceIndexes();
      await _createOutboxIndex();
      await _createImportIndexes();
      await _installFingerprintCache(this);
      await _installRevisionTriggers(this);
      await _installProjectIntents(this);
      // Nothing merged by older builds: no equal-version repair pull needed.
      await writeState('sync_repair:remote_nulls_v1', '1');
    },
    onUpgrade: (migrator, from, to) async {
      // First: the steps below read and write the moved keys.
      if (from < 12) {
        if (!await _tableExists('local_state')) {
          await migrator.createTable(localState);
        }
        await _moveLocalState(this);
      }
      if (from < 10) await _installFingerprintCache(this);
      if (from < 2) await _createPerformanceIndexes();
      if (from < 4) await _ensureImportSchema(migrator);
      if (from < 5 && !await _columnExists('tasks', tasks.itemKind.$name)) {
        await migrator.addColumn(tasks, tasks.itemKind);
      }
      if (from < 7 && !await _tableExists('activity_revisions')) {
        await migrator.createTable(activityRevisions);
      }
      if (from < 6) {
        await customStatement('DROP INDEX IF EXISTS tasks_kind_order_idx');
      }
      if (from < 7) await _installRevisionTriggers(this);
      if (from < 8) await _installProjectIntents(this, migrate: true);
      if (from < 9) {
        await _createOutboxIndex();
        for (final table in ['projects', 'project_sections']) {
          for (final operation in ['insert', 'update']) {
            await customStatement(
              'DROP TRIGGER IF EXISTS ${table}_intent_$operation',
            );
          }
        }
        await _installProjectIntents(this);
      }
      if (from < 11) await _dropDueDate();
      if (from < 12) await _reinstallTriggers(this);
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      if (!databaseInBrowser) {
        await customStatement('PRAGMA journal_mode = WAL');
      }
      // Obsolete since AI capture was retired. Never touch provider keys.
      await (delete(
        appSettings,
      )..where((s) => s.key.equals('agenda_ai_event_calendar'))).go();
      await (delete(activityRevisions)..where(
            (row) => row.recordedAt.isSmallerThanValue(
              AppClock.now()
                  .toUtc()
                  .subtract(const Duration(days: 90))
                  .microsecondsSinceEpoch,
            ),
          ))
          .go();
    },
  );

  Future<void> _ensureImportSchema(Migrator migrator) async {
    for (final column in [
      tasks.priority,
      tasks.itemKind,
      tasks.projectId,
      tasks.sectionId,
      tasks.externalSource,
      tasks.externalId,
    ]) {
      if (!await _columnExists('tasks', column.$name)) {
        await migrator.addColumn(tasks, column);
      }
    }
    if (!await _tableExists('projects')) await migrator.createTable(projects);
    if (!await _tableExists('project_sections')) {
      await migrator.createTable(projectSections);
    }
    await _createImportIndexes();
  }

  /// `due_date` was never shown or edited. Revision triggers snapshot every
  /// column and SQLite refuses DROP COLUMN while a trigger or index names it,
  /// so both are rebuilt from the current Dart schema.
  Future<void> _dropDueDate() async {
    if (!await _columnExists('tasks', 'due_date')) return;
    for (final operation in ['insert', 'update', 'delete']) {
      await customStatement('DROP TRIGGER IF EXISTS tasks_history_$operation');
    }
    await customStatement('DROP INDEX IF EXISTS tasks_dates_idx');
    try {
      await customStatement('ALTER TABLE tasks DROP COLUMN due_date');
    } on Object {
      // An engine without DROP COLUMN keeps an unused nullable column:
      // Drift names its columns explicitly, so startup must not fail here.
    }
    await _createPerformanceIndexes();
    await _installRevisionTriggers(this);
  }

  Future<bool> _columnExists(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((row) => row.read<String>('name') == column);
  }

  Future<bool> _tableExists(String table) async {
    final row = await customSelect(
      'SELECT 1 FROM sqlite_master WHERE type = ? AND name = ? LIMIT 1',
      variables: [Variable.withString('table'), Variable.withString(table)],
    ).getSingleOrNull();
    return row != null;
  }

  Stream<Set<String>> watchOutboxOperationIds() =>
      (selectOnly(
        outboxEntries,
      )..addColumns([outboxEntries.operationId])).watch().map(
        (rows) => rows.map((r) => r.read(outboxEntries.operationId)!).toSet(),
      );

  Future<void> _createOutboxIndex() => customStatement(
    'CREATE INDEX IF NOT EXISTS outbox_entity_operation_idx '
    'ON outbox_entries (entity_id, operation)',
  );

  Future<void> _createPerformanceIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS tasks_status_order_idx '
      'ON tasks (deleted_at, status, position, created_at, id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS tasks_dates_idx '
      'ON tasks (deleted_at, show_date)',
    );
  }

  Future<void> _createImportIndexes() async {
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS tasks_external_idx '
      'ON tasks (external_source, external_id) WHERE external_id IS NOT NULL',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS projects_external_idx '
      'ON projects (external_source, external_id) WHERE external_id IS NOT NULL',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS sections_external_idx '
      'ON project_sections (external_source, external_id) WHERE external_id IS NOT NULL',
    );
  }
}

QueryExecutor _openConnection() => openDatabaseConnection();
