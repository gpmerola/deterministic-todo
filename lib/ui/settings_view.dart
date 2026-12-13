part of '../main.dart';

class SettingsView extends StatelessWidget {
  const SettingsView({
    required this.repository,
    required this.checkForUpdates,
    required this.showCompleted,
    required this.dailyStepGoal,
    required this.onDailyStepGoalChanged,
    this.steps,
    this.syncClient,
    this.syncService,
    this.autoBackup,
    this.cloudBackup,
    this.earnings,
    this.agendaService,
    this.onCalendarBackup,
    this.onPinCalendar,
    super.key,
  });

  /// Android only: weekly encrypted backups kept on this phone.
  final AutoBackupService? autoBackup;

  /// Android with an account: daily copies in Supabase.
  final CloudBackupService? cloudBackup;
  final PrivateEarningsService? earnings;

  /// Calendar filter holding the Semble «hide admin items» flag.
  /// Read only when Semble's page opens: building the service needs
  /// the platform calendar or the Supabase client.
  final AgendaService Function()? agendaService;

  final VoidCallback? onCalendarBackup;
  final VoidCallback? onPinCalendar;
  final TaskRepository repository;
  final Future<UpdateResult> Function() checkForUpdates;
  final VoidCallback showCompleted;
  final DailyStepsController? steps;
  final int dailyStepGoal;
  final Future<void> Function(int) onDailyStepGoalChanged;
  final SupabaseClient? syncClient;
  final SyncService? syncService;

  Future<void> _editDailyStepGoal(BuildContext context) async {
    final value = await showStepGoalDialog(
      context,
      steps?.goal ?? dailyStepGoal,
    );
    if (value != null) await onDailyStepGoalChanged(value);
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppLayout.readableWidth),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _UpdateTile(checkForUpdates),
          const SizedBox(height: 12),
          _SettingsGroup(
            'Account',
            children: [
              SyncAccountCard(
                client: syncClient,
                syncService: syncService,
                onDetails: syncService == null
                    ? null
                    : () => _showHealth(context),
              ),
            ],
          ),
          _StableStream<({int trash, int undated})>(
            key: ObjectKey(repository),
            create: repository.watchSettingsCounts,
            builder: (context, snapshot) {
              Widget counter(int count, String id) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (count > 0)
                    Text('$count', key: ValueKey('settings-count-$id')),
                  const Icon(Icons.chevron_right),
                ],
              );
              return _SettingsGroup(
                'Attività',
                children: [
                  ListTile(
                    leading: const Icon(Icons.check_circle_outline),
                    title: const Text('Attività completate'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: showCompleted,
                  ),

                  ListTile(
                    leading: const Icon(Icons.event_busy_outlined),
                    title: const Text('Senza data'),
                    trailing: counter(snapshot.data?.undated ?? 0, 'undated'),
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      builder: (_) => UndatedTasksView(
                        repository: repository,
                        syncService: syncService,
                      ),
                    ),
                  ),
                  _StableStream<int>(
                    create: EveningRoutine(repository.db).watchStart,
                    builder: (context, snapshot) {
                      final minutes =
                          snapshot.data ?? EveningRoutine.defaultMinutes;
                      final time = TimeOfDay(
                        hour: minutes ~/ 60,
                        minute: minutes % 60,
                      );
                      return ListTile(
                        leading: const Icon(Icons.bedtime_outlined),
                        title: const Text('Routine serale'),
                        trailing: Text(time.format(context)),
                        onTap: () async {
                          final chosen = await showTimePicker(
                            context: context,
                            initialTime: time,
                            helpText: 'Apri la routine serale dalle',
                          );
                          if (chosen != null) {
                            await EveningRoutine(
                              repository.db,
                            ).setStart(chosen.hour * 60 + chosen.minute);
                          }
                        },
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: const Text('Storico'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ActivityHistoryView(repository: repository),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: const Text('Cestino'),
                    trailing: counter(snapshot.data?.trash ?? 0, 'trash'),
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      sheetAnimationStyle: const AnimationStyle(
                        duration: Duration.zero,
                        reverseDuration: Duration.zero,
                      ),
                      builder: (_) => TrashView(
                        repository: repository,
                        syncService: syncService,
                      ),
                    ),
                  ),
                  // The step counter's only setting, without a group of its
                  // own (build 380).
                  ListTile(
                    leading: const Icon(Icons.track_changes_outlined),
                    title: const Text('Obiettivo passi'),
                    trailing: steps == null
                        ? Text(
                            NumberFormat.decimalPattern(
                              'it',
                            ).format(dailyStepGoal),
                          )
                        : ListenableBuilder(
                            listenable: steps!,
                            builder: (_, _) => Text(
                              NumberFormat.decimalPattern(
                                'it',
                              ).format(steps!.goal),
                            ),
                          ),
                    onTap: () => _editDailyStepGoal(context),
                  ),
                ],
              );
            },
          ),
          if (isAndroidPlatform && agendaService != null)
            _SettingsGroup(
              'Calendario',
              children: [
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Promemoria'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    isScrollControlled: true,
                    builder: (_) => AgendaReminderSheet(
                      reminders: AgendaReminders(agendaService!()),
                    ),
                  ),
                ),
              ],
            ),
          if (sembleAvailable)
            _SettingsGroup(
              'Lavoro',
              children: [...workSettings(context, agendaService, earnings)],
            ),
          _SettingsGroup(
            'Backup',
            verified: repository.db,
            icon: Icons.backup_outlined,
            children: [
              if (onCalendarBackup != null)
                ListTile(
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: const Text('Backup del Calendario'),
                  onTap: onCalendarBackup,
                ),
              if (autoBackup != null || cloudBackup != null)
                ListTile(
                  leading: const Icon(Icons.enhanced_encryption_outlined),
                  title: const Text('Backup automatici'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showBackups(context),
                ),
              _ExportTile(
                db: repository.db,
                onExport: (json) => _export(context, json),
              ),
              ListTile(
                leading: const Icon(Icons.file_upload_outlined),
                title: const Text('Importa backup'),
                onTap: () => _import(context),
              ),
            ],
          ),
          _SettingsGroup(
            'Avanzate',
            icon: Icons.tune,
            children: [
              if (onPinCalendar != null)
                ListTile(
                  leading: const Icon(Icons.add_to_home_screen),
                  title: const Text('Aggiungi alla schermata Home'),

                  onTap: onPinCalendar,
                ),
              ListTile(
                leading: const Icon(Icons.health_and_safety_outlined),
                title: const Text('Diagnostica'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _showHealth(context),
              ),
              // Android only: the key lives in the Android Keystore.
              if (isAndroidPlatform) apiSettings(context),
            ],
          ),
        ],
      ),
    ),
  );
}
