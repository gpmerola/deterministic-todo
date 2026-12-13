import 'dart:async';

import 'package:flutter/material.dart';

import '../data/sync/sync_service.dart';
import '../domain/clock.dart';
import '../domain/task.dart';
import 'display_dates.dart';

/// How the gesture's task sync ended, for the message shown afterwards.
enum PullSyncOutcome { synced, background, failed, signedOut }

final class PullSyncResult {
  const PullSyncResult(this.outcome, [this.snapshot]);
  final PullSyncOutcome outcome;

  /// The failed snapshot, for the reason; null otherwise.
  final SyncSnapshot? snapshot;
}

/// Pull to refresh: one full task check with a fresh remote read. Without
/// an account it does nothing but says so. The gesture's spinner waits at
/// most [limit]; the check itself carries on in background and SQLite stays
/// the source of what the list shows, so nothing waits for the network.
Future<PullSyncResult> pullToSync(
  SyncService? service, {
  Duration limit = const Duration(seconds: 8),
}) async {
  if (service == null || service.client.auth.currentUser == null) {
    return const PullSyncResult(PullSyncOutcome.signedOut);
  }
  try {
    await service.sync(freshSnapshot: true).timeout(limit);
  } on TimeoutException {
    return const PullSyncResult(PullSyncOutcome.background);
  } on Object {
    return PullSyncResult(PullSyncOutcome.failed, service.latest);
  }
  final latest = service.latest;
  return switch (latest.phase) {
    SyncPhase.current => const PullSyncResult(PullSyncOutcome.synced),
    SyncPhase.syncing => const PullSyncResult(PullSyncOutcome.background),
    SyncPhase.disabled => const PullSyncResult(PullSyncOutcome.signedOut),
    SyncPhase.error ||
    SyncPhase.offline => PullSyncResult(PullSyncOutcome.failed, latest),
  };
}

/// The short message after the gesture; [reason] turns a failed snapshot
/// into plain Italian (the sync status wording).
String pullSyncMessage(
  PullSyncResult result, {
  String Function(SyncSnapshot snapshot)? reason,
}) {
  switch (result.outcome) {
    case PullSyncOutcome.synced:
      return 'Sincronizzato';
    case PullSyncOutcome.background:
      return 'Sync in corso in background';
    case PullSyncOutcome.signedOut:
      return 'Nessun account collegato';
    case PullSyncOutcome.failed:
      final snapshot = result.snapshot;
      final detail = snapshot == null
          ? 'errore'
          : snapshot.phase == SyncPhase.offline
          ? 'nessuna connessione'
          : reason?.call(snapshot) ?? snapshot.error ?? 'errore';
      final short = detail.isEmpty
          ? 'errore'
          : detail[0].toLowerCase() + detail.substring(1);
      return 'Sync non riuscita: $short';
  }
}

/// «aggiornato X fa» with coarse steps, so a modest refresh stays truthful.
String syncAgeLabel(DateTime? at, DateTime now) {
  if (at == null) return 'mai aggiornato';
  final age = now.difference(at);
  if (age.inSeconds < 10) return 'aggiornato adesso';
  if (age.inSeconds < 60) return 'aggiornato ${age.inSeconds} s fa';
  if (age.inMinutes < 60) return 'aggiornato ${age.inMinutes} min fa';
  final local = at.toLocal();
  final today = now.toLocal();
  final sameDay =
      local.year == today.year &&
      local.month == today.month &&
      local.day == today.day;
  return sameDay
      ? 'aggiornato alle ${clockLabel(local)}'
      : 'aggiornato il ${momentLabel(local, today: CivilDate.fromDateTime(today))}';
}

String realtimeLinkLabel(RealtimeLink link) => switch (link) {
  RealtimeLink.connected => 'Live',
  RealtimeLink.connecting => 'Live in collegamento…',
  RealtimeLink.disconnected => 'Live non collegato',
};

/// Live delay first; changes sent while the app was closed are described
/// by how soon they appeared after reopening, never as a sync delay.
String remoteLatencyLabel(RemoteChangeLatency latency) {
  final time = clockSecondsLabel(latency.measuredAt.toLocal());
  final reopen = latency.reopenCount == 0
      ? null
      : latency.reopenCount == 1
      ? 'trovata alla riapertura, comparsa ${latency.reopenMedianMs} ms dopo'
      : '${latency.reopenCount} trovate alla riapertura, comparse '
            '${latency.reopenMedianMs} ms dopo';
  if (latency.count == 0) {
    return '${reopen![0].toUpperCase()}${reopen.substring(1)} · $time';
  }
  final via = latency.path == RemoteChangePath.realtime
      ? 'Realtime'
      : 'controllo completo';
  final many = latency.count > 1
      ? ' · max ${latency.maxMs} ms su ${latency.count}'
      : '';
  return "Con l'app aperta: ${latency.medianMs} ms$many · via $via"
      '${reopen == null ? '' : ' · altre $reopen'} · $time';
}

/// Next refresh of the relative age: every 10 s in the first minute, then
/// every 30 s. Only while the widget is mounted (the view is open).
Duration syncAgeRefresh(DateTime? at, DateTime now) =>
    at != null && now.difference(at) < const Duration(minutes: 1)
    ? const Duration(seconds: 10)
    : const Duration(seconds: 30);

/// «Live · aggiornato 12 s fa». Rebuilds on channel and sync events; the
/// relative age is refreshed by a single one-shot timer while mounted.
class SyncLiveLine extends StatefulWidget {
  const SyncLiveLine({required this.service, this.style, super.key});

  final SyncService service;
  final TextStyle? style;

  @override
  State<SyncLiveLine> createState() => _SyncLiveLineState();
}

class _SyncLiveLineState extends State<SyncLiveLine> {
  StreamSubscription<SyncSnapshot>? _snapshots;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _snapshots = widget.service.snapshots.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _snapshots?.cancel();
    super.dispose();
  }

  void _schedule(DateTime? at) {
    _tick?.cancel();
    _tick = Timer(syncAgeRefresh(at, AppClock.now()), () {
      // A covered route keeps its widgets mounted: skip the rebuild there.
      if (!mounted) return;
      if (TickerMode.getValuesNotifier(context).value.enabled) {
        setState(() {});
      }
      _schedule(widget.service.latest.lastSuccess);
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<RealtimeLink>(
    valueListenable: widget.service.realtimeLink,
    builder: (context, link, _) {
      final at = widget.service.latest.lastSuccess;
      _schedule(at);
      return Text(
        '${realtimeLinkLabel(link)} · ${syncAgeLabel(at, AppClock.now())}',
        key: const ValueKey('sync-live-line'),
        style: widget.style,
      );
    },
  );
}
