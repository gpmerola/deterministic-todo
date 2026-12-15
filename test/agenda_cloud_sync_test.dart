import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_backup.dart';
import 'package:deterministic_todo/services/agenda_mirror.dart';
import 'package:deterministic_todo/services/agenda_phone_sync.dart';
import 'package:deterministic_todo/services/agenda_requests.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_server.dart';

class _Calendar extends Mock implements DeviceCalendar {}

/// Counts cloud sync requests; calendar access is granted.
class _Phone extends AndroidAgendaService {
  _Phone(super.database) : super(calendar: _Calendar());
  int cloudSyncs = 0;

  @override
  Future<AgendaAccess> access() async => AgendaAccess.granted;

  final forced = <bool>[];

  @override
  Future<void> requestCloudSync({bool force = false}) async {
    cloudSyncs++;
    forced.add(force);
  }
}

/// Granted phone with a fixed, synthetic calendar content.
class _MirrorPhone extends _Phone {
  _MirrorPhone(super.database);
  String name = 'Synthetic';

  @override
  Future<Set<String>> hiddenCalendarIds() async => const {};

  @override
  Future<List<AgendaCalendar>> calendars() async => [
    AgendaCalendar(
      id: 'c1',
      name: name,
      accountName: 'synthetic',
      writable: true,
    ),
  ];

  @override
  Future<List<AgendaDay>> agendaDays(
    CivilDate first,
    int count, {
    AgendaFilter Function(AgendaFilter user)? filter,
  }) async => [];

  @override
  Future<String?> deviceZoneLabel() async => 'Europe/London';
}

/// Web-like service: remote changes while watched, reloads counted.
class _Watched extends AndroidAgendaService {
  _Watched(super.database) : super(calendar: _Calendar());
  final changes = ValueNotifier<int>(0);
  final watching = <bool>[];
  int reads = 0;

  @override
  ValueListenable<int> get remoteChanges => changes;

  @override
  void watchRemote(bool active) => watching.add(active);

  @override
  bool get writesViaPhone => true;

  @override
  bool get canOpenInSystem => false;

  @override
  Future<AgendaAccess> access() async {
    reads++;
    return AgendaAccess.granted;
  }

  @override
  Future<String?> deviceZoneLabel() async => 'Europe/London';

  @override
  Future<List<AgendaCalendar>> calendars() async => lastCalendars = const [
    AgendaCalendar(id: 'c', name: 'Synthetic', accountName: 'x'),
  ];

  @override
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) async => const [];
}

class _Processor extends AgendaRequestProcessor {
  _Processor(AgendaService service, SupabaseClient client, this.handled)
    : super(service: service, client: client);
  final int handled;

  @override
  Future<int> process() async => handled;

  @override
  Future<int> processIfStale() async => handled;
}

class _Mirror extends AgendaMirror {
  _Mirror(AgendaService service, SupabaseClient client)
    : super(service: service, client: client, deviceId: 'd');

  @override
  Future<bool> upload({bool force = false}) async => true;

  @override
  Future<void> uploadIfStale() async {}
}

class _Backup extends AgendaBackup {
  _Backup(AgendaService service, SupabaseClient client)
    : super(service: service, client: client, deviceId: 'd');

