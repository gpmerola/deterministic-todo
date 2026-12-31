import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/features/semble/domain/semble_bookings.dart';
import 'package:deterministic_todo/features/semble/domain/semble_dna.dart';
import 'package:deterministic_todo/features/semble/services/semble_client.dart';
import 'package:deterministic_todo/features/semble/services/semble_dna.dart';
import 'package:deterministic_todo/features/semble/services/semble_layer.dart';
import 'package:deterministic_todo/features/semble/services/semble_settings.dart';
import 'package:deterministic_todo/services/agenda_marks.dart';
import 'package:deterministic_todo/services/agenda_reminders.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_event_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

/// London wall clock, so the tests hold in any zone.
DateTime _at(int month, int day, int hour, [int year = 2026]) =>
    londonWallClock(DateTime.utc(year, month, day, hour)).toLocal();

SembleBooking _booking(
  DateTime start,
  String? person, {
  bool dna = false,
  bool deleted = false,
  String? doctor = 'Dr Prova',
}) => SembleBooking(
  start: start,
  end: start.add(const Duration(minutes: 30)),
  deleted: deleted,
  dna: dna,
  doctorName: doctor,
  patientId: person,
);

/// A visit as Semble's API sends it, London digits labelled UTC.
Map<String, Object?> _json(String start, String person, {bool dna = false}) => {
  'start': '$start:00.000Z',
  'end': '${start.substring(0, 14)}45:00.000Z',
  'deleted': false,
  'doctorName': 'Dr Prova',
  'patientId': person,
  'appointment': {'title': 'Follow-up (30 min)'},
  'bookingJourney': {'dna': dna ? '$start:00.000Z' : null},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('it'));
  final now = _at(12, 31, 12);
  final marks = <int>{};
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    marks.clear();
    calls.clear();
    messenger.setMockMethodCallHandler(AgendaReminders.channel, (call) async {
      calls.add(call);
      if (call.method == 'markSembleDna') {
        final arguments = call.arguments as Map<Object?, Object?>;
        final start = arguments['start']! as int;
        arguments['dna'] == true ? marks.add(start) : marks.remove(start);
      }
      return call.method.endsWith('SembleDna') ? marks.toList() : null;
    });
  });
  tearDown(
    () => messenger.setMockMethodCallHandler(AgendaReminders.channel, null),
  );

  group('storia', () {
    const empty = SembleDnaHistory(salt: 'sale');
    SembleDnaHistory learn(
      SembleDnaHistory history,
      List<SembleBooking> bookings, {
      Set<int> marks = const {},
    }) => history.learn(
      bookings,
      from: DateTime(2026, 11),
      until: DateTime(2026, 12),
      marks: marks,
      now: now,
      month: const CivilDate(2026, 11, 1),
    );

    test('DNA di Semble e marchi, senza il codice in chiaro', () {
      final marked = _at(11, 20, 10);
      final mine = {marked.millisecondsSinceEpoch};
      final history = learn(empty, [
        _booking(_at(11, 12, 10), 'paziente-1', dna: true),
        _booking(marked, 'paziente-1'),
        _booking(_at(11, 21, 10), 'paziente-1'),
        _booking(_at(11, 13, 10), 'paziente-2', dna: true, deleted: true),
        _booking(_at(11, 14, 10), 'paziente-3', dna: true, doctor: null),
      ], marks: mine);
      final read = SembleDnaHistory.decode(history.encode())!;
      expect(history.encode(), isNot(contains('paziente')));
      expect(read.missed('paziente-1', now, mine), [marked, _at(11, 12, 10)]);
      // The mark taken back, and only what came before.
      expect(read.missed('paziente-1', now, {}), [_at(11, 12, 10)]);
      expect(read.missed('paziente-1', _at(11, 12, 10), mine), isEmpty);
      expect(read.missed('paziente-2', now, mine), isEmpty);
      expect(read.missed('paziente-3', now, mine), isEmpty);
    });

    test('una DNA tolta in Semble sparisce, le altre restano', () {
      final first = learn(empty, [_booking(_at(11, 12, 10), 'p', dna: true)]);
      final other = first.learn(
        const [],
        from: DateTime(2026, 10),
        until: DateTime(2026, 11),
        marks: const {},
        now: now,
      );
      expect(other.visits, hasLength(1));
      expect(learn(first, [_booking(_at(11, 12, 10), 'p')]).visits, isEmpty);
    });

    test('prima tutti i mesi, poi solo quelli ancora aperti', () {
      expect(empty.due(now, {}), hasLength(sembleDnaMonths));
      expect(empty.due(now, {}).first, const CivilDate(2026, 12, 1));
      expect(empty.due(now, {}).last, const CivilDate(2025, 12, 1));
      final yesterday = now.subtract(const Duration(hours: 25));
      final all = SembleDnaHistory(
        salt: 'sale',
        months: {
          for (final month in empty.due(now, {}))
            SembleDnaHistory.monthKey(month): yesterday,
        },
      );
      expect(all.due(now, {}), const [
        CivilDate(2026, 12, 1),
        CivilDate(2026, 11, 1),
      ]);
      expect(all.due(yesterday, {}), isEmpty);
      // A mark on an older visit still has to find its person.
      expect(
        all.due(now, {_at(7, 8, 10).millisecondsSinceEpoch}),
        contains(const CivilDate(2026, 7, 1)),
      );
    });

    test('illeggibile: si ricomincia', () {
      expect(SembleDnaHistory.decode(null), isNull);
      expect(SembleDnaHistory.decode('{"salt":1}'), isNull);
    });
  });

  group('domanda a fine visita', () {
    AgendaSourceEvent event(
      String title,
      DateTime start, {
      int minutes = 45,
      bool canceled = false,
    }) => AgendaSourceEvent(
      instanceId: '7@${start.millisecondsSinceEpoch}',
      calendarId: 'semble',
      title: title,
      start: start,
      end: start.add(Duration(minutes: minutes)),
      allDay: false,
      canceled: canceled,
    );

    test('alla fine clinica, senza titolo né ricette', () {
      final start = _at(12, 31, 14);
      final plan = sembleDnaPlan([
        event('Segreto follow-up (30 min)', start),
        event('Repeat prescription', _at(12, 31, 15)),
        event('Follow-up (30 min)', _at(12, 31, 16), canceled: true),
        event('Finita da poco', _at(12, 31, 11), minutes: 30),
        event('Finita da ore', _at(12, 31, 8)),
      ], now);
      expect(plan, hasLength(2));
      expect(plan.last, {
        'start': start.millisecondsSinceEpoch,
        'at': start.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
        'eventId': '7',
      });
    });

    test('spenta o senza chiave, ritira le domande', () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final settings = SembleSettings();
      final agenda = _Agenda(database)
        ..visits = [event('Follow-up (30 min)', _at(12, 31, 14))];
      Future<int> planned() async {
        calls.clear();
        await SembleDnaQuestions(
          agenda,
          settings: settings,
        ).check(now: () => now);
        final arguments = calls.single.arguments as Map<Object?, Object?>;
        return (arguments['events']! as List<Object?>).length;
      }

      expect(await planned(), 0);
      await settings.save(key: 'k', userId: 'u1', doctorName: 'Prova');
      expect(await planned(), 1);
      await settings.setDnaEnabled(false);
      expect(await planned(), 0);
    });
  });

  group('calendario', () {
    final queries = <String>[];
    bool refusePatient = false;
    late SembleSettings settings;
    const calendars = [
      AgendaCalendar(id: 'semble', name: 'Semble', accountName: ''),
    ];
    AgendaEntry visit(DateTime start) => AgendaEntry(
      instanceId: '1@${start.millisecondsSinceEpoch}',
      calendarIds: const ['semble'],
      title: 'Follow-up (30 min)',
      start: start,
      end: start.add(const Duration(minutes: 45)),
      allDay: false,
    );

    Future<SembleLayer> open() async {
      settings = SembleSettings();
      await settings.save(key: 'k', userId: 'u1', doctorName: 'Prova');
      final layer = SembleLayer(
        zoneShift: (_) => 0,
        settings: settings,
        dna: SembleDna(settings: settings),
        client: SembleClient(
          client: MockClient((request) async {
            final body = jsonDecode(request.body) as Map<String, Object?>;
            final query = body['query']! as String;
            Object data = {'data': const <Object>[]};
            if (query.contains('bookings(')) {
              // Pages are asked together: each read counts once.
              if (query.contains('page: 1,')) queries.add(query);
              if (refusePatient && query.contains('patientId')) {
                return http.Response(
                  '{"errors":[{"extensions":{"code":"FORBIDDEN"}}]}',
                  200,
                );
              }
              data = {
                'data': [
                  if (query.contains('start: "2026-12-30"')) ...[
                    _json('2026-12-31T09:00', 'p2'),
                    _json('2027-01-08T10:00', 'p1'),
                    _json('2027-01-09T10:00', 'p2'),
                  ],
                  if (query.contains('start: "2026-11-01"'))
                    _json('2026-11-12T10:00', 'p1', dna: true),
                ],
                'pageInfo': {'hasMore': false},
              };
            }
            final name = query.contains('bookings(')
                ? 'bookings'
                : query.contains('availabilitySlots')
                ? 'availabilitySlots'
                : 'availabilityRules';
            return http.Response(
              jsonEncode({
                'data': {name: data},
              }),
              200,
            );
          }),
        ),
      );
      addTearDown(layer.dispose);
      await layer.refresh(today: const CivilDate(2026, 12, 31), now: () => now);
      await layer.dnaReading;
      return layer;
    }

    List<int> flags(SembleLayer layer) => [
      for (final entry in layer.adjustEntries(
        calendars,
        const {},
        now: () => now,
      )!([visit(_at(1, 8, 10, 2027)), visit(_at(1, 9, 10, 2027))]))
        if (entry.start.year == 2027) entry.missedBefore,
    ];

    setUp(() {
      queries.clear();
      refusePatient = false;
    });

    test('una vecchia DNA di Semble segna la visita della stessa '
        'persona', () async {
      final layer = await open();
      expect(flags(layer), [1, 0]);
      expect(queries, hasLength(1 + sembleDnaMonths));
      final next = visit(_at(1, 8, 10, 2027));
      expect(layer.visitDna(next, now: () => now)!.missed, [_at(11, 12, 10)]);
      expect(layer.visitDna(next, now: () => now)!.marked, isNull);
      final raw = (await const FlutterSecureStorage().readAll()).toString();
      expect(raw, isNot(contains('p1')));
      // Nothing more to read the same day.
      await layer.refresh(
        today: const CivilDate(2026, 12, 31),
        force: true,
        now: () => now,
      );
      await layer.dnaReading;
      expect(queries, hasLength(2 + sembleDnaMonths));
    });

    test('il marchio della notifica vale appena si apre il '
        'Calendario, e si toglie', () async {
      final layer = await open();
      final today = visit(_at(12, 31, 9));
      expect(flags(layer), [1, 0]);
      expect(layer.visitDna(today, now: () => now)!.marked, isFalse);
      marks.add(today.start.millisecondsSinceEpoch);
      // Within the 15 minutes: no new call to Semble.
      final asked = queries.length;
      await layer.refresh(today: const CivilDate(2026, 12, 31), now: () => now);
      expect(queries, hasLength(asked));
      expect(flags(layer), [1, 1]);
      expect(layer.visitDna(today, now: () => now)!.marked, isTrue);
      await layer.markDna(today, false);
      expect(flags(layer), [1, 0]);
      expect(marks, isEmpty);
    });

    test(
      'codice paziente rifiutato: il Calendario si legge lo stesso',
      () async {
        refusePatient = true;
        final layer = await open();
        expect(layer.bookingCount, 3);
        expect(flags(layer), [0, 0]);
      },
    );

    test('spenta: nessun codice chiesto né conservato', () async {
      final layer = await open();
      await settings.setDnaEnabled(false);
      expect(await settings.dnaHistory(), isNull);
      queries.clear();
      await layer.reset(today: const CivilDate(2026, 12, 31));
      expect(queries.where((q) => q.contains('patientId')), isEmpty);
      expect(layer.visitDna(visit(_at(12, 31, 9))), isNull);
    });
  });

  testWidgets('la scheda dice le DNA precedenti e segna questa', (
    tester,
  ) async {
    final entry = AgendaEntry(
      instanceId: '1',
      calendarIds: const ['semble'],
      title: 'Follow-up',
      start: DateTime(2026, 12, 31, 9),
      end: DateTime(2026, 12, 31, 9, 30),
      allDay: false,
      missedBefore: 1,
    );
    expect(AgendaMarks.displayTitle(entry), '⚑ Follow-up');
    AgendaEventAction? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await AgendaEventSheet(
              entry: entry,
              calendarName: 'Semble',
              editable: false,
              zoneLabel: 'Europe/London',
              missedBefore: [DateTime(2026, 11, 12, 10)],
              missed: false,
            ).show(context),
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 DNA precedente: '), findsOne);
    await tester.tap(find.byKey(const ValueKey('agenda-sheet-missed')));
    await tester.pumpAndSettle();
    expect(chosen, AgendaEventAction.missed);
  });
}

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
