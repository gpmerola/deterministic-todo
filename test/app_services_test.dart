import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/services/app_services.dart';
import 'package:deterministic_todo/ui/shell/app_services_scope.dart';
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  late AppDatabase db;
  late TaskRepository repository;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = TaskRepository(db, deviceId: 'synthetic');
  });

  SupabaseClient client() => SupabaseClient(
    'http://127.0.0.1:1',
    'synthetic-key',
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  test('services are built once from the repository and the test clock', () {
    addTearDown(db.close);
    final services = AppServices(
      repository: repository,
      enablePlatformServices: false,
      clock: () => DateTime(2026, 12, 6, 23, 30),
    );
    addTearDown(services.dispose);
    expect(services.repository, same(repository));
    expect(services.dayClock.today.toString(), '2026-12-06');
    expect(services.dayClock, same(services.dayClock));
    expect(services.quickAdd, same(services.quickAdd));
    expect(services.foregroundJobs, same(services.foregroundJobs));
    // No platform services: no Calendar, no backups, no account services.
    expect(services.agendaAvailable, isFalse);
    expect(services.autoBackup, isNull);
    expect(services.agendaSync, isNull);
    expect(services.cloudBackup, isNull);
    expect(services.syncClient, isNull);
    expect(services.syncService, isNull);
  });

  test('a late account is bound without rebuilding local services', () async {
    addTearDown(db.close);
    final services = AppServices(repository: repository);
    addTearDown(services.dispose);
    final quickAdd = services.quickAdd;
    final remote = client();
    services.bindRemote(remote, null);
    expect(services.syncClient, same(remote));
    expect(services.quickAdd, same(quickAdd));
    // The phone-only services exist on Android alone; this test runs on
    // the host, where they stay absent with or without an account.
    expect(services.agendaSync, isNull);
    expect(services.cloudBackup, isNull);
    services.bindRemote(null, null);
    expect(services.syncClient, isNull);
  });

  testWidgets('the scope keeps one AppServices and notifies on rebinding', (
    tester,
  ) async {
    final remote = (await tester.runAsync(() async => client()))!;
    final seen = <AppServices>[];
    final revisions = <int>[];
    var builds = 0;
    Widget app({SupabaseClient? syncClient, int unrelated = 0}) =>
        AppServicesHost(
          repository: repository,
          syncClient: syncClient,
          enablePlatformServices: false,
          child: Builder(
            key: const ValueKey('reader'),
            builder: (context) {
              builds++;
              final scope = AppServicesScope.of(context);
              seen.add(scope.services);
              revisions.add(scope.remoteRevision);
              expect(AppServicesScope.read(context), same(scope.services));
              return const SizedBox.shrink();
            },
          ),
        );

    await tester.pumpWidget(app());
    expect(builds, 1);
    expect(seen.single.syncClient, isNull);

    await tester.pumpWidget(app(syncClient: remote));
    expect(seen.last, same(seen.first), reason: 'never rebuilt');
    expect(seen.last.syncClient, same(remote));
    expect(revisions, [0, 1]);

    // The same account again: no rebinding.
    await tester.pumpWidget(app(syncClient: remote));
    expect(revisions.last, 1);

    await tester.pumpWidget(app());
    expect(seen.last.syncClient, isNull);
    expect(revisions.last, 2);

    // Removing the host disposes the services it owns.
    final dayClock = seen.first.dayClock;
    await tester.pumpWidget(const SizedBox.shrink());
    expect(() => dayClock.addListener(() {}), throwsFlutterError);
    await tester.runAsync(db.close);
  });
}
