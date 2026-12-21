import '../domain/task.dart';
import '../domain/task_series.dart';
import 'local/database.dart';
import 'sync/synced_settings.dart';

/// Reads and writes [TaskSeries] records. They travel with the shared
/// preferences (`user_preferences`, last writer wins), so the server needs
/// no new table and older clients ignore them.
class TaskSeriesStore {
  TaskSeriesStore(this.db);
  final AppDatabase db;

  final _known = <String, TaskSeries>{};

  Future<TaskSeries?> read(String seriesId) async => TaskSeries.decode(
    await SyncedSettings.forDatabase(db).read(TaskSeries.settingKey(seriesId)),
  );

  Future<void> write(String seriesId, TaskSeries value) async {
    await SyncedSettings.forDatabase(
      db,
    ).write(TaskSeries.settingKey(seriesId), value.encode());
    _known[seriesId] = value;
  }

  /// Fills the memory copy that [labelDate] reads while building a row.
  Future<void> load() async {
    final stored = await SyncedSettings.forDatabase(
      db,
    ).readPrefix(TaskSeries.settingPrefix);
    _known
      ..clear()
      ..addAll({
        for (final MapEntry(:key, :value) in stored.entries)
          key.substring(TaskSeries.settingPrefix.length): ?TaskSeries.decode(
            value,
          ),
      });
  }

  /// Reloads when another device changed a series.
  void follow() => SyncedSettings.remoteChanges.addListener(() {
    if (SyncedSettings.remoteChanges.value.any(
      (key) => key.startsWith(TaskSeries.settingPrefix),
    )) {
      load().ignore();
    }
  });

  /// The date a repetition label is worded from: the series' own day, not
  /// that of an occurrence moved elsewhere.
  String? labelDate(Task task, {String? recurrence, String? showDate}) {
    final rule = recurrence ?? task.recurrence;
    final known = _known[task.seriesId];
    return known != null &&
            known.rule == rule &&
            rule == task.recurrence &&
            RecurrenceRule.decode(rule)?.usesAnchor == true
        ? '${known.anchor}'
        : showDate ?? task.showDate;
  }
}
