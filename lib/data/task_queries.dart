import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show mapEquals;

import '../domain/link_inventory.dart';
import '../domain/task.dart';
import '../domain/text_fold.dart';
import 'local/database.dart';

/// Bounded reads. Implementations only need a local database.
mixin TaskQueries {
  AppDatabase get db;
  Stream<Map<String, int>> watchProjectCounts() => db
      .customSelect(
        "SELECT project_id, COUNT(*) AS n FROM tasks WHERE project_id IS NOT NULL AND deleted_at IS NULL AND status != 'completed' GROUP BY project_id",
        readsFrom: {db.tasks},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.read<String>('project_id'): row.read<int>('n'),
        },
      )
      .distinct(mapEquals);

  /// Read only the current screen; long descriptions in other views stay in SQLite.
  ///
  /// This is the only definition of view membership: the UI sorts and groups
  /// the rows but never filters them again. See [legacyOpenStatus].
  Stream<List<Task>> watchView({
    required String view,
    required String today,
    String? projectId,
    String? fromDate,
    String? throughDate,
  }) {
    if (view == 'completed') return watchCompleted();
    if (view == 'proposals') return watchProposals();
    final query = db.select(db.tasks)
      ..where(
        (t) =>
            t.deletedAt.isNull() &
            t.status.isNotIn([
              TaskStatus.completed.name,
              TaskStatus.proposed.name,
            ]),
      );
    Expression<bool> open($TasksTable t) =>
        t.status.equals(TaskStatus.waiting.name).not();
    switch (view) {
      case 'today':
        // Overdue and today's dated items, plus the Inbox: undated items
        // without a project. Waiting items only on their exact date.
        query.where(
          (t) =>
              (open(t) & t.showDate.isSmallerOrEqualValue(today)) |
              (open(t) & t.showDate.isNull() & t.projectId.isNull()) |
              t.showDate.equals(today),
        );
      case 'upcoming':
        query.where(
          (t) =>
              open(t) &
              t.showDate.isBiggerThanValue(today) &
              t.showDate.isBiggerOrEqualValue(fromDate ?? today) &
              t.showDate.isSmallerOrEqualValue(throughDate ?? today),
        );
      case 'projects':
        query.where(
          (t) => projectId == null
              ? const Constant(false)
              : t.projectId.equals(projectId),
        );
      default:
        query.where((t) => const Constant(false));
    }
    query.orderBy([
      (t) => OrderingTerm(expression: t.position),
      (t) => OrderingTerm(expression: t.createdAt),
      (t) => OrderingTerm(expression: t.id),
    ]);
    return query.watch();
  }

  /// Search filtered and bounded in SQLite: active items before completed
  /// ones, then by date. Matching ignores case and accents ("attivita"
  /// finds "attività"): accents are folded on both sides, `LIKE` folds case.
  Stream<List<Task>> watchSearch({
    required String text,
    bool projectOnly = false,
    String? onDate,
    bool undated = false,
    bool recurring = false,
    bool highPriority = false,
    int limit = searchLimit,
  }) {
    final pattern = searchLikePattern(text);
    final terms = serviceUrlTerms(text);
    Expression<bool> matches(String column) {
      Expression<bool> result = CustomExpression<String>(
        sqlFoldAccents(column),
      ).like(pattern, escapeChar: r'\');
      for (final term in terms) {
        result = result | CustomExpression<String>(column).like('%$term%');
      }
      return result;
    }

    final matchingProjects = db.selectOnly(db.projects)
      ..addColumns([db.projects.id])
      ..where(matches('"projects"."name"'));
    final inProject = db.tasks.projectId.isInQuery(matchingProjects);
    final query = db.select(db.tasks)..where((t) => t.deletedAt.isNull());
    if (text.isNotEmpty) {
      query.where(
        (t) => projectOnly
            ? inProject
            : matches('"tasks"."title"') |
                  matches('"tasks"."notes"') |
                  inProject,
      );
    }
    if (onDate != null) query.where((t) => t.showDate.equals(onDate));
    if (undated) query.where((t) => t.showDate.isNull());
    if (recurring) query.where((t) => t.recurrence.isNotNull());
    if (highPriority) query.where((t) => t.priority.isBiggerOrEqualValue(3));
    query
      ..orderBy([
        (t) => OrderingTerm(
          expression: t.status.equals(TaskStatus.completed.name),
        ),
        (t) => OrderingTerm(expression: t.showDate.isNull()),
        (t) => OrderingTerm(expression: t.showDate),
        (t) => OrderingTerm(expression: t.position),
        (t) => OrderingTerm(expression: t.id),
      ])
      ..limit(limit);
    return query.watch();
  }

  static const searchLimit = 100;

  Stream<List<Task>> watchAll() =>
      (db.select(db.tasks)
            ..where((task) => task.deletedAt.isNull())
            ..orderBy([
              (task) => OrderingTerm(expression: task.position),
              (task) => OrderingTerm(expression: task.createdAt),
              (task) => OrderingTerm(expression: task.id),
            ]))
          .watch();

  Stream<List<Task>> watchActive() =>
      (db.select(db.tasks)
            ..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.status.equals(TaskStatus.completed.name).not(),
            )
            ..orderBy([
              (task) => OrderingTerm(expression: task.position),
              (task) => OrderingTerm(expression: task.createdAt),
              (task) => OrderingTerm(expression: task.id),
            ]))
          .watch();

  // Count the same recoverable rows as watchTrash, without its page limit.
  Stream<({int trash, int undated})> watchSettingsCounts() => db
      .customSelect(
        '''
 SELECT (SELECT COUNT(*) FROM tasks WHERE deleted_at IS NULL AND show_date IS NULL
 AND project_id IS NULL AND status NOT IN ('completed', 'proposed')) AS undated,
 (SELECT COUNT(*) FROM projects WHERE is_archived = 1)
 + (SELECT COUNT(*) FROM project_sections WHERE is_archived = 1)
 + (SELECT COUNT(*) FROM tasks t WHERE t.deleted_at IS NOT NULL AND
 (t.status='completed' OR NOT EXISTS(SELECT 1 FROM tasks live WHERE live.series_id=t.series_id
 AND live.id<>t.id AND live.deleted_at IS NULL AND live.status<>'completed'))) AS trash
 ''',
        readsFrom: {db.tasks, db.projects, db.projectSections},
      )
      .watchSingle()
      .map(
        (row) =>
            (trash: row.read<int>('trash'), undated: row.read<int>('undated')),
      )
      .distinct();

  Stream<List<Task>> watchUndatedActive() =>
      (db.select(db.tasks)
            ..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.showDate.isNull() &
                  task.projectId.isNull() &
                  task.status.isNotIn([
                    TaskStatus.completed.name,
                    TaskStatus.proposed.name,
                  ]),
            )
            ..orderBy([
              (task) => OrderingTerm(expression: task.position),
              (task) => OrderingTerm(expression: task.createdAt),
              (task) => OrderingTerm(expression: task.id),
            ]))
          .watch();

  /// What the assistant suggests, newest first: only in «Proposte».
  Stream<List<Task>> watchProposals() =>
      (db.select(db.tasks)
            ..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.status.equals(TaskStatus.proposed.name),
            )
            ..orderBy([
              (task) => OrderingTerm(
                expression: task.createdAt,
                mode: OrderingMode.desc,
              ),
              (task) => OrderingTerm(expression: task.id),
            ]))
          .watch();

  Stream<int> watchProposalCount() => db
      .customSelect(
        "SELECT COUNT(*) AS n FROM tasks WHERE deleted_at IS NULL AND status = 'proposed'",
        readsFrom: {db.tasks},
      )
      .watchSingle()
      .map((row) => row.read<int>('n'))
      .distinct();

  Stream<List<Task>> watchCompleted({int limit = 200}) =>
      (db.select(db.tasks)
            ..where(
              (task) =>
                  task.deletedAt.isNull() &
                  task.status.equals(TaskStatus.completed.name),
            )
            ..orderBy([
              (task) => OrderingTerm(
                expression: task.completedAt,
                mode: OrderingMode.desc,
              ),
              (task) => OrderingTerm(expression: task.id),
            ])
            ..limit(limit))
          .watch();

  /// Trashed tasks the user can restore. An open occurrence whose series
  /// still has another live open occurrence is left out: it is the copy an
  /// Undo of a completion removed, and restoring it would duplicate the
  /// series (build 311). Its tombstone stays for sync and for the next
  /// completion, which revives it.
  Stream<List<Task>> watchTrash({int limit = 200}) {
    final live = db.alias(db.tasks, 'live');
    return (db.select(db.tasks)
          ..where(
            (task) =>
                task.deletedAt.isNotNull() &
                (task.status.equals(TaskStatus.completed.name) |
                    notExistsQuery(
                      db.select(live)..where(
                        (other) =>
                            other.seriesId.equalsExp(task.seriesId) &
                            other.id.equalsExp(task.id).not() &
                            other.deletedAt.isNull() &
                            other.status
                                .equals(TaskStatus.completed.name)
                                .not(),
                      ),
                    )),
          )
          ..orderBy([
            (task) => OrderingTerm(
              expression: task.deletedAt,
              mode: OrderingMode.desc,
            ),
            (task) => OrderingTerm(expression: task.id),
          ])
          ..limit(limit))
        .watch();
  }
}

/// `LIKE` pattern for a search: the words of [text], accents folded, in
/// order with anything between them (build 380). Spacing, apostrophes and
/// common punctuation no longer have to match: "dell appuntamento" finds
/// "dell’appuntamento", "follow up" finds "follow-up".
String searchLikePattern(String text) {
  String escape(String value) =>
      value.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');
  final words = searchWords(text);
  if (words.isEmpty) return '%${escape(foldAccents(text))}%';
  return '%${words.map(escape).join('%')}%';
}
