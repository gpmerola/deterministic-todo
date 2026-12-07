part of '../main.dart';

/// Which tab of [MaintenanceView] opens first.
enum MaintenanceTab { undated, history, sync }

/// Attività senza data, Storico attività and the sync queue in one page
/// (build 361). The trash stays on its own.
class MaintenanceView extends StatelessWidget {
  const MaintenanceView({
    required this.repository,
    this.syncService,
    this.initial = MaintenanceTab.undated,
    super.key,
  });

  final TaskRepository repository;

  /// Without an account there is no queue to show: two tabs only.
  final SyncService? syncService;
  final MaintenanceTab initial;

  @override
  Widget build(BuildContext context) {
    final sync = syncService;
    final tabs = [
      MaintenanceTab.undated,
      MaintenanceTab.history,
      if (sync != null) MaintenanceTab.sync,
    ];
    final start = tabs.indexOf(initial);
    return DefaultTabController(
      length: tabs.length,
      initialIndex: start < 0 ? 0 : start,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Manutenzione'),
          bottom: TabBar(
            tabs: [
              const Tab(
                key: ValueKey('maintenance-tab-undated'),
                text: 'Senza data',
              ),
              const Tab(
                key: ValueKey('maintenance-tab-history'),
                text: 'Storico',
              ),
              if (sync != null)
                const Tab(
                  key: ValueKey('maintenance-tab-sync'),
                  text: 'Sincronizzazione',
                ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            UndatedTasksView(
              repository: repository,
              syncService: sync,
              embedded: true,
            ),
            ActivityHistoryView(repository: repository, embedded: true),
            if (sync != null)
              SyncIssuesView(
                repository: repository,
                service: sync,
                embedded: true,
              ),
          ],
        ),
      ),
    );
  }
}
