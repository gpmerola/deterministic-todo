part of '../../main.dart';

/// Once-a-day housekeeping started by the shell: archive old completions
/// and the performance diagnostics reminder.
extension _ShellMaintenance on _TaskShellState {
  Future<void> _runDailyMaintenance() async {
    final today = CivilDate.fromDateTime(AppClock.now()).toString();
    final setting = await (services.repository.db.select(
      services.repository.db.appSettings,
    )..where((row) => row.key.equals('maintenance_date'))).getSingleOrNull();
    if (setting?.value == today) return;
    await services.repository.archiveCompletedOlderThan(
      AppClock.now().subtract(const Duration(days: 365)),
    );
    await services.repository.removeRetiredSettings();
    await _savePreference('maintenance_date', today);
  }

  Future<void> _showDailyPerformanceReminder() async {
    if (!DiagnosticLogService.instance.isInitialized) return;
    final today = CivilDate.fromDateTime(AppClock.now()).toString();
    final setting =
        await (services.repository.db.select(services.repository.db.appSettings)
              ..where((row) => row.key.equals('performance_reminder_date')))
            .getSingleOrNull();
    if (setting?.value == today || !mounted) return;
    await services.repository.db
        .into(services.repository.db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: 'performance_reminder_date',
            value: today,
          ),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        persist: false,
        showCloseIcon: true,
        content: const Text('Diagnostica prestazioni disponibile'),
        action: SnackBarAction(
          label: 'Apri',
          onPressed: _showPerformanceDialog,
        ),
      ),
    );
  }

  Future<void> _showPerformanceDialog() => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Controllare le prestazioni?'),
      content: const Text(
        'Se hai usato abbastanza l’app, puoi esportare i log e inviarli a '
        'un assistente AI a tua scelta con questo prompt:\n\n'
        '“Analizza questi log prestazionali, '
        'individua colli di bottiglia di RAM, CPU, storage, frame e sync e '
        'implementa le ottimizzazioni sicure.”',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Non oggi'),
        ),
        TextButton(
          onPressed: () async {
            await Clipboard.setData(
              const ClipboardData(
                text:
                    'Analizza questi log prestazionali, individua colli di '
                    'bottiglia di RAM, CPU, storage, frame e sync e '
                    'implementa le ottimizzazioni sicure.',
              ),
            );
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          },
          child: const Text('Copia prompt'),
        ),
        FilledButton(
          onPressed: () async {
            final data = await DiagnosticLogService.instance.exportData();
            if (data != null) {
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
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          },
          child: const Text('Esporta log'),
        ),
      ],
    ),
  );
}
