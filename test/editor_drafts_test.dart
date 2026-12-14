import 'dart:async';

import 'package:deterministic_todo/data/editor_drafts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'a failed write does not skip a queued replacement or cleanup',
    () async {
      final queue = DraftQueue();
      final gate = Completer<void>();
      final first = queue.enqueue(() => gate.future);
      final calls = <String>[];
      final failed = expectLater(first, throwsStateError);
      final next = queue.enqueue(() async => calls.add('replace'));
      await Future<void>.delayed(Duration.zero);
      expect(calls, isEmpty);
      gate.completeError(StateError('synthetic'));
      await failed;
      await queue.pending;
      await next;
      expect(calls, ['replace']);
    },
  );

  testWidgets('rescheduling and close cancel obsolete saves', (tester) async {
    final queue = DraftQueue();
    var saves = 0;
    queue.schedule(() => saves++);
    await tester.pump(const Duration(milliseconds: 200));
    queue.schedule(() => saves++);
    await tester.pump(const Duration(milliseconds: 299));
    expect(saves, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(saves, 1);
    queue.schedule(() => saves++);
    queue.cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(saves, 1);
  });
}
