import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show QueryRow;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'background/agenda_background.dart';
import 'data/diagnostic_queries.dart';
import 'data/editor_drafts.dart';
import 'data/local/database.dart';
import 'data/local/integrity_check.dart';
import 'data/sync/server_migrations.dart';
import 'data/sync/sync_service.dart';
import 'data/task_repository.dart';
import 'domain/agenda.dart';
import 'domain/clock.dart';
import 'domain/link_syntax.dart';
import 'domain/quick_add_parser.dart';
import 'domain/task.dart';
import 'domain/task_planning.dart';
import 'features/h96_remote/h96_remote.dart';
import 'features/semble/semble.dart';
import 'services/agenda_reminders.dart';
import 'services/agenda_service.dart';
import 'services/agenda_tasks.dart';
import 'services/agenda_urgent_visits.dart';
import 'services/app_package_info.dart';
import 'services/app_runtime.dart';
import 'services/app_services.dart';
import 'services/auto_backup_service.dart';
import 'services/calendar_service.dart';
import 'services/calendar_shortcut_service.dart';
import 'services/cloud_backup_service.dart';
import 'services/diagnostic_log_service.dart';
import 'services/error_reporting.dart';
import 'services/evening_routine.dart';
import 'services/export_service.dart';
import 'services/last_exit.dart';
import 'services/markdown_export.dart';
import 'services/performance_monitor.dart';
import 'services/picked_text.dart';
import 'services/platform_runtime_native.dart'
    if (dart.library.js_interop) 'services/platform_runtime_web.dart';
import 'services/private_earnings_service.dart';
import 'services/run_tracker_service.dart';
import 'ui/activity_history_view.dart';
import 'ui/app_section.dart';
import 'ui/app_undo.dart';
import 'ui/auto_backup_sheet.dart';
import 'ui/cloud_backup_sheet.dart';
import 'ui/completion_hold.dart';
import 'ui/daily_step_goal_indicator.dart';
import 'ui/daily_steps_sheet.dart';
import 'ui/evening_routine_toggle.dart';
import 'ui/link_text_editing_controller.dart';
import 'ui/linked_text.dart';
import 'ui/optional_settings.dart';
import 'ui/priority_color.dart';
import 'ui/quick_add_sheet.dart';
import 'ui/search.dart';
import 'ui/shell/app_services_scope.dart';
import 'ui/shell/app_update_flow.dart';
import 'ui/shell/civil_day_clock.dart';
import 'ui/shell/daily_steps_controller.dart';
import 'ui/shell/shell_navigation.dart';
import 'ui/shell/sync_lifecycle.dart';
import 'ui/sync_issues_view.dart';
import 'ui/sync_live_status.dart';
import 'ui/task_controls.dart';
import 'ui/task_link_dialog.dart';
import 'ui/views/agenda_backup_sheet.dart';
import 'ui/views/agenda_colors.dart';
import 'ui/views/agenda_day_view.dart';
import 'ui/views/agenda_event_flows.dart';
import 'ui/views/agenda_reminder_sheet.dart';
import 'ui/views/agenda_view.dart';
import 'ui/views/empty_view_label.dart';
import 'ui/views/projects_view.dart';
import 'ui/views/task_order.dart';
import 'ui/views/today_agenda_strip.dart';
import 'ui/views/today_view.dart';
import 'ui/views/upcoming_view.dart';

export 'ui/shell/sync_lifecycle.dart';

part 'ui/data_health_view.dart';
part 'ui/settings_view.dart';
part 'ui/shell/bootstrap_app.dart';
part 'ui/shell/shell_capture.dart';
part 'ui/shell/shell_content.dart';
part 'ui/shell/shell_layout.dart';
part 'ui/shell/shell_maintenance.dart';
part 'ui/shell/todo_app.dart';
part 'ui/sync_account_card.dart';
part 'ui/task_editor.dart';
part 'ui/task_widgets.dart';
part 'ui/trash_view.dart';
part 'ui/undated_tasks_view.dart';

const _pageMotion = Duration(milliseconds: 140);
const _pageMotionOut = Duration(milliseconds: 90);
const _microMotion = Duration(milliseconds: 110);

/// Android background job for the web Agenda (see agenda_background.dart).
@pragma('vm:entry-point')
Future<void> agendaBackgroundMain() => startAgendaBackground();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  installGlobalErrorHandlers();
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache
    ..maximumSize = 100
    ..maximumSizeBytes = 16 * 1024 * 1024;
  runApp(const BootstrapApp());
}

class TaskShell extends StatefulWidget {
  /// Services come from the [AppServicesScope] above: the shell owns only
  /// interface state.
  const TaskShell({super.key});

  @override
  State<TaskShell> createState() => _TaskShellState();
}

class _TaskShellState extends State<TaskShell> with WidgetsBindingObserver {
  late final AppServices services = AppServicesScope.read(context);
  int? remoteRevision;
  final navigation = ShellNavigation();
  var desktopEditorKey = GlobalKey<_TaskEditorState>();
  String? selectedDesktopTaskId;
  final search = TextEditingController();
  String? viewStreamKey;
  Stream<List<Task>>? viewStream;
  final updates = AppUpdateFlow();

