import 'dart:convert';

import 'task.dart';

/// What a recurring series is, apart from its single occurrences: the date
/// its day of the month or weekday comes from, and the rule that date
/// belongs to. Without it both were guessed from the rows left on the device,
/// and emptying the trash could move a series from the 31st to the 28th.
final class TaskSeries {
  const TaskSeries({required this.anchor, required this.rule, this.endedAfter});

  final CivilDate anchor;

  /// Encoded [RecurrenceRule]. A task with another rule was edited by an
  /// older version of the app: the record no longer describes it.
  final String rule;

  /// Completion time (microseconds) of the last occurrence when the user
  /// said the series is over; a later completion makes it current again.
  final int? endedAfter;

  static const settingPrefix = 'task_series:';
  static String settingKey(String seriesId) => '$settingPrefix$seriesId';

  TaskSeries ended(int completedAt) =>
      TaskSeries(anchor: anchor, rule: rule, endedAfter: completedAt);

  String encode() => jsonEncode({
    'anchor': '$anchor',
    'rule': rule,
    'ended_after': ?endedAfter,
  });

  /// Null when unreadable: the series falls back to its rows.
  static TaskSeries? decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      return TaskSeries(
        anchor: CivilDate.parse(json['anchor']! as String),
        rule: json['rule']! as String,
        endedAfter: (json['ended_after'] as num?)?.toInt(),
      );
    } on Object {
      return null;
    }
  }
}
