import 'sync_policy.dart' show syncRetryDelay;

/// Where the sync engine is. Derived from [SyncMachine]'s state, never
/// stored: two flags cannot disagree about it.
enum SyncMachinePhase {
  /// Nothing running and nothing scheduled ("ferma").
  stopped,

  /// A cycle is reading the outbox and sending local edits ("invio").
  uploading,

  /// A cycle is reading the server after its uploads ("scaricamento").
  downloading,

  /// A transient failure is waiting for its retry ("recupero").
  recovering,

  /// In background: no timers and no reads; at most pending edits are
  /// flushed, during which the phase is [uploading] ("pausa").
  paused,
}

/// Answer to a request for a check.
enum SyncRequestOutcome {
  /// Disposed: nothing happens.
  ignored,

  /// A run is active and the caller waits for it. The machine recorded
  /// whether one more cycle is needed.
  joined,

  /// The caller starts a new run.
  begun,
}

enum SyncStartOutcome { ignored, background, foreground }

enum SyncResumeOutcome {
  ignored,

  /// Never paused (for example a system dialog): only a staleness check.
  wasActive,
  resumed,
}

enum SyncPauseOutcome {
  ignored,
  paused,

  /// Local edits are waiting: one upload-only run goes out in background.
  flushUploads,

  /// The active cycle only reads: its requests are cancelled.
  cancelReadOnlyCycle,
}

/// The decisions of the sync engine, without network, database or timers.
///
/// `SyncService` owns the effects (requests, timers, Realtime, snapshots)
/// and asks this object what to do at every event: a request for a check,
/// the start and end of a cycle, a failure, pause, resume, a network change.
/// Everything here is synchronous and deterministic given [now].
final class SyncMachine {
  SyncMachine({
    required this.now,
    required this.fastRecoveryWindow,
    required this.fastRetryDelay,
  });

  /// Wall clock for the recovery window.
  final DateTime Function() now;

  /// Read at every use: the service lets tests change them.
  final Duration Function() fastRecoveryWindow;
  final Duration Function() fastRetryDelay;

  bool _disposed = false;
  bool _started = false;
  bool _paused = false;
  bool _running = false;
  bool _pulling = false;
  bool _syncAgain = false;
  bool _pullAllRequested = false;
  bool _flushUploads = false;
  bool _activePullAll = false;
  bool _activeSnapshotStarted = false;
  bool _activeHasUploads = false;
  bool _retryScheduled = false;
  int _consecutiveFailures = 0;
  int _backoffStep = 0;
  DateTime? _fastRecoveryUntil;

  bool get disposed => _disposed;
  bool get started => _started;
  bool get paused => _paused;

  /// A run (one or more cycles) is active.
  bool get running => _running;

  /// A retry timer is pending.
  bool get retryScheduled => _retryScheduled;

  /// Transient failures since the last success or network change.
  int get consecutiveFailures => _consecutiveFailures;

  /// A full check is owed to the next foreground cycle.
  bool get fullCheckRequested => _pullAllRequested;

  /// Timers, Realtime and reads are allowed.
  bool get active => !_disposed && !_paused;

  bool get inFastRecovery {
    final until = _fastRecoveryUntil;
    return until != null && now().isBefore(until);
  }

  SyncMachinePhase get phase {
    if (_running) {
      return _pulling
          ? SyncMachinePhase.downloading
          : SyncMachinePhase.uploading;
    }
    if (_disposed) return SyncMachinePhase.stopped;
    if (_paused) return SyncMachinePhase.paused;
    if (_retryScheduled) return SyncMachinePhase.recovering;
    return SyncMachinePhase.stopped;
  }

  void _openFastRecovery() =>
      _fastRecoveryUntil = now().add(fastRecoveryWindow());

  /// A started service runs its first check unless it began in background,
  /// where [resume] does it.
  SyncStartOutcome start() {
    if (_disposed || _started) return SyncStartOutcome.ignored;
    _started = true;
    if (_paused) return SyncStartOutcome.background;
    _openFastRecovery();
    return SyncStartOutcome.foreground;
  }

  /// A check is wanted. [freshSnapshot] requires a remote read that starts
  /// after this call: a full check whose read is already under way cannot
  /// satisfy it, so one more cycle is queued.
  SyncRequestOutcome request({
    required bool pullAll,
    required bool freshSnapshot,
  }) {
    if (_disposed) return SyncRequestOutcome.ignored;
    if (_running) {
      // Join an existing full check: startup, auth and connectivity must not
      // queue another identical scan. New outbox work still gets a trailing
      // upload.
      if (!pullAll ||
          !_activePullAll ||
          (freshSnapshot && _activeSnapshotStarted)) {
        _syncAgain = true;
        if (pullAll) _pullAllRequested = true;
      }
      return SyncRequestOutcome.joined;
    }
    if (pullAll) _pullAllRequested = true;
    _running = true;
    _pulling = false;
    return SyncRequestOutcome.begun;
  }

