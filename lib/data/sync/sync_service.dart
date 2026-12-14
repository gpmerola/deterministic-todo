import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/clock.dart';
import '../../domain/task.dart' show LogicalVersion;
import '../../services/diagnostic_log_service.dart';
import '../local/database.dart';
import 'preference_sync.dart';
import 'realtime_versions.dart';
import 'remote_batch_merge.dart';
import 'remote_latency.dart';
import 'sync_connection.dart';
import 'sync_machine.dart';
import 'sync_policy.dart';
import 'sync_pull.dart';
import 'sync_request_scope.dart';
import 'sync_status.dart';
import 'sync_upload.dart';
import 'synced_settings.dart';

export 'realtime_versions.dart';
export 'remote_latency.dart';
export 'sync_connection.dart' show RealtimeLink;
export 'sync_machine.dart';
export 'sync_policy.dart';
export 'sync_status.dart';

class SyncService {
  SyncService(this.db, this.client) {
    preferences = PreferenceSync(
      db,
      client,
      SyncedSettings.forDatabase(db),
      deviceId: _deviceId,
    );
    preferences.settings.onLocalChange = () {
      if (!_disposed && !_paused) preferences.schedule();
    };
  }

  /// Shared preferences (hidden events, filters, amber edges, evening
  /// routine) synced alongside the tasks since build 352.
  late final PreferenceSync preferences;

  /// The next successful full check also reads the preferences.
  bool _preferencesDue = true;

  /// Latest preference change according to this cycle's overview (build
  /// 366); null when unknown.
  ({DateTime? at})? _overviewPreferences;
  static const periodicInterval = Duration(minutes: 10);
  static const eventDebounce = Duration(milliseconds: 120);

  /// Diverged task buckets downloaded in parallel during a full check.
  static const bucketFetchConcurrency = SyncPull.bucketFetchConcurrency;

  /// A visible client that regains focus (a Web tab, Android after the
  /// notification shade) relies on Realtime. A socket that died silently
  /// would leave it stale until [periodicInterval]; a focus at least this
  /// long after the last successful check runs one. An unchanged server
  /// answers it with a single fingerprint request.
  @visibleForTesting
  Duration firstCheckTimeout = const Duration(seconds: 8);

  @visibleForTesting
  Duration focusRefreshAfter = const Duration(seconds: 30);

  /// After a return from pause, a network change or [start], transient
  /// failures retry every [fastRetryDelay] for this long instead of climbing
  /// the backoff: the radio or VPN is usually back within seconds, and the
  /// other device's edit should then appear at once. Outside the window the
  /// ordinary [syncRetryDelay] steps apply.
  @visibleForTesting
  Duration fastRecoveryWindow = const Duration(seconds: 20);

  @visibleForTesting
  Duration fastRetryDelay = const Duration(seconds: 1);

  /// Wall clock for the recovery window and latency samples.
  @visibleForTesting
  DateTime Function() clock = () => AppClock.nowUtc();

  /// Every decision about when to check, retry, pause and resume: phases
  /// and transitions without network or timers. This class executes them.
  late final _machine = SyncMachine(
    now: () => clock(),
    fastRecoveryWindow: () => fastRecoveryWindow,
    fastRetryDelay: () => fastRetryDelay,
  );

  @visibleForTesting
  SyncMachinePhase get machinePhase => _machine.phase;

  bool get _disposed => _machine.disposed;
  bool get _paused => _machine.paused;

  /// Last return to the foreground ([start] or [resume] after a pause).
  /// Remote rows sent before it are measured as catch-up, not as delay.
  DateTime? _openedAt;

  @visibleForTesting
  bool get inFastRecovery => _machine.inFastRecovery;

  final _remoteLatency = ValueNotifier<RemoteChangeLatency?>(null);

  /// Last measured delay of remote task changes with at least one sample.
  ValueListenable<RemoteChangeLatency?> get remoteLatency => _remoteLatency;

  final _resumeCheckMs = ValueNotifier<int?>(null);

