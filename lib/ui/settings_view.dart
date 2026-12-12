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

  Future<void> _export(BuildContext context, bool json) async {
    final service = ExportService(repository.db);
    final content = json
        ? await service.exportJson()
        : await service.exportCsv();
    final name = 'attivita.${json ? 'json' : 'csv'}';
    if (context.mounted) {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(content)),
              name: name,
              mimeType: json ? 'application/json' : 'text/csv',
            ),
          ],
          fileNameOverrides: [name],
          title: 'Esporta attività',
        ),
      );
      if (json) {
        await repository.db
            .into(repository.db.appSettings)
            .insertOnConflictUpdate(
              AppSettingsCompanion.insert(
                key: 'last_backup_at',
                value: AppClock.nowUtc().toIso8601String(),
              ),
            );
      }
    }
  }

  Future<void> _import(BuildContext context) async {
    try {
      await _importBackup(context);
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Importazione non riuscita. Verifica il file di backup; nessuna modifica parziale è stata salvata.',
            ),
            showCloseIcon: true,
          ),
        );
      }
    }
  }

  Future<void> _importBackup(BuildContext context) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked.isEmpty || !context.mounted) return;
    final source = decodePickedText(await picked.single.readAsBytes());
    if (context.mounted) await _previewAndImport(context, source);
  }

  /// Shared by file and automatic backups: preview first, one transaction.
  Future<void> _previewAndImport(
    BuildContext context,
    String source, {
    DateTime? savedAt,
  }) async {
    final service = ExportService(repository.db);
    final preview = await service.preview(source);
    if (savedAt != null) await recordVerifiedCopy(repository.db, savedAt);
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Anteprima importazione'),
        content: Text(
          'Attività da aggiungere: ${preview.added}\n'
          'Attività da aggiornare: ${preview.updated}\nInvariate: ${preview.unchanged}\n'
          'Progetti: ${preview.projects} · Sezioni: ${preview.sections}\n'
          'Preferenze: ${preview.settings}\n'
          'Eliminati definitivamente, esclusi: ${preview.skippedPurged}'
          '${preview.legacy ? '\nBackup precedente: progetti e sezioni potrebbero mancare.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Importa'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await service.importValidated(source);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Importazione completata'),
            showCloseIcon: true,
          ),
        );
      }
    }
  }

  Future<void> _showBackups(BuildContext context) async {
    final local = autoBackup;
    final remote = cloudBackup;
    final choice = await Navigator.of(context).push<Object>(
      MaterialPageRoute<Object>(
        builder: (_) => _SettingsPage(
          title: 'Backup automatici',
          panels: {
            if (local != null) 'Telefono': AutoBackupSheet(backups: local),
            if (remote != null)
              'Cloud': CloudBackupSheet(
                backups: remote,
                deviceId: repository.deviceId,
              ),
          },
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice is CloudBackupEntry && remote != null) {
      await _restoreCloud(context, remote, choice);
      return;
    }
    if (local == null ||
        (choice is! AutoBackupEntry && choice != AutoBackupSheet.fromFile)) {
      return;
    }
    final backups = local;
    try {
      final source = choice is AutoBackupEntry
          ? await backups.read(choice)
          : await _decryptPickedBackup(context, backups);
      if (source != null && context.mounted) {
        await _previewAndImport(
          context,
          source,
          savedAt: choice is AutoBackupEntry ? choice.savedAt : null,
        );
      }
    } on Object catch (error) {
      if (context.mounted) {
        final wrongCode =
            error is PlatformException &&
            const {'key_mismatch', 'invalid_code'}.contains(error.code);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              wrongCode
                  ? 'Codice di ripristino non valido per questo backup. '
                        'Nessuna modifica è stata salvata.'
                  : 'Ripristino non riuscito: il file non è un backup '
                        'leggibile. Nessuna modifica è stata salvata.',
            ),
            showCloseIcon: true,
          ),
        );
      }
    }
  }

  Future<void> _restoreCloud(
    BuildContext context,
    CloudBackupService backups,
    CloudBackupEntry choice,
  ) async {
    try {
      final source = await backups.read(choice);
      if (context.mounted) {
        await _previewAndImport(context, source, savedAt: choice.savedAt);
      }
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Ripristino dal cloud non riuscito. Nessuna modifica è stata '
              'salvata.',
            ),
            showCloseIcon: true,
          ),
        );
      }
    }
  }

  /// Uses this installation's key first, then asks for the recovery code.
  Future<String?> _decryptPickedBackup(
    BuildContext context,
    AutoBackupService backups,
  ) async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    if (picked.isEmpty || !context.mounted) return null;
    final bytes = await picked.single.readAsBytes();
    try {
      return await backups.decryptFile(bytes);
    } on PlatformException catch (error) {
      if (!const {'key_mismatch', 'not_configured'}.contains(error.code)) {
        rethrow;
      }
    }
    if (!context.mounted) return null;
    final code = await _askRecoveryCode(context);
    if (code == null) return null;
    return backups.decryptFile(bytes, code: code);
  }

  Future<String?> _askRecoveryCode(BuildContext context) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Codice di ripristino'),
        content: TextField(
          controller: controller,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            hintText: 'XXXX-XXXX-…',
            helperText: 'Il codice mostrato quando hai attivato i backup',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Apri'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  Future<void> _exportDiagnostics(BuildContext context) async {
    final data = await DiagnosticLogService.instance.exportData();
    if (data == null || !context.mounted) return;
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            data.bytes,
            name: data.name,
            mimeType: 'application/x-ndjson',
          ),
        ],
        fileNameOverrides: [data.name],
        title: 'Diagnostica Deterministic Todo',
      ),
    );
  }

  Future<void> _resetLocalData(BuildContext context) async {
    if (syncClient?.auth.currentUser != null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Sincronizzazione ancora collegata'),
          content: const Text(
            'Prima scollega questo dispositivo. Altrimenti i dati verrebbero '
            'scaricati di nuovo da Supabase subito dopo la cancellazione.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Ho capito'),
            ),
          ],
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancellare tutti i dati locali?'),
        content: const Text(
          'Attività, progetti, sezioni e preferenze saranno cancellati in '
          'un’unica operazione. Questa azione non può essere annullata.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancella tutto'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await repository.resetAllLocalData();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Dati locali cancellati'),
          showCloseIcon: true,
        ),
      );
    }
  }

  Future<void> _showHealth(BuildContext context) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (page) => _SettingsPage(
            title: 'Diagnostica',
            actions: [
              IconButton(
                tooltip: 'Esporta diagnostica',
                icon: const Icon(Icons.ios_share),
                onPressed: () => _exportDiagnostics(page),
              ),
            ],
            panels: {
              'Salute dati': DataHealthView(
                repository: repository,
                syncService: syncService,
                onDisconnect: syncClient == null
                    ? null
                    : () => syncClient!.auth.signOut(),
                serverMigrations: syncClient == null
                    ? null
                    : () => readServerMigrations(syncClient!),
              ),
              'Ripristino': ListView(
                children: [
                  ListTile(
                    leading: const Icon(Icons.file_upload_outlined),
                    title: const Text('Importa backup'),
                    onTap: () => _import(page),
                  ),
                  if (autoBackup != null || cloudBackup != null)
                    ListTile(
                      leading: const Icon(Icons.restore),
                      title: const Text('Backup automatici'),
                      onTap: () => _showBackups(page),
                    ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_forever_outlined,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: const Text('Cancella tutti i dati locali'),
                    onTap: () => _resetLocalData(page),
                  ),
                ],
              ),
              if (syncService case final service?)
                'Problemi sync': SyncIssuesView(
                  repository: repository,
                  service: service,
                  embedded: true,
                ),
            },
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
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
            '',
            children: [
              ListTile(
                leading: const Icon(Icons.track_changes_outlined),
                title: const Text('Obiettivo passi'),
                trailing: steps == null
                    ? Text(
                        NumberFormat.decimalPattern('it').format(dailyStepGoal),
                      )
                    : ListenableBuilder(
                        listenable: steps!,
                        builder: (_, _) => Text(
                          NumberFormat.decimalPattern('it').format(steps!.goal),
                        ),
                      ),
                onTap: () => _editDailyStepGoal(context),
              ),
            ],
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
              ExpansionTile(
                key: const PageStorageKey('formats'),
                title: const Text('Esporta'),
                leading: const Icon(Icons.file_download_outlined),
                children: [
                  _MarkdownTile(repository.db),
                  ListTile(
                    title: const Text('CSV'),
                    onTap: () => _export(context, false),
                  ),
                  ListTile(
                    title: const Text('JSON'),
                    onTap: () => _export(context, true),
                  ),
                ],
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

class _UpdateTile extends StatefulWidget {
  const _UpdateTile(this.check);
  final Future<UpdateResult> Function() check;

  @override
  State<_UpdateTile> createState() => _UpdateTileState();
}

class _UpdateTileState extends State<_UpdateTile> {
  final package = appPackageInfo();
  bool checking = false;
  UpdateResult? result;

  Future<void> _check() async {
    if (checking) return;
    setState(() => checking = true);
    final outcome = await widget.check();
    if (!mounted) return;
    setState(() {
      checking = false;
      result = outcome;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final message = checking
        ? 'Verifica in corso…'
        : switch (result) {
            UpdateResult.current => 'App aggiornata',
            UpdateResult.failed =>
              'Verifica non riuscita. Tocca per riprovare.',
            UpdateResult.available => 'Aggiornamento disponibile',
            null => null,
          };
    return Material(
      color: colors.primaryContainer,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        textColor: colors.onPrimaryContainer,
        iconColor: colors.onPrimaryContainer,
        leading: checking
            ? SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.onPrimaryContainer,
                ),
              )
            : const Icon(Icons.system_update_outlined),
        title: const Text('Controlla aggiornamenti'),
        trailing: FutureBuilder<PackageInfo>(
          future: package,
          builder: (context, snapshot) => snapshot.hasData
              ? Tooltip(
                  message: 'Build ${snapshot.requireData.buildNumber}',
                  child: Text(snapshot.requireData.version),
                )
              : const SizedBox.shrink(),
        ),
        subtitle: message == null
            ? null
            : Semantics(liveRegion: true, child: Text(message)),
        enabled: !checking,
        onTap: checking ? null : _check,
      ),
    );
  }
}

/// Frequent actions are visible. Groups with an icon expand on demand.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup(
    this.title, {
    required this.children,
    this.icon,
    this.verified,
  });
  final AppDatabase? verified;
  final String title;
  final List<Widget> children;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heading = Text(
      title,
      style: theme.textTheme.titleSmall?.copyWith(
        color: colors.primary,
        fontWeight: FontWeight.w600,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colors.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(18),
        child: ListTileTheme.merge(
          iconColor: colors.onSurfaceVariant,
          minLeadingWidth: 24,
          child: icon == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (title.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Semantics(header: true, child: heading),
                      ),
                    ...children,
                  ],
                )
              : ExpansionTile(
                  key: PageStorageKey(title),
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: Icon(icon, color: colors.primary),
                  title: verified == null
                      ? heading
                      : Row(
                          children: [
                            Expanded(child: heading),
                            _VerifiedDate(verified!),
                          ],
                        ),
                  children: children,
                ),
        ),
      ),
    );
  }
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage({
    required this.title,
    required this.panels,
    this.actions,
  });
  final String title;
  final Map<String, Widget> panels;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: panels.length,
    child: Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: actions,
        bottom: panels.length == 1
            ? null
            : TabBar(tabs: [for (final name in panels.keys) Tab(text: name)]),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: panels.length == 1
              ? panels.values.single
              : TabBarView(children: panels.values.toList()),
        ),
      ),
    ),
  );
}