  @override
  Future<AgendaBackupStatus> save({bool force = false}) async =>
      AgendaBackupStatus.unchanged;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.deterministic.todo/agenda');
  late AppDatabase db;
  late AgendaService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = AndroidAgendaService(db, calendar: _Calendar());
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await db.close();
  });

  test('la richiesta di sync arriva al lato nativo senza argomenti', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    await service.requestCloudSync();
    expect(calls.map((c) => c.method), ['requestCloudSync']);
    expect(calls.single.arguments, isNull);
    await service.requestCloudSync(force: true);
    expect(calls.last.arguments, {'force': true});
  });

  test('un rifiuto o un lato nativo assente non diventano errori', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'cloud_sync_failed');
        });
    await expectLater(service.requestCloudSync(), completes);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await expectLater(service.requestCloudSync(), completes);
  });

  for (final (handled, expected) in [(0, 0), (2, 1)]) {
    test('web requests applied: $handled -> $expected cloud sync', () async {
      final client = await SyntheticSyncServer().client();
      addTearDown(client.dispose);
      final phone = _Phone(db);
      AgendaPhoneSync build() => AgendaPhoneSync(
        service: phone,
        client: client,
        deviceId: 'd',
        processor: _Processor(phone, client, handled),
        mirror: _Mirror(phone, client),
        backup: _Backup(phone, client),
      );
      await build().foreground();
      expect(phone.cloudSyncs, expected);
      expect(await build().background('periodic'), 'done');
      expect(phone.cloudSyncs, expected * 2);
    });
  }

  test('an identical copy is not sent again for six hours', () async {
    final server = SyntheticSyncServer();
    final client = await server.client();
    addTearDown(client.dispose);
    final phone = _MirrorPhone(db);
    var now = DateTime.utc(2026, 12, 9, 10);
    AgendaMirror mirror() => AgendaMirror(
      service: phone,
      client: client,
      deviceId: 'd',
      now: () => now,
    );
    expect(await mirror().upload(), isTrue);
    expect(server.agendaSnapshots, 1);
    // A new process (background job) still sees the stored fingerprint.
    final second = mirror();
    expect(await second.upload(), isTrue);
    expect(second.lastSkipped, isTrue);
    expect(server.agendaSnapshots, 1);
    expect(await mirror().upload(force: true), isTrue);
    expect(server.agendaSnapshots, 2);
    phone.name = 'Changed';
    expect(await mirror().upload(), isTrue);
    expect(server.agendaSnapshots, 3);
    now = now.add(AgendaMirror.maxUnchangedAge);
    expect(await mirror().upload(), isTrue);
    expect(server.agendaSnapshots, 4);
  });

  testWidgets('il Calendario aperto chiede a Google di sincronizzare ogni '
      'pochi minuti, solo in primo piano; il trascinamento forza', (
    tester,
  ) async {
    await initializeDateFormatting('it');
    final phone = _MirrorPhone(db);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: phone,
            today: const CivilDate(2026, 12, 9),
            autoSyncEvery: const Duration(minutes: 3),
            syncSettle: const Duration(seconds: 30),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final start = phone.cloudSyncs;
    await tester.pump(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 30));
    expect(phone.cloudSyncs, start + 1);
    expect(phone.forced.last, isFalse);
    await tester.pump(const Duration(minutes: 3));
    expect(phone.cloudSyncs, start + 2);

    // In the background nothing runs.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 10));
    expect(phone.cloudSyncs, start + 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(minutes: 3));
    expect(phone.cloudSyncs, start + 3);

    // The pull is forced past the native throttle.
    await tester.fling(
      find.byType(Scrollable).first,
      const Offset(0, 600),
      1500,
    );
    await tester.pumpAndSettle();
    expect(phone.forced.last, isTrue);

    // Leaving the Calendar stops the timer.
    final left = phone.cloudSyncs;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 10));
    expect(phone.cloudSyncs, left);
  });

  testWidgets('su schermo largo frecce, Oggi e tastiera cambiano periodo', (
    tester,
  ) async {
    await initializeDateFormatting('it');
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final phone = _MirrorPhone(db);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: phone,
            today: const CivilDate(2026, 12, 9),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    String period() =>
        tester.widget<Text>(find.byKey(const ValueKey('agenda-period'))).data!;
    final start = period();
    await tester.tap(find.byKey(const ValueKey('agenda-next')));
    await tester.pumpAndSettle();
    final next = period();
    expect(next, isNot(start));
    await tester.tap(find.byKey(const ValueKey('agenda-previous')));
    await tester.pumpAndSettle();
    expect(period(), start);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(period(), next);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(period(), isNot(start));
    await tester.tap(find.byKey(const ValueKey('agenda-today')));
    await tester.pumpAndSettle();
    expect(period(), start);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sul telefono niente frecce: si scorre come prima', (
    tester,
  ) async {
    await initializeDateFormatting('it');
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: _MirrorPhone(db),
            today: const CivilDate(2026, 12, 9),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda-next')), findsNothing);
    expect(find.byKey(const ValueKey('agenda-today')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the Calendar listens only while shown and reloads on news', (
    tester,
  ) async {
    await initializeDateFormatting('it');
    final service = _Watched(db);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(
            service: service,
            today: const CivilDate(2026, 12, 9),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.watching, [true]);
    final before = service.reads;
    service.changes.value++;
    await tester.pumpAndSettle();
    expect(service.reads, greaterThan(before));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(service.watching, [true, false]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(service.watching, [true, false, true]);
    await tester.pumpWidget(const SizedBox());
    expect(service.watching.last, isFalse);
  });
}
