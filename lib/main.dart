import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show QueryRow;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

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
import 'domain/quick_add_metadata.dart';
import 'domain/quick_add_parser.dart';
import 'domain/task.dart';
import 'domain/task_planning.dart';
import 'features/h96_remote/h96_remote.dart';
import 'services/agenda_phone_sync.dart';
import 'services/agenda_reminders.dart';
import 'services/agenda_service.dart';
import 'services/agenda_tasks.dart';
import 'services/agenda_urgent_visits.dart';
import 'services/agenda_web_service.dart';
import 'services/ai_capture_actions.dart';
import 'services/ai_settings.dart';
import 'services/app_package_info.dart';
import 'services/app_runtime.dart';
import 'services/auto_backup_service.dart';
import 'services/calendar_service.dart';
import 'services/calendar_shortcut_service.dart';
import 'services/cloud_backup_service.dart';
import 'services/diagnostic_log_service.dart';
import 'services/error_reporting.dart';
import 'services/export_service.dart';
import 'services/last_exit.dart';
import 'services/performance_monitor.dart';
import 'services/picked_text.dart';
import 'services/platform_runtime_native.dart'
    if (dart.library.js_interop) 'services/platform_runtime_web.dart';
import 'services/private_earnings_service.dart';
import 'services/quick_add_service.dart';
import 'services/run_tracker_service.dart';
import 'services/semble_conflicts.dart';
import 'services/semble_service.dart';
import 'services/todoist_import_service.dart';
import 'services/todoist_import_verification.dart';
import 'ui/activity_history_view.dart';
import 'ui/ai_capture_page.dart';
import 'ui/ai_settings_view.dart';
import 'ui/app_section.dart';
import 'ui/app_undo.dart';
import 'ui/auto_backup_sheet.dart';
import 'ui/cloud_backup_sheet.dart';
import 'ui/completion_hold.dart';
import 'ui/daily_step_goal_indicator.dart';
import 'ui/daily_steps_sheet.dart';
import 'ui/evening_routine_toggle.dart';
import 'ui/link_text_editing_controller.dart';
import 'ui/priority_color.dart';
import 'ui/private_earnings_sheet.dart';
import 'ui/quick_add_sheet.dart';
import 'ui/search.dart';
import 'ui/semble_settings_view.dart';
import 'ui/shell/app_update_flow.dart';
import 'ui/shell/civil_day_clock.dart';
import 'ui/shell/daily_steps_controller.dart';
import 'ui/shell/foreground_jobs.dart';
import 'ui/shell/shell_navigation.dart';
import 'ui/shell/sync_lifecycle.dart';
import 'ui/sync_issues_view.dart';
import 'ui/sync_live_status.dart';
import 'ui/task_link_dialog.dart';
import 'ui/todoist_link_text.dart';
import 'ui/views/agenda_colors.dart';
import 'ui/views/agenda_day_view.dart';
import 'ui/views/agenda_event_flows.dart';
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
  const TaskShell({
    required this.repository,
    this.syncClient,
    this.syncService,
    this.enablePlatformServices = true,
    this.clock,
    super.key,
  });

  final TaskRepository repository;
  final SupabaseClient? syncClient;
  final SyncService? syncService;
  final bool enablePlatformServices;
  final DateTime Function()? clock;

  @override
  State<TaskShell> createState() => _TaskShellState();
}

class _TaskShellState extends State<TaskShell> with WidgetsBindingObserver {
  final navigation = ShellNavigation();
  var desktopEditorKey = GlobalKey<_TaskEditorState>();
  String? selectedDesktopTaskId;
  final search = TextEditingController();
  String? viewStreamKey;
  Stream<List<Task>>? viewStream;
  final updates = AppUpdateFlow();
  late final foregroundJobs = ForegroundJobs(
    onFailure: (job, error) => unawaited(
      DiagnosticLogService.instance.event(
        'foreground_job_failed',
        fields: {'phase': job, 'error_type': error.runtimeType.toString()},
      ),
    ),
  );
  final calendarShortcut = CalendarShortcutService();

  /// Event or day a conflict notification asked the Calendar to open.
  final calendarLaunch = ValueNotifier<CalendarLaunch?>(null);
  late final dayClock = CivilDayClock(now: widget.clock);

