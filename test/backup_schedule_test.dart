import 'dart:async';

import 'package:deterministic_todo/services/backup_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('retry and ordinary interval include the precise boundary', () {
    final now = DateTime.utc(2026, 12, 14);
    const interval = Duration(days: 1);
    const retry = Duration(hours: 6);
    bool due(DateTime? last, DateTime? attempt) => BackupSchedule.due(
      now,
      last,
      attempt,
      interval: interval,
      retry: retry,
    );
    expect(due(null, null), isTrue);
    expect(due(now.subtract(interval), null), isTrue);
    expect(due(now.subtract(retry), null), isFalse);
    expect(due(null, now.subtract(retry)), isTrue);
    expect(due(now.subtract(interval), now), isFalse);
  });
  test('overlapping runs coalesce and release on error', () async {
    final queue = BackupSchedule();
    final gate = Completer<bool>();
    final first = queue.run(() => gate.future);
    expect(identical(first, queue.run(() async => false)), isTrue);
    final failure = expectLater(first, throwsStateError);
    gate.completeError(StateError('synthetic'));
    await failure;
    expect(await queue.run(() async => true), isTrue);
  });
}
