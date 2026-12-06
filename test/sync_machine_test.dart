import 'package:deterministic_todo/data/sync/sync_machine.dart';
import 'package:deterministic_todo/data/sync/sync_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late SyncMachine machine;

  setUp(() {
    now = DateTime.utc(2026, 12, 6, 9);
    machine = SyncMachine(
      now: () => now,
      fastRecoveryWindow: () => const Duration(seconds: 20),
      fastRetryDelay: () => const Duration(seconds: 1),
    );
  });

  void pass(Duration time) => now = now.add(time);

  /// One complete run of a single cycle; returns whether it pulled.
  bool run({bool pullAll = true, bool succeed = true}) {
    expect(
      machine.request(pullAll: pullAll, freshSnapshot: false),
      SyncRequestOutcome.begun,
    );
    final pulled = machine.beginCycle();
    machine.outboxRead(hasUploads: false);
    if (pulled) machine.pullStarted();
    if (succeed) machine.succeeded();
    expect(machine.cycleEnded(), isFalse);
    machine.runSettled();
    machine.runReleased();
    return pulled;
  }

  test('starts stopped and a first run goes upload, download, stopped', () {
    expect(machine.phase, SyncMachinePhase.stopped);
    expect(machine.start(), SyncStartOutcome.foreground);
    expect(machine.start(), SyncStartOutcome.ignored);
    expect(machine.inFastRecovery, isTrue);

    expect(
      machine.request(pullAll: true, freshSnapshot: false),
      SyncRequestOutcome.begun,
    );
    expect(machine.beginCycle(), isTrue);
    expect(machine.phase, SyncMachinePhase.uploading);
    machine.outboxRead(hasUploads: true);
    machine.pullStarted();
    expect(machine.phase, SyncMachinePhase.downloading);
    expect(machine.succeeded(), 0);
    expect(machine.cycleEnded(), isFalse);
    machine.runSettled();
    // Still running until the future completes: a request here joins.
    expect(machine.running, isTrue);
    machine.runReleased();
    expect(machine.phase, SyncMachinePhase.stopped);
    expect(machine.fullCheckRequested, isFalse);
  });

  test('an upload-only run never enters download', () {
    expect(run(pullAll: false), isFalse);
    expect(machine.fullCheckRequested, isFalse);
  });

  group('joining an active run', () {
    setUp(() {
      machine.request(pullAll: true, freshSnapshot: false);
      machine.beginCycle();
    });

    test('an identical full check does not queue another scan', () {
      expect(
        machine.request(pullAll: true, freshSnapshot: false),
        SyncRequestOutcome.joined,
      );
      expect(machine.cycleEnded(), isFalse);
    });

    test('new outbox work gets a trailing upload-only cycle', () {
      expect(
        machine.request(pullAll: false, freshSnapshot: false),
        SyncRequestOutcome.joined,
      );
      expect(machine.cycleEnded(), isTrue);
      expect(machine.beginCycle(), isFalse);
      expect(machine.cycleEnded(), isFalse);
    });

    test('a fresh snapshot is satisfied before the remote read starts', () {
      expect(
        machine.request(pullAll: true, freshSnapshot: true),
        SyncRequestOutcome.joined,
      );
      expect(machine.cycleEnded(), isFalse);
    });

    test('a fresh snapshot after the read started queues a full cycle', () {
      machine.snapshotStarted();
      machine.request(pullAll: true, freshSnapshot: true);
      expect(machine.cycleEnded(), isTrue);
      expect(machine.beginCycle(), isTrue);
      // The new cycle has not started its read yet.
      machine.request(pullAll: true, freshSnapshot: true);
      expect(machine.cycleEnded(), isFalse);
    });

    test('a full check behind an upload-only cycle is queued', () {
      machine.cycleEnded();
      machine.runSettled();
      machine.runReleased();
      machine.request(pullAll: false, freshSnapshot: false);
      expect(machine.beginCycle(), isFalse);
      machine.request(pullAll: true, freshSnapshot: false);
      expect(machine.cycleEnded(), isTrue);
      expect(machine.beginCycle(), isTrue);
    });
  });

  group('recovery', () {
    test('inside the window retries stay short and backoff does not climb', () {
      machine.start();
      for (var i = 1; i <= 5; i++) {
        expect(
          machine.transientFailure(signedIn: true),
          const Duration(seconds: 1),
        );
        expect(machine.consecutiveFailures, i);
        pass(const Duration(seconds: 2));
      }
      expect(machine.phase, SyncMachinePhase.recovering);
      // Window over: the first ordinary step, not the sixth.
      pass(const Duration(seconds: 20));
      expect(machine.inFastRecovery, isFalse);
      expect(machine.transientFailure(signedIn: true), syncRetryDelay(0));
      expect(machine.transientFailure(signedIn: true), syncRetryDelay(1));
    });

    test('outside the window the backoff climbs to its ceiling', () {
      final delays = [
        for (var i = 0; i < 7; i++) machine.transientFailure(signedIn: true),
      ];
      expect(delays, [for (var i = 0; i < 7; i++) syncRetryDelay(i)]);
      expect(delays.last, const Duration(minutes: 2));
      expect(machine.consecutiveFailures, 7);
    });

    test('a success reports the failures recovered and resets the steps', () {
      machine.transientFailure(signedIn: true);
      machine.transientFailure(signedIn: true);
      expect(machine.retryFired(), isTrue);
      expect(machine.phase, SyncMachinePhase.stopped);
      expect(machine.succeeded(), 2);
      expect(machine.succeeded(), 0);
      expect(machine.consecutiveFailures, 0);
      expect(machine.transientFailure(signedIn: true), syncRetryDelay(0));
    });

    test('no retry when signed out, paused or disposed', () {
      expect(machine.transientFailure(signedIn: false), isNull);
      machine.pause(
        outboxDebouncePending: false,
        hasUnsentWork: false,
        signedIn: true,
      );
      expect(machine.transientFailure(signedIn: true), isNull);
      machine.resume();
      machine.dispose();
      expect(machine.transientFailure(signedIn: true), isNull);
      expect(machine.consecutiveFailures, 0);
      expect(machine.retryScheduled, isFalse);
    });

    test('a retry that fires in background or after dispose does not run', () {
      machine.transientFailure(signedIn: true);
      machine.dispose();
      expect(machine.retryFired(), isFalse);
      expect(machine.retryScheduled, isFalse);
    });

    test('a network change restarts from the shortest step, in a window', () {
      for (var i = 0; i < 4; i++) {
        machine.transientFailure(signedIn: true);
      }
      expect(machine.networkChanged(signedIn: true), isTrue);
      expect(machine.consecutiveFailures, 0);
      expect(machine.retryScheduled, isFalse);
      expect(machine.inFastRecovery, isTrue);
      pass(const Duration(seconds: 21));
      expect(machine.transientFailure(signedIn: true), syncRetryDelay(0));
    });

    test('a network change is ignored signed out or in background', () {
      machine.transientFailure(signedIn: true);
      expect(machine.networkChanged(signedIn: false), isFalse);
      expect(machine.consecutiveFailures, 1);
      expect(machine.retryScheduled, isTrue);
      machine.pause(
        outboxDebouncePending: false,
        hasUnsentWork: false,
        signedIn: true,
      );
      expect(machine.networkChanged(signedIn: true), isFalse);
      expect(machine.inFastRecovery, isFalse);
    });

    test('going offline drops the retry and keeps the failure count', () {
      machine.transientFailure(signedIn: true);
      machine.retryCancelled();
      expect(machine.phase, SyncMachinePhase.stopped);
      expect(machine.consecutiveFailures, 1);
    });
  });

  group('pause', () {
    SyncPauseOutcome pause({
      bool debounce = false,
      bool unsent = false,
      bool signedIn = true,
    }) => machine.pause(
      outboxDebouncePending: debounce,
      hasUnsentWork: unsent,
      signedIn: signedIn,
    );

    test('idle: paused, and a second pause is ignored', () {
      expect(pause(), SyncPauseOutcome.paused);
      expect(machine.phase, SyncMachinePhase.paused);
      expect(machine.active, isFalse);
      expect(pause(debounce: true), SyncPauseOutcome.ignored);
    });

    test('a debounced edit is flushed, but not when signed out', () {
      expect(pause(debounce: true), SyncPauseOutcome.flushUploads);
      machine.resume();
      expect(pause(debounce: true, signedIn: false), SyncPauseOutcome.paused);
    });

    test('the flush run uploads only and keeps the full check owed', () {
      machine.request(pullAll: true, freshSnapshot: false);
      machine.beginCycle();
      machine.outboxRead(hasUploads: true);
      machine.snapshotStarted();
      machine.request(pullAll: true, freshSnapshot: true);
      machine.request(pullAll: false, freshSnapshot: false);
      // Queued behind the active cycle: flushed in background.
      expect(pause(), SyncPauseOutcome.flushUploads);
      expect(machine.cycleEnded(), isTrue);
      expect(machine.beginCycle(), isFalse, reason: 'no reads in background');
      expect(machine.phase, SyncMachinePhase.uploading);
      expect(machine.fullCheckRequested, isTrue);
      expect(machine.cycleEnded(), isFalse);
      machine.runSettled();
      machine.runReleased();
      expect(machine.phase, SyncMachinePhase.paused);

      expect(machine.resume(), SyncResumeOutcome.resumed);
      expect(run(), isTrue, reason: 'the owed full check runs in foreground');
    });

    test(
      'after the flush, later requests do not keep cycling in background',
      () {
        pause(debounce: true);
        machine.request(pullAll: false, freshSnapshot: false);
        machine.beginCycle();
        machine.request(pullAll: false, freshSnapshot: false);
        expect(machine.cycleEnded(), isTrue);
        machine.beginCycle();
        expect(machine.cycleEnded(), isFalse);
        machine.runSettled();
        machine.runReleased();
        // The flush permission ended with the run.
        machine.request(pullAll: false, freshSnapshot: false);
        machine.beginCycle();
        machine.request(pullAll: false, freshSnapshot: false);
        expect(machine.cycleEnded(), isFalse);
      },
    );

    test('edits left by a transient failure get one more try', () {
      machine.transientFailure(signedIn: true);
      expect(pause(unsent: true), SyncPauseOutcome.flushUploads);
      expect(machine.retryScheduled, isFalse);
    });

    test('a retry with an empty outbox is simply dropped', () {
      machine.transientFailure(signedIn: true);
      expect(pause(), SyncPauseOutcome.paused);
      expect(machine.phase, SyncMachinePhase.paused);
      expect(machine.retryScheduled, isFalse);
    });

    test('a read-only cycle is cancelled, one with uploads is not', () {
      machine.request(pullAll: true, freshSnapshot: false);
      machine.beginCycle();
      // Until the outbox is read the cycle is assumed to carry uploads.
      expect(pause(), SyncPauseOutcome.paused);
      machine.resume();
      machine.outboxRead(hasUploads: false);
      expect(pause(), SyncPauseOutcome.cancelReadOnlyCycle);
      machine.resume();
      machine.outboxRead(hasUploads: true);
      expect(pause(), SyncPauseOutcome.paused);
    });
  });

  group('resume and start', () {
    test('resume without a pause only allows a staleness check', () {
      expect(machine.resume(), SyncResumeOutcome.wasActive);
      expect(machine.inFastRecovery, isFalse);
      expect(machine.idleForFocusCheck, isFalse, reason: 'not started');
      machine.start();
      expect(machine.idleForFocusCheck, isTrue);
      machine.request(pullAll: true, freshSnapshot: false);
      expect(machine.idleForFocusCheck, isFalse);
      machine.runReleased();
      machine.transientFailure(signedIn: true);
      expect(machine.idleForFocusCheck, isFalse);
    });

    test('resume after a pause opens a new recovery window', () {
      machine.start();
      pass(const Duration(minutes: 5));
      machine.pause(
        outboxDebouncePending: false,
        hasUnsentWork: false,
        signedIn: true,
      );
      expect(machine.inFastRecovery, isFalse);
      expect(machine.resume(), SyncResumeOutcome.resumed);
      expect(machine.inFastRecovery, isTrue);
      expect(machine.phase, SyncMachinePhase.stopped);
      pass(const Duration(seconds: 20));
      expect(machine.inFastRecovery, isFalse);
    });

    test('started in background: no window until resume', () {
      machine.pause(
        outboxDebouncePending: false,
        hasUnsentWork: false,
        signedIn: true,
      );
      expect(machine.start(), SyncStartOutcome.background);
      expect(machine.inFastRecovery, isFalse);
      expect(machine.resume(), SyncResumeOutcome.resumed);
      expect(machine.inFastRecovery, isTrue);
    });

    test('the window follows durations changed after construction', () {
      var window = const Duration(seconds: 20);
      var retry = const Duration(seconds: 1);
      final custom = SyncMachine(
        now: () => now,
        fastRecoveryWindow: () => window,
        fastRetryDelay: () => retry,
      );
      window = const Duration(minutes: 1);
      retry = const Duration(milliseconds: 5);
      custom.start();
      pass(const Duration(seconds: 59));
      expect(
        custom.transientFailure(signedIn: true),
        const Duration(milliseconds: 5),
      );
    });
  });

  test('dispose stops everything and nothing restarts it', () {
    machine.start();
    machine.request(pullAll: true, freshSnapshot: false);
    machine.beginCycle();
    machine.request(pullAll: false, freshSnapshot: false);
    machine.dispose();
    expect(machine.cycleEnded(), isFalse);
    machine.runSettled();
    machine.runReleased();
    expect(machine.phase, SyncMachinePhase.stopped);
    expect(
      machine.request(pullAll: true, freshSnapshot: false),
      SyncRequestOutcome.ignored,
    );
    expect(machine.start(), SyncStartOutcome.ignored);
    expect(machine.resume(), SyncResumeOutcome.ignored);
    expect(
      machine.pause(
        outboxDebouncePending: true,
        hasUnsentWork: true,
        signedIn: true,
      ),
      SyncPauseOutcome.ignored,
    );
    expect(machine.networkChanged(signedIn: true), isFalse);
    expect(machine.active, isFalse);
  });
}