  /// Agenda on Android (phone calendars) and on the web (the phone's mirror,
  /// read-only, when sync is configured).
  bool get _agendaAvailable =>
      widget.enablePlatformServices &&
      (isAndroidPlatform || (isWebPlatform && widget.syncClient != null));

  late final AgendaService agendaService = isAndroidPlatform
      ? AgendaService(widget.repository.db)
      : WebAgendaService(widget.repository.db, widget.syncClient!);

  /// Phone side of the web Agenda (mirror upload, queued web edits); null
  /// elsewhere.
  AgendaPhoneSync? agendaSync;

  Stream<List<Task>> _visibleTasks() {
    final today = dayClock.today;
    final start = navigation.selectedUpcomingDate == null
        ? today.addDays(1)
        : CivilDate.parse(navigation.selectedUpcomingDate!);
    final key =
        '${navigation.section.name}:$today:${navigation.selectedProjectId}:$start:${navigation.upcomingDays}';
    if (key != viewStreamKey) {
      viewStreamKey = key;
      viewStream = CompletionHold.of(widget.repository).keep(
        widget.repository.watchView(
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
  late final quickAdd = QuickAddService(widget.repository);

  /// Encrypted weekly snapshot; Android Keystore only, never on the Web.
  late final AutoBackupService? autoBackup =
      widget.enablePlatformServices && isAndroidPlatform
      ? AutoBackupService(widget.repository.db)
      : null;

  /// Daily copy in the Supabase account; Android with an account only.
  CloudBackupService? cloudBackup;
  late final steps = DailyStepsController(
    database: widget.repository.db,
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
    dayClock.addListener(_onCivilDayChanged);
    _maintainDailyTasks();
    unawaited(_initializeProjectCaches());
    if (widget.enablePlatformServices && isAndroidPlatform) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            calendarShortcut.attach((target) async {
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
      if (!mounted || !widget.enablePlatformServices) return;
      _runForegroundJobs(initial: true);
    });
    if (widget.enablePlatformServices && !isPlayDistribution) {
      updateTimer = Timer.periodic(const Duration(hours: 6), (_) {
        if (appIsForeground) {
          unawaited(
            foregroundJobs.run(
              'updates',
              () => _checkForUpdates(automatic: true),
              timeout: null,
            ),
          );
        }
      });
    }
    if (widget.enablePlatformServices && isAndroidPlatform) {
      steps.startPeriodicRefresh(() => appIsForeground);
    }
  }

  @override
  void didUpdateWidget(covariant TaskShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncService != widget.syncService ||
        oldWidget.syncClient != widget.syncClient) {
      _bindRemoteServices();
    }
  }

  void _bindRemoteServices() {
    unawaited(remoteTaskSubscription?.cancel());
    agendaSync?.detach();
    agendaSync =
        widget.enablePlatformServices &&
            isAndroidPlatform &&
            widget.syncClient != null
        ? AgendaPhoneSync(
            service: agendaService,
            client: widget.syncClient!,
            deviceId: widget.repository.deviceId,
          )
        : null;
    cloudBackup =
        widget.enablePlatformServices &&
            isAndroidPlatform &&
            widget.syncClient != null
        ? CloudBackupService(
            widget.repository.db,
            SupabaseCloudBackupRemote(widget.syncClient!),
            deviceId: widget.repository.deviceId,
          )
        : null;
    remoteTaskSubscription = widget.syncService?.remoteTaskChanges.listen((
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

    if (agendaSync != null) {
      unawaited(agendaSync!.attach());
      if (appIsForeground) unawaited(agendaSync!.foreground());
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
      message = switch (await calendarShortcut.pin()) {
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
    final db = widget.repository.db;
    final task = await (db.select(
      db.tasks,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (task == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => TaskEditor(task: task, repository: widget.repository),
    );
  }

  Future<void> _initializeProjectCaches() async {
    await quickAdd.refresh();
    if (mounted) setState(() {});
  }

  void _runForegroundJobs({bool initial = false}) {
    unawaited(foregroundJobs.run('steps', _refreshDailyMovement));
    if (initial || updates.isDue(AppClock.now())) {
      // The network request already has a deadline. An update dialog may wait
      // for the user indefinitely, so it must not be classified as a timeout.
      unawaited(
        foregroundJobs.run(
          'updates',
          () => _checkForUpdates(automatic: true),
          timeout: null,
        ),
      );
    }
    unawaited(
      foregroundJobs.run('backup', () async {
        await autoBackup?.runIfDue();
      }, timeout: const Duration(minutes: 2)),
    );
    unawaited(
      foregroundJobs.run('cloud_backup', () async {
        await cloudBackup?.runIfDue();
      }, timeout: const Duration(minutes: 2)),
    );
    if (initial) {
      unawaited(foregroundJobs.run('maintenance', _runDailyMaintenance));
      unawaited(
        foregroundJobs.run(
          'diagnostic_reminder',
          _showDailyPerformanceReminder,
        ),
      );
    } else {
      unawaited(
        foregroundJobs.run(
          'performance',
          () => PerformanceMonitor.instance.snapshot(
            'resumed',
            widget.repository.db,
          ),
        ),
      );
      unawaited(
        foregroundJobs.run('calendar_sync', () async {
          await agendaSync?.foreground();
        }),
      );
    }
    if (isAndroidPlatform) {
      // Preserve the ordering of permission-dependent calendar operations.
      unawaited(
        foregroundJobs.run('calendar_reminders', () async {
          await AgendaReminders(
            agendaService,
          ).foreground(requestPermission: true);
          if (mounted) await AgendaUrgentVisits(agendaService).foreground();
        }, timeout: null),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.enablePlatformServices) return;
    if (state == AppLifecycleState.resumed) {
      if (appIsForeground) return; // Only `inactive`: nothing was suspended.
      appIsForeground = true;
      backgroundSnapshotTaken = false;
      dayClock.refresh();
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
          unawaited(SembleConflicts(agendaService).check());
        }
        unawaited(PerformanceMonitor.instance.flushFrames());
        final imageCache = PaintingBinding.instance.imageCache;
        imageCache
          ..clear()
          ..clearLiveImages();
        unawaited(
          PerformanceMonitor.instance.snapshot(
            'background',
            widget.repository.db,
          ),
        );
      }
    }
  }

  Future<void> _checkForUpdates({bool automatic = false}) =>
      updates.check(context, automatic: automatic);

  /// Date-derived views re-query when the civil day changes: see
  /// [CivilDayClock]. Only overdue daily tasks are rescheduled.
  void _onCivilDayChanged() {
    _maintainDailyTasks();
    if (mounted) setState(() {});
  }

  void _maintainDailyTasks() {
    unawaited(dailyTaskSubscription?.cancel());
    dailyTaskSubscription = widget.repository
        .maintainDailyTasks(dayClock.today.toString())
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
    agendaSync?.detach();
    if (widget.enablePlatformServices && isAndroidPlatform) {
      calendarShortcut.detach();
    }
    calendarLaunch.dispose();
    HardwareKeyboard.instance.removeHandler(_handleDesktopEscape);
    updateTimer?.cancel();
    foregroundJobs.dispose();
    steps.dispose();
    remoteHighlightTimer?.cancel();
    remoteTaskSubscription?.cancel();
    dayClock
      ..removeListener(_onCivilDayChanged)
      ..dispose();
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
      await quickAdd.create(input, projects: projects);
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

  Future<void> _savePreference(String key, String value) => widget.repository.db
      .into(widget.repository.db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value),
      );

  Future<void> _showQuickAddSheet({
    String? projectId,
    String? sectionId,
  }) async {
    if (!await _closeDesktopEditor() || !mounted) return;
    final projects = List<Project>.of(quickAdd.projects);
    // Refresh in background for the next opening. The current sheet must be
    // mounted immediately, without waiting for SQLite or preferences.
    unawaited(quickAdd.refresh());
    await showQuickAddSheet(
      context,
      projects: projects,
      draftStore: EditorDrafts(widget.repository.db),
      // Only an explicit project (adding from inside one); never the last
      // project used (build 356).
      projectId: projectId,
      sectionId: sectionId,
      onSubmit: (input) => _createFrom(input, projects: projects),
    );
  }

  bool get _canExitFromBack => navigation.canExit;

  Future<void> _navigateTo(AppSection destination) async {
    if (destination == navigation.section) return;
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

  late final aiActions = AiCaptureActions(
    repository: widget.repository,
    agenda: agendaService,
  );

  /// [setState] for the shell's `part` extensions, which may not call the
  /// protected member directly.
  void _update(VoidCallback change) => setState(change);
}

class _BackIntent extends Intent {
  const _BackIntent();
}
