import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/sync/sync_service.dart';
import '../../data/task_repository.dart';
import '../../services/app_services.dart';

/// Builds the app's [AppServices] from what bootstrap opened and keeps them
/// for the life of the app. When remote startup completes (or is retried)
/// the account-bound services are rebuilt and dependents are notified.
class AppServicesHost extends StatefulWidget {
  const AppServicesHost({
    required this.repository,
    required this.child,
    this.syncClient,
    this.syncService,
    this.enablePlatformServices = true,
    this.clock,
    super.key,
  });

  final TaskRepository repository;
  final SupabaseClient? syncClient;
  final SyncService? syncService;
  final bool enablePlatformServices;
  final DateTime Function()? clock;
  final Widget child;

  @override
  State<AppServicesHost> createState() => _AppServicesHostState();
}

class _AppServicesHostState extends State<AppServicesHost> {
  late final services = AppServices(
    repository: widget.repository,
    enablePlatformServices: widget.enablePlatformServices,
    clock: widget.clock,
    syncClient: widget.syncClient,
    syncService: widget.syncService,
  );
  var remoteRevision = 0;

  @override
  void initState() {
    super.initState();
    services; // Built with the tree, before the first widget asks.
  }

  @override
  void didUpdateWidget(covariant AppServicesHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncService != widget.syncService ||
        oldWidget.syncClient != widget.syncClient) {
      services.bindRemote(widget.syncClient, widget.syncService);
      remoteRevision++;
    }
  }

  @override
  void dispose() {
    services.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppServicesScope(
    services: services,
    remoteRevision: remoteRevision,
    child: widget.child,
  );
}

/// Gives the widgets below the app's services. No library: a plain
/// [InheritedWidget].
class AppServicesScope extends InheritedWidget {
  const AppServicesScope({
    required this.services,
    required this.remoteRevision,
    required super.child,
    super.key,
  });

  final AppServices services;

  /// Grows each time the account-bound services were rebuilt.
  final int remoteRevision;

  /// Rebuilds the caller when the account-bound services change.
  static AppServicesScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppServicesScope>()!;

  /// For `initState` and callbacks: no dependency is registered.
  static AppServices read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppServicesScope>()!.services;

  @override
  bool updateShouldNotify(AppServicesScope oldWidget) =>
      remoteRevision != oldWidget.remoteRevision ||
      !identical(services, oldWidget.services);
}