  /// Opens the next cycle of the run and says whether it reads the server.
  /// While paused only uploads are flushed; the full check stays requested
  /// for the next foreground cycle.
  bool beginCycle() {
    _syncAgain = false;
    final pullAll = _pullAllRequested && !_paused;
    if (pullAll) _pullAllRequested = false;
    _activePullAll = pullAll;
    _activeSnapshotStarted = false;
    _activeHasUploads = true; // Until the cycle has read the outbox.
    _pulling = false;
    return pullAll;
  }

  /// The cycle has read the outbox.
  void outboxRead({required bool hasUploads}) => _activeHasUploads = hasUploads;

  /// Uploads are done; the cycle now reads the server.
  void pullStarted() => _pulling = true;

  /// The remote snapshot of the active full check is under way.
  void snapshotStarted() => _activeSnapshotStarted = true;

  /// After a cycle: true when the run continues with another one.
  bool cycleEnded() => _syncAgain && !_disposed && (!_paused || _flushUploads);

  /// The run's cycles are over (also after an error).
  void runSettled() {
    if (_paused) _flushUploads = false;
  }

  /// The run's future has completed: a new request starts a new run.
  void runReleased() {
    _running = false;
    _pulling = false;
  }

  /// A cycle succeeded. Returns the failures it recovered from.
  int succeeded() {
    final recovered = _consecutiveFailures;
    _consecutiveFailures = 0;
    _backoffStep = 0;
    _retryScheduled = false;
    return recovered;
  }

  /// A cycle failed with a transient error. Returns the delay of the retry
  /// to schedule, or null when none is due (background, signed out).
  /// Inside the fast recovery window the delay is short and the backoff
  /// does not climb.
  Duration? transientFailure({required bool signedIn}) {
    if (_disposed || _paused || !signedIn) return null;
    final delay = inFastRecovery
        ? fastRetryDelay()
        : syncRetryDelay(_backoffStep++);
    _consecutiveFailures++;
    _retryScheduled = true;
    return delay;
  }

  /// The retry timer fired. True when the check runs.
  bool retryFired() {
    _retryScheduled = false;
    return !_disposed && !_paused;
  }

  /// The pending retry was dropped (the device went offline).
  void retryCancelled() => _retryScheduled = false;

  /// The network came back or changed. True when a full check runs now:
  /// retries restart from the shortest step inside a new recovery window.
  bool networkChanged({required bool signedIn}) {
    if (_disposed || _paused || !signedIn) return false;
    _retryScheduled = false;
    _consecutiveFailures = 0;
    _backoffStep = 0;
    _openFastRecovery();
    return true;
  }

  /// The app went to background. [outboxDebouncePending] is an edit whose
  /// debounce has not fired yet; [hasUnsentWork] is a non-empty outbox.
  /// A debounced edit, one queued behind the active cycle, or one left by a
  /// transient failure is sent now; rejected or conflicting entries wait
  /// for the user. Uploads in flight are never cancelled.
  SyncPauseOutcome pause({
    required bool outboxDebouncePending,
    required bool hasUnsentWork,
    required bool signedIn,
  }) {
    if (_disposed || _paused) return SyncPauseOutcome.ignored;
    final unsentEdits =
        outboxDebouncePending ||
        (_running && _syncAgain) ||
        (_retryScheduled && hasUnsentWork);
    _paused = true;
    _retryScheduled = false;
    if (unsentEdits && signedIn) {
      _flushUploads = true;
      return SyncPauseOutcome.flushUploads;
    }
    if (_running && !_activeHasUploads) {
      return SyncPauseOutcome.cancelReadOnlyCycle;
    }
    return SyncPauseOutcome.paused;
  }

  SyncResumeOutcome resume() {
    if (_disposed) return SyncResumeOutcome.ignored;
    if (!_paused) return SyncResumeOutcome.wasActive;
    _paused = false;
    _flushUploads = false;
    _openFastRecovery();
    return SyncResumeOutcome.resumed;
  }

  /// A focus without a pause may run a check only when nothing is running
  /// or scheduled.
  bool get idleForFocusCheck => _started && !_running && !_retryScheduled;

  void dispose() {
    _disposed = true;
    _syncAgain = false;
  }
}
