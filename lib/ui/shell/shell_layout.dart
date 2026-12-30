part of '../../main.dart';

/// Scaffold of the shell: navigation, shortcuts, desktop split and FAB.
extension _ShellLayout on _TaskShellState {
  Widget _sectionIcon(AppSection section) => section == AppSection.proposals
      ? ProposalsIcon(
          key: const ValueKey('proposals-icon'),
          repository: services.repository,
          icon: section.icon,
        )
      : Icon(section.icon);

  Widget _buildShell(BuildContext context) => PopScope(
    canPop: _canExitFromBack,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _handleBack();
    },
    child: Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): _BackIntent(),
      },
      child: Actions(
        actions: {
          _BackIntent: CallbackAction<_BackIntent>(
            onInvoke: (_) {
              _handleBack();
              return null;
            },
          ),
        },
        child: StreamBuilder<List<Task>>(
          stream: _visibleTasks(),
          builder: (context, snapshot) {
            // StreamBuilder retains the previous stream's data while switching.
            // A new view must not render rows from the old query (Inbox has no dates).
            final loaded =
                snapshot.connectionState == ConnectionState.active ||
                snapshot.connectionState == ConnectionState.done;
            final tasks = loaded
                ? snapshot.data ?? const <Task>[]
                : const <Task>[];
            final primarySections = [
              AppSection.today,
              AppSection.upcoming,
              AppSection.proposals,
              if (services.agendaAvailable) AppSection.agenda,
            ];
            return LayoutBuilder(
              builder: (context, constraints) {
                final desktop = constraints.maxWidth >= 900;
                // Four icons at the bottom of the phone; the wide rail has
                // room for the projects too (build 410).
                final railSections = [...primarySections]
                  ..insert(3, AppSection.projects);
                final secondary =
                    navigation.section == AppSection.settings ||
                    navigation.section == AppSection.completed ||
                    (!desktop && navigation.section == AppSection.projects);
                final inProject =
                    navigation.section == AppSection.projects &&
                    navigation.selectedProjectId != null;
                final pageIdentity =
                    '${navigation.section.name}:'
                    '${navigation.section == AppSection.projects ? navigation.selectedProjectId ?? 'root' : ''}';
                final selectedDesktopTask = desktop
                    ? tasks
                          .where((task) => task.id == selectedDesktopTaskId)
                          .firstOrNull
                    : null;
                final content = Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: desktop ? 1180 : 720,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: AnimatedSwitcher(
                            key: const ValueKey('page-motion'),
                            duration: _pageMotion,
                            reverseDuration: _pageMotionOut,
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0.012, 0),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: KeyedSubtree(
                              key: ValueKey('page-$pageIdentity'),
                              child: _content(
                                tasks,
                                loaded: loaded && snapshot.hasData,
                              ),
                            ),
                          ),
                        ),
                        AnimatedSize(
                          duration: _pageMotion,
                          reverseDuration: _pageMotionOut,
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.centerRight,
                          child: selectedDesktopTask == null
                              ? const SizedBox.shrink()
                              : SizedBox(
                                  width: 331,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const VerticalDivider(width: 1),
                                      Expanded(
                                        child: ClipRect(
                                          child: _desktopItemDetails(
                                            selectedDesktopTask,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                );
                return Scaffold(
                  // Agenda gives its whole height to the days; search and
                  // settings move into its own header menu.
                  appBar: navigation.section == AppSection.agenda || inProject
                      ? null
                      : AppBar(
                          leadingWidth: desktop ? 80 : null,
                          leading:
                              desktop &&
                                  navigation.section != AppSection.settings &&
                                  navigation.section != AppSection.completed
                              ? const SizedBox.shrink()
                              : secondary
                              ? IconButton(
                                  tooltip: 'Indietro',
                                  onPressed: _handleBack,
                                  icon: const Icon(Icons.arrow_back),
                                )
                              : null,
                          title: AnimatedSwitcher(
                            key: const ValueKey('appbar-title-motion'),
                            duration: _microMotion,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                            child: Text(
                              navigation.section.label,
                              key: ValueKey(
                                'appbar-title-${navigation.section.name}',
                              ),
                            ),
                          ),
                          actions: [
                            // Amounts only after the tap (build 425).
                            if (services.enablePlatformServices &&
                                isAndroidPlatform &&
                                sembleAvailable &&
                                navigation.section == AppSection.today)
                              IconButton(
                                key: const ValueKey('today-private-earnings'),
                                tooltip: 'Stima lavoro privato',
                                onPressed: () =>
                                    showPrivateEarnings(context, earnings),
                                icon: const Icon(Icons.payments_outlined),
                              ),
                            // Steps only in Today: five actions cut the
                            // title elsewhere ("Prossi…", build 217).
                            if (services.enablePlatformServices &&
                                isAndroidPlatform &&
                                navigation.section == AppSection.today)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                child: ListenableBuilder(
                                  listenable: steps,
                                  builder: (context, _) =>
                                      DailyStepGoalIndicator(
                                        key: const ValueKey('daily-step-goal'),
                                        steps: steps.progress?.steps ?? 0,
                                        goal: steps.goal,
                                        onTap: _showDailySteps,
                                      ),
                                ),
                              ),
                            if (services.syncService != null)
                              SyncStatusAction(
                                service: services.syncService!,
                                repository: services.repository,
                              ),
                            if (navigation.section != AppSection.settings) ...[
                              if (navigation.section == AppSection.projects &&
                                  navigation.selectedProjectId == null)
                                IconButton(
                                  key: const ValueKey('create-project'),
                                  tooltip: 'Nuovo progetto',
                                  icon: const Icon(Icons.add),
                                  onPressed: () async {
                                    final id = await createProjectDialog(
                                      context,
                                      services.repository,
                                    );
                                    if (id == null || !mounted) return;
                                    _update(
                                      () => navigation.selectedProjectId = id,
                                    );
                                    await services.syncService?.sync();
                                  },
                                ),
                              if (navigation.section == AppSection.upcoming)
                                UpcomingDateJump(
                                  today: services.dayClock.today,
                                  selected:
                                      navigation.selectedUpcomingDate == null
                                      ? null
                                      : CivilDate.parse(
                                          navigation.selectedUpcomingDate!,
                                        ),
                                  onSelected: (date) => _update(() {
                                    navigation.selectUpcomingDate(
                                      date.toString(),
                                    );
                                  }),
                                ),
                              IconButton(
                                tooltip: 'Cerca',
                                onPressed: _showSearch,
                                icon: const Icon(Icons.search_rounded),
                              ),
                              BarMenu(
                                entries: [
                                  if (!desktop &&
                                      navigation.section != AppSection.projects)
                                    (
                                      key: 'menu-projects',
                                      icon: AppSection.projects.icon,
                                      label: AppSection.projects.label,
                                      open: () =>
                                          _navigateTo(AppSection.projects),
                                    ),
                                  if (services.dashboard case final sheet?
                                      when navigation.section ==
                                          AppSection.proposals)
                                    (
                                      key: 'menu-dashboard-changes',
                                      icon: Icons.history,
                                      label: 'Modifiche al foglio',
                                      open: () => unawaited(
                                        showDashboardJournal(context, sheet),
                                      ),
                                    ),
                                  // Isolated feature
                                  // (docs/architecture/H96_REMOTE.md).
                                  if (services.enablePlatformServices &&
                                      navigation.section == AppSection.today)
                                    ...h96MenuEntries(context),
                                  (
                                    key: 'menu-settings',
                                    icon: AppSection.settings.icon,
                                    label: AppSection.settings.label,
                                    open: () =>
                                        _navigateTo(AppSection.settings),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                  body: desktop
                      ? Row(
                          children: [
                            NavigationRail(
                              selectedIndex:
                                  railSections.contains(navigation.section)
                                  ? railSections.indexOf(navigation.section)
                                  : null,
                              onDestinationSelected: (index) =>
                                  _navigateTo(railSections[index]),
                              labelType: NavigationRailLabelType.all,
                              leading: inProject
                                  ? null
                                  : Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 12,
                                      ),
                                      child: IconButton.filled(
                                        tooltip: 'Nuova attività',
                                        onPressed: _showQuickAddSheet,
                                        icon: const Icon(Icons.add),
                                      ),
                                    ),
                              destinations: [
                                for (final item in railSections)
                                  NavigationRailDestination(
                                    icon: _sectionIcon(item),
                                    label: Text(item.label),
                                  ),
                              ],
                            ),
                            const VerticalDivider(width: 1),
                            Expanded(child: content),
                          ],
                        )
                      : content,
                  floatingActionButton:
                      !desktop &&
                          navigation.section != AppSection.settings &&
                          navigation.section != AppSection.projects &&
                          navigation.section != AppSection.proposals &&
                          navigation.section != AppSection.agenda &&
                          navigation.section != AppSection.completed
                      ? FloatingActionButton(
                          tooltip: 'Nuova attività',
                          onPressed: _showQuickAddSheet,
                          child: const Icon(Icons.add),
                        )
                      : null,
                  bottomNavigationBar: desktop || secondary
                      ? null
                      : Center(
                          heightFactor: 1,
                          child: SizedBox(
                            width: 720,
                            // Same bar in every section (it was lower and
                            // without labels in Agenda until build 217).
                            child: NavigationBar(
                              height: 64,
                              labelBehavior:
                                  NavigationDestinationLabelBehavior.alwaysShow,
                              selectedIndex: primarySections
                                  .indexOf(navigation.section)
                                  .clamp(0, primarySections.length - 1),
                              onDestinationSelected: (index) =>
                                  _navigateTo(primarySections[index]),
                              destinations: [
                                for (final item in primarySections)
                                  NavigationDestination(
                                    icon: _sectionIcon(item),
                                    label: item.label,
                                  ),
                              ],
                            ),
                          ),
                        ),
                );
              },
            );
          },
        ),
      ),
    ),
  );
}
