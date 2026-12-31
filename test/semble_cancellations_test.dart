import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/features/semble/domain/semble_bookings.dart';
import 'package:deterministic_todo/features/semble/domain/semble_cancellations.dart';
import 'package:deterministic_todo/features/semble/services/semble_cancellations.dart';
import 'package:deterministic_todo/features/semble/services/semble_client.dart';
import 'package:deterministic_todo/features/semble/services/semble_layer.dart';
import 'package:deterministic_todo/features/semble/services/semble_settings.dart';
import 'package:deterministic_todo/features/semble/ui/semble_settings_view.dart';
import 'package:deterministic_todo/services/agenda_reminders.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// London wall clock, so the tests hold in any zone.
DateTime _london(int year, int month, int day, int hour, [int minute = 0]) =>
    londonWallClock(DateTime.utc(year, month, day, hour, minute)).toLocal();

SembleSeenVisit _visit(String id, DateTime start) =>
    (id: id, start: start, end: start.add(const Duration(minutes: 30)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('termine di disdetta', () {
    void expectDeadline(DateTime start, DateTime deadline) => expect(
      sembleCancellationDeadline(start).isAtSameMomentAs(deadline),
      isTrue,
      reason: '${sembleCancellationDeadline(start)} invece di $deadline',
    );

    test('24 ore prima, il lunedì entro le 14 del venerdì', () {
      // Wednesday, Monday, Tuesday, Saturday.
      expectDeadline(_london(2027, 1, 6, 11), _london(2027, 1, 5, 11));
      expectDeadline(_london(2027, 1, 4, 10), _london(2027, 1, 1, 14));
      expectDeadline(_london(2027, 1, 5, 10), _london(2027, 1, 4, 10));
      expectDeadline(_london(2027, 1, 2, 15), _london(2027, 1, 1, 15));
    });

    test('ora di Londra anche al cambio dell ora', () {
      // The clocks go back on Sunday 25 October 2026.
      expectDeadline(_london(2026, 10, 25, 10), _london(2026, 10, 24, 10));
      expectDeadline(_london(2026, 10, 26, 9), _london(2026, 10, 23, 14));
    });
  });

  group('visite sparite dal calendario', () {
    final start = _london(2027, 1, 6, 11);
    final deadline = _london(2027, 1, 5, 11);
    final other = _visit('altra', _london(2027, 1, 8, 9));

    List<SembleLateCancellation>? late({
      List<SembleSeenVisit>? present,
      required DateTime seenAt,
      required DateTime now,
    }) => sembleLateCancellations(
      seen: [_visit('v', start), other],
      seenAt: seenAt,
      present: present ?? [other],
      now: now,
    );

    test('entro il termine nessun avviso, oltre sì', () {
      expect(
        late(
          seenAt: deadline.subtract(const Duration(hours: 1)),
          now: deadline,
        ),
        isEmpty,
      );
      final found = late(
        seenAt: deadline.add(const Duration(hours: 2)),
        now: deadline.add(const Duration(hours: 3)),
      )!;
      expect(found.single.visit.id, 'v');
      expect(found.single.certain, isTrue);
    });

    test('vicino al termine l avviso resta in dubbio', () {
      for (final seenAt in [
        deadline.subtract(const Duration(minutes: 10)),
        // The copy itself may be 45 minutes old.
        deadline.add(const Duration(minutes: 30)),
      ]) {
        final found = late(
          seenAt: seenAt,
          now: deadline.add(const Duration(hours: 1)),
        )!;
        expect(found.single.certain, isFalse);
      }
    });

    test('spostata, ricreata o sostituita: nessun avviso', () {
      final seenAt = deadline.add(const Duration(hours: 2));
      final now = deadline.add(const Duration(hours: 3));
      for (final visit in [
        _visit('v', _london(2027, 2, 20, 9)),
        _visit('nuovo-id', start),
      ]) {
        expect(
          late(present: [other, visit], seenAt: seenAt, now: now),
          isEmpty,
        );
      }
    });

    test('annullata all ultimo minuto si avvisa anche dopo l inizio', () {
      final seenAt = start.subtract(const Duration(minutes: 20));
      expect(
        late(seenAt: seenAt, now: start.add(const Duration(minutes: 40))),
        hasLength(1),
      );
      expect(
        late(seenAt: seenAt, now: start.add(const Duration(hours: 4))),
        isEmpty,
      );
    });

    test('calendario vuoto o troppe visite sparite: letto male', () {
      final now = deadline.add(const Duration(hours: 3));
      expect(late(present: const [], seenAt: deadline, now: now), isNull);
      expect(
        sembleLateCancellations(
          seen: [
            for (var i = 0; i < 6; i++)
              _visit('v$i', start.add(Duration(hours: i))),
            other,
          ],
          seenAt: deadline,
          present: [other],
          now: now,
        ),
        isNull,
      );
    });
  });

  group('controllo in background', () {
    late AppDatabase database;
    late _Agenda agenda;
    late SembleSettings settings;
    final sent = <List<Object?>>[];
    final start = _london(2027, 1, 6, 11);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      database = AppDatabase.forTesting(NativeDatabase.memory());
      agenda = _Agenda(database);
      settings = SembleSettings();
      sent.clear();
      messenger.setMockMethodCallHandler(AgendaReminders.channel, (call) async {
        if (call.method != 'notifySembleCancellations') return null;
        final events =
            (call.arguments as Map<Object?, Object?>)['events']!
                as List<Object?>;
        sent.add(events);
        return events.length;
      });
    });
    tearDown(() async {
      messenger.setMockMethodCallHandler(AgendaReminders.channel, null);
      await database.close();
    });

    Future<void> check(DateTime at) =>
        SembleCancellations(agenda, settings: settings).check(now: () => at);

    test('avvisa una volta, senza titolo; le ricette non contano', () async {
      agenda.visits = [
        _event('v', start, title: 'Paziente segreto 30'),
        _event('ricetta', start, title: 'Repeat prescription'),
        _event('altra', _london(2027, 1, 8, 9)),
      ];
      await check(_london(2027, 1, 5, 14));
      expect(sent, isEmpty, reason: 'la prima lettura è solo il confronto');
      final stored = await const FlutterSecureStorage().read(
        key: 'semble_seen_visits',
      );
      expect(stored, isNot(contains('segreto')));
      expect((await settings.seenVisits())!.visits, hasLength(2));

      agenda.visits = [_event('altra', _london(2027, 1, 8, 9))];
      await check(_london(2027, 1, 5, 15));
      final event = sent.single.single! as Map<Object?, Object?>;
      expect(event.keys.toSet(), {'id', 'start', 'visitEnd', 'end', 'certain'});
      expect(event['start'], start.millisecondsSinceEpoch);
      expect(event['certain'], isTrue);
      expect('$event', isNot(contains('segreto')));

      await check(_london(2027, 1, 5, 16));
      expect(sent, hasLength(1));
    });

    test('se la notifica fallisce si riprova', () async {
      agenda.visits = [
        _event('v', start),
        _event('altra', _london(2027, 1, 8, 9)),
      ];
      await check(_london(2027, 1, 5, 14));
      agenda.visits = [_event('altra', _london(2027, 1, 8, 9))];
      messenger.setMockMethodCallHandler(
        AgendaReminders.channel,
        (_) async => throw PlatformException(code: 'x'),
      );
      await check(_london(2027, 1, 5, 15));
      expect((await settings.seenVisits())!.visits, hasLength(2));
    });

    test('spento non legge e dimentica le visite viste', () async {
      agenda.visits = [_event('v', start)];
      await check(_london(2027, 1, 5, 14));
      await settings.setCancellationAlerts(false);
      expect(await settings.seenVisits(), isNull);
      await check(_london(2027, 1, 5, 15));
      expect(await settings.seenVisits(), isNull);
    });
  });

  group('annullate lette con la chiave API', () {
    final today = const CivilDate(2027, 1, 5);
    final now = _london(2027, 1, 5, 9);
    final kept = _london(2027, 1, 7, 10);
    final gone = _london(2027, 1, 6, 10, 30);
    final unpaid = _london(2027, 1, 7, 15);

    Future<List<AgendaEntry>> shown({required bool history}) async {
      FlutterSecureStorage.setMockInitialValues({});
      final settings = SembleSettings();
      await settings.save(key: 'k', userId: 'user1', doctorName: 'Test');
      Map<String, Object?> booking(
        String start,
        String end, {
        bool deleted = false,
        String status = 'confirmed',
      }) => {
        'start': start,
        'end': end,
        'deleted': deleted,
        'status': status,
        'doctorName': 'Dr Test',
        'appointment': {'title': 'Follow-up Consultation (30 min)'},
      };
      final layer = SembleLayer(
        settings: settings,
        client: SembleClient(
          client: MockClient((request) async {
            final query =
                (jsonDecode(request.body) as Map<String, Object?>)['query']!
                    as String;
            Map<String, Object?> body;
            if (query.contains('includeDeleted') && !history) {
              body = {
                'errors': [
                  {
                    'message': 'no',
                    'extensions': {'code': 'FORBIDDEN'},
                  },
                ],
              };
            } else if (query.contains('bookings')) {
              body = {
                'data': {
                  'bookings': {
                    'data': [
                      booking(
                        '2027-01-07T10:00:00.000Z',
                        '2027-01-07T10:45:00.000Z',
                      ),
                      if (history) ...[
                        booking(
                          '2027-01-06T10:30:00.000Z',
                          '2027-01-06T11:15:00.000Z',
                          deleted: true,
                        ),
                        booking(
                          '2027-01-07T15:00:00.000Z',
                          '2027-01-07T15:45:00.000Z',
                          deleted: true,
                          status: 'pending',
                        ),
                      ],
                    ],
                  },
                },
              };
            } else if (query.contains('availabilitySlots')) {
              body = {
                'data': {
                  'availabilitySlots': {'data': <Object?>[]},
                },
              };
            } else {
              body = {
                'data': {
                  'availabilityRules': {'data': <Object?>[]},
                },
              };
            }
            return http.Response(jsonEncode(body), 200);
          }),
        ),
      );
      await layer.refresh(today: today, now: () => now);
      expect(layer.bookingsSource, SembleBookingsSource.api);
      expect(layer.bookingCount, 1, reason: 'le annullate non si contano');
      AgendaEntry copy(String id, DateTime start) => AgendaEntry(
        instanceId: id,
        calendarIds: const ['semble'],
        title: "Follow-up 30'",
        start: start,
        end: start.add(const Duration(minutes: 30)),
        allDay: false,
      );
      final merged = [
        copy('gone', gone),
        copy('kept', kept),
        copy('oltre', _london(2027, 3, 1, 10)),
      ];
      final adjust = layer.adjustEntries(
        const [AgendaCalendar(id: 'semble', name: 'Semble', accountName: '')],
        const {},
        now: () => now,
      );
      return adjust!(merged);
    }

    test('la copia Google sparisce e resta la voce barrata', () async {
      final entries = await shown(history: true);
      final ids = [for (final entry in entries) entry.instanceId];
      expect(ids, containsAll(['kept', 'oltre']));
      expect(ids, isNot(contains('gone')));
      final cancelled = entries.where((entry) => entry.cancelled).toList();
      expect(cancelled.single.start.isAtSameMomentAs(gone), isTrue);
      expect(cancelled.single.title, startsWith('Annullata'));
      expect(
        entries.any((entry) => entry.start.isAtSameMomentAs(unpaid)),
        isFalse,
        reason: 'mai pagata: non era una visita',
      );
    });

    test('se Semble rifiuta le annullate non si nasconde nulla', () async {
      final entries = await shown(history: false);
      expect([
        for (final entry in entries) entry.instanceId,
      ], containsAll(['gone', 'kept', 'oltre']));
    });
  });

  testWidgets('l interruttore si salva', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final settings = SembleSettings();
    await settings.save(key: 'k', userId: 'user1');
    await tester.pumpWidget(
      MaterialApp(
        home: SembleSettingsView(
          settings: settings,
          layer: SembleLayer(settings: settings),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('semble-cancellation-alerts'));
    await tester.scrollUntilVisible(toggle, 200);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await settings.cancellationAlerts(), isFalse);
  });
}

AgendaSourceEvent _event(
  String id,
  DateTime start, {
  String title = "Follow-up 30'",
}) => AgendaSourceEvent(
  instanceId: id,
  calendarId: 'semble',
  title: title,
  start: start,
  end: start.add(const Duration(minutes: 30)),
  allDay: false,
);

class _Agenda extends AndroidAgendaService {
  _Agenda(super.database);

  List<AgendaSourceEvent> visits = const [];

  @override
  Future<AgendaAccess> access() async => AgendaAccess.granted;

  @override
  Future<List<AgendaCalendar>> calendars() async => const [
    AgendaCalendar(id: 'semble', name: 'Semble', accountName: ''),
  ];

  @override
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) async => visits;
}
