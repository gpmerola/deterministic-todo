part of '../../main.dart';

/// Once-a-day housekeeping started by the shell: archive old completions
/// and drop preferences the app no longer reads.
extension _ShellMaintenance on _TaskShellState {
  Future<void> _runDailyMaintenance() async {
    final today = CivilDate.fromDateTime(AppClock.now()).toString();
    final settings = LocalSettings(services.repository.db);
    if (await settings.read('maintenance_date') == today) return;
    await services.repository.archiveCompletedOlderThan(
      AppClock.now().subtract(const Duration(days: 365)),
    );
    await services.repository.removeRetiredSettings();
    await _savePreference('maintenance_date', today);
  }
}
