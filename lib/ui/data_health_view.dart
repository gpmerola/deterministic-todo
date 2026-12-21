import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/diagnostic_queries.dart';
import '../data/local/integrity_check.dart';
import '../data/local_settings.dart';
import '../data/sync/server_migrations.dart';
import '../data/sync/sync_service.dart';
import '../data/task_repository.dart';
import '../domain/clock.dart';
import '../services/app_package_info.dart';
import '../services/auto_backup_service.dart';
import '../services/last_exit.dart';
import '../services/platform_runtime_native.dart'
    if (dart.library.js_interop) '../services/platform_runtime_web.dart';
import 'display_dates.dart';
import 'interrupted_series_sheet.dart';
import 'notice.dart';
import 'sync_live_status.dart';

typedef _Health = ({
  int tasks,
  int projects,
  int pending,
  int interrupted,
  String? backup,
  AutoBackupStatus? auto,
  ({DateTime? okAt, DateTime? failedAt}) integrity,
});

/// Salute dati (build 401): «Tutto a posto», or only what needs the user;
/// every other line is under «Dettagli».
class DataHealthView extends StatefulWidget {
  const DataHealthView({
    required this.repository,
    this.syncService,
    this.backups,
    this.onDisconnect,
    this.serverMigrations,
    this.integrityCheck = quickCheck,
    super.key,
  });

  final TaskRepository repository;
  final SyncService? syncService;

  /// Signs this device out of sync (moved here from Settings, build 346).
  final Future<void> Function()? onDisconnect;

  final AutoBackupService? backups;

  /// Reads the server's migration registry once when the sheet opens. Null
  /// without an account: the row is not shown.
  final Future<ServerMigrationStatus?> Function()? serverMigrations;

  /// «Verifica ora»; only tests replace it.
  final IntegrityCheck integrityCheck;

  @override
  State<DataHealthView> createState() => _DataHealthViewState();
}

class _DataHealthViewState extends State<DataHealthView> {
  TaskRepository get repository => widget.repository;
  SyncService? get syncService => widget.syncService;
  bool get showAutomatic => isAndroidPlatform || widget.backups != null;
  late var snapshotFuture = _snapshot();
  ServerMigrationStatus? migrations;
  PackageInfo? package;

  @override
  void initState() {
    super.initState();
    // Extra lines: without an answer they are simply not shown.
    widget.serverMigrations?.call().then((value) {
      if (mounted) setState(() => migrations = value);
    }).ignore();
    appPackageInfo().then((value) {
      if (mounted) setState(() => package = value);
    }).ignore();
  }

  Future<_Health> _snapshot() async {
    final counts = await diagnosticCounts(repository.db);
    final backup = await LocalSettings(repository.db).read('last_backup_at');
    final automatic = showAutomatic
        ? await (widget.backups ?? AutoBackupService(repository.db)).status()
        : null;
    return (
      integrity: await BackupIntegrityGate.status(repository.db),
      auto: automatic,
      tasks: counts.tasks,
      projects: counts.projects,
      pending: counts.pending,
      interrupted: (await repository.interruptedSeries()).length,
      backup: backup,
    );
  }

  bool verifying = false;

  /// «Verifica ora» inside the integrity row; absent on the Web.
  Widget? _verifyAction() => isWebPlatform
      ? null
      : TextButton(
          key: const ValueKey('health-integrity-verify'),
          onPressed: verifying ? null : _verifyIntegrity,
          child: Text(verifying ? 'Verifica…' : 'Verifica ora'),
        );

  /// `PRAGMA quick_check` on request: reads the database, creates no copy.
  Future<void> _verifyIntegrity() async {
    if (verifying) return;
    setState(() => verifying = true);
    final result = await BackupIntegrityGate.verifyNow(
      repository.db,
      check: widget.integrityCheck,
    );
    if (!mounted) return;
    setState(() => verifying = false);
    unawaited(_refresh());
    ScaffoldMessenger.maybeOf(context)?.notice(switch (result) {
      DatabaseIntegrity.ok => 'Database integro.',
      DatabaseIntegrity.failed =>
        'Controllo non superato: esporta un JSON e ripristina una copia.',
      DatabaseIntegrity.skipped =>
        'Controllo non disponibile su questo dispositivo.',
    });
  }

