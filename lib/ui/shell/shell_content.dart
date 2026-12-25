part of '../../main.dart';

/// The selected view's content, task tiles and the desktop detail pane.
extension _ShellContent on _TaskShellState {
  /// [loaded] is false until SQLite answers: the web database can take
  /// seconds to open, and an early "Nessuna attività" looks like data loss.
  Widget _content(List<Task> all, {bool loaded = true}) {
    if (navigation.section == AppSection.settings) {
      return SettingsView(
        steps: steps,
        repository: services.repository,
        syncClient: services.syncClient == null
            ? null
            : SyncAccount(services.syncClient!),
        syncService: services.syncService,
        agentProposals: services.agentProposals,
        aiControl: services.aiControl,
        autoBackup: services.autoBackup,
        cloudBackup: services.cloudBackup,
        agendaService: () => services.agendaService,
        onPinCalendar: isAndroidPlatform ? _pinCalendarShortcut : null,
        onCalendarBackup: services.agendaSync == null
            ? null
            : () async {
                final sync = services.agendaSync;
                if (sync != null &&
                    await showAgendaBackupSheet(context, sync.backup) &&
                    mounted) {
                  _agendaChanged();
                }
              },
        earnings: isAndroidPlatform
            ? PrivateEarningsService(
                services.agendaService,
                semble: SembleSettings(),
              )
            : null,
        checkForUpdates: _checkForUpdates,
        showCompleted: () => _navigateTo(AppSection.completed),
        dailyStepGoal: steps.goal,
        onDailyStepGoalChanged: steps.setGoal,
      );
    }
    if (navigation.section == AppSection.agenda) {
      return SafeArea(
        bottom: false,
        child: AgendaPalette(
          child: AgendaView(
            service: services.agendaService,
            launch: calendarLaunch,
            todayRequest: _calendarTodayRequest,
            today: services.dayClock.today,
            onOpenTask: _openTaskById,
            onCreateTask: _createLinkedTask,
            onSearch: _showSearch,
            onSettings: () => _navigateTo(AppSection.settings),
            onChanged: _agendaChanged,
            onPull: () => _pullToSyncAll(fromCalendar: true),
          ),
        ),
      );
    }
    return _withPullToSync(_taskContent(all, loaded: loaded));
  }

  void _agendaChanged() {
    unawaited(services.agendaSync?.changed());
    if (isAndroidPlatform) {
      unawaited(AgendaReminders(services.agendaService).foreground());
    }
  }

  /// Pull-to-refresh on task lists; without a sync service the gesture is
  /// not offered (an account signed out still answers, see [pullToSync]).
  Widget _withPullToSync(Widget child) {
    if (services.syncService == null) return child;
    return RefreshIndicator(
      key: const ValueKey('pull-to-sync'),
      onRefresh: _pullToSyncAll,
      child: child,
    );
  }

