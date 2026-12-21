part of '../../main.dart';

class BootstrapApp extends StatefulWidget {
  const BootstrapApp({
    this.runtime,
    this.enablePlatformServices = true,
    super.key,
  });
  final AppRuntime? runtime;
  final bool enablePlatformServices;
  @override
  State<BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<BootstrapApp> {
  late final AppRuntime runtime =
      widget.runtime ??
      AppRuntime(
        beforeSyncStart: (service) {
          syncLifecycle?.dispose();
          syncLifecycle = bindSyncToLifecycle(service);
          guardPageUnload(() => service.hasUnsentWork);
        },
      );
  AppLifecycleListener? syncLifecycle;
  bool remoteScheduled = false;

  @override
  void initState() {
    super.initState();
    unawaited(runtime.open());
  }

  @override
  void dispose() {
    syncLifecycle?.dispose();
    runtime.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: runtime,
    builder: (context, _) {
      final repository = runtime.repository;
      if (repository != null) {
        if (!remoteScheduled) {
          remoteScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(runtime.startRemote());
          });
        }
        return TodoApp(
          repository: repository,
          syncClient: runtime.syncClient,
          syncService: runtime.syncService,
          startupError: runtime.remoteFailed,
          onRetryStartup: runtime.openRemote,
          enablePlatformServices: widget.enablePlatformServices,
        );
      }
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: runtime.localError == null
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Impossibile aprire i dati locali. I dati restano '
                          'sul dispositivo.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                      FilledButton(
                        key: const ValueKey('local-retry'),
                        onPressed: runtime.retryLocal,
                        child: const Text('Riprova'),
                      ),
                    ],
                  ),
          ),
        ),
      );
    },
  );
}