  /// Milliseconds from the last return to the foreground to its first
  /// finished full check, i.e. remote changes on screen (build 344).
  ValueListenable<int?> get resumeCheckMs => _resumeCheckMs;

  /// Realtime channel state («Live»); changes only on channel events.
  ValueListenable<RealtimeLink> get realtimeLink => _connection.link;

  String? _localDeviceId;

  Future<String?> _deviceId() async => _localDeviceId ??= (await (db.select(
    db.appSettings,
  )..where((row) => row.key.equals('device_id'))).getSingleOrNull())?.value;

  void _reportLatency(RemoteLatencySamples samples, RemoteChangePath path) {
    final latency = samples.summary(path, clock());
    if (latency == null || _disposed) return;
    logRemoteLatency(latency);
    if (latency.count > 0 || latency.reopenCount > 0) {
      _remoteLatency.value = latency;
    }
  }

  /// Keeps `id=in.(...)` URLs well below common proxy limits.
  static const idBatchSize = syncIdBatchSize;
  static const receiptBatchSize = SyncUpload.receiptBatchSize;
  final AppDatabase db;
  final SupabaseClient client;
  final _state = StreamController<SyncSnapshot>.broadcast();
  final _remoteTaskChanges = StreamController<Set<String>>.broadcast();
  StreamSubscription<Set<String>>? _outbox;
  Timer? _timer;
  Timer? _outboxTimer;
  Timer? _realtimeTimer;
  Timer? _retryTimer;
  Future<void>? _realtimeRemoval;
  Future<void>? _inFlight;
  Future<void>? _disposing;
  final _scopes = <SyncRequestScope>{};
  final _operations = <Future<void>>{};
  static final _scopeKey = Object();
  SyncPull get _pull => SyncPull(db, client, _requests);
  SyncRequestScope get _requests => Zone.current[_scopeKey] as SyncRequestScope;

  Future<void> _runScoped(
    Future<void> Function() body, {
    bool cancelIsSuccess = true,
  }) {
    if (_disposed) {
      return cancelIsSuccess
          ? Future.value()
          : Future.error(const SyncCancelled());
    }
    final scope = SyncRequestScope(client);
    _scopes.add(scope);
    late final Future<void> operation;
    operation =
        runZoned(() async {
          try {
            await body();
            scope.check();
          } on Object {
            if (scope.isActive) rethrow;
            if (!cancelIsSuccess) throw const SyncCancelled();
          } finally {
            _scopes.remove(scope);
          }
        }, zoneValues: {_scopeKey: scope}).whenComplete(() {
          _operations.remove(operation);
        });
    _operations.add(operation);
    return operation;
  }

  void _cancelRequests() {
    for (final scope in _scopes) {
      scope.cancel();
    }
  }

  SyncAlignment? _alignment;
  int _syncCycle = 0;
  DateTime? _lastFailureAt;
  String? _lastError;
  SyncStage? _lastFailureStage;
  DateTime? _lastRecoveryAt;
  Set<String> _observedOutboxOperations = const {};
  final Map<String, Set<String>> _pendingRealtimeIds = {
    'tasks': <String>{},
    'projects': <String>{},
    'project_sections': <String>{},
  };

  /// Highest version announced per queued ID; null when an event had none
  /// (for example a delete), which always requires a fetch.
  final Map<String, Map<String, LogicalVersion?>> _announcedVersions = {
    'tasks': {},
    'projects': {},
    'project_sections': {},
  };
  SyncSnapshot _latest = const SyncSnapshot(SyncPhase.disabled);
  String? _authenticatedUserId;

  static bool shouldSyncForAuthChange(String? previous, String? next) =>
      next != null && previous != next;

  @visibleForTesting
  bool get isPaused => _paused;

  /// Local edits not yet acknowledged by the server, read synchronously
  /// (the Web page-close guard cannot wait).
  bool get hasUnsentWork => _observedOutboxOperations.isNotEmpty;

  Stream<SyncSnapshot> get snapshots => _state.stream;
  Stream<Set<String>> get remoteTaskChanges => _remoteTaskChanges.stream;
  SyncSnapshot get latest => _latest;