  /// Event or day a conflict notification asked the Calendar to open.
  final _todayScroll = ScrollController(), _upcomingScroll = ScrollController();
  int _calendarTodayRequest = 0;
  final calendarLaunch = ValueNotifier<CalendarLaunch?>(null);
  Stream<List<Task>> _visibleTasks() {
    final today = services.dayClock.today;
    final start = navigation.selectedUpcomingDate == null
        ? today.addDays(1)
        : CivilDate.parse(navigation.selectedUpcomingDate!);
    final key =
        '${navigation.section.name}:$today:${navigation.selectedProjectId}:$start:${navigation.upcomingDays}';
    if (key != viewStreamKey) {
      viewStreamKey = key;
      viewStream = CompletionHold.of(services.repository).keep(
        services.repository.watchView(
          view: navigation.section.name,
          today: today.toString(),
          projectId: navigation.selectedProjectId,
          fromDate: start.toString(),
          throughDate: start.addDays(navigation.upcomingDays - 1).toString(),
        ),
      );
    }
    return viewStream!;
  }

  bool backgroundSnapshotTaken = false;
  Timer? updateTimer;
  bool appIsForeground = true;
  final Set<String> recentlySyncedTaskIds = {};
  StreamSubscription<Set<String>>? remoteTaskSubscription;
  Timer? remoteHighlightTimer;
  StreamSubscription<int>? dailyTaskSubscription;
  late final steps = DailyStepsController(
    database: services.repository.db,
    onGoalReached: _celebrateStepGoal,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // In background no frames are built, so this may run long after startup:
    // align the foreground bookkeeping with the current state.
    final initialLifecycle = WidgetsBinding.instance.lifecycleState;
    if (isBackgroundLifecycle(initialLifecycle)) {
      didChangeAppLifecycleState(initialLifecycle!);
    }
    HardwareKeyboard.instance.addHandler(_handleDesktopEscape);
    services.dayClock.addListener(_onCivilDayChanged);
    _maintainDailyTasks();
    unawaited(_initializeProjectCaches());
    if (services.enablePlatformServices && isAndroidPlatform) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            services.calendarShortcut.attach((target) async {
              if (!mounted) return;
              await _navigateTo(AppSection.agenda);
              calendarLaunch.value = target;
            }),
          );
        }
      });
    }
    _bindRemoteServices();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !services.enablePlatformServices) return;
      _runForegroundJobs(initial: true);
    });
    if (services.enablePlatformServices) {
      updateTimer = Timer.periodic(const Duration(hours: 6), (_) {
        if (appIsForeground) {
          unawaited(
            services.foregroundJobs.run(
              'updates',
              () => _checkForUpdates(automatic: true),
              timeout: null,
            ),
          );
        }
      });
    }
    if (services.enablePlatformServices && isAndroidPlatform) {
      steps.startPeriodicRefresh(() => appIsForeground);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Remote startup completed or was retried: [AppServicesHost] has rebuilt
    // the account-bound services just before this call.
    final revision = AppServicesScope.of(context).remoteRevision;
    if (remoteRevision != null && remoteRevision != revision) {
      _bindRemoteServices();
    }
    remoteRevision = revision;
  }

  /// Interface side of the remote services: the highlight of rows changed
  /// by another device, and the first attach of the phone Calendar mirror.
  void _bindRemoteServices() {
    unawaited(remoteTaskSubscription?.cancel());
    remoteTaskSubscription = services.syncService?.remoteTaskChanges.listen((
      ids,
    ) {
      if (!mounted) return;
      setState(() {
        recentlySyncedTaskIds
          ..clear()
          ..addAll(ids);
      });
      remoteHighlightTimer?.cancel();
      remoteHighlightTimer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(recentlySyncedTaskIds.clear);
      });
    });

    if (services.agendaSync != null) {
      unawaited(services.agendaSync!.attach());
      if (appIsForeground) unawaited(services.agendaSync!.foreground());
    }
  }

  Future<void> _refreshDailyMovement() async {
    if (isAndroidPlatform) await steps.refresh();
  }

  void _celebrateStepGoal() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Obiettivo passi raggiunto! Ottimo lavoro ★'),
        duration: Duration(seconds: 4),
        showCloseIcon: true,
      ),
    );
  }

  Future<void> _showDailySteps() => showDailyStepsSheet(
    context,
    progress: steps.progress,
    goal: steps.goal,
    enableSteps: () async {
      await RunTrackerService.requestStepPermission();
      await _refreshDailyMovement();
    },
    editGoal: () async {
      final value = await showStepGoalDialog(context, steps.goal);
      if (value != null) await steps.setGoal(value);
    },
  );

  Future<void> _pinCalendarShortcut() async {
    String message;
    try {
      message = switch (await services.calendarShortcut.pin()) {
        'requested' => 'Conferma l’aggiunta nella schermata Android.',
        'alreadyPinned' => 'Il collegamento Calendario è già nella Home.',
        _ => 'La schermata Home non supporta questo collegamento.',
      };
    } catch (_) {
      message = 'Impossibile aggiungere il collegamento. Riprova.';
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// Task editor for a task shown in the Agenda.
  Future<void> _openTaskById(String id) async {
    final db = services.repository.db;
    final task = await (db.select(
      db.tasks,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (task == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => TaskEditor(task: task, repository: services.repository),
    );
  }

  Future<void> _initializeProjectCaches() async {
    await services.quickAdd.refresh();
    if (mounted) setState(() {});
  }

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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!services.enablePlatformServices) return;
    if (state == AppLifecycleState.resumed) {
      if (appIsForeground) return; // Only `inactive`: nothing was suspended.
      appIsForeground = true;
      backgroundSnapshotTaken = false;
      services.dayClock.refresh();
      _runForegroundJobs();
    } else if (isBackgroundLifecycle(state)) {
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
  }

  Future<UpdateResult> _checkForUpdates({bool automatic = false}) =>
      updates.check(context, automatic: automatic);

  /// Date-derived views re-query when the civil day changes: see
  /// [CivilDayClock]. Only overdue daily tasks are rescheduled.
  void _onCivilDayChanged() {
    _maintainDailyTasks();
    if (mounted) setState(() {});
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

  @override
  void dispose() {
    dailyTaskSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _todayScroll.dispose();
    _upcomingScroll.dispose();
    calendarLaunch.dispose();
    HardwareKeyboard.instance.removeHandler(_handleDesktopEscape);
    updateTimer?.cancel();
    steps.dispose();
    remoteHighlightTimer?.cancel();
    remoteTaskSubscription?.cancel();
    services.dayClock.removeListener(_onCivilDayChanged);
    search.dispose();
    super.dispose();
  }

  bool _handleDesktopEscape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        selectedDesktopTaskId == null) {
      return false;
    }
    unawaited(_closeDesktopEditor());
    return true;
  }

  Future<bool> _createFrom(
    QuickAddInput input, {
    required List<Project> projects,
  }) async {
    if (input.text.trim().isEmpty) return false;
    final elapsed = Stopwatch()..start();
    try {
      await services.quickAdd.create(input, projects: projects);
      if (mounted) setState(() => selectedDesktopTaskId = null);
      elapsed.stop();
      unawaited(
        DiagnosticLogService.instance.event(
          'interaction_latency',
          fields: {
            'interaction': 'task_submit',
            'outcome': 'success',
            'duration_ms': elapsed.elapsedMilliseconds,
          },
        ),
      );
      return true;
    } on FormatException catch (error) {
      elapsed.stop();
      unawaited(
        DiagnosticLogService.instance.event(
          'interaction_latency',
          level: 'warning',
          fields: {
            'interaction': 'task_submit',
            'outcome': 'invalid',
            'duration_ms': elapsed.elapsedMilliseconds,
          },
        ),
      );
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message.toString()), showCloseIcon: true),
      );
      return false;
    }
  }

  Future<void> _savePreference(String key, String value) => services
      .repository
      .db
      .into(services.repository.db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value),
      );

  Future<void> _showQuickAddSheet({Project? project, String? sectionId}) async {
    if (!await _closeDesktopEditor() || !mounted) return;
    final projects = [
      ?project,
      for (final item in services.quickAdd.projects)
        if (item.id != project?.id) item,
    ];
    // Refresh in background for the next opening. The current sheet must be
    // mounted immediately, without waiting for SQLite or preferences.
    unawaited(services.quickAdd.refresh());
    await showQuickAddSheet(
      context,
      projects: projects,
      draftStore: EditorDrafts(services.repository.db),
      // Only an explicit project (adding from inside one); never the last
      // project used (build 356).
      projectId: project?.id,
      sectionId: sectionId,
      onSubmit: (input) => _createFrom(input, projects: projects),
    );
  }

  bool get _canExitFromBack => navigation.canExit;

  Future<void> _navigateTo(AppSection destination) async {
    if (destination == navigation.section) {
      if (destination == AppSection.today ||
          destination == AppSection.upcoming) {
        final scroll = destination == AppSection.today
            ? _todayScroll
            : _upcomingScroll;
        if (scroll.hasClients) {
          await scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOut,
          );
        }
      }
      if (destination == AppSection.agenda) {
        setState(() => _calendarTodayRequest++);
      }
      return;
    }
    if (!await _closeDesktopEditor() || !mounted) return;
    final elapsed = Stopwatch()..start();
    setState(() => navigation.navigateTo(destination));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      elapsed.stop();
      unawaited(
        DiagnosticLogService.instance.event(
          'interaction_latency',
          fields: {
            'interaction': 'screen_change',
            'outcome': 'visible',
            'duration_ms': elapsed.elapsedMilliseconds,
          },
        ),
      );
    });
  }

  Future<void> _handleBack() async {
    if (selectedDesktopTaskId != null) {
      await _closeDesktopEditor();
      return;
    }
    setState(navigation.back);
  }

  @override
  Widget build(BuildContext context) => _buildShell(context);

  /// [setState] for the shell's `part` extensions, which may not call the
  /// protected member directly.
  void _update(VoidCallback change) => setState(change);
}

class _BackIntent extends Intent {
  const _BackIntent();
}
