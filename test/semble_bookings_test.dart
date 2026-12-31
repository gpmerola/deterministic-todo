import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/private_earnings.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/features/semble/domain/semble_availability.dart';
import 'package:deterministic_todo/features/semble/domain/semble_bookings.dart';
import 'package:deterministic_todo/features/semble/services/semble_service.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/services/private_earnings_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

// Synthetic bookings shaped like Semble's: clinic wall-clock digits
// labelled Z; no real data.
String semble(DateTime instant) {
  final utc = instant.toUtc();
  final digits = londonSummerTime(utc)
      ? utc.add(const Duration(hours: 1))
      : utc;
  return digits.toIso8601String();
}

Map<String, Object?> booking(
  DateTime start, {
  int minutes = 30,
  bool deleted = false,
  String doctor = 'Dr Test Merola',
  String type = 'Follow-up 30',
  bool arrived = false,
  bool dna = false,
}) => {
  'start': semble(start),
  'end': semble(start.add(Duration(minutes: minutes))),
  'deleted': deleted,
  'doctorName': doctor,
  'appointment': {'title': type},
  'bookingJourney': {
    'arrived': arrived ? semble(start) : null,
    'consultation': null,
    'departed': null,
    'dna': dna ? semble(start) : null,
  },
};

SembleBooking parsed(Map<String, Object?> json) =>
    SembleBooking.fromJson(json)!;

AgendaEntry visit(String title, DateTime start, {String id = 'v'}) =>
    AgendaEntry(
      instanceId: id,
      calendarIds: const ['semble'],
      title: title,
      start: start,
      end: start.add(const Duration(minutes: 30)),
      allDay: false,
    );

final at10 = DateTime(2026, 10, 5, 10);

