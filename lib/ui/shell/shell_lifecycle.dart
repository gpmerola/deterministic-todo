part of '../../main.dart';

/// Foreground and background transitions of the shell (build 380: moved out
/// of main.dart). Every job runs through [ForegroundJobs], never blocking a
/// frame.
extension _ShellLifecycle on _TaskShellState {
  void _runForegroundJobs({bool initial = false}) {
    unawaited(services.foregroundJobs.run('steps', _refreshDailyMovement));
    if (initial || updates.isDue(AppClock.now())) {
      // The network request already has a deadline. An update dialog may wait
      // for the user indefinitely, so it must not be classified as a timeout.
      unawaited(
        services.foregroundJobs.run(
          'updates',
          () => _checkForUpdates(automatic: true),
          timeout: null,
        ),
      );
    }
    unawaited(
      services.foregroundJobs.run('backup', () async {
        await services.autoBackup?.runIfDue();
      }, timeout: const Duration(minutes: 2)),
    );
    unawaited(
      services.foregroundJobs.run('cloud_backup', () async {
        await services.cloudBackup?.runIfDue();
      }, timeout: const Duration(minutes: 2)),
    );
    if (initial) {
      unawaited(
        services.foregroundJobs.run('maintenance', _runDailyMaintenance),
      );
      unawaited(
        services.foregroundJobs.run(
          'diagnostic_reminder',
          _showDailyPerformanceReminder,
        ),
      );
    } else {
      unawaited(
        services.foregroundJobs.run(
          'performance',
          () => PerformanceMonitor.instance.snapshot(
            'resumed',
            services.repository.db,
          ),
        ),
      );
      unawaited(
        services.foregroundJobs.run('calendar_sync', () async {
          await services.agendaSync?.foreground();
        }),
      );
    }
    if (isAndroidPlatform) {
      // Back from background: fetch Google changes made elsewhere.
      unawaited(services.agendaService.requestCloudSync());
      // Preserve the ordering of permission-dependent calendar operations.
      unawaited(
        services.foregroundJobs.run('calendar_reminders', () async {
          await AgendaReminders(
            services.agendaService,
          ).foreground(requestPermission: true);
          if (!mounted) return;
          await AgendaUrgentVisits(services.agendaService).foreground();
        }, timeout: null),
      );
    }
  }

  void _enterBackground() {
    // Sync pause/resume is owned by [bindSyncToLifecycle].
    appIsForeground = false;
    if (!backgroundSnapshotTaken) {
      backgroundSnapshotTaken = true;
      // Events created or seen in the app with an amber edge were left
      // to a background run; notify them now that the app is away
      // (build 305). Cached rules only, no Semble call.
      if (isAndroidPlatform) {
        unawaited(SembleConflicts(services.agendaService).check());
      }
      unawaited(PerformanceMonitor.instance.flushFrames());
      final imageCache = PaintingBinding.instance.imageCache;
      imageCache
        ..clear()
        ..clearLiveImages();
      unawaited(
        PerformanceMonitor.instance.snapshot(
          'background',
          services.repository.db,
        ),
      );
    }
  }

  void _maintainDailyTasks() {
    unawaited(dailyTaskSubscription?.cancel());
    dailyTaskSubscription = services.repository
        .maintainDailyTasks(services.dayClock.today.toString())
        .listen(
          (_) {},
          onError: (Object error) {
            unawaited(
              DiagnosticLogService.instance.event(
                'daily_reschedule_failed',
                fields: {'error_type': error.runtimeType.toString()},
              ),
            );
          },
        );
  }
}