  Future<void> _refresh() async {
    final next = _snapshot();
    // A block body: an arrow would return the Future to setState, which
    // asserts in debug builds.
    setState(() {
      snapshotFuture = next;
    });
    try {
      await next;
    } on Object {
      /* Displayed by FutureBuilder. */
    }
  }

  String _date(DateTime? value) => value == null ? 'Mai' : momentLabel(value);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: snapshotFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(
          child: TextButton(
            onPressed: _refresh,
            child: const Text('Stato non disponibile · Riprova'),
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final data = snapshot.requireData;
      final service = syncService;
      return StreamBuilder<SyncSnapshot>(
        stream: service?.snapshots,
        initialData: service?.latest,
        builder: (context, syncSnapshot) => ListenableBuilder(
          listenable: Listenable.merge([
            service?.realtimeLink,
            service?.resumeCheckMs,
            service?.remoteLatency,
            LastExitMonitor.latest,
          ]),
          builder: (context, _) => _list(context, data, syncSnapshot.data),
        ),
      );
    },
  );

  Widget _list(BuildContext context, _Health data, SyncSnapshot? sync) {
    final rows = _rows(context, data, sync);
    final problems = [
      for (final row in rows)
        if (row.problem) row,
    ];
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        children: [
          if (problems.isEmpty)
            const _HealthRow(
              key: ValueKey('health-all-good'),
              icon: Icons.verified_user_outlined,
              title: 'Tutto a posto',
              value: 'Nessuna azione richiesta',
            ),
          ...problems,
          if (sync?.alignment?.aligned == false)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: OutlinedButton.icon(
                onPressed: sync?.phase == SyncPhase.syncing
                    ? null
                    : syncService?.repairAlignment,
                icon: const Icon(Icons.healing_outlined),
                label: const Text('Riscarica tutto dal server'),
              ),
            ),
          ExpansionTile(
            key: const ValueKey('health-details'),
            title: const Text('Dettagli'),
            children: [
              for (final row in rows)
                if (!row.problem) row,
            ],
          ),
          if (syncService != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: FilledButton.icon(
                key: const ValueKey('health-sync-now'),
                onPressed: syncService?.sync,
                icon: const Icon(Icons.sync),
                label: Text(
                  sync?.phase == SyncPhase.error || data.pending > 0
                      ? 'Riprova sincronizzazione'
                      : 'Sincronizza ora',
                ),
              ),
            ),
          if (widget.onDisconnect != null)
            TextButton(
              key: const ValueKey('health-disconnect'),
              onPressed: () async {
                await widget.onDisconnect!();
                if (context.mounted) await Navigator.of(context).maybePop();
              },
              child: const Text('Scollega questo dispositivo'),
            ),
        ],
      ),
    );
  }

  /// Every line, in order. Only a [_HealthRow.problem] is something to act
  /// on: a slow resume, a closed live channel or a backup never switched on
  /// are facts, and stay among the details.
  List<_HealthRow> _rows(
    BuildContext context,
    _Health data,
    SyncSnapshot? sync,
  ) {
    final auto = data.auto;
    final autoHealthy = auto?.healthy(AppClock.now()) ?? false;
    final resumeMs = syncService?.resumeCheckMs.value;
    final latency = syncService?.remoteLatency.value;
    final exit = LastExitMonitor.latest.value;
    return [
      _HealthRow(
        problem: sync?.phase == SyncPhase.error,
        icon: Icons.sync,
        title: 'Sincronizzazione',
        value: switch (sync?.phase) {
          SyncPhase.current => 'Aggiornata',
          SyncPhase.syncing => 'In corso',
          SyncPhase.error => 'Da controllare',
          SyncPhase.offline => 'Offline',
          _ => 'Locale',
        },
      ),
      if (syncService case final service?)
        _HealthRow(
          good: service.realtimeLink.value == RealtimeLink.connected,
          icon: Icons.bolt_outlined,
          title: 'Aggiornamenti in tempo reale',
          line: SyncLiveLine(service: service),
        ),
      if (resumeMs != null)
        _HealthRow(
          key: const ValueKey('health-resume-check'),
          good: resumeMs < 2000,
          icon: Icons.restart_alt,
          title: 'Ultima riapertura',
          value: 'Dati aggiornati in $resumeMs ms',
        ),
      if (latency != null)
        _HealthRow(
          icon: Icons.timer_outlined,
          title: 'Arrivo ultima modifica da altro dispositivo',
          value: remoteLatencyLabel(latency),
        ),
      _HealthRow(
        problem: sync?.alignment?.aligned == false,
        icon: Icons.compare_arrows,
        title: 'Allineamento con il server',
        value: syncAlignmentLabel(sync?.alignment),
      ),
      if (data.pending > 0)
        _HealthRow(
          problem: sync?.phase != SyncPhase.syncing,
          icon: Icons.outbox_outlined,
          title: 'Modifiche in attesa',
          value: '${data.pending}',
        ),
      if (sync?.retryAt != null)
        _HealthRow(
          good: false,
          icon: Icons.schedule_outlined,
          title: 'Nuovo tentativo',
          value: clockSecondsLabel(sync!.retryAt!.toLocal()),
        ),
      if (sync?.lastFailure != null)
        _HealthRow(
          problem: !(sync!.lastRecovery?.isAfter(sync.lastFailure!) ?? false),
          icon: Icons.troubleshoot_outlined,
          title: 'Ultimo problema sync',
          value: _syncIncidentLabel(sync),
        ),
      if (sync?.lastSuccess != null)
        _HealthRow(
          icon: Icons.cloud_done_outlined,
          title: 'Ultimo sync riuscito',
          value: momentSecondsLabel(sync!.lastSuccess!),
        ),
      _HealthRow(
        icon: Icons.storage_outlined,
        title: 'Dati locali',
        value: data.tasks == 0 && data.projects == 0
            ? 'Nessun elemento'
            : [
                if (data.tasks > 0) '${data.tasks} attività',
                if (data.projects > 0) '${data.projects} progetti',
              ].join(' · '),
      ),
      if (data.interrupted > 0)
        _HealthRow(
          key: const ValueKey('health-interrupted-series'),
          problem: true,
          icon: Icons.repeat,
          title: 'Ricorrenze interrotte',
          value: data.interrupted == 1
              ? '1 senza una prossima data'
              : '${data.interrupted} senza una prossima data',
          action: TextButton(
            onPressed: () async {
              await InterruptedSeriesSheet.show(context, repository);
              if (mounted) await _refresh();
            },
            child: const Text('Rivedi'),
          ),
        ),
      if (BackupIntegrityGate.failing(data.integrity))
        _HealthRow(
          key: const ValueKey('health-integrity-failed'),
          problem: true,
          icon: Icons.report_problem_outlined,
          title: 'Database locale da controllare',
          value:
              'Controllo non superato il '
              '${_date(data.integrity.failedAt)} · nessuna nuova '
              'copia: quelle precedenti restano. Esporta un JSON e '
              'ripristina una copia.',
          action: _verifyAction(),
        )
      else if (data.integrity.okAt != null)
        _HealthRow(
          key: const ValueKey('health-integrity-ok'),
          icon: Icons.fact_check_outlined,
          title: 'Integrità del database',
          value: 'Verificata il ${_date(data.integrity.okAt)}',
          action: _verifyAction(),
        )
      // Never checked yet. The browser's SQLite has no file to walk, so
      // there is nothing to offer there.
      else if (!isWebPlatform)
        _HealthRow(
          key: const ValueKey('health-integrity-never'),
          icon: Icons.fact_check_outlined,
          title: 'Integrità del database',
          value: 'Non ancora verificata',
          action: _verifyAction(),
        ),
      if (migrations case final status?)
        _HealthRow(
          key: const ValueKey('health-server-migrations'),
          problem: !status.ok,
          icon: Icons.dns_outlined,
          title: 'Funzioni del server',
          value: status.label,
        ),
      _HealthRow(
        problem: data.backup == null && !autoHealthy,
        icon: Icons.backup_outlined,
        title: 'Ultimo backup',
        value: data.backup != null
            ? 'Esportazione manuale: ${_date(DateTime.tryParse(data.backup!))}'
            : autoHealthy
            ? 'Copia automatica disponibile'
            : 'Nessuna copia verificata disponibile',
      ),
      if (showAutomatic) ...[
        _HealthRow(
          problem: auto?.configured == true && !autoHealthy,
          good: autoHealthy,
          icon: Icons.enhanced_encryption_outlined,
          title: 'Backup automatico cifrato',
          value: auto?.unavailable == true
              ? 'Stato non disponibile'
              : auto?.configured != true
              ? 'Non attivo'
              : auto!.lastAttemptFailed
              ? 'Ultimo tentativo non riuscito'
              : !auto.available
              ? 'Ultima copia non disponibile · usa Crea ora'
              : 'Copia disponibile',
        ),
        _HealthRow(
          icon: Icons.history,
          title: 'Ultimo controllo dei contenuti',
          value: _date(auto?.checkedAt),
        ),
        _HealthRow(
          icon: Icons.save_outlined,
          title: 'Ultima copia creata',
          value: _date(auto?.createdAt),
        ),
      ],
      if (exit != null)
        _HealthRow(
          key: const ValueKey('health-last-exit'),
          good: !exit.abnormal,
          icon: Icons.power_settings_new,
          title: 'Ultima chiusura dell\'app',
          value: '${exit.label} · ${_date(exit.at)}',
        ),
      _HealthRow(
        icon: Icons.verified_outlined,
        title: 'Versione',
        value: package == null
            ? 'Controllo…'
            : '${package!.version} (${package!.buildNumber})',
      ),
    ];
  }
}

