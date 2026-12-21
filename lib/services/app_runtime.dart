import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../data/local/database.dart';
import '../data/sync/secure_supabase_storage.dart';
import '../data/sync/sync_service.dart';
import '../data/sync/synced_settings.dart';
import '../data/task_repository.dart';
import 'agenda_marks.dart';
import 'diagnostic_log_service.dart';
import 'last_exit.dart';
import 'performance_monitor.dart';
import 'platform_runtime_native.dart'
    if (dart.library.js_interop) 'platform_runtime_web.dart';

/// Local startup and optional remote startup have independent failure domains.
/// Since build 367 the Supabase client opens alongside the local database and
/// sync starts as soon as both are ready, without waiting for the first frame
/// (the caller's post-frame [openRemote] joins it). A remote failure never
/// delays or breaks the local UI.
class AppRuntime extends ChangeNotifier {
  AppRuntime({
    Future<TaskRepository> Function()? openLocal,
    Future<SupabaseClient?> Function()? openRemote,
    this.beforeSyncStart,
  }) : _openLocal = openLocal ?? openLocalRepository,
       _openRemote = openRemote ?? openSupabase;
  final Future<TaskRepository> Function() _openLocal;
  final Future<SupabaseClient?> Function() _openRemote;
  final void Function(SyncService)? beforeSyncStart;
  TaskRepository? repository;
  SupabaseClient? syncClient;
  SyncService? syncService;
  Object? localError;
  bool remoteFailed = false;
  bool _disposed = false;
  Future<void>? _localOpening;
  Future<void>? _remoteOpening;
  Future<SupabaseClient?>? _clientOpening;
  bool _remoteOpened = false;

  Future<void> open() => _localOpening ??= _open();

  /// «Riprova» after the local database could not be opened.
  Future<void> retryLocal() {
    if (_disposed || localError == null) return open();
    localError = null;
    _localOpening = null;
    notifyListeners();
    return open();
  }

  Future<void> _open() async {
    final timer = Stopwatch()..start();
    // Telemetry must never hold local startup hostage.
    final diagnostics = DiagnosticLogService.instance.initialize().catchError(
      (Object _) {},
    );
    // Build 367: the client (session from secure storage) opens while the
    // local database does; errors surface in [openRemote].
    final client = _clientOpening ??= _openRemote();
    client.ignore();
    try {
      final local = await _openLocal();
      if (_disposed) return;
      repository = local;
      PerformanceMonitor.instance.start();
      final duration = timer.elapsedMilliseconds;
      unawaited(
        diagnostics.then((_) async {
          await PerformanceMonitor.instance.snapshot(
            'startup',
            local.db,
            durationMs: duration,
          );
          // After the startup measure: one platform call, Android 11+ only.
          if (isAndroidPlatform) await LastExitMonitor.record(local.db);
        }),
      );
    } catch (error) {
      localError = error;
    }
    if (!_disposed) notifyListeners();
    // Sync starts as soon as the client is ready, not after the first frame.
    if (repository != null) unawaited(startRemote());
  }

  bool _remoteStarted = false;

  /// The automatic first remote start, once; a retry after a failure is
  /// the user's ([openRemote], «Riprova»).
  Future<void> startRemote() {
    if (_remoteStarted) return _remoteOpening ?? Future.value();
    _remoteStarted = true;
    return openRemote();
  }

  Future<void> openRemote() {
    if (_disposed || repository == null || _remoteOpened) return Future.value();
    return _remoteOpening ??= _openServices().whenComplete(
      () => _remoteOpening = null,
    );
  }

  Future<void> _openServices() async {
    remoteFailed = false;
    if (!_disposed) notifyListeners();
    SyncService? starting;
    try {
      final opening = _clientOpening;
      _clientOpening = null;
      // A retry after a failure opens a new client.
      final client = await (opening ?? _openRemote());
      if (_disposed) return;
      if (client != null) {
        final service = starting = SyncService(repository!.db, client);
        beforeSyncStart?.call(service);
        service.start();
        syncClient = client;
        syncService = service;
      }
      _remoteOpened = true;
    } catch (_) {
      await starting?.dispose();
      remoteFailed = true;
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(syncService?.dispose());
    super.dispose();
  }
}

Future<TaskRepository> openLocalRepository() async {
  final db = AppDatabase();
  try {
    return await _openRepository(db);
  } on Object {
    // A second attempt opens a new connection: never leave this one behind.
    unawaited(db.close().catchError((Object _) {}));
    rethrow;
  }
}

Future<TaskRepository> _openRepository(AppDatabase db) async {
  // Preferences shared by the user's devices (build 352).
  final synced = SyncedSettings.shared = SyncedSettings(db);
  // Highlighted Calendar events (build 353), shown by every view.
  unawaited(AgendaMarks.load(synced));
  AgendaMarks.follow(synced);
  final stored = await (db.select(
    db.appSettings,
  )..where((setting) => setting.key.equals('device_id'))).getSingleOrNull();
  var deviceId = stored?.value;
  if (deviceId == null) {
    try {
      const storage = FlutterSecureStorage();
      deviceId = await storage.read(key: 'device_id') ?? const Uuid().v4();
      await storage.write(key: 'device_id', value: deviceId);
    } on Object {
      deviceId = const Uuid().v4();
    }
    await db
        .into(db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(key: 'device_id', value: deviceId),
        );
  }
  final repository = TaskRepository(db, deviceId: deviceId);
  unawaited(repository.series.load());
  repository.series.follow();
  return repository;
}

Future<SupabaseClient?> openSupabase() async {
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_ANON_KEY');
  if (url.isEmpty || key.isEmpty) return null;
  await Supabase.initialize(
    url: url,
    publishableKey: key,
    postgrestOptions: const PostgrestClientOptions(
      requestTimeout: Duration(seconds: 20),
    ),
    authOptions: const FlutterAuthClientOptions(
      localStorage: SecureSupabaseStorage(),
      autoRefreshToken: true,
    ),
  );
  return Supabase.instance.client;
}
