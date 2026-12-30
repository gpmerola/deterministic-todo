import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'background/agenda_background.dart';
import 'data/editor_drafts.dart';
import 'data/local/database.dart';
import 'data/local_settings.dart';
import 'data/sync/sync_account.dart';
import 'data/sync/sync_service.dart';
import 'data/task_repository.dart';
import 'domain/agenda.dart';
import 'domain/ai_proposal.dart';
import 'domain/clock.dart';
import 'domain/task.dart';
import 'features/h96_remote/h96_remote.dart';
import 'features/semble/semble.dart';
import 'services/agenda_reminders.dart';
import 'services/agenda_service.dart';
import 'services/agenda_tasks.dart';
import 'services/agenda_urgent_visits.dart';
import 'services/app_runtime.dart';
import 'services/app_services.dart';
import 'services/calendar_shortcut_service.dart';
import 'services/civil_day_clock.dart';
import 'services/dashboard_journal.dart';
import 'services/diagnostic_log_service.dart';
import 'services/error_reporting.dart';
import 'services/performance_monitor.dart';
import 'services/platform_runtime_native.dart'
    if (dart.library.js_interop) 'services/platform_runtime_web.dart';
import 'services/private_earnings_service.dart';
import 'services/run_tracker_service.dart';
import 'ui/agent_proposals_view.dart';
import 'ui/app_section.dart';
import 'ui/app_style.dart';
import 'ui/bar_menu.dart';
import 'ui/completion_hold.dart';
import 'ui/daily_step_goal_indicator.dart';
import 'ui/daily_steps_sheet.dart';
import 'ui/dashboard_row_sheets.dart';
import 'ui/notice.dart';
import 'ui/private_earnings_sheet.dart';
import 'ui/quick_add_sheet.dart';
import 'ui/search.dart';
import 'ui/settings_view.dart';
import 'ui/shell/app_services_scope.dart';
import 'ui/shell/app_update_flow.dart';
import 'ui/shell/daily_steps_controller.dart';
import 'ui/shell/shell_navigation.dart';
import 'ui/shell/sync_lifecycle.dart';
import 'ui/sync_account_card.dart';
import 'ui/sync_live_status.dart';
import 'ui/task_editor.dart';
import 'ui/task_widgets.dart';
import 'ui/views/agenda_backup_sheet.dart';
import 'ui/views/agenda_colors.dart';
import 'ui/views/agenda_day_view.dart';
import 'ui/views/agenda_event_flows.dart';
import 'ui/views/agenda_view.dart';
import 'ui/views/empty_view_label.dart';
import 'ui/views/projects_view.dart';
import 'ui/views/proposals_view.dart';
import 'ui/views/task_order.dart';
import 'ui/views/today_agenda_strip.dart';
import 'ui/views/today_view.dart';
import 'ui/views/upcoming_view.dart';

export 'ui/data_health_view.dart';
export 'ui/settings_view.dart';
export 'ui/shell/sync_lifecycle.dart';
export 'ui/sync_account_card.dart';
export 'ui/task_editor.dart';
export 'ui/task_widgets.dart';
export 'ui/trash_view.dart';
export 'ui/undated_tasks_view.dart';

part 'ui/shell/bootstrap_app.dart';
part 'ui/shell/shell_actions.dart';
part 'ui/shell/shell_capture.dart';
part 'ui/shell/shell_content.dart';
part 'ui/shell/shell_layout.dart';
part 'ui/shell/shell_lifecycle.dart';
part 'ui/shell/shell_maintenance.dart';
part 'ui/shell/todo_app.dart';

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
  var desktopEditorKey = GlobalKey<TaskEditorHandle>();
  String? selectedDesktopTaskId;
  final search = TextEditingController();
  String? viewStreamKey;
  Stream<List<Task>>? viewStream;
  final updates = AppUpdateFlow();

  /// Created on the first tap; keeps the last estimate while the app lives.
  late final earnings = PrivateEarningsService(
    services.agendaService,
    semble: SembleSettings(),
  );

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

    if (services.enablePlatformServices) services.agentProposals?.start();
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
      _enterBackground();
    }
  }

  // Kept as members: a listener must be the same tear-off when removed,
  // which extension methods do not guarantee.
  bool _handleDesktopEscape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        selectedDesktopTaskId == null) {
      return false;
    }
    unawaited(_closeDesktopEditor());
    return true;
  }

  /// Date-derived views re-query when the civil day changes: see
  /// [CivilDayClock]. Only overdue daily tasks are rescheduled.
  void _onCivilDayChanged() {
    _maintainDailyTasks();
    if (mounted) setState(() {});
  }

  Future<UpdateResult> _checkForUpdates({bool automatic = false}) =>
      updates.check(context, automatic: automatic);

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

  Future<void> _savePreference(String key, String value) =>
      LocalSettings(services.repository.db).write(key, value);

  @override
  Widget build(BuildContext context) => _buildShell(context);

  /// [setState] for the shell's `part` extensions, which may not call the
  /// protected member directly.
  void _update(VoidCallback change) => setState(change);
}

class _BackIntent extends Intent {
  const _BackIntent();
}
