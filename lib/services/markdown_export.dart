import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show compute;

import '../data/local/database.dart';
import '../data/task_series_store.dart';
import '../domain/link_syntax.dart';
import '../domain/task.dart';
import 'evening_routine.dart';

typedef _Snapshot = (
  List<Project>,
  List<ProjectSection>,
  List<Task>,
  Set<String>,
  Map<String, String?>,
);

/// Read a consistent snapshot only on explicit request. Never include settings,
/// drafts, deleted records, sync metadata or external calendar contents.
Future<Uint8List> exportMarkdown(AppDatabase db) async {
  final series = TaskSeriesStore(db);
  await series.load();
  final snapshot = await db.transaction(() async {
    final projects =
        await (db.select(db.projects)
              ..where((p) => p.isArchived.equals(false))
              ..orderBy([
                (p) => OrderingTerm.asc(p.position),
                (p) => OrderingTerm.asc(p.id),
              ]))
            .get();
    final sections =
        await (db.select(db.projectSections)
              ..where((s) => s.isArchived.equals(false))
              ..orderBy([
                (s) => OrderingTerm.asc(s.position),
                (s) => OrderingTerm.asc(s.id),
              ]))
            .get();
    final tasks =
        await (db.select(db.tasks)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([
                (t) => OrderingTerm.asc(t.position),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    final flags =
        await (db.select(db.appSettings)..where(
              (r) =>
                  r.key.like('evening!_routine:%', escapeChar: '!') &
                  r.value.equals('1'),
            ))
            .get();
    return (
      projects,
      sections,
      tasks,
      {
        for (final row in flags)
          row.key.substring(EveningRoutine.prefix.length),
      },
      {for (final task in tasks) task.id: series.labelDate(task)},
    );
  });
  return compute(_encode, snapshot);
}

String _part(int index, String name) {
  final clean = markdownToPlainText(name)
      .replaceAll(RegExp(r'[^a-zA-Z0-9À-ÿ]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  final short = clean.isEmpty
      ? 'Todo'
      : clean.substring(0, clean.length.clamp(0, 48));
  return '${index.toString().padLeft(3, "0")}-$short';
}

Uint8List _encode(_Snapshot snapshot) {
  final (projects, sections, tasks, evening, seriesDates) = snapshot;
  final zip = Archive();
  void add(String path, String body) {
    final bytes = utf8.encode(body);
    zip.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  final index = StringBuffer('# Todo\n\n');
  final folders = {
    for (final (i, p) in projects.indexed) p.id: _part(i + 1, p.name),
  };
  final byProject = <String, List<ProjectSection>>{};
  final owners = <String, String>{};
  for (final s in sections) {
    if (!folders.containsKey(s.projectId)) continue;
    (byProject[s.projectId] ??= []).add(s);
    owners[s.id] = s.projectId;
  }
  final buckets = <(String?, String?), List<Task>>{};
  for (final task in tasks) {
    final project = folders.containsKey(task.projectId) ? task.projectId : null;
    final section = project != null && owners[task.sectionId] == project
        ? task.sectionId
        : null;
    (buckets[(project, section)] ??= []).add(task);
  }
  void write(String path, String heading, List<Task> rows) {
    final body = StringBuffer('# $heading\n\n');
    for (final t in rows) {
      final completed = t.status == 'completed';
      body.writeln(
        '- [${completed ? "x" : " "}] ${t.title.replaceAll("\n", "\n  ")}',
      );
      final minutes = t.timeMinutes;
      final meta = [
        ?t.showDate,
        if (minutes != null)
          '${(minutes ~/ 60).toString().padLeft(2, "0")}:${(minutes % 60).toString().padLeft(2, "0")}',
        ?t.timeZone,
        if (t.priority > 1) 'P${5 - t.priority}',
        if (t.recurrence != null)
          recurrenceSmartLabel(t.recurrence, seriesDates[t.id]),
        if (evening.contains(EveningRoutine.identity(t))) 'Routine serale',
        if (t.status == 'waiting') 'In attesa',
        if (t.status == 'proposed') 'Proposta AI, da accettare',
      ];
      if (meta.isNotEmpty) body.writeln('  - ${meta.join(" · ")}');
      if (t.notes?.isNotEmpty ?? false) {
        body.writeln();
        for (final line in const LineSplitter().convert(t.notes!)) {
          body.writeln('  $line');
        }
      }
      body.writeln();
    }
    add(path, body.toString());
  }

  index.writeln('- [Inbox](Inbox.md)');
  write('Inbox.md', 'Inbox', buckets[(null, null)] ?? []);
  for (final p in projects) {
    final folder = folders[p.id]!;
    final title = p.name.replaceAll('\n', ' ');
    index.writeln('- [${markdownToPlainText(title)}]($folder/Attivita.md)');
    write('$folder/Attivita.md', title, buckets[(p.id, null)] ?? []);
    for (final (i, s) in (byProject[p.id] ?? <ProjectSection>[]).indexed) {
      final path = '$folder/${_part(i + 1, s.name)}.md';
      index.writeln('  - [${markdownToPlainText(s.name)}]($path)');
      write(path, '$title / ${s.name}', buckets[(p.id, s.id)] ?? []);
    }
  }
  add('Indice.md', index.toString());
  return Uint8List.fromList(ZipEncoder().encode(zip)!);
}