class _MarkdownTile extends StatefulWidget {
  const _MarkdownTile(this.db);
  final AppDatabase db;
  @override
  State<_MarkdownTile> createState() => _MarkdownTileState();
}

class _MarkdownTileState extends State<_MarkdownTile> {
  bool busy = false;
  Future<void> _save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await exportMarkdown(widget.db);
      if (!mounted) return;
      await FilePicker.saveFile(
        fileName:
            'Todo-${AppClock.now().toIso8601String().substring(0, 10)}.zip',
        bytes: bytes,
        mimeType: 'application/zip',
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Esportazione Markdown non riuscita. Riprova.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.folder_zip_outlined),
    title: Text(busy ? 'Preparo il file…' : 'Markdown'),
    onTap: busy ? null : _save,
  );
}

class _StableStream<T> extends StatefulWidget {
  const _StableStream({required this.create, required this.builder, super.key});
  final Stream<T> Function() create;
  final AsyncWidgetBuilder<T> builder;
  @override
  State<_StableStream<T>> createState() => _StableStreamState<T>();
}

class _StableStreamState<T> extends State<_StableStream<T>> {
  late final stream = widget.create();
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<T>(stream: stream, builder: widget.builder);
}

class _VerifiedDate extends StatelessWidget {
  const _VerifiedDate(this.db);
  final AppDatabase db;
  @override
  Widget build(BuildContext context) => _StableStream<DateTime?>(
    key: ObjectKey(db),
    create: () => watchVerifiedCopy(db),
    builder: (context, snapshot) {
      final date = snapshot.data?.toLocal();
      if (date == null) return const SizedBox.shrink();
      return Tooltip(
        message: 'Ultima copia verificata',
        child: Text(DateFormat('dd/MM/yy', 'it').format(date)),
      );
    },
  );
}