  /// One sync for the gesture, from any screen (build 383): tasks with a
  /// fresh read; on the phone Google Calendar and the web copy of the
  /// Calendar; Semble forced. The Calendar's own reload already asks Google
  /// and Semble ([fromCalendar]). Each keeps its own limits; only the task
  /// check holds the spinner, and a short message says how it ended.
  Future<void> _pullToSyncAll({bool fromCalendar = false}) async {
    void aside(String where, Future<void> Function() work) => unawaited(
      Future<void>.sync(work).catchError((Object error) {
        reportCaughtError(where, error);
      }),
    );
    if (services.agendaAvailable) {
      if (!fromCalendar) {
        aside('pull_calendar', services.agendaService.requestCloudSync);
        if (sembleAvailable) {
          aside(
            'pull_semble',
            () => SembleLayer.shared.refresh(
              today: services.dayClock.today,
              zoneLabel: services.agendaService.lastZoneLabel,
              force: true,
            ),
          );
        }
      }
      if (services.agendaSync case final agenda?) {
        aside('pull_agenda_web', agenda.foreground);
      }
    }
    if (services.agentProposals case final proposals?) {
      aside('pull_agent_proposals', proposals.refresh);
    }
    final result = await pullToSync(services.syncService);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('pull-sync-message'),
          duration: const Duration(seconds: 3),
          content: Text(pullSyncMessage(result, reason: syncErrorText)),
        ),
      );
  }

  /// Task sections: Today, Inbox, Upcoming, Completed, projects and lists.
  Widget _taskContent(List<Task> all, {required bool loaded}) {
    if (navigation.section == AppSection.projects) {
      return ProjectsView(
        repository: services.repository,
        syncService: services.syncService,
        tasks: all,
        selectedProjectId: navigation.selectedProjectId,
        onSelectProject: (id) =>
            _update(() => navigation.selectedProjectId = id),
        beforeLeavingProject: () async =>
            await _closeDesktopEditor() && mounted,
        actions: [
          if (services.syncService case final service?)
            SyncStatusAction(service: service, repository: services.repository),
          IconButton(
            tooltip: 'Cerca',
            onPressed: _showSearch,
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: 'Impostazioni',
            onPressed: () => _navigateTo(AppSection.settings),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
        onAddTask: (project, sectionId) =>
            _showQuickAddSheet(project: project, sectionId: sectionId),
        tileBuilder: (task) => TaskTile(
          onCompleted: _rowCloser(task),
          key: ValueKey('project-${task.id}'),
          task: task,
          repository: services.repository,
          highlightRemote: recentlySyncedTaskIds.contains(task.id),
        ),
      );
    }
    final today = services.dayClock.today;
    // Membership comes from SQL (`watchView`); here rows are only ordered.
    final visible = List<Task>.of(all)
      ..sort(
        (a, b) => navigation.section == AppSection.upcoming
            ? compareByDateThenPriority(a, b, today.toString())
            : compareByPriority(a, b, today.toString()),
      );
    if (navigation.section == AppSection.upcoming) {
      final start = navigation.selectedUpcomingDate == null
          ? today.addDays(1)
          : CivilDate.parse(navigation.selectedUpcomingDate!);
      return Column(
        children: [
          // "Vai a data" lives in the app bar since build 351.
          Expanded(
            child: UpcomingTaskList(
              controller: _upcomingScroll,
              listKey: PageStorageKey(
                'upcoming-${navigation.selectedUpcomingDate}-${navigation.upcomingVisit}',
              ),
              tasks: visible,
              today: today,
              start: start,
              loaded: loaded,
              days: navigation.upcomingDays,
              onLoadMore: () => _update(
                () => navigation.upcomingDays = (navigation.upcomingDays + 30)
                    .clamp(30, UpcomingTaskList.maxDays),
              ),
              onAddOnDay: (date) => _showQuickAddSheet(date: date),
              tileBuilder: (task) => TaskTile(
                onCompleted: _rowCloser(task),
                key: ValueKey(task.id),
                task: task,
                repository: services.repository,
                showDateMetadata: false,
                highlightRemote: recentlySyncedTaskIds.contains(task.id),
              ),
            ),
          ),
        ],
      );
    }
    final list = AnimatedSwitcher(
      key: ValueKey('task-state-motion-${navigation.section.name}'),
      duration: _microMotion,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: visible.isEmpty && !loaded
          ? SizedBox.shrink(key: ValueKey('loading-${navigation.section.name}'))
          : visible.isEmpty
          ? _scrollableForPull(
              EmptyViewLabel(
                navigation.section == AppSection.completed
                    ? 'Nessuna attività completata'
                    : navigation.section == AppSection.proposals
                    ? 'Nessuna proposta. Quelle dell\'AI arrivano qui.'
                    : 'Nessuna attività',
                key: ValueKey('empty-${navigation.section.name}'),
              ),
              key: ValueKey('empty-pull-${navigation.section.name}'),
            )
          : navigation.section == AppSection.proposals
          ? ProposalsView(
              tasks: all,
              today: today,
              repository: services.repository,
              onOpen: (task) => unawaited(_openTaskById(task.id)),
              dashboard: services.dashboard,
              busyWith: services.agendaAvailable && isAndroidPlatform
                  ? _busyWith
                  : null,
              onAddEvent: services.agendaAvailable && isAndroidPlatform
                  ? _addProposedEvent
                  : null,
            )
          : navigation.section == AppSection.today
          ? TodayTaskList(
              controller: _todayScroll,
              database: services.repository.db,
              tasks: visible,
              today: today.toString(),
              tileBuilder: _taskTile,
            )
          : ListView.builder(
              key: PageStorageKey('task-list-${navigation.section.name}'),
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: visible.length,
              itemBuilder: (context, index) => _taskTile(visible[index]),
            ),
    );
    if (navigation.section == AppSection.proposals) {
      final journal = services.dashboard;
      if (journal == null) return list;
      return Column(
        children: [
          DashboardStatus(journal: journal),
          Expanded(child: list),
        ],
      );
    }
    final proposals = navigation.section == AppSection.today
        ? services.agentProposals
        : null;
    if (navigation.section != AppSection.today || !services.agendaAvailable) {
      if (proposals == null) return list;
      return Column(
        children: [
          AgentProposalsBanner(service: proposals),
          Expanded(child: list),
        ],
      );
    }
    // Today's remaining appointments above the tasks: one look for both.
    return Column(
      children: [
        if (proposals != null) AgentProposalsBanner(service: proposals),
        TodayAgendaStrip(
          dayKey: today.toString(),
          loadEntries: () async => (await services.agendaService.agendaDays(
            today,
            1,
          )).single.entries,
          onOpen: () => unawaited(_openAgendaDay(today)),
          colorOf: (entry) => parseCalendarColor(
            services.agendaService.lastCalendars
                ?.where((c) => c.id == entry.calendarIds.first)
                .firstOrNull
                ?.colorHex,
          ),
        ),
        Expanded(child: list),
      ],
    );
  }

  /// Appointments of the shown calendars at the time of a proposal; null
  /// without access, so that an unread calendar never looks free.
  Future<List<String>?> _busyWith(ProposedEvent event) async {
    final agenda = services.agendaService;
    if (await agenda.access() != AgendaAccess.granted) return null;
    final days = await agenda.agendaDays(
      CivilDate.fromDateTime(event.start),
      1,
    );
    return [
      for (final entry in days.single.entries)
        if (!entry.allDay &&
            !entry.cancelled &&
            entry.taskId == null &&
            entry.start.isBefore(event.end) &&
            entry.end.isAfter(event.start))
          entry.title,
    ];
  }

  Future<bool> _addProposedEvent(ProposedEvent event) async {
    var access = await services.agendaService.access();
    if (access != AgendaAccess.granted) {
      access = await services.agendaService.requestAccess();
    }
    if (access != AgendaAccess.granted || !mounted) return false;
    await services.agendaService.shownCalendars();
    await services.agendaService.deviceZoneLabel();
    if (!mounted) return false;
    final saved = await _agendaFlows().create(
      context,
      start: event.start,
      end: event.end,
      title: event.title,
      location: event.location,
    );
    if (saved) _agendaChanged();
    return saved;
  }

  /// Day view of the Agenda opened from elsewhere (Today strip).
  Future<void> _openAgendaDay(CivilDate day) async {
    await services.agendaService.deviceZoneLabel();
    if (!mounted) return;
    final flows = _agendaFlows();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (pageContext) => AgendaDayPage(
          initialDay: day,
          today: services.dayClock.today,
          loadDays: services.agendaService.agendaDays,
          peekDays: (_, _) => null,
          colors: {
            for (final calendar in flows.calendars)
              calendar.id: parseCalendarColor(calendar.colorHex),
          },
          onOpen: (entry) => flows.show(pageContext, entry),
          onLongPress: (entry) => flows.quickActions(pageContext, entry),
          onCreate: (start, {end}) =>
              flows.create(pageContext, start: start, end: end),
          zoneLabel: services.agendaService.lastZoneLabel,
          onPull: () {
            services.agendaService.invalidateEventCache();
            return _pullToSyncAll();
          },
        ),
      ),
    );
    if (mounted) _update(() {});
  }

  /// An empty list still answers the pull gesture (only offered with sync).
  Widget _scrollableForPull(Widget child, {Key? key}) =>
      services.syncService == null
      ? child
      : LayoutBuilder(
          key: key,
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: child,
            ),
          ),
        );

  /// Completing a task born from DASHBOARD AZIONI asks about its row.
  VoidCallback? _rowCloser(Task task) {
    final sheet = services.dashboard;
    if (sheet == null || !DashboardJournal.fromDashboard(task)) return null;
    return () {
      if (!mounted) return;
      unawaited(askToCloseRow(context, sheet, task));
    };
  }

  Widget _taskTile(Task task) => TaskTile(
    key: ValueKey(task.id),
    task: task,
    repository: services.repository,
    highlightRemote: recentlySyncedTaskIds.contains(task.id),
    dense: navigation.section == AppSection.completed,
    onCompleted: _rowCloser(task),
    showDateMetadata:
        navigation.section != AppSection.today &&
        navigation.section != AppSection.upcoming,
    onSelected: MediaQuery.sizeOf(context).width >= 900
        ? () async {
            if (selectedDesktopTaskId == task.id) return;
            if (await _closeDesktopEditor() && mounted) {
              _update(() {
                desktopEditorKey = GlobalKey<TaskEditorHandle>();
                selectedDesktopTaskId = task.id;
              });
            }
          }
        : null,
  );

  Future<bool> _closeDesktopEditor() async {
    if (!await (desktopEditorKey.currentState?.preserveDraft() ??
        Future.value(true))) {
      return false;
    }
    if (mounted) _update(() => selectedDesktopTaskId = null);
    return true;
  }

  Widget _desktopItemDetails(Task task) => Padding(
    key: ValueKey('desktop-detail-${task.id}'),
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Dettagli',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Chiudi dettagli',
              onPressed: _closeDesktopEditor,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Focus(
            key: ValueKey('desktop-inline-editor-${task.id}'),
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                unawaited(_closeDesktopEditor());
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TaskEditor(
              key: desktopEditorKey,
              task: task,
              repository: services.repository,
              embedded: true,
              onSaved: (_) => _update(() => selectedDesktopTaskId = null),
              onDeleted: () => _update(() => selectedDesktopTaskId = null),
            ),
          ),
        ),
      ],
    ),
  );
}
