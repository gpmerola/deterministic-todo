import 'dart:async';

import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';

import '../data/sync/sync_account.dart';
import '../data/sync/sync_service.dart';
import '../data/task_repository.dart';
import 'display_dates.dart';
import 'sync_issues_view.dart';

/// A transient failure with an automatic retry already scheduled is not
/// alarming yet. Repeated failures, conflicts and rejections stay red.
/// Retries a second apart belong to the fast recovery window after a resume
/// or network change and stay calm however many there are.
bool isBriefSyncRetry(SyncSnapshot snapshot) {
  final retryAt = snapshot.retryAt;
  final failedAt = snapshot.lastFailure;
  return snapshot.phase == SyncPhase.error &&
      retryAt != null &&
      (snapshot.consecutiveFailures <= 3 ||
          (failedAt != null &&
              retryAt.difference(failedAt) <= const Duration(seconds: 1)));
}

/// Plain Italian for a failed sync. Network failures say what happens next;
/// the technical class stays in the debug provider and diagnostics.
String syncErrorText(SyncSnapshot snapshot) {
  final retryAt = snapshot.retryAt;
  final retry = retryAt == null ? null : clockSecondsLabel(retryAt.toLocal());
  return switch (snapshot.errorClass) {
    'dns' =>
      'La rete non trova il server: controlla VPN o Wi-Fi'
          '${retry == null ? '' : ' · riprovo alle $retry'}',
    'network' || 'timeout' || 'auth_transport' =>
      retry == null
          ? 'Nessuna connessione, riprovo appena torna la rete'
          : 'Nessuna connessione · riprovo alle $retry',
    _ =>
      snapshot.error == null
          ? 'Errore di sincronizzazione'
          : 'Errore · ${snapshot.error}',
  };
}

class SyncStatusAction extends StatefulWidget {
  const SyncStatusAction({
    required this.service,
    required this.repository,
    super.key,
  });

  final TaskRepository repository;

  final SyncService service;

  @override
  State<SyncStatusAction> createState() => _SyncStatusActionState();
}

class _SyncStatusActionState extends State<SyncStatusAction> {
  StreamSubscription<SyncSnapshot>? subscription;
  StreamSubscription<List<QueryRow>>? pendingSubscription;
  int? localPending;

  late SyncSnapshot snapshot;

  @override
  void initState() {
    super.initState();
    snapshot = widget.service.latest;
    subscription = widget.service.snapshots.listen(_onSnapshot);
    pendingSubscription = widget.repository.db
        .customSelect(
          'SELECT COUNT(*) AS pending FROM outbox_entries',
          readsFrom: {widget.repository.db.outboxEntries},
        )
        .watch()
        .listen((rows) {
          if (mounted) {
            setState(() => localPending = rows.single.read<int>('pending'));
          }
        });
  }

  void _onSnapshot(SyncSnapshot next) {
    if (mounted) setState(() => snapshot = next);
  }

  @override
  void dispose() {
    subscription?.cancel();
    pendingSubscription?.cancel();
    super.dispose();
  }

  void _openIssues() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SyncIssuesView(
        repository: widget.repository,
        service: widget.service,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final pending = localPending ?? snapshot.pending;
    final retryAt = snapshot.retryAt;
    if (isBriefSyncRetry(snapshot) && retryAt != null) {
      return IconButton(
        tooltip:
            'Salvato sul dispositivo · nuovo tentativo alle '
            '${clockSecondsLabel(retryAt.toLocal())}',
        onPressed: _openIssues,
        icon: const Icon(Icons.cloud_queue_outlined, size: 20),
      );
    }
    if (snapshot.phase == SyncPhase.error ||
        snapshot.phase == SyncPhase.offline) {
      return IconButton(
        tooltip: snapshot.phase == SyncPhase.offline
            ? 'Offline'
            : syncErrorText(snapshot),
        onPressed: _openIssues,
        icon: Icon(
          snapshot.phase == SyncPhase.offline
              ? Icons.cloud_off_outlined
              : Icons.sync_problem_outlined,
          // Offline is expected: changes stay on the device and leave
          // later. Only a real failure is red (build 380).
          color: snapshot.phase == SyncPhase.offline
              ? null
              : Theme.of(context).colorScheme.error,
        ),
      );
    }
    if (pending == 0) return const SizedBox.shrink();
    return IconButton(
      tooltip: '$pending modifiche da sincronizzare',
      onPressed: _openIssues,
      icon: const Icon(Icons.cloud_upload_outlined, size: 20),
    );
  }
}

