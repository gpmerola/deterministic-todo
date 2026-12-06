import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

import 'diagnostic_log_service.dart';

typedef DiagnosticSink =
    Future<void> Function(
      String name, {
      String level,
      Map<String, Object?> fields,
    });

/// Records errors in the local diagnostic log without any user content.
///
/// Only the error class, a platform error code and a few stack frames are
/// kept. Exception messages are never read: they can carry titles, notes,
/// event details, URLs or tokens.
class ErrorReporter {
  ErrorReporter({DiagnosticSink? sink})
    : _sink = sink ?? DiagnosticLogService.instance.event;

  static ErrorReporter instance = ErrorReporter();

  /// A build error can repeat on every frame: keep the log readable.
  static const maxUnhandledPerSession = 20;
  static const maxFrames = 6;
  static const maxFrameLength = 160;

  final DiagnosticSink _sink;
  final _seen = <String>{};
  int _unhandled = 0;

  /// Class name only. `PlatformException` codes are fixed identifiers chosen
  /// by the native side or the plugin, never free text typed by the user.
  static String typeOf(Object error) => error.runtimeType.toString();

  static String? codeOf(Object error) {
    if (error is! PlatformException) return null;
    final code = error.code.trim();
    // A code is an identifier: anything else is dropped, not truncated.
    if (code.isEmpty || code.length > 64) return null;
    return RegExp(r'^[A-Za-z0-9_.:\-]+$').hasMatch(code) ? code : null;
  }

  /// Frames are code locations (symbol, file, line). The first lines of a
  /// Dart stack trace never contain the exception message.
  static String frames(StackTrace? stack) {
    if (stack == null) return '';
    final lines = <String>[];
    for (final raw in stack.toString().split('\n')) {
      final line = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (line.isEmpty || line.startsWith('<asynchronous suspension>')) {
        continue;
      }
      lines.add(
        line.length > maxFrameLength ? line.substring(0, maxFrameLength) : line,
      );
      if (lines.length == maxFrames) break;
    }
    return lines.join(' | ');
  }

  /// An error nobody caught: Flutter framework or platform dispatcher.
  void unhandled(Object error, StackTrace? stack, {required String source}) {
    final trace = frames(stack);
    final key = '${typeOf(error)}|${trace.split(' | ').first}';
    if (_unhandled >= maxUnhandledPerSession || !_seen.add(key)) return;
    _unhandled++;
    unawaited(
      _sink(
        'unhandled_error',
        level: 'error',
        fields: {
          'source': source,
          'error_type': typeOf(error),
          'error_code': ?codeOf(error),
          'stack': trace,
        },
      ),
    );
  }

  /// An error a `catch` already turned into a message on screen. [where] is
  /// a fixed identifier of the call site, never data.
  void caught(String where, Object error) {
    unawaited(
      _sink(
        'caught_error',
        level: 'warning',
        fields: {
          'phase': where,
          'error_type': typeOf(error),
          'error_code': ?codeOf(error),
        },
      ),
    );
  }
}

/// Shorthand for `catch` blocks.
void reportCaughtError(String where, Object error) =>
    ErrorReporter.instance.caught(where, error);

/// Installs the two global handlers once, keeping whatever was there before
/// (Flutter's console presentation, a test binding's handler).
void installGlobalErrorHandlers({ErrorReporter? reporter}) {
  final previousFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    (reporter ?? ErrorReporter.instance).unhandled(
      details.exception,
      details.stack,
      source: 'flutter',
    );
    previousFlutter?.call(details);
  };
  final previousPlatform = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    (reporter ?? ErrorReporter.instance).unhandled(
      error,
      stack,
      source: 'platform',
    );
    // Unchanged outcome: an earlier handler decides, otherwise the engine
    // still prints the error as it did before.
    return previousPlatform?.call(error, stack) ?? false;
  };
}