void main() {
  group('esiti', () {
    test('il percorso in reception dà l esito', () {
      expect(
        parsed(booking(at10, arrived: true)).outcome,
        SembleOutcome.attended,
      );
      expect(parsed(booking(at10, dna: true)).outcome, SembleOutcome.dna);
      expect(
        parsed(booking(at10, deleted: true)).outcome,
        SembleOutcome.cancelled,
      );
      expect(parsed(booking(at10)).outcome, SembleOutcome.unknown);
      expect(parsed(booking(at10)).start, at10);
      expect(SembleBooking.fromJson({'start': null}), isNull);
    });

    test('le cifre di Semble sono ora di Londra, anche con Z', () {
      // 10:00 in London is 09:00 UTC in BST and 10:00 UTC in winter; the
      // phone shows it in its own zone (11:00 in Rome).
      final summer = DateTime.utc(2026, 10, 23, 9).toLocal();
      for (final text in [
        '2026-10-23T10:00:00.000Z',
        '2026-10-23T10:00:00.000',
        '2026-10-23 10:00:00',
        '${DateTime.utc(2026, 10, 23, 10).millisecondsSinceEpoch}',
      ]) {
        expect(
          SembleBooking.fromJson({'start': text})!.start,
          summer,
          reason: text,
        );
      }
      expect(
        SembleBooking.fromJson({'start': '2026-11-10T10:00:00.000Z'})!.start,
        DateTime.utc(2026, 11, 10, 10).toLocal(),
      );
      // Around the changes (25 October 2026, 28 March 2027 at 01:00 UTC).
      expect(
        SembleBooking.fromJson({'start': '2026-10-25T00:30:00.000Z'})!.start,
        DateTime.utc(2026, 10, 24, 23, 30).toLocal(),
      );
      expect(
        SembleBooking.fromJson({'start': '2026-10-25T09:00:00.000Z'})!.start,
        DateTime.utc(2026, 10, 25, 9).toLocal(),
      );
      expect(
        SembleBooking.fromJson({'start': '2027-03-28T09:00:00.000Z'})!.start,
        DateTime.utc(2027, 3, 28, 8).toLocal(),
      );
      expect(
        SembleBooking.fromJson({'start': '2027-03-27T09:00:00.000Z'})!.start,
        DateTime.utc(2027, 3, 27, 9).toLocal(),
      );
      // A real offset is still an instant.
      expect(
        SembleBooking.fromJson({'start': '2026-10-23T11:00:00+01:00'})!.start,
        DateTime.utc(2026, 10, 23, 10).toLocal(),
      );
    });

    test('DNA e cancellate escono dai totali e restano visibili', () {
      final now = DateTime(2026, 10, 12, 18);
      final dna = visit('Follow-up 30', at10, id: 'a');
      final done = visit(
        'Follow-up 30',
        at10.add(const Duration(days: 1)),
        id: 'b',
      );
      final gone = visit(
        'Follow-up 30',
        at10.add(const Duration(days: 2)),
        id: 'c',
      );
      final outcomes = {
        'a': SembleOutcome.dna,
        'b': SembleOutcome.attended,
        'c': SembleOutcome.cancelled,
      };
      final result = estimatePrivateEarnings(
        [dna, done, gone],
        now,
        outcome: (entry) => outcomes[entry.instanceId]!,
      );
      expect(result.pence, PrivateFee.followUp30.pence);
      expect(result.dna.single.fee, PrivateFee.followUp30);
      expect(result.dna.single.start, at10);
      expect(result.cancelled, hasLength(1));
      expect(result.sembleMatched, (matched: 3, checked: 3));
      final plain = estimatePrivateEarnings([dna, done, gone], now);
      expect(plain.pence, 3 * PrivateFee.followUp30.pence);
      expect(plain.sembleMatched, isNull);
    });
  });

  test('stima dalle prenotazioni: tipi Semble, copie del calendario tolte', () {
    final now = DateTime(2026, 10, 23, 12);
    final day = DateTime(2026, 10, 23);
    DateTime h(int hour, [int minute = 0]) =>
        day.add(Duration(hours: hour, minutes: minute));
    Map<String, Object?> typed(
      DateTime start,
      int minutes,
      String type, {
      bool deleted = false,
      bool dna = false,
      bool arrived = false,
    }) => booking(
      start,
      minutes: minutes,
      type: type,
      deleted: deleted,
      dna: dna,
      arrived: arrived,
    );
    final bookings = [
      typed(h(10), 30, 'Follow-up Consultation (15 min)', arrived: true),
      typed(h(11), 45, 'Follow-up Consultation - 30 min (PLE)', dna: true),
      typed(h(17, 30), 75, 'Initial Consultation (Adult) (60 min)'),
      // Moved in place: the deleted copy is not a cancellation.
      typed(
        h(17, 30),
        75,
        'Initial Consultation (Adult) (60 min)',
        deleted: true,
      ),
      typed(h(19), 30, 'Follow-up Consultation (15 min)', deleted: true),
    ].map(parsed).toList();
    AgendaEntry entry(String id, String calendar, String title, DateTime at) =>
        AgendaEntry(
          instanceId: id,
          calendarIds: [calendar],
          title: title,
          start: at,
          end: at.add(const Duration(minutes: 30)),
          allDay: false,
        );
    final result = estimateWithSembleBookings(
      calendarEntries: [
        entry('ical', 'semble', 'Follow-up 15', h(10)),
        // A copy of a booking in a calendar named otherwise.
        entry('opuk', 'opuk', 'Prima visita 60 min', h(17, 30)),
        entry('heydoc', 'heydoc', 'Follow-up 15 min', h(14)),
      ],
      bookings: bookings,
      sembleCalendarIds: const {'semble'},
      now: now,
    );
    expect(result.counts, {PrivateFee.followUp15: 1});
    expect(result.scheduledCounts, {
      PrivateFee.initial: 1,
      PrivateFee.followUp15: 1,
    });
    expect(result.dna.single.fee, PrivateFee.followUp30);
    expect(result.cancelled.single.start, h(19));
    expect(result.sembleVisits, 4);
  });

  test('cancellate e pagamenti mancanti fuori dai totali (build 422)', () {
    final now = DateTime(2026, 10, 12, 18);
    DateTime day(int value) => DateTime(2026, 10, value, 10);
    AgendaEntry copy(String id, DateTime at) => AgendaEntry(
      instanceId: id,
      calendarIds: const ['heydoc'],
      title: 'Follow-up 30 min',
      start: at,
      end: at.add(const Duration(minutes: 45)),
      allDay: false,
    );
    final result = estimateWithSembleBookings(
      calendarEntries: [copy('a', day(5)), copy('b', day(20))],
      bookings: [
        parsed({
          ...booking(day(5), deleted: true),
          'cancelledAt': semble(day(4)),
        }),
        parsed({...booking(day(20)), 'status': 'pending'}),
        parsed({...booking(day(6)), 'status': 'failed'}),
        // Seen by the clinic: the payment status no longer matters.
        parsed({...booking(day(7), arrived: true), 'status': 'pending'}),
        parsed({...booking(day(8)), 'status': 'confirmed'}),
        parsed(booking(day(9), type: 'Repeat prescription')),
        parsed(booking(day(21))),
      ],
      sembleCalendarIds: const {'semble'},
      now: now,
    );
    // The heydoc copies of the cancelled and unpaid bookings stay out.
    expect(result.counts, {
      PrivateFee.followUp30: 2,
      PrivateFee.prescription: 1,
    });
    expect(result.scheduledCounts, {PrivateFee.followUp30: 1});
    expect(result.cancelled.single.cancelledAt, day(4));
    expect(result.incomplete.map((v) => v.start), [day(6), day(20)]);
  });

  group('client', () {
    http.Response reply(List<Object?> data, {bool more = false}) =>
        http.Response(
          jsonEncode({
            'data': {
              'bookings': {
                'data': data,
                'pageInfo': {'hasMore': more},
              },
            },
          }),
          200,
        );
    Future<List<SembleBooking>> history(SembleClient client) => client.bookings(
      key: 'k',
      first: const CivilDate(2026, 10, 1),
      last: const CivilDate(2026, 10, 31),
      doctorName: 'merola',
      history: true,
      maxPages: 2,
    );

    test('la verifica del codice paziente dice solo sì, no o nulla '
        '(build 434)', () async {
      final bodies = <Map<String, Object?>>[];
      Future<bool?> check(List<Object?> data) => SembleClient(
        client: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, Object?>);
          return reply(data);
        }),
      ).readsPatientCode('k', const CivilDate(2026, 7, 2));
      expect(
        await check([
          {'patientId': null},
          {'patientId': 'p1'},
        ]),
        isTrue,
      );
      expect(
        await check([
          {'patientId': null},
        ]),
        isFalse,
      );
      expect(await check([]), isNull);
      expect(bodies, hasLength(3));
      expect(bodies.first['query'], isNot(contains('patient {')));
      expect(bodies.first['variables'], {
        'range': {'start': '2026-07-02', 'end': '2026-07-09'},
      });
    });

    test('le cancellate si chiedono solo con history', () async {
      final queries = <String>[];
      final client = SembleClient(
        client: MockClient((request) async {
          queries.add((jsonDecode(request.body) as Map)['query'] as String);
          return reply([
            booking(at10, deleted: true),
            {...booking(at10, deleted: true), 'doctorName': null},
          ]);
        }),
      );
      // Without a clinician it may be a colleague's cancellation.
      expect(await history(client), hasLength(1));
      expect(queries.single, contains('includeDeleted: true'));
      expect(queries.single, contains('status cancelledAt'));
      for (final forbidden in ['patient', 'comments', 'cancellationReason']) {
        expect(queries.single, isNot(contains(forbidden)));
      }
      await client.bookings(
        key: 'k',
        first: const CivilDate(2026, 10, 1),
        last: const CivilDate(2026, 10, 31),
      );
      expect(queries.last, isNot(contains('includeDeleted')));
      expect(queries.last, isNot(contains('cancelledAt')));
    });

    test('una visita attiva senza medico non è del medico; se Semble non '
        'nomina nessuno le visite restano (build 429)', () async {
      final unassigned = {...booking(at10), 'doctorName': null};
      Future<List<SembleBooking>> read(List<Object?> data) =>
          history(SembleClient(client: MockClient((_) async => reply(data))));
      final at11 = at10.add(const Duration(hours: 1));
      expect((await read([unassigned, booking(at11)])).map((b) => b.start), [
        at11,
      ]);
      // Even when only colleagues are named.
      expect(
        await read([unassigned, booking(at11, doctor: 'Dr Other')]),
        isEmpty,
      );
      expect(
        await read([
          unassigned,
          {...unassigned, 'doctorName': ' '},
          {...unassigned, 'deleted': true},
        ]),
        hasLength(2),
      );
    });

    test('tre pagine insieme, in ordine, e le pagine oltre la fine non contano '
        '(build 425)', () async {
      var open = 0, most = 0;
      final client = SembleClient(
        client: MockClient((request) async {
          final query = (jsonDecode(request.body) as Map)['query'] as String;
          final page = int.parse(
            RegExp(r'page: (\d+)').firstMatch(query)!.group(1)!,
          );
          open++;
          if (open > most) most = open;
          // The first page answers last.
          await Future<void>.delayed(Duration(milliseconds: 40 - 10 * page));
          open--;
          if (page == 3) return http.Response('oltre la fine', 500);
          return reply([
            booking(at10.add(Duration(days: page))),
          ], more: page == 1);
        }),
      );
      final bookings = await client.bookings(
        key: 'k',
        first: const CivilDate(2026, 10, 1),
        last: const CivilDate(2026, 10, 31),
        doctorName: 'merola',
        history: true,
        together: 3,
      );
      expect(most, 3);
      expect(bookings.map((b) => b.start), [
        at10.add(const Duration(days: 1)),
        at10.add(const Duration(days: 2)),
      ]);
    });

    test('una lista tagliata non passa per completa', () async {
      final client = SembleClient(
        client: MockClient((_) async => reply([booking(at10)], more: true)),
      );
      await expectLater(history(client), throwsA(isA<SembleException>()));
    });

    test(
      'legge solo campi senza pazienti, filtra per cognome e pagina',
      () async {
        final queries = <String>[];
        final client = SembleClient(
          client: MockClient((request) async {
            final query = (jsonDecode(request.body) as Map)['query'] as String;
            queries.add(query);
            final page = queries.length;
            return http.Response(
              jsonEncode({
                'data': {
                  'bookings': {
                    'data': [
                      booking(at10.add(Duration(days: page))),
                      booking(at10, doctor: 'Dr Other'),
                    ],
                    'pageInfo': {'hasMore': page < 2},
                  },
                },
              }),
              200,
            );
          }),
        );
        final bookings = await client.bookings(
          key: 'k',
          first: const CivilDate(2026, 10, 1),
          last: const CivilDate(2026, 10, 31),
          doctorName: 'merola',
        );
        expect(bookings, hasLength(2));
        expect(queries, hasLength(2));
        for (final query in queries) {
          expect(query, contains('start: "2026-10-01", end: "2026-11-01"'));
          for (final forbidden in [
            'patient',
            'comments',
            'reference',
            'cancellationReason',
            'mutation',
            'room',
          ]) {
            expect(query, isNot(contains(forbidden)));
          }
        }
        expect(queries.last, contains('page: 2'));
      },
    );
  });

  group('stima', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('con chiave e cognome la stima usa gli esiti Semble', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final settings = SembleSettings();
      await settings.save(key: 'k', userId: 'u1', doctorName: 'Merola');
      final service = PrivateEarningsService(
        _Agenda(db),
        semble: settings,
        client: SembleClient(
          client: MockClient(
            (_) async => http.Response(
              jsonEncode({
                'data': {
                  'bookings': {
                    'data': [booking(at10, dna: true)],
                    'pageInfo': {'hasMore': false},
                  },
                },
              }),
              200,
            ),
          ),
        ),
      );
      final result = await service.load(now: DateTime(2026, 10, 12, 18));
      expect(result.pence, 0);
      expect(result.dna.single.fee, PrivateFee.followUp30);
      // The heydoc visit is not a Semble one and is left as it is.
      expect(result.scheduledPence, PrivateFee.followUp15.pence);
      expect(result.sembleVisits, 1);
      expect(result.sembleProblem, isNull);
    });

    test(
      'senza rete resta l ultima stima fatta con Semble (build 425)',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final settings = SembleSettings();
        await settings.save(key: 'k', userId: 'u1', doctorName: 'Merola');
        var online = true;
        final service = PrivateEarningsService(
          _Agenda(db),
          semble: settings,
          client: SembleClient(
            client: MockClient((_) async {
              if (!online) throw const SocketExceptionLike();
              return http.Response(
                jsonEncode({
                  'data': {
                    'bookings': {
                      'data': [booking(at10, dna: true)],
                      'pageInfo': {'hasMore': false},
                    },
                  },
                }),
                200,
              );
            }),
          ),
        );
        final now = DateTime(2026, 10, 12, 18);
        expect(service.last(now), isNull);
        final first = await service.load(now: now);
        expect(service.last(now), same(first));
        expect(service.last(DateTime(2026, 9)), isNull);
        online = false;
        final offline = await service.load(
          now: now.add(const Duration(hours: 1)),
        );
        // Not the calendar copy, which would count the missed visit.
        expect(offline.dna, hasLength(1));
        expect(offline.asOf, now);
        expect(offline.sembleProblem, contains('non raggiungibile'));
      },
    );

    test('se Semble rifiuta le cancellate i totali restano', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final settings = SembleSettings();
      await settings.save(key: 'k', userId: 'u1', doctorName: 'Merola');
      final service = PrivateEarningsService(
        _Agenda(db),
        semble: settings,
        client: SembleClient(
          client: MockClient((request) async {
            final refused = request.body.contains('includeDeleted');
            return http.Response(
              jsonEncode(
                refused
                    ? {
                        'errors': [
                          {'message': 'Cannot query field'},
                        ],
                      }
                    : {
                        'data': {
                          'bookings': {
                            'data': [booking(at10)],
                            'pageInfo': {'hasMore': false},
                          },
                        },
                      },
              ),
              200,
            );
          }),
        ),
      );
      final result = await service.load(now: DateTime(2026, 10, 12, 18));
      expect(result.pence, PrivateFee.followUp30.pence);
      expect(result.sembleVisits, 1);
      expect(result.sembleProblem, contains('cancellate'));
    });

    test(
      'senza cognome o con Semble irraggiungibile resta la stima di oggi',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final settings = SembleSettings();
        await settings.save(key: 'k', userId: 'u1');
        var calls = 0;
        final service = PrivateEarningsService(
          _Agenda(db),
          semble: settings,
          client: SembleClient(
            client: MockClient((_) async {
              calls++;
              throw const SocketExceptionLike();
            }),
          ),
        );
        final now = DateTime(2026, 10, 12, 18);
        final unnamed = await service.load(now: now);
        expect(unnamed.pence, PrivateFee.followUp30.pence);
        expect(unnamed.sembleProblem, contains('cognome'));
        expect(calls, 0);

        await settings.save(key: null, userId: 'u1', doctorName: 'Merola');
        final offline = await service.load(now: now);
        expect(offline.pence, PrivateFee.followUp30.pence);
        expect(offline.sembleMatched, isNull);
        expect(offline.sembleProblem, contains('non raggiungibile'));
        // Three pages asked together (build 425).
        expect(calls, 3);
      },
    );
  });

  group('calendario', () {
    const calendars = [
      AgendaCalendar(id: 'semble', name: 'Semble', accountName: ''),
      AgendaCalendar(id: 'kcl', name: 'KCL', accountName: ''),
    ];
    final at11 = at10.add(const Duration(hours: 1));
    List<AgendaEntry> adjust(
      List<SembleBooking> bookings,
      List<AgendaEntry> merged, {
      Set<String> hidden = const {},
      DateTime? now,
    }) => sembleAdjustEntries(
      bookings: bookings,
      merged: merged,
      calendars: calendars,
      hiddenCalendarIds: hidden,
      // After every fixture unless a test says otherwise: no cancelled
      // outline left to show.
      now: now ?? DateTime.utc(2100),
    );

    test('una prenotazione annullata resta come sagoma finché non finisce', () {
      final noon = at11.add(const Duration(hours: 1));
      final bookings = [
        parsed(booking(noon, type: 'Follow-up 30', deleted: true)),
        // Also cancelled, but a live booking took its minute.
        parsed(booking(at11, deleted: true)),
        parsed(booking(at11, type: 'Prima visita')),
      ];
      final before = adjust(bookings, const [], now: at10);
      final ghost = before.singleWhere((e) => e.isSembleCancelled);
      expect(ghost.cancelled, isTrue);
      expect(ghost.copyWith(end: ghost.end).cancelled, isTrue);
      expect(ghost.isSembleBooking, isTrue);
      expect(ghost.title, 'Annullata · Follow-up 30');
      expect(ghost.start, noon);
      // Not busy: the freed time is bookable again.
      expect(agendaBusyMinutes([ghost], CivilDate.fromDateTime(noon)), isEmpty);
      final after = adjust(
        bookings,
        const [],
        now: noon.add(const Duration(hours: 1)),
      );
      expect(after.where((e) => e.isSembleCancelled), isEmpty);
    });

    test('aggiunge solo le prenotazioni non ancora arrivate', () {
      final merged = [visit('Follow-up 30 · M.R.', at10)];
      final entries = adjust([
        parsed(booking(at10)),
        parsed(booking(at11, type: 'Prima visita')),
        parsed(booking(at11, type: 'Prima visita')),
        parsed(booking(at11.add(const Duration(hours: 1)), deleted: true)),
      ], merged);
      expect(entries, hasLength(2));
      expect(entries.first, same(merged.single));
      final added = entries.last;
      expect(added.isSembleBooking, isTrue);
      expect(added.title, 'Prima visita');
      expect(added.start, at11);
      expect(added.calendarIds, ['semble']);
      expect(added.isOrganizer, isFalse);
      // Any timed event in the same minute hides it.
      final kcl = AgendaEntry(
        instanceId: 'k',
        calendarIds: const ['kcl'],
        title: 'Meeting',
        start: at10,
        end: at11,
        allDay: false,
      );
      expect(adjust([parsed(booking(at10))], [kcl]), [kcl]);
      // Semble calendar hidden: nothing changes.
      expect(
        adjust([parsed(booking(at10))], const [], hidden: {'semble'}),
        isEmpty,
      );
    });

    test('la durata viene dal titolo, la pausa resta fuori', () {
      expect(sembleTitleMinutes('Follow-up Consultation (15 min)'), 15);
      expect(sembleTitleMinutes('Follow-up Consultation - 30 min (PLE)'), 30);
      expect(sembleTitleMinutes("Prima visita (adulto) 60'"), 60);
      expect(sembleTitleMinutes("Follow-up 30' · Insurance"), 30);
      expect(sembleTitleMinutes('Follow-up 30'), isNull);
      expect(sembleTitleMinutes('15 min o 30 min'), isNull);
      final ical = AgendaEntry(
        instanceId: 'ical',
        calendarIds: const ['semble'],
        title: "Prima visita (adulto) 60'",
        start: at10,
        end: at10.add(const Duration(minutes: 75)),
        allDay: false,
      );
      final kcl = AgendaEntry(
        instanceId: 'k',
        calendarIds: const ['kcl'],
        title: 'Meeting 15 min',
        start: at11,
        end: at11.add(const Duration(minutes: 60)),
        allDay: false,
      );
      final later = at10.add(const Duration(hours: 3));
      final entries = adjust(
        [
          parsed(booking(at10, minutes: 75)),
          parsed(
            booking(
              later,
              minutes: 30,
              type: 'Follow-up Consultation (15 min)',
            ),
          ),
        ],
        [ical, kcl],
      );
      expect(
        entries.map((e) => (e.instanceId, e.end.difference(e.start).inMinutes)),
        [
          ('ical', 60),
          ('k', 60),
          ('$sembleBookingPrefix${later.millisecondsSinceEpoch}', 15),
        ],
      );
    });

    test('in Italia le fasce di Londra si spostano di un ora', () {
      const bands = [
        SembleBand(SembleBandKind.available, 600, 1080),
        SembleBand(SembleBandKind.unavailable, 1380, 1440),
      ];
      expect(sembleShiftBands(bands, 60), const [
        SembleBand(SembleBandKind.available, 660, 1140),
      ]);
      expect(sembleShiftBands(bands, 0), same(bands));
      // Phone in London: no shift; elsewhere the difference from London.
      for (final day in const [
        CivilDate(2026, 10, 23),
        CivilDate(2026, 11, 10),
        CivilDate(2027, 3, 28),
      ]) {
        final noon = londonWallClock(
          DateTime.utc(day.year, day.month, day.day, 12),
        );
        expect(
          sembleZoneShift(day),
          noon.toLocal().timeZoneOffset.inMinutes -
              (londonSummerTime(noon) ? 60 : 0),
        );
      }
    });

    test('le ore aperte ma non offerte come slot restano visibili', () {
      // 15 December 2026: Semble opens 12:00-15:00 but offers only
      // 13:45-14:00; the rest is open, not bookable (build 389).
      const day = CivilDate(2026, 12, 15);
      final noon = day.asLocalDate.add(const Duration(hours: 13, minutes: 45));
      final bands = sembleSlotBands(
        const [
          SembleBand(SembleBandKind.available, 720, 900),
          SembleBand(SembleBandKind.unavailable, 1110, 1410),
        ],
        [(start: noon, end: noon.add(const Duration(minutes: 15)))],
        day,
      );
      expect(bands, const [
        SembleBand(SembleBandKind.open, 720, 825),
        SembleBand(SembleBandKind.available, 825, 840),
        SembleBand(SembleBandKind.open, 840, 900),
        SembleBand(SembleBandKind.unavailable, 1110, 1410),
      ]);
      // Visits cut the open time too; it never counts as bookable.
      expect(sembleFreeBands(bands, const [(720, 780)]), const [
        SembleBand(SembleBandKind.open, 780, 825),
        SembleBand(SembleBandKind.available, 825, 840),
        SembleBand(SembleBandKind.open, 840, 900),
        SembleBand(SembleBandKind.unavailable, 1110, 1410),
      ]);
    });

    test('la pausa di 15 minuti non diventa spazio libero', () {
      const open = SembleBand(SembleBandKind.available, 600, 720);
      expect(sembleFreeBands([open], [(600, 615), (630, 645)]), const [
        SembleBand(SembleBandKind.available, 645, 720),
      ]);
      expect(sembleFreeBands([open], const []), [open]);
    });

    test('il calendario Semble non viene mai spostato', () {
      // 23 October 2026: Semble and its iCal copy agree on 10:00, 10:30…
      final day = DateTime(2026, 10, 23);
      DateTime h(int hour, [int minute = 0]) =>
          day.add(Duration(hours: hour, minutes: minute));
      final starts = [h(10), h(10, 30), h(11), h(12, 15), h(16), h(16, 30)];
      final bookings = [for (final start in starts) parsed(booking(start))];
      final ical = [
        for (final (index, start) in starts.indexed)
          visit('Visita $index', start, id: 'ical$index'),
      ];
      expect(adjust(bookings, ical), same(ical));
    });

    test('buildAgenda le mette nel giorno giusto, in ordine', () {
      final layer = SembleLayer()
        ..seedBookings([
          // Not one hour after the iCal visit, which in BST would be moved.
          parsed(
            booking(at10.add(const Duration(hours: 3)), type: 'Prima visita'),
          ),
        ]);
      final days = buildAgenda(
        events: [
          AgendaSourceEvent(
            instanceId: 'ical',
            calendarId: 'semble',
            title: 'Follow-up 30',
            start: at10,
            end: at10.add(const Duration(minutes: 30)),
            allDay: false,
          ),
        ],
        calendars: calendars,
        hiddenCalendarIds: const {},
        first: const CivilDate(2026, 10, 5),
        days: 1,
        adjust: layer.adjustEntries(calendars, const {}),
      );
      expect(days.single.entries.map((e) => e.title), [
        'Follow-up 30',
        'Prima visita',
      ]);
      expect(SembleLayer().adjustEntries(calendars, const {}), isNull);
    });
  });
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}

class _Agenda extends AndroidAgendaService {
  _Agenda(super.database);

  @override
  Future<AgendaAccess> access() async => AgendaAccess.granted;

  @override
  Future<List<AgendaCalendar>> calendars() async => const [
    AgendaCalendar(id: 'semble', name: 'Semble', accountName: ''),
    AgendaCalendar(id: 'heydoc', name: 'heydoc', accountName: ''),
  ];

  @override
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) async => [
    AgendaSourceEvent(
      instanceId: 'semble-visit',
      calendarId: 'semble',
      title: 'Follow-up 30',
      start: at10,
      end: at10.add(const Duration(minutes: 30)),
      allDay: false,
    ),
    AgendaSourceEvent(
      instanceId: 'heydoc-visit',
      calendarId: 'heydoc',
      title: 'Follow-up',
      start: DateTime(2026, 10, 20, 10),
      end: DateTime(2026, 10, 20, 10, 15),
      allDay: false,
    ),
  ];
}
