part of '../main.dart';

/// Export, import and the automatic backup page of the Settings (build 381:
/// split out of settings_view.dart).
extension _SettingsBackup on SettingsView {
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
        await LocalSettings(
          repository.db,
        ).write('last_backup_at', AppClock.nowUtc().toIso8601String());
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
    if (savedAt != null) {
      await BackupIntegrityGate.recordVerifiedCopy(repository.db, savedAt);
    }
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
        // One page for both copies (build 380): phone first, cloud below.
        builder: (_) => _SettingsPage(
          title: 'Backup automatici',
          panels: {
            'Backup': ListView(
              children: [
                if (local != null) AutoBackupSheet(backups: local),
                if (local != null && remote != null) const Divider(),
                if (remote != null)
                  CloudBackupSheet(
                    backups: remote,
                    deviceId: repository.deviceId,
                  ),
              ],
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
}

/// "Esporta" asks the format in a small menu (build 380) instead of an
/// always open list of three formats.
class _ExportTile extends StatefulWidget {
  const _ExportTile({required this.db, required this.onExport});
  final AppDatabase db;
  final Future<void> Function(bool json) onExport;
  @override
  State<_ExportTile> createState() => _ExportTileState();
}

enum _ExportFormat { markdown, csv, json }

class _ExportTileState extends State<_ExportTile> {
  bool busy = false;

  Future<void> _markdown() async {
    final bytes = await exportMarkdown(widget.db);
    if (!mounted) return;
    await FilePicker.saveFile(
      fileName: 'Todo-${AppClock.now().toIso8601String().substring(0, 10)}.zip',
      bytes: bytes,
      mimeType: 'application/zip',
    );
  }

  Future<void> _choose() async {
    if (busy) return;
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    final format = await showMenu<_ExportFormat>(
      context: context,
      position: RelativeRect.fromLTRB(
        origin.dx + 56,
        origin.dy + box.size.height,
        origin.dx + box.size.width,
        0,
      ),
      items: const [
        PopupMenuItem(
          value: _ExportFormat.markdown,
          child: Text('Markdown (ZIP)'),
        ),
        PopupMenuItem(value: _ExportFormat.csv, child: Text('CSV')),
        PopupMenuItem(value: _ExportFormat.json, child: Text('JSON')),
      ],
    );
    if (format == null || !mounted) return;
    setState(() => busy = true);
    try {
      await switch (format) {
        _ExportFormat.markdown => _markdown(),
        _ExportFormat.csv => widget.onExport(false),
        _ExportFormat.json => widget.onExport(true),
      };
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Esportazione non riuscita. Riprova.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    key: const ValueKey('settings-export'),
    leading: const Icon(Icons.file_download_outlined),
    title: Text(busy ? 'Preparo il file…' : 'Esporta'),
    onTap: busy ? null : _choose,
  );
}

class _VerifiedDate extends StatelessWidget {
  const _VerifiedDate(this.db);
  final AppDatabase db;
  @override
  Widget build(BuildContext context) => _StableStream<DateTime?>(
    key: ObjectKey(db),
    create: () => BackupIntegrityGate.watchVerifiedCopy(db),
    builder: (context, snapshot) {
      final date = snapshot.data?.toLocal();
      if (date == null) return const SizedBox.shrink();
      return Tooltip(
        message: 'Ultima copia verificata',
        child: Text(shortDayLabel(CivilDate.fromDateTime(date))),
      );
    },
  );
}
