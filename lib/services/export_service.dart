import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;
import 'package:uuid/uuid.dart';

import '../data/local/database.dart';
import '../data/sync/synced_settings.dart';
import '../domain/clock.dart';
import '../domain/earnings_history.dart' show earningsMonthPrefix;
import '../domain/project_card.dart';
import '../domain/task_series.dart';

class ImportPreview {
  const ImportPreview({
    required this.added,
    required this.updated,
    required this.unchanged,
    this.projects = 0,
    this.sections = 0,
    this.settings = 0,
    this.skippedPurged = 0,
    this.legacy = false,
  });
  final int added,
      updated,
      unchanged,
      projects,
      sections,
      settings,
      skippedPurged;
  final bool legacy;
}

/// Portable preferences only. Identity, sync receipts, purge markers, calendar
/// mappings, maintenance timestamps, drafts and health data are never imported.
/// `last_quick_project` and `project_view:*` are no longer read by the app
/// (builds 356 and 361): since build 380 they are neither exported nor
/// imported, and `TaskRepository.removeRetiredSettings` removes them from the device.
bool isPortableTodoSetting(String key) =>
    key == 'evening_start_minutes' ||
    key.startsWith('evening_routine:') ||
    key.startsWith(ProjectCard.prefix) ||
    key.startsWith(TaskSeries.settingPrefix) ||
    key.startsWith(earningsMonthPrefix);

class _Backup {
  _Backup(this.tasks, this.projects, this.sections, this.settings, this.legacy);
  final List<Task> tasks;
  final List<Project> projects;
  final List<ProjectSection> sections;
  final List<AppSetting> settings;
  final bool legacy;
}

typedef EncodedBackup = ({Uint8List bytes, String contentHash});

String encodeExportDocument(Map<String, Object?> document) =>
    const JsonEncoder.withIndent('  ').convert(document);

/// SHA-256 of an export without `exported_at`, which changes every time:
/// equal content gives an equal hash.
String backupContentHash(String json) => sha256
    .convert(
      utf8.encode(json.replaceFirst(RegExp(r'"exported_at": "[^"]*"'), '')),
    )
    .toString();

/// Top level so [compute] can run it in another isolate.
EncodedBackup encodeBackupDocument(Map<String, Object?> document) {
  final json = encodeExportDocument(document);
  return (
    bytes: Uint8List.fromList(utf8.encode(json)),
    contentHash: backupContentHash(json),
  );
}

class ExportService {
  ExportService(this.db);
  final AppDatabase db;

  Future<String> exportJson({DateTime? exportedAt}) async =>
      encodeExportDocument(await _exportDocument(exportedAt));

  /// Automatic backup bytes and their content hash. From [isolateFromTasks]
  /// tasks, encoding, UTF-8 and hashing run in a background isolate (inline
  /// on the web): at 10,000 rows they paused the interface for about 0.75 s
  /// on the Galaxy (P2, October 2026). Smaller exports stay inline, where
  /// starting an isolate would cost more than the work. Either way the output
  /// is byte for byte that of [exportJson].
  Future<EncodedBackup> exportBackup({
    DateTime? exportedAt,
    @visibleForTesting int isolateFromTasks = 500,
  }) async {
    final document = await _exportDocument(exportedAt);
    return (document['tasks']! as List).length >= isolateFromTasks
        ? compute(encodeBackupDocument, document)
        : encodeBackupDocument(document);
  }

  /// Rows are read in one transaction, so the export is a consistent snapshot.
  Future<Map<String, Object?>> _exportDocument(DateTime? exportedAt) =>
      db.transaction(() async {
        final tasks = await (db.select(
          db.tasks,
        )..orderBy([(r) => OrderingTerm(expression: r.id)])).get();
        final projects = await (db.select(
          db.projects,
        )..orderBy([(r) => OrderingTerm(expression: r.id)])).get();
        final sections = await (db.select(
          db.projectSections,
        )..orderBy([(r) => OrderingTerm(expression: r.id)])).get();
        final settings = await (db.select(
          db.appSettings,
        )..orderBy([(r) => OrderingTerm(expression: r.key)])).get();
        final projectKeys = projects
            .map((p) => '${ProjectCard.prefix}${p.id}')
            .toSet();
        return {
          'format': 'deterministic_todo',
          'version': 2,
          'exported_at': (exportedAt ?? AppClock.now())
              .toUtc()
              .toIso8601String(),
          'tasks': tasks.map((r) => r.toJson()).toList(),
          'projects': projects.map((r) => r.toJson()).toList(),
          'sections': sections.map((r) => r.toJson()).toList(),
          'settings': settings
              .where(
                (r) =>
                    isPortableTodoSetting(r.key) &&
                    (!r.key.startsWith(ProjectCard.prefix) ||
                        (projectKeys.contains(r.key) &&
                            ProjectCard.decode(r.value) != null)),
              )
              .map((r) => r.toJson())
              .toList(),
        };
      });

