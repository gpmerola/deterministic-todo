part of '../main.dart';

/// Diagnostica: data health, sync problems, diagnostic export and local
/// reset (build 381: split out of settings_view.dart).
extension _SettingsDiagnostics on SettingsView {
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

  /// The "Problemi sync" tab appears only when there is something in it
  /// (build 381): one cheap read before opening.
  Future<void> _showHealth(BuildContext context) async {
    var issues = false;
    if (syncService != null) {
      try {
        issues = (await watchSyncIssues(
          repository.db,
          offset: 0,
          pageSize: 1,
        ).first).isNotEmpty;
      } on Object {
        issues = true; // Unknown: keep the tab, it shows its own error.
      }
    }
    if (!context.mounted) return;
    return _openHealth(context, showIssues: issues);
  }

  Future<void> _openHealth(BuildContext context, {required bool showIssues}) =>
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
              'Cancella dati': ListView(
                children: [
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
              if (syncService case final service? when showIssues)
                'Problemi sync': SyncIssuesView(
                  repository: repository,
                  service: service,
                  embedded: true,
                ),
            },
          ),
        ),
      );
}
