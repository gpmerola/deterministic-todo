import 'package:deterministic_todo/services/error_reporting.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _PrivateFailure implements Exception {
  @override
  String toString() => 'Synthetic private title in a message';
}

void main() {
  final events = <(String, String, Map<String, Object?>)>[];
  ErrorReporter reporter() => ErrorReporter(
    sink: (name, {level = 'info', fields = const {}}) async {
      events.add((name, level, fields));
    },
  );
  setUp(events.clear);

  test('unhandled errors keep class and frames, never the message', () {
    final stack = StackTrace.fromString(
      '#0      Synthetic.method (package:app/a.dart:1:2)\n'
      '<asynchronous suspension>\n'
      '#1      B (package:app/b.dart:3:4)\n'
      '#2      C\n#3      D\n#4      E\n#5      F\n#6      G\n#7      H\n',
    );
    reporter().unhandled(_PrivateFailure(), stack, source: 'platform');
    final (name, level, fields) = events.single;
    expect(name, 'unhandled_error');
    expect(level, 'error');
    expect(fields['error_type'], '_PrivateFailure');
    expect(fields['source'], 'platform');
    expect(fields.containsKey('error_code'), isFalse);
    final frames = (fields['stack']! as String).split(' | ');
    expect(frames, hasLength(ErrorReporter.maxFrames));
    expect(frames.first, '#0 Synthetic.method (package:app/a.dart:1:2)');
    expect(fields.values.join(' '), isNot(contains('Synthetic private')));
  });

  test('the same failure is logged once and the session is capped', () {
    final log = reporter();
    final stack = StackTrace.fromString('#0 A (package:app/a.dart:1:1)');
    log.unhandled(StateError('x'), stack, source: 'flutter');
    log.unhandled(StateError('y'), stack, source: 'flutter');
    expect(events, hasLength(1));
    for (var i = 0; i < 40; i++) {
      log.unhandled(
        StateError('z'),
        StackTrace.fromString('#0 A (package:app/a.dart:$i:9)'),
        source: 'flutter',
      );
    }
    expect(events, hasLength(ErrorReporter.maxUnhandledPerSession));
  });

  test('caught errors keep the PlatformException code, not its message', () {
    reporter().caught(
      'calendar_event_save',
      PlatformException(
        code: 'calendar_write_failed',
        message: 'Synthetic private event title',
        details: 'Synthetic private draft',
      ),
    );
    final (name, level, fields) = events.single;
    expect(name, 'caught_error');
    expect(level, 'warning');
    expect(fields, {
      'phase': 'calendar_event_save',
      'error_type': 'PlatformException',
      'error_code': 'calendar_write_failed',
    });
  });

  test('a code that is not an identifier is dropped', () {
    expect(
      ErrorReporter.codeOf(PlatformException(code: 'Synthetic title text')),
      isNull,
    );
    expect(ErrorReporter.codeOf(PlatformException(code: 'a' * 65)), isNull);
    expect(ErrorReporter.codeOf(StateError('x')), isNull);
    expect(ErrorReporter.frames(null), '');
  });

  test('global handlers report and keep the previous handlers', () {
    final previousFlutter = FlutterError.onError;
    final previousPlatform = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = previousFlutter;
      PlatformDispatcher.instance.onError = previousPlatform;
    });
    var presented = 0;
    var platformSeen = 0;
    FlutterError.onError = (_) => presented++;
    PlatformDispatcher.instance.onError = (_, _) {
      platformSeen++;
      return true;
    };
    installGlobalErrorHandlers(reporter: reporter());
    FlutterError.onError!(
      FlutterErrorDetails(
        exception: _PrivateFailure(),
        stack: StackTrace.fromString('#0 Build (package:app/w.dart:1:1)'),
      ),
    );
    final handled = PlatformDispatcher.instance.onError!(
      StateError('Synthetic private note'),
      StackTrace.fromString('#0 Async (package:app/x.dart:2:2)'),
    );
    expect(presented, 1);
    expect(platformSeen, 1);
    expect(handled, isTrue);
    expect(events.map((event) => event.$3['source']), ['flutter', 'platform']);
    expect(
      events.map((event) => event.$3.values.join(' ')).join(' '),
      isNot(contains('Synthetic private')),
    );
  });

  test('without an earlier platform handler the error stays unhandled', () {
    final previousFlutter = FlutterError.onError;
    final previousPlatform = PlatformDispatcher.instance.onError;
    addTearDown(() {
      FlutterError.onError = previousFlutter;
      PlatformDispatcher.instance.onError = previousPlatform;
    });
    PlatformDispatcher.instance.onError = null;
    installGlobalErrorHandlers(reporter: reporter());
    expect(
      PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.empty),
      isFalse,
    );
    expect(events.single.$3['stack'], '');
  });
}
