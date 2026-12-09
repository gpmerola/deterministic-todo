import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Calendar extends Mock implements DeviceCalendar {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.deterministic.todo/agenda');
  late AppDatabase db;
  late AgendaService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = AgendaService(db, calendar: _Calendar());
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
          return 1;
        });
    await service.requestCloudSync();
    expect(calls.map((c) => c.method), ['requestCloudSync']);
    expect(calls.single.arguments, isNull);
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
}