/// Bucket fingerprints count groups of tasks, not single tasks.
@visibleForTesting
String syncAlignmentLabel(SyncAlignment? alignment) {
  if (alignment == null) return 'Non ancora verificato';
  final time = momentLabel(alignment.checkedAt);
  final scope = alignment.contentChecked ? '' : ' · solo versioni';
  final repaired = alignment.repaired ? ' · dopo download completo' : '';
  if (alignment.aligned) return 'Allineato · $time$scope$repaired';
  final n = alignment.divergedBuckets;
  return '${n == 1 ? '1 gruppo diverso' : '$n gruppi diversi'} dal server'
      ' · $time$scope$repaired';
}

String _syncIncidentLabel(SyncSnapshot snapshot) {
  final timestamp = momentSecondsLabel(snapshot.lastFailure!);
  final stage = switch (snapshot.lastFailureStage) {
    SyncStage.overview => 'controllo versioni',
    SyncStage.projects => 'progetti',
    SyncStage.taskUpload => 'invio attività',
    SyncStage.receipt => 'ricevuta outbox',
    SyncStage.taskPull => 'download attività',
    SyncStage.taskMerge => 'confronto locale',
    SyncStage.purgePull => 'registro eliminazioni',
    _ => 'avvio',
  };
  final recovered =
      snapshot.lastRecovery != null &&
      snapshot.lastRecovery!.isAfter(snapshot.lastFailure!);
  return '$timestamp · $stage · ${snapshot.lastError ?? 'errore'}'
      '${recovered ? ' · recuperato' : ''}';
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({
    required this.icon,
    required this.title,
    this.value = '',
    this.line,
    this.problem = false,
    this.good = true,
    this.action,
    super.key,
  });

  /// Something for the user to act on: listed first, outside the details.
  final bool problem;

  /// False for a fact worth knowing that asks for nothing.
  final bool good;

  /// Shown before the status icon.
  final Widget? action;
  final IconData icon;
  final String title;
  final String value;

  /// Replaces [value] when the text changes on its own.
  final Widget? line;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: line ?? Text(value),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?action,
          Icon(
            problem || !good ? Icons.error_outline : Icons.check_circle,
            color: problem
                ? colors.error
                : good
                ? Colors.green
                : colors.outline,
          ),
        ],
      ),
    );
  }
}
