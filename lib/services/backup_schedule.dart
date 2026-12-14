/// One in-flight operation per destination. Manual backups bypass scheduling.
final class BackupSchedule {
  Future<bool>? _active;
  Future<bool> run(Future<bool> Function() action) =>
      _active ??= action().whenComplete(() {
        _active = null;
      });

  static bool due(
    DateTime now,
    DateTime? last,
    DateTime? attempt, {
    required Duration interval,
    required Duration retry,
  }) {
    if (last != null && now.difference(last) < interval) return false;
    return attempt == null ||
        (last != null && !attempt.isAfter(last)) ||
        now.difference(attempt) >= retry;
  }
}
