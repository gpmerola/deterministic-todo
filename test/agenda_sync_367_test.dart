import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/synced_settings.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_mirror.dart';
import 'package:deterministic_todo/services/agenda_phone_sync.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/agenda_web_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/sync_server.dart';

class _Calendar extends Mock implements DeviceCalendar {}

const _work = AgendaCalendar(
  id: '12',
  name: 'Lavoro',
  accountName: 'synthetic@example.invalid',
);
const _home = AgendaCalendar(
  id: '7',
  name: 'Casa',
  accountName: 'synthetic@example.invalid',
);

/// Phone with fixed synthetic calendars and events.
class _Phone extends AndroidAgendaService {
  _Phone(super.database) : super(calendar: _Calendar());
  List<AgendaCalendar> list = const [_work, _home];
  List<String> titles = const ['Uno', 'Due', 'Tre'];

  @override
  Future<AgendaAccess> access() async => AgendaAccess.granted;

  @override
  Future<List<AgendaCalendar>> calendars() async => lastCalendars = list;

  @override
  Future<List<AgendaDay>> agendaDays(
    CivilDate first,
    int count, {
    AgendaFilter Function(AgendaFilter user)? filter,
  }) async => [
    AgendaDay(first, [
      for (final (i, title) in titles.indexed)
        AgendaEntry(
          instanceId: 'e$i',
          calendarIds: const ['12'],
          title: title,
          start: DateTime.utc(2026, 12, 11, 9 + i),
          end: DateTime.utc(2026, 12, 11, 10 + i),
          allDay: false,
        ),
    ]),
  ];

  @override
  Future<String?> deviceZoneLabel() async => 'Europe/London';
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  group('calendari visibili condivisi (build 367)', () {
    test('the shared choice wins, by account and name, not by ID', () {
      // The same calendar has another ID on the web copy of another phone.
      const elsewhere = AgendaCalendar(
        id: '99',
        name: 'Lavoro',
        accountName: 'synthetic@example.invalid',
      );
      final key = agendaCalendarShownKey(_work);
      expect(key, agendaCalendarShownKey(elsewhere));
      expect(key, isNot(contains('synthetic')), reason: 'hashed');
      expect(
        hiddenAgendaCalendars([elsewhere, _home], {key: false, '99': true}),
        {'99'},
      );
      expect(hiddenAgendaCalendars([elsewhere], {'99': false}), {'99'});
    });

    test('a change on the phone is shared, an unchanged one is not', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final phone = _Phone(db);
      await phone.calendars();
      await phone.saveCalendarChoices({'12': true, '7': true});
      final settings = SyncedSettings(db);
      expect(
        await settings.readPrefix(agendaCalendarShownPrefix),
        isEmpty,
        reason: 'shown by the system already: nothing to share',
      );
      await phone.saveCalendarChoices({'12': false, '7': true});
      expect(await settings.readPrefix(agendaCalendarShownPrefix), {
        agendaCalendarShownKey(_work): '0',
      });
      expect(await phone.hiddenCalendarIds(), {'12'});
      // Shown again: the shared value follows.
      await phone.saveCalendarChoices({'12': true, '7': true});
      expect(await settings.read(agendaCalendarShownKey(_work)), '1');
      expect(await phone.hiddenCalendarIds(), isEmpty);
    });

    test(
      'the phone shares its pre-367 choices once; the web does not',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await db
            .into(db.appSettings)
            .insert(
              AppSettingsCompanion.insert(
                key: AgendaService.calendarChoicesKey,
                value: '{"12":false,"7":true}',
              ),
            );
        final phone = _Phone(db);
        await phone.calendars();
        await phone.calendarChoices();
        final settings = SyncedSettings(db);
        expect(await settings.readPrefix(agendaCalendarShownPrefix), {
          agendaCalendarShownKey(_work): '0',
          agendaCalendarShownKey(_home): '1',
        });
        // A later local-only change is not adopted again over the shared one.
        await settings.write(agendaCalendarShownKey(_work), '1');
        await phone.calendarChoices();
        expect(await settings.read(agendaCalendarShownKey(_work)), '1');
        expect(await phone.hiddenCalendarIds(), isEmpty);

        final webDb = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(webDb.close);
        final web = WebAgendaService(
          webDb,
          SupabaseClient('http://localhost', 'synthetic'),
        );
        expect(web.adoptsLocalCalendarChoices, isFalse);
      },
    );