  void _emit(SyncSnapshot snapshot) {
    if (_disposed) return;
    // Every phase carries the last measured alignment; only a sync updates it.
    if (snapshot.alignment == null && _alignment != null) {
      snapshot = SyncSnapshot(
        snapshot.phase,
        pending: snapshot.pending,
        lastSuccess: snapshot.lastSuccess,
        error: snapshot.error,
        stage: snapshot.stage,
        lastFailure: snapshot.lastFailure,
        lastError: snapshot.lastError,
        lastFailureStage: snapshot.lastFailureStage,
        lastRecovery: snapshot.lastRecovery,
        retryAt: snapshot.retryAt,
        consecutiveFailures: snapshot.consecutiveFailures,
        alignment: _alignment,
        errorClass: snapshot.errorClass,
      );
    }
    _latest = snapshot;
    _state.add(snapshot);
  }

  late final _connection = SyncConnection(
    client,
    isActive: () => !_disposed && !_paused,
    onAuth: _onAuth,
    onOffline: () {
      _retryTimer?.cancel();
      _retryTimer = null;
      _machine.retryCancelled();
      _emit(
        SyncSnapshot(
          SyncPhase.offline,
          pending: _latest.pending,
          lastSuccess: _latest.lastSuccess,
        ),
      );
    },
    onOnline: _onNetworkChanged,
    onSubscribed: () => unawaited(sync(freshSnapshot: true)),
    onRecord: _queueRealtimeChange,
    retryDelay: () =>
        inFastRecovery ? fastRetryDelay : const Duration(seconds: 2),
  );

