import 'package:flutter/foundation.dart';

import '../data/local/database.dart';
import 'diagnostic_log_service.dart';
import 'platform_runtime_native.dart'
    if (dart.library.js_interop) 'platform_runtime_web.dart';

/// Why Android ended the previous process of this app
/// (`ApplicationExitInfo`, API 30+). Reason and time only: the system
/// description and the trace are never read.
@immutable
class LastExit {
  const LastExit({required this.reason, required this.at, this.status = 0});

  /// Stable identifier from the native side, e.g. `crash`, `anr`,
  /// `low_memory`, `user_requested`.
  final String reason;
  final DateTime at;

  /// Exit code or signal number, when Android reports one.
  final int status;

  static LastExit? fromMap(Map<Object?, Object?>? values) {
    if (values == null) return null;
    final reason = values['reason'];
    final timestamp = values['timestamp'];
    if (reason is! String || timestamp is! int || timestamp <= 0) return null;
    final status = values['status'];
    return LastExit(
      reason: reason,
      at: DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: true),
      status: status is int ? status : 0,
    );
  }

  /// The app did not end by itself or by the user's choice.
  bool get abnormal => const {
    'crash',
    'crash_native',
    'anr',
    'initialization_failure',
    'low_memory',
    'excessive_resource_usage',
  }.contains(reason);

  String get label => switch (reason) {
    'crash' => 'Errore dell\'app',
    'crash_native' => 'Errore nel codice nativo',
    'anr' => 'App bloccata (non rispondeva)',
    'low_memory' => 'Chiusa da Android per poca memoria',
    'excessive_resource_usage' => 'Chiusa da Android per consumo eccessivo',
    'initialization_failure' => 'Avvio non riuscito',
    'user_requested' => 'Chiusa dall\'utente o da un aggiornamento',
    'package_updated' => 'Aggiornamento dell\'app',
    'user_stopped' => 'Arresto forzato dall\'utente',
    'exit_self' => 'Uscita normale',
    'signaled' => 'Terminata dal sistema',
    'permission_change' => 'Permesso modificato',
    'dependency_died' => 'Chiusa insieme a un componente di sistema',
    'freezer' => 'Chiusa mentre era sospesa',
    'package_state_change' => 'Stato dell\'app modificato',
    _ => 'Chiusa dal sistema',
  };
}

/// Read once per process, after local startup, never on the Web.
class LastExitMonitor {
  LastExitMonitor._();

  static const settingKey = 'last_exit_recorded_at';

  /// Shown by Salute dati; null until read, or when Android has no record.
  static final latest = ValueNotifier<LastExit?>(null);
  static bool _read = false;

  @visibleForTesting
  static void reset() {
    _read = false;
    latest.value = null;
  }

  /// Logs each exit once: the same record is returned again when only the
  /// activity, not the process, is recreated.
  static Future<void> record(
    AppDatabase db, {
    Future<Map<Object?, Object?>?> Function() read = readLastExit,
    DiagnosticSinkFn? log,
  }) async {
    if (_read) return;
    _read = true;
    try {
      final exit = LastExit.fromMap(await read());
      if (exit == null) return;
      latest.value = exit;
      final stamp = exit.at.millisecondsSinceEpoch.toString();
      final stored = await (db.select(
        db.appSettings,
      )..where((row) => row.key.equals(settingKey))).getSingleOrNull();
      if (stored?.value == stamp) return;
      await db
          .into(db.appSettings)
          .insertOnConflictUpdate(
            AppSettingsCompanion.insert(key: settingKey, value: stamp),
          );
      await (log ?? DiagnosticLogService.instance.event)(
        'last_exit',
        level: exit.abnormal ? 'warning' : 'info',
        fields: {
          'exit_reason': exit.reason,
          'exit_at': exit.at.toIso8601String(),
          'exit_status': exit.status,
        },
      );
    } on Object {
      // Diagnostics only: never in the way of startup.
    }
  }
}

typedef DiagnosticSinkFn =
    Future<void> Function(
      String name, {
      String level,
      Map<String, Object?> fields,
    });