    test('the copy lists every calendar, those not shown marked', () {
      final payload = buildAgendaMirror(
        days: const [],
        calendars: const [_work, _home],
        hiddenCalendarIds: const {'7'},
        first: CivilDate(2026, 12, 10),
        count: 1,
        deviceId: 'd',
        zoneLabel: null,
        taskLinks: const {},
      );
      final calendars = payload['calendars']! as List;
      expect(calendars, hasLength(2));
      expect((calendars[0] as Map).containsKey('shown'), isFalse);
      expect((calendars[1] as Map)['shown'], isFalse);
    });

    test('a shared calendar change resends the copy', () {
      expect(
        AgendaPhoneSync.mirrorAffectedBy({agendaCalendarShownKey(_work)}),
        isTrue,
      );
    });
  });

  group('copia del Calendario per differenze (build 367)', () {
    test('only added, changed and removed events', () {
      Map<String, Object?> event(String key, String title) => {
        'instance_key': key,
        'title': title,
      };
      final before = AgendaMirrorEvents.of([
        event('a', 'A'),
        event('b', 'B'),
        event('c', 'C'),
        event('d', 'D'),
      ]);
      final after = AgendaMirrorEvents.of([
        event('a', 'A'),
        event('b', 'B2'),
        event('c', 'C'),
        event('e', 'E'),
      ]);
      final delta = after.deltaFrom(before)!;
      expect([for (final e in delta.upserts) e['instance_key']], ['b', 'e']);
      expect(delta.deletes, ['d']);
      // Round trip of the stored state, digest checked.
      final stored = AgendaMirrorEvents.parse(before.encode())!;
      expect(stored.digest, before.digest);
      expect(AgendaMirrorEvents.parse('{"digest":"x","events":{}}'), isNull);
      // Everything changed: the whole copy instead.
      expect(
        AgendaMirrorEvents.of([event('z', 'Z')]).deltaFrom(before),
        isNull,
      );
    });

    Future<(AgendaMirror Function(), _Phone, SyntheticSyncServer)> setUpPhone(
      AppDatabase db, {
      bool delta = true,
    }) async {
      final server = SyntheticSyncServer()..agendaDelta = delta;
      final client = await server.client();
      addTearDown(client.dispose);
      final phone = _Phone(db);
      var now = DateTime.utc(2026, 12, 10, 10);
      AgendaMirror mirror() {
        now = now.add(const Duration(minutes: 1));
        return AgendaMirror(
          service: phone,
          client: client,
          deviceId: 'd',
          now: () => now,
        );
      }

      return (mirror, phone, server);
    }

    test(
      'after the first whole copy, one changed event travels alone',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final (mirror, phone, server) = await setUpPhone(db);
        final first = mirror();
        expect(await first.upload(), isTrue);
        expect(first.lastDelta, isFalse);
        expect(server.agendaSnapshots, 1);
        expect(server.agendaDigest, isNotNull);

        phone.titles = const ['Uno', 'Due bis', 'Tre'];
        final second = mirror();
        expect(await second.upload(), isTrue);
        expect(second.lastDelta, isTrue);
        expect(server.agendaSnapshots, 1);
        expect(server.agendaDeltas, 1);
        final sent = server.lastAgendaDelta!;
        expect(
          [for (final e in sent['upserts'] as List) (e as Map)['title']],
          ['Due bis'],
        );
        expect(sent['deletes'], isEmpty);
        expect(sent.containsKey('events'), isFalse);
      },
    );

    test('a copy changed elsewhere on the server is replaced whole', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final (mirror, phone, server) = await setUpPhone(db);
      expect(await mirror().upload(), isTrue);
      server.agendaDigest = null; // e.g. an older phone replaced the copy
      phone.titles = const ['Uno', 'Due', 'Quattro'];
      final next = mirror();
      expect(await next.upload(), isTrue);
      expect(next.lastDelta, isFalse);
      expect(server.agendaSnapshots, 2);
      expect(server.agendaDeltas, 0);
    });

    test('a server without the delta function gets whole copies', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final (mirror, phone, server) = await setUpPhone(db, delta: false);
      expect(await mirror().upload(), isTrue);
      phone.titles = const ['Uno'];
      expect(await mirror().upload(), isTrue);
      expect(server.agendaSnapshots, 2);
    });
  });
}