  Future<String> exportCsv() async {
    final tasks = await db.select(db.tasks).get();
    const columns = [
      'id',
      'title',
      'notes',
      'item_kind',
      'status',
      'show_date',
      'completed_at',
      'deleted_at',
    ];
    final lines = <String>[columns.join(',')];
    for (final task in tasks) {
      lines.add(
        [
          task.id,
          task.title,
          task.notes ?? '',
          task.itemKind,
          task.status,
          task.showDate ?? '',
          task.completedAt?.toString() ?? '',
          task.deletedAt?.toString() ?? '',
        ].map(_csvCell).join(','),
      );
    }
    return lines.join('\r\n');
  }

  _Backup _parse(String source) {
    try {
      final root = jsonDecode(source);
      if (root is! Map<String, dynamic> ||
          root['format'] != 'deterministic_todo' ||
          !const [1, 2].contains(root['version'])) {
        throw const FormatException('Formato di backup non supportato');
      }
      final legacy = root['version'] == 1;
      List<T> rows<T>(
        String key,
        T Function(Map<String, dynamic>) decode, {
        bool optional = false,
      }) {
        final raw = root[key];
        if (raw == null && optional) return [];
        if (raw is! List) {
          throw const FormatException('Elenco del backup non valido');
        }
        final ids = <String>{};
        return raw.map((entry) {
          if (entry is! Map<String, dynamic>) {
            throw const FormatException('Riga del backup non valida');
          }
          final id = entry[key == 'settings' ? 'key' : 'id'];
          if (id is! String || id.isEmpty || !ids.add(id)) {
            throw const FormatException(
              'Identificatore mancante o duplicato nel backup',
            );
          }
          return decode(entry);
        }).toList();
      }

      final tasks = rows('tasks', (r) {
        final task = Task.fromJson({'itemKind': 'task', ...r});
        if (task.title.trim().isEmpty ||
            task.logicalVersion < 1 ||
            task.priority < 1 ||
            task.priority > 4) {
          throw const FormatException('Attività del backup non valida');
        }
        return task;
      });
      final projects = rows('projects', Project.fromJson, optional: legacy);
      final sections = rows(
        'sections',
        ProjectSection.fromJson,
        optional: legacy,
      );
      if (projects.any((r) => r.name.trim().isEmpty || r.logicalVersion < 1) ||
          sections.any((r) => r.name.trim().isEmpty || r.logicalVersion < 1)) {
        throw const FormatException('Progetto o sezione del backup non validi');
      }
      final settings = rows(
        'settings',
        AppSetting.fromJson,
        optional: legacy,
      ).where((r) => isPortableTodoSetting(r.key)).toList();
      final ids = projects.map((p) => p.id).toSet();
      for (final setting in settings) {
        if (!setting.key.startsWith(ProjectCard.prefix)) continue;
        final project = setting.key.substring(ProjectCard.prefix.length);
        if (!ids.contains(project) ||
            ProjectCard.decode(setting.value) == null) {
          throw const FormatException('Scheda Second Brain non valida');
        }
      }
      return _Backup(tasks, projects, sections, settings, legacy);
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException('Backup non valido o incompleto');
    }
  }

  Future<bool> _purged(String table, String id) => db.isPurged(table, id);

  Future<ImportPreview> preview(String source) =>
      db.transaction(() => _preview(_parse(source)));