  /// A network that comes back or changes (Wi-Fi, mobile, VPN) gets a full
  /// check now instead of waiting for the backoff, and the following
  /// retries restart from the shortest step. Realtime is re-joined if lost.
  void _onNetworkChanged() {
    if (!_machine.networkChanged(signedIn: client.auth.currentUser != null)) {
      return;
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    unawaited(_subscribeRealtime());
    unawaited(sync());
  }

  @visibleForTesting
  void networkChangedForTesting() => _onNetworkChanged();

  void _onAuth(AuthState state) {
    if (_disposed) return;
    final nextUserId = state.session?.user.id;
    if (nextUserId != _authenticatedUserId) {
      _cancelRequests();
      for (final ids in _pendingRealtimeIds.values) {
        ids.clear();
      }
      for (final versions in _announcedVersions.values) {
        versions.clear();
      }
      unawaited(_removeRealtime());
    }
    final shouldSync = shouldSyncForAuthChange(
      _authenticatedUserId,
      nextUserId,
    );
    _authenticatedUserId = nextUserId;
    if (nextUserId != null) {
      unawaited(_subscribeRealtime());
      if (shouldSync) unawaited(sync());
    } else {
      unawaited(_removeRealtime());
      _emit(const SyncSnapshot(SyncPhase.disabled));
    }
  }

  void start() {
    final outcome = _machine.start();
    if (outcome == SyncStartOutcome.ignored) return;
    _authenticatedUserId = client.auth.currentUser?.id;
    _connection.start();
    _outbox = db.watchOutboxOperationIds().listen((operations) {
      final hasNewWork = outboxOperationsChanged(
        _observedOutboxOperations,
        operations,
      );
      _observedOutboxOperations = operations;
      if (operations.isNotEmpty && hasNewWork) _scheduleOutboxSync();
    });
    // Started in background: [resume] performs the first check and timer.
    if (outcome == SyncStartOutcome.background) return;
    _openedAt = clock();
    if (client.auth.currentUser != null) {
      unawaited(_subscribeRealtime());
      unawaited(sync());
    }
    _startTimer();
  }

  void pause() {
    // A debounced edit, or one queued behind the active cycle, is sent now
    // instead of waiting for the next foreground: the other device sees it.
    // Edits left by a transient failure (retry scheduled) get one more try
    // too; rejected or conflicting entries wait for the user.
    final outcome = _machine.pause(
      outboxDebouncePending: _outboxTimer?.isActive == true,
      hasUnsentWork: _observedOutboxOperations.isNotEmpty,
      signedIn: client.auth.currentUser != null,
    );
    if (outcome == SyncPauseOutcome.ignored) return;
    _timer?.cancel();
    _timer = null;
    _outboxTimer?.cancel();
    _outboxTimer = null;
    _realtimeTimer?.cancel();
    _realtimeTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    unawaited(_suspendRealtime());
    unawaited(preferences.unsubscribe());
    if (outcome == SyncPauseOutcome.flushUploads) {
      unawaited(sync(pullAll: false));
    } else if (outcome == SyncPauseOutcome.cancelReadOnlyCycle) {
      // A read-only check started by a brief foreground (for example the
      // unlock screen showing this app for a second) would otherwise run on
      // in background and fail when Android restricts the process. Resume
      // performs a new full check; uploads in flight are never cancelled.
      _cancelRequests();
    }
  }

  /// Undoes [pause]. A transient interruption that never paused (for
  /// example a system dialog) keeps Realtime and only runs a check when the
  /// last success is older than [focusRefreshAfter].
  void resume() {
    final outcome = _machine.resume();
    if (outcome == SyncResumeOutcome.ignored) return;
    if (outcome == SyncResumeOutcome.wasActive) {
      _refreshIfStale();
      return;
    }
    _preferencesDue = true;
    _openedAt = clock();
    _startTimer();
    unawaited(_restoreRealtimeAndSync());
  }

  DateTime? _lastFocusRefresh;

  /// Return to the foreground waiting for its first successful full check.
  DateTime? _resumeCheckFrom;
  int? _resumeFirstMs;

  void _refreshIfStale() {
    if (!_machine.idleForFocusCheck || client.auth.currentUser == null) {
      return;
    }
    final now = AppClock.nowUtc();
    bool recent(DateTime? at) =>
        at != null && now.difference(at) < focusRefreshAfter;
    // A failing server is not asked again at every focus either.
    if (recent(_latest.lastSuccess) || recent(_lastFocusRefresh)) return;
    _lastFocusRefresh = now;
    unawaited(sync());
  }

  Future<void> _suspendRealtime() {
    final active = _realtimeRemoval;
    if (active != null) return active;
    late final Future<void> operation;
    operation = _removeRealtime().catchError((Object _) {}).whenComplete(() {
      if (identical(_realtimeRemoval, operation)) _realtimeRemoval = null;
    });
    _realtimeRemoval = operation;
    return operation;
  }

  /// The server check starts at once (build 343): it does not need the live
  /// channel, while the old channel's removal can hang on a socket Android
  /// froze in background. The check that the new subscription runs covers
  /// any change made between this read and the channel going live.
  Future<void> _restoreRealtimeAndSync() async {
    if (_disposed || _paused || client.auth.currentUser == null) return;
    final resumedAt = clock();
    _resumeCheckFrom = resumedAt;
    _resumeFirstMs = null;
    final check = sync().whenComplete(() {
      if (_disposed) return;
      unawaited(
        DiagnosticLogService.instance.event(
          'resume_check',
          fields: {
            'first_ms': ?_resumeFirstMs,
            'total_ms': clock().difference(resumedAt).inMilliseconds,
            'realtime': _connection.link.value.name,
          },
        ),
      );
    });
    await _realtimeRemoval;
    if (_disposed || _paused || client.auth.currentUser == null) return;
    await _subscribeRealtime();
    await check;
  }

  void _startTimer() {
    if (_disposed || _timer?.isActive == true) return;
    _timer = Timer.periodic(periodicInterval, (_) => unawaited(sync()));
  }

  void _scheduleOutboxSync() {
    if (_disposed || _paused || client.auth.currentUser == null) return;
    _outboxTimer?.cancel();
    _outboxTimer = Timer(eventDebounce, () => unawaited(sync(pullAll: false)));
  }

  Future<void> _subscribeRealtime() => _connection.subscribe();

  void _queueRealtimeChange(String table, PostgresChangePayload payload) =>
      _queueRealtimeRecord(table, payload.newRecord, payload.oldRecord);

  void _queueRealtimeRecord(
    String table,
    Map<String, dynamic> newRecord,
    Map<String, dynamic> oldRecord,
  ) {
    if (_disposed || _paused) return;
    final id = (newRecord['id'] ?? oldRecord['id']) as String?;
    if (id == null) return;
    _pendingRealtimeIds[table]!.add(id);
    final versions = _announcedVersions[table]!;
    final next = announcedVersion(newRecord);
    final previous = versions[id];
    if (!versions.containsKey(id)) {
      versions[id] = next;
    } else if (previous != null &&
        (next == null || next.compareTo(previous) > 0)) {
      versions[id] = next;
    }
    _realtimeTimer?.cancel();
    _realtimeTimer = Timer(
      eventDebounce,
      () => unawaited(_pullQueuedRealtimeChanges()),
    );
  }

  /// Delivers synthetic Realtime notifications without a live channel.
  /// [records] are the announced new rows; bare [ids] announce no version.
  @visibleForTesting
  Future<void> pullRealtimeChangesForTesting(
    String table,
    Iterable<String> ids, {
    Iterable<Map<String, dynamic>> records = const [],
  }) {
    for (final id in ids) {
      _queueRealtimeRecord(table, {'id': id}, const {});
    }
    for (final record in records) {
      _queueRealtimeRecord(table, record, const {});
    }
    _realtimeTimer?.cancel();
    return _pullQueuedRealtimeChanges();
  }

  Future<void> _pullQueuedRealtimeChanges() =>
      _runScoped(_pullQueuedRealtimeChangesScoped);

  Future<void> _pullQueuedRealtimeChangesScoped() async {
    if (_disposed || _paused || client.auth.currentUser == null) return;
    final queued = {
      for (final entry in _pendingRealtimeIds.entries)
        entry.key: entry.value.toSet(),
    };
    final announced = {
      for (final entry in _announcedVersions.entries)
        entry.key: Map<String, LogicalVersion?>.from(entry.value),
    };
    for (final ids in _pendingRealtimeIds.values) {
      ids.clear();
    }
    for (final versions in _announcedVersions.values) {
      versions.clear();
    }
    try {
      for (final table in queued.keys) {
        queued[table] = await realtimeIdsToFetch(
          db,
          table,
          queued[table]!,
          announced[table]!,
        );
      }
      final changedTasks = <String>{};
      final taskIds = queued['tasks']!.toList();
      final latency = RemoteLatencySamples(
        taskIds.isEmpty ? null : await _deviceId(),
        openedAt: _openedAt,
      );
      for (var start = 0; start < taskIds.length; start += idBatchSize) {
        final remoteRows = await _requests.send(
          client
              .from('tasks')
              .select()
              .inFilter('id', taskIds.skip(start).take(idBatchSize).toList()),
        );
        final arrivedAt = clock();
        final newer = <Map<String, dynamic>>[];
        changedTasks.addAll(
          await mergeRemoteBatch(
            db,
            'tasks',
            remoteRows,
            _requests,
            newer: newer,
          ),
        );
        latency.add(newer, arrivedAt);
      }
      _reportLatency(latency, RemoteChangePath.realtime);
      if (!_disposed && changedTasks.isNotEmpty) {
        _remoteTaskChanges.add(changedTasks);
      }
      if (queued['projects']!.isNotEmpty ||
          queued['project_sections']!.isNotEmpty) {
        await _pull.projects(
          projectIds: queued['projects']!,
          sectionIds: queued['project_sections']!,
        );
      }
    } on Object {
      // Gli ID sono già stati tolti dalla coda: senza un controllo completo
      // l'evento resterebbe perso fino al timer periodico. Il controllo a
      // impronte recupera anche righe mai notificate; errori di rete seguono
      // il backoff ordinario.
      if (_requests.isActive && !_disposed && !_paused) unawaited(sync());
    }
  }

  Future<void> _removeRealtime() => _connection.disconnect();

  /// [freshSnapshot] requires a remote read that starts after this call. A
  /// full check whose remote snapshot is already under way cannot satisfy it.
  Future<void> sync({bool pullAll = true, bool freshSnapshot = false}) {
    switch (_machine.request(pullAll: pullAll, freshSnapshot: freshSnapshot)) {
      case SyncRequestOutcome.ignored:
        return Future.value();
      case SyncRequestOutcome.joined:
        return _inFlight!;
      case SyncRequestOutcome.begun:
        final operation = _syncUntilQuiet();
        _inFlight = operation;
        return operation.whenComplete(() {
          _inFlight = null;
          _machine.runReleased();
        });
    }
  }

  /// Explicit user repair: the next full check ignores bucket fingerprints
  /// and rewrites every remote row with an equal or newer version. Pending
  /// local changes still win; nothing is deleted or uploaded implicitly.
  Future<void> repairAlignment() async {
    if (_disposed) return;
    await (db.delete(
      db.appSettings,
    )..where((r) => r.key.equals(remoteNullRepairKey))).go();
    await sync(freshSnapshot: true);
  }

  Future<void> purgeRemoteTrash() =>
      _runScoped(_purgeRemoteTrashScoped, cancelIsSuccess: false);

  Future<void> _purgeRemoteTrashScoped() async {
    await sync();
    if (_latest.phase != SyncPhase.current ||
        (await db.select(db.outboxEntries).get()).isNotEmpty) {
      throw const SyncWriteVerificationException();
    }
    await _requests.send(client.rpc('purge_trash_v2'));
    await _pull.purges();
  }

  Future<void> _syncUntilQuiet() async {
    try {
      do {
        final pullAll = _machine.beginCycle();
        await _runScoped(() => _syncOnce(pullAll: pullAll));
      } while (_machine.cycleEnded());
    } finally {
      _machine.runSettled();
    }
  }

  void _reportProgress(
    int cycle,
    SyncStage stage,
    int pending, {
    int remoteRows = 0,
  }) {
    _requests.check();
    _emit(
      SyncSnapshot(
        SyncPhase.syncing,
        pending: pending,
        stage: stage,
        lastSuccess: _latest.lastSuccess,
      ),
    );
    unawaited(
      DiagnosticLogService.instance.event(
        'sync_progress',
        fields: {
          'cycle_id': cycle,
          'sync_stage': stage.name,
          'pending': pending,
          'remote_rows': remoteRows,
          ..._requests.pullDiagnostics,
        },
      ),
    );
  }

  Future<void> _syncOnce({required bool pullAll}) async {
    if (client.auth.currentUser == null) {
      _emit(const SyncSnapshot(SyncPhase.disabled));
      return;
    }
    _requests.check();
    final entries =
        await (db.select(db.outboxEntries)..orderBy([
              (row) => OrderingTerm(expression: row.createdAt),
              (_) => OrderingTerm(
                expression: const CustomExpression<int>('rowid'),
              ),
            ]))
            .get();
    _requests.check();
    _machine.outboxRead(hasUploads: entries.isNotEmpty);
    final cycle = ++_syncCycle;
    var stage = SyncStage.projects;
    final oldestOutboxAgeMs = syncOutboxOldestAgeMs(
      entries.map((entry) => entry.createdAt),
      AppClock.nowUtc(),
    );
    _emit(
      SyncSnapshot(
        SyncPhase.syncing,
        pending: entries.length,
        stage: stage,
        consecutiveFailures: _machine.consecutiveFailures,
      ),
    );
    unawaited(
      DiagnosticLogService.instance.event(
        'sync_started',
        fields: {
          'pending': entries.length,
          'cycle_id': cycle,
          'sync_stage': stage.name,
          'pull_all': pullAll,
          'outbox_oldest_age_ms': oldestOutboxAgeMs,
          'auth_state': syncAuthState(client.auth.currentSession),
        },
      ),
    );
    final timer = Stopwatch()..start();
    final isolated = <String>{};
    try {
      final upload = await SyncUpload(
        db,
        client,
        _requests,
      ).run(entries, isolated, (next) => stage = next);
      stage = SyncStage.taskPull;
      if (pullAll) _machine.pullStarted();
      var remoteCount = 0;
      int? divergedBuckets;
      if (pullAll) {
        _machine.snapshotStarted();
        final pulled = await _pull.run(
          timeout: _machine.consecutiveFailures == 0 ? firstCheckTimeout : null,
          deviceId: _deviceId,
          openedAt: () => _openedAt,
          clock: () => clock(),
          report: (samples) => _reportLatency(samples, RemoteChangePath.full),
          onAlignment: (value) => _alignment = value,
          onPreferences: (value) => _overviewPreferences = value,
          enter: (next, remoteRows) {
            stage = next;
            _reportProgress(
              cycle,
              next,
              entries.length,
              remoteRows: remoteRows,
            );
          },
        );
        remoteCount = pulled.remoteRows;
        divergedBuckets = pulled.divergedBuckets;
      }
      final remaining = await db.select(db.outboxEntries).get();
      _requests.check();
      final conflicts = remaining
          .where(
            (e) =>
                e.lastError == 'intent_conflict' ||
                e.lastError == 'purged_entity',
          )
          .map((e) => e.entityId)
          .toSet()
          .length;
      final rejected = remaining
          .where((e) => e.lastError == 'server_rejected')
          .map((e) => e.entityId)
          .toSet()
          .length;
      final now = AppClock.nowUtc();
      timer.stop();
      final recoveredFailures = _machine.succeeded();
      _retryTimer?.cancel();
      _retryTimer = null;
      if (recoveredFailures > 0) _lastRecoveryAt = now;
      _emit(
        SyncSnapshot(
          conflicts + rejected > 0 ? SyncPhase.error : SyncPhase.current,
          pending: remaining.length,
          error: conflicts > 0
              ? 'Serve una scelta per $conflicts elementi'
              : rejected > 0
              ? 'Rifiutati dal server: $rejected elementi'
              : null,
          lastSuccess: now,
          lastFailure: _lastFailureAt,
          lastError: _lastError,
          lastFailureStage: _lastFailureStage,
          lastRecovery: _lastRecoveryAt,
          alignment: _alignment,
        ),
      );
      // Shared preferences are read after the first full check of each
      // foreground session (build 352); then their own live channel, joined
      // only once the table is known to exist, and local edits keep them
      // current without one more request per cycle.
      // From build 366 the overview says when they last changed: with the
      // cursor already there the read is skipped.
      if (pullAll && !_paused && _preferencesDue) {
        _preferencesDue = false;
        final latest = _overviewPreferences;
        unawaited(
          (latest == null
                  ? preferences.sync()
                  : preferences.syncKnowing(latest))
              .then((_) {
                if (!_disposed && !_paused && preferences.available) {
                  preferences.subscribe();
                }
              })
              .catchError((Object _) {}),
        );
      }
      // First full check after a return to the foreground: the moment the
      // remote changes are on screen (build 344).
      final resumedAt = _resumeCheckFrom;
      if (resumedAt != null && pullAll) {
        _resumeCheckFrom = null;
        _resumeFirstMs = clock().difference(resumedAt).inMilliseconds;
        _resumeCheckMs.value = _resumeFirstMs;
      }
      unawaited(
        DiagnosticLogService.instance.event(
          'sync_completed',
          fields: {
            'count': entries.length,
            'cycle_id': cycle,
            'sync_stage': SyncStage.idle.name,
            'pending': remaining.length,
            'auth_state': syncAuthState(client.auth.currentSession),
            'request_count': _requests.requestCount,
            'network_ms': _requests.networkMs,
            'comparison_ms': _requests.comparisonMs,
            'purge_ms': _requests.purgeMs,
            'uploaded_entities': upload.uploaded,
            'rebased_entities': upload.rebased,
            'remote_rows': remoteCount,
            'conflicts': conflicts,
            'rejected': rejected,
            'diverged_buckets': ?divergedBuckets,
            if (upload.rejectedCodes.isNotEmpty)
              'rejected_codes': (upload.rejectedCodes.toList()..sort()).join(
                ',',
              ),
            'pull_all': pullAll,
            ..._requests.pullDiagnostics,
            'duration_ms': timer.elapsedMilliseconds,
          },
        ),
      );
      if (recoveredFailures > 0) {
        unawaited(
          DiagnosticLogService.instance.event(
            'sync_recovered',
            fields: {
              'cycle_id': cycle,
              'recovered_failures': recoveredFailures,
              'pending': entries.length,
              'duration_ms': timer.elapsedMilliseconds,
            },
          ),
        );
      }
    } catch (error) {
      if (!_requests.isActive) {
        unawaited(
          DiagnosticLogService.instance.event(
            'sync_cancelled',
            fields: {
              'cycle_id': cycle,
              'sync_stage': stage.name,
              'pending': entries.length,
            },
          ),
        );
        return;
      }
      timer.stop();
      final errorCode = safeSyncErrorCode(error);
      final failedAt = AppClock.nowUtc();
      final transient = isTransientSyncError(error);
      final retryDelay = transient ? _scheduleRetry() : null;
      final retryAt = retryDelay == null ? null : failedAt.add(retryDelay);
      final networkState = await safeSyncNetworkState();
      if (!_requests.isActive) return;
      _lastFailureAt = failedAt;
      _lastError = errorCode;
      _lastFailureStage = stage;
      _emit(
        SyncSnapshot(
          SyncPhase.error,
          pending: entries.length,
          error: errorCode,
          stage: stage,
          lastFailure: failedAt,
          lastError: errorCode,
          lastFailureStage: stage,
          lastRecovery: _lastRecoveryAt,
          retryAt: retryAt,
          consecutiveFailures: _machine.consecutiveFailures,
          errorClass: safeSyncErrorClass(error),
        ),
      );
      final unmarked = entries
          .where((entry) => !isolated.contains(entry.operationId))
          .toList();
      if (unmarked.isNotEmpty) {
        try {
          var nextAttempt = 1;
          for (final entry in entries) {
            if (entry.attempts >= nextAttempt) {
              nextAttempt = entry.attempts + 1;
            }
          }
          await (db.update(db.outboxEntries)..where(
                (row) => row.operationId.isIn(
                  unmarked.map((entry) => entry.operationId),
                ),
              ))
              .write(
                OutboxEntriesCompanion(
                  attempts: Value(nextAttempt),
                  lastError: Value(errorCode),
                ),
              );
        } on Object {
          // La diagnostica dell'outbox non deve mascherare l'errore originale.
        }
      }
      unawaited(
        DiagnosticLogService.instance.event(
          'sync_failed',
          level: 'error',
          fields: {
            'pending': entries.length,
            'cycle_id': cycle,
            'sync_stage': stage.name,
            'error_type': safeSyncErrorType(error),
            if (error is PostgrestException) 'error_code': error.code,
            'error_class': safeSyncErrorClass(error),
            'pull_all': pullAll,
            ..._requests.pullDiagnostics,
            'network_state': networkState,
            'auth_state': syncAuthState(client.auth.currentSession),
            'failure_index': _machine.consecutiveFailures,
            'retry_delay_ms': retryDelay?.inMilliseconds,
            'retry_at': retryAt?.toIso8601String(),
            'outbox_oldest_age_ms': oldestOutboxAgeMs,
            'duration_ms': timer.elapsedMilliseconds,
          },
        ),
      );
    }
  }

  Duration? _scheduleRetry() {
    final delay = _machine.transientFailure(
      signedIn: client.auth.currentUser != null,
    );
    if (delay == null) return null;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_machine.retryFired()) unawaited(sync());
    });
    return delay;
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _machine.dispose();
    _cancelRequests();
    _timer?.cancel();
    _outboxTimer?.cancel();
    _realtimeTimer?.cancel();
    _retryTimer?.cancel();
    await _connection.dispose();
    await preferences.dispose();
    await _outbox?.cancel();
    await _removeRealtime();
    await Future.wait(_operations.toList());
    await _state.close();
    await _remoteTaskChanges.close();
  }
}
