part of '../../main.dart';

/// Moving between sections and creating tasks from the shell (build 380:
/// moved out of main.dart).
extension _ShellActions on _TaskShellState {
  Future<bool> _createFrom(
    QuickAddInput input, {
    required List<Project> projects,
  }) async {
    if (input.text.trim().isEmpty) return false;
    final elapsed = Stopwatch()..start();
    try {
      await services.quickAdd.create(input, projects: projects);
      if (mounted) _update(() => selectedDesktopTaskId = null);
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

  Future<void> _showQuickAddSheet({
    Project? project,
    String? sectionId,
    CivilDate? date,
  }) async {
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
      date: date,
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
        _update(() => _calendarTodayRequest++);
      }
      return;
    }
    if (!await _closeDesktopEditor() || !mounted) return;
    final elapsed = Stopwatch()..start();
    _update(() => navigation.navigateTo(destination));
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
    _update(navigation.back);
  }
}