class SyncAccountCard extends StatefulWidget {
  const SyncAccountCard({
    this.client,
    this.syncService,
    this.onDetails,
    super.key,
  });

  final SyncAccount? client;
  final SyncService? syncService;

  /// Opens the details (Salute dati) where "sync now" and "disconnect"
  /// live since build 346.
  final VoidCallback? onDetails;

  @override
  State<SyncAccountCard> createState() => _SyncAccountCardState();
}

class _SyncAccountCardState extends State<SyncAccountCard> {
  final email = TextEditingController();
  final password = TextEditingController();
  StreamSubscription<void>? authSubscription;
  bool busy = false;
  String? message;

  @override
  void initState() {
    super.initState();
    authSubscription = widget.client?.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    authSubscription?.cancel();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final client = widget.client;
    if (client == null || busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await client.connect(email: email.text.trim(), password: password.text);
      await widget.syncService?.sync();
      message = 'Collegamento permanente attivo.';
      password.clear();
    } on FormatException catch (error) {
      message = error.message;
    } on Object {
      message = 'Collegamento non riuscito. Controlla la connessione.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = widget.client;
    if (client == null) {
      return const ListTile(
        leading: Icon(Icons.cloud_off_outlined),
        title: Text('Sincronizzazione non configurata'),
      );
    }

    if (client.connected) {
      final service = widget.syncService;
      return StreamBuilder<SyncSnapshot>(
        stream: service?.snapshots,
        initialData: service?.latest,
        builder: (context, snapshot) {
          final sync = snapshot.data;
          final normal =
              (sync == null ||
                  sync.phase == SyncPhase.current ||
                  sync.phase == SyncPhase.syncing ||
                  sync.phase == SyncPhase.disabled) &&
              (sync?.pending ?? 0) == 0;
          return ListTile(
            leading: Icon(
              normal
                  ? Icons.person_outline
                  : sync != null && isBriefSyncRetry(sync)
                  ? Icons.cloud_queue_outlined
                  : sync?.phase == SyncPhase.error
                  ? Icons.sync_problem_outlined
                  : sync?.phase == SyncPhase.offline
                  ? Icons.cloud_off_outlined
                  : Icons.cloud_upload_outlined,
            ),
            // One line since build 346; live state and actions are in
            // Salute dati.
            title: Text(
              normal ? 'Account e sincronizzazione' : _syncLabel(sync),
            ),
            trailing: widget.onDetails == null
                ? null
                : const Icon(Icons.chevron_right),
            onTap: widget.onDetails,
          );
        },
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Collega i dispositivi una sola volta',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),

            const SizedBox(height: 12),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            if (message != null) ...[const SizedBox(height: 8), Text(message!)],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                FilledButton(
                  onPressed: busy ? null : _connect,
                  child: Text(busy ? 'Collego…' : 'Collega'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _syncLabel(SyncSnapshot? snapshot) => switch (snapshot?.phase) {
    SyncPhase.syncing =>
      snapshot!.pending > 0
          ? 'Sincronizzazione · ${snapshot.pending} da inviare…'
          : 'Sincronizzazione…',
    SyncPhase.error when isBriefSyncRetry(snapshot!) =>
      'Salvato sul dispositivo · nuovo tentativo alle '
          '${clockSecondsLabel(snapshot.retryAt!.toLocal())}',
    SyncPhase.current when snapshot!.pending > 0 =>
      'Salvato sul dispositivo · ${snapshot.pending} da sincronizzare',
    SyncPhase.current => 'Sincronizzato',
    SyncPhase.error => syncErrorText(snapshot!),
    SyncPhase.offline => 'Offline',
    SyncPhase.disabled || null => 'Collegato',
  };
}