  Future<ImportPreview> _preview(_Backup backup) async {
    var added = 0,
        updated = 0,
        unchanged = 0,
        projects = 0,
        sections = 0,
        purged = 0;
    for (final task in backup.tasks) {
      if (await _purged('tasks', task.id)) {
        purged++;
        continue;
      }
      final old = await (db.select(
        db.tasks,
      )..where((r) => r.id.equals(task.id))).getSingleOrNull();
      if (old == null) {
        added++;
      } else if (task.logicalVersion > old.logicalVersion) {
        updated++;
      } else {
        unchanged++;
      }
    }
    for (final row in backup.projects) {
      if (await _purged('projects', row.id)) {
        purged++;
        continue;
      }
      final old = await (db.select(
        db.projects,
      )..where((r) => r.id.equals(row.id))).getSingleOrNull();
      if (old == null || row.logicalVersion > old.logicalVersion) projects++;
    }
    for (final row in backup.sections) {
      if (await _purged('project_sections', row.id)) {
        purged++;
        continue;
      }
      final old = await (db.select(
        db.projectSections,
      )..where((r) => r.id.equals(row.id))).getSingleOrNull();
      if (old == null || row.logicalVersion > old.logicalVersion) sections++;
    }
    return ImportPreview(
      added: added,
      updated: updated,
      unchanged: unchanged,
      projects: projects,
      sections: sections,
      settings: backup.settings.length,
      skippedPurged: purged,
      legacy: backup.legacy,
    );
  }

  Future<ImportPreview> importValidated(String source) async {
    final backup = _parse(source); // Decode every row before any write.
    return db.withRevisionSource('backup_import', () async {
      final result = await _preview(backup);
      // Existing newer rows win. Triggers atomically enqueue project/section intents.
      for (final row in backup.projects) {
        if (await _purged('projects', row.id)) continue;
        final old = await (db.select(
          db.projects,
        )..where((r) => r.id.equals(row.id))).getSingleOrNull();
        if (old == null || row.logicalVersion > old.logicalVersion) {
          await db
              .into(db.projects)
              .insertOnConflictUpdate(row.toCompanion(false));
        }
      }
      for (final row in backup.sections) {
        if (await _purged('project_sections', row.id)) continue;
        final old = await (db.select(
          db.projectSections,
        )..where((r) => r.id.equals(row.id))).getSingleOrNull();
        if (old == null || row.logicalVersion > old.logicalVersion) {
          await db
              .into(db.projectSections)
              .insertOnConflictUpdate(row.toCompanion(false));
        }
      }
      for (final task in backup.tasks) {
        if (await _purged('tasks', task.id)) continue;
        final old = await (db.select(
          db.tasks,
        )..where((r) => r.id.equals(task.id))).getSingleOrNull();
        if (old != null && old.logicalVersion >= task.logicalVersion) continue;
        await db.into(db.tasks).insertOnConflictUpdate(task.toCompanion(false));
        await db
            .into(db.outboxEntries)
            .insert(
              OutboxEntriesCompanion.insert(
                operationId: const Uuid().v4(),
                entityId: task.id,
                operation: task.deletedAt == null ? 'upsert' : 'delete',
                payload: jsonEncode({
                  'id': task.id,
                  'version': task.logicalVersion,
                  'schema': 2,
                  'kind': 'replace',
                  'snapshot': task.toJson(),
                }),
                createdAt: AppClock.nowUtc().microsecondsSinceEpoch,
              ),
            );
      }
      final synced = SyncedSettings.forDatabase(db);
      for (final setting in backup.settings) {
        // A month already saved here is at least as good as its backup.
        if (setting.key.startsWith(earningsMonthPrefix) &&
            await synced.read(setting.key) != null) {
          continue;
        }
        if (!SyncedSettings.isSynced(setting.key)) {
          await db.into(db.appSettings).insertOnConflictUpdate(setting);
          continue;
        }
        final current = await synced.read(setting.key);
        if (setting.key.startsWith(ProjectCard.prefix)) {
          // A restore must not replace or resurrect a link edited here.
          final project = setting.key.substring(ProjectCard.prefix.length);
          if (current != null ||
              await synced.read('${SyncedSettings.metaPrefix}${setting.key}') !=
                  null ||
              await _purged('projects', project)) {
            continue;
          }
          await synced.write(
            setting.key,
            ProjectCard.decode(setting.value)!.encode(),
          );
          continue;
        }
        // A series already known here is newer than its backup.
        if (current == setting.value ||
            (current != null &&
                setting.key.startsWith(TaskSeries.settingPrefix))) {
          continue;
        }
        // Recorded as a change, so the other devices follow the restore.
        await synced.write(setting.key, setting.value);
      }
      return result;
    });
  }

  String _csvCell(String value) => '"${value.replaceAll('"', '""')}"';
}
