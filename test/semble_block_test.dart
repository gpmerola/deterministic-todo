import 'dart:convert';

import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/features/semble/domain/semble_bookings.dart';
import 'package:deterministic_todo/features/semble/services/semble_service.dart';
import 'package:deterministic_todo/features/semble/ui/semble_block.dart';
import 'package:deterministic_todo/ui/views/agenda_event_editor.dart';
import 'package:deterministic_todo/ui/views/agenda_event_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

// Synthetic ids only; no real Semble data.
const _created = {
  'data': {
    'createAvailability': {
      'data': {'id': 'block1'},
    },
  },
};

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  group('orari del blocco', () {
    test('ora di Londra, un solo giorno, 24:00 ammesso', () {
      // 14:00–15:00 London in BST is 13:00–14:00 UTC.
      final start = DateTime.utc(2026, 10, 23, 13).toLocal();
      final block = sembleBlockFor(start, start.add(const Duration(hours: 1)))!;
      expect(block.date, const CivilDate(2026, 10, 23));
      expect(block.startTime, '14:00');
      expect(block.endTime, '15:00');
      final winter = DateTime.utc(2026, 11, 10, 23).toLocal();
      expect(
        sembleBlockFor(winter, winter.add(const Duration(hours: 1)))!.endTime,
        '24:00',
      );
      expect(
        sembleBlockFor(winter, winter.add(const Duration(hours: 2))),
        isNull,
      );
      expect(sembleBlockFor(start, start), isNull);
    });
  });

  group('client', () {
    test('crea senza endDate e cancella solo quell id', () async {
      final bodies = <Map<String, Object?>>[];
      final client = SembleClient(
        client: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, Object?>);
          return http.Response(
            jsonEncode(
              bodies.length == 1
                  ? _created
                  : {
                      'data': {
                        'deleteAvailability': {
                          'data': {'id': 'block1'},
                        },
                      },
                    },
            ),
            200,
          );
        }),
      );
      final start = DateTime.utc(2026, 10, 23, 13).toLocal();
      final id = await client.createUnavailability(
        key: 'k',
        userId: 'user1',
        roomId: 'room1',
        start: start,
        end: start.add(const Duration(minutes: 30)),
      );
      expect(id, 'block1');
      expect(bodies.single['query'], sembleCreateBlockMutation);
      expect(bodies.single['variables'], {
        'data': {
          'unavailability': true,
          'room': 'room1',
          'user': 'user1',
          'startDate': '2026-10-23',
          'startTime': '14:00',
          'endTime': '14:30',
          'unavailabilityType': 'other',
        },
      });
      await client.deleteUnavailability(key: 'k', id: id);
      expect(bodies.last['query'], sembleDeleteBlockMutation);
      expect(bodies.last['variables'], {'id': 'block1'});
    });
  });

  group('interfaccia', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    testWidgets('blocco creato e Annulla lo cancella', (tester) async {
      final settings = SembleSettings();
      expect(await sembleBlockReady(settings), isFalse);
      await settings.save(key: 'k', userId: 'user1', roomId: 'room1');
      expect(await sembleBlockReady(settings), isTrue);
      final queries = <String>[];
      final client = SembleClient(
        client: MockClient((request) async {
          final query = (jsonDecode(request.body) as Map)['query'] as String;
          queries.add(query);
          return http.Response(
            jsonEncode(
              query == sembleCreateBlockMutation
                  ? _created
                  : {
                      'data': {
                        'deleteAvailability': {
                          'data': {'id': 'block1'},
                        },
                        'availabilityRules': {'data': <Object?>[]},
                        'bookings': {
                          'data': <Object?>[],
                          'pageInfo': {'hasMore': false},
                        },
                      },
                    },
            ),
            200,
          );
        }),
      );
      final layer = SembleLayer(
        settings: settings,
        client: client,
        zoneShift: (_) => 0,
      );
      await layer.refresh(today: const CivilDate(2026, 10, 23), force: true);
      expect(layer.canBlock, isTrue);
      queries.clear();
      final start = DateTime(2026, 10, 23, 14);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => createSembleBlock(
                  context,
                  start: start,
                  end: start.add(const Duration(hours: 1)),
                  settings: settings,
                  client: client,
                  layer: layer,
                ),
                child: const Text('blocca'),
              ),
            ),
          ),
        ),
      );
      expect(queries, isEmpty, reason: 'nulla prima del tocco');
      await tester.tap(find.text('blocca'));
      await tester.pumpAndSettle();
      expect(queries.first, sembleCreateBlockMutation);
      expect(queries.where((q) => q.startsWith('mutation')), hasLength(1));
      expect(find.text('Bloccato in Semble.'), findsOne);
      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.persist, isFalse, reason: 'deve sparire da solo');
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(
        queries.where((q) => q == sembleDeleteBlockMutation),
        hasLength(1),
      );
      expect(find.text('Blocco Semble annullato.'), findsOne);
    });

    testWidgets('una disponibilità toglie l indisponibilità del giorno', (
      tester,
    ) async {
      // The block is on 4 December 2026: it must not be over "now", or it
      // is pruned (this test failed from 5 December until the clock was
      // pinned).
      AppClock.source = () => DateTime(2026, 12, 1, 9);
      addTearDown(AppClock.reset);
      final settings = SembleSettings();
      await settings.save(key: 'k', userId: 'user1', roomId: 'room1');
      final calls = <(String, Object?)>[];
      var ids = 0;
      // The whole day was blocked earlier.
      final live = <Object?, Map<String, Object?>>{
        'blocked-day': {
          'id': 'blocked-day',
          'unavailability': true,
          'startDate': '2026-12-04',
          'startTime': '00:00',
          'endTime': '24:00',
        },
      };
      final client = SembleClient(
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          final query = body['query']! as String;
          calls.add((query, body['variables']));
          if (query == sembleDeleteBlockMutation) {
            live.remove((body['variables']! as Map)['id']);
          }
          if (query == sembleCreateBlockMutation) {
            final data = (body['variables']! as Map)['data']! as Map;
            live['new${ids + 1}'] = {
              'id': 'new${ids + 1}',
              'unavailability': data['unavailability'],
              'startDate': data['startDate'],
              'startTime': data['startTime'],
              'endTime': data['endTime'],
            };
            return http.Response(
              jsonEncode({
                'data': {
                  'createAvailability': {
                    'data': {'id': 'new${++ids}'},
                  },
                },
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'data': {
                'deleteAvailability': {
                  'data': {'id': 'x'},
                },
                'availabilityRules': {'data': live.values.toList()},
                'bookings': {
                  'data': <Object?>[],
                  'pageInfo': {'hasMore': false},
                },
              },
            }),
            200,
          );
        }),
      );
      final layer = SembleLayer(
        settings: settings,
        client: client,
        zoneShift: (_) => 0,
      );
      // 10:00–12:00 London in winter is the same in UTC.
      final start = DateTime.utc(2026, 12, 4, 10).toLocal();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => createSembleBlock(
                  context,
                  start: start,
                  end: start.add(const Duration(hours: 2)),
                  settings: settings,
                  client: client,
                  layer: layer,
                  available: true,
                ),
                child: const Text('disponibile'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('disponibile'));
      await tester.pumpAndSettle();
      final mutations = [
        for (final (query, variables) in calls)
          if (query.startsWith('mutation')) (query, variables),
      ];
      Object? data(int i) => (mutations[i].$2! as Map)['data'];
      expect(mutations, hasLength(4));
      expect((data(0)! as Map)['unavailability'], isFalse);
      expect((data(1)! as Map)['endTime'], '10:00');
      expect((data(2)! as Map)['startTime'], '12:00');
      expect(mutations[3].$1, sembleDeleteBlockMutation);
      expect(mutations[3].$2, {'id': 'blocked-day'});
      expect(
        find.text('Disponibilità aggiunta, tolta l\'indisponibilità.'),
        findsOne,
      );
      final blocks = await settings.todoBlocks();
      expect(blocks.map((b) => b.id).toSet(), {'new1', 'new2', 'new3'});

      // Annulla puts the day back as it was: one block from 00:00 to 24:00.
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(live.values.map((r) => (r['startTime'], r['endTime'])), [
        ('00:00', '24:00'),
      ]);
      expect(live.values.single['unavailability'], isTrue);
    });

    Widget editor(
      List<(DateTime, DateTime, bool)> blocked, {
      Object? failure,
    }) => MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<AgendaEventDraft>(
            MaterialPageRoute(
              builder: (_) => AgendaEventEditor(
                calendars: const [
                  AgendaCalendar(
                    id: 'g',
                    name: 'Personale',
                    accountName: 'me@example.com',
                    writable: true,
                  ),
                ],
                initialStart: DateTime(2026, 10, 23, 14),
                initialEnd: DateTime(2026, 10, 23, 15, 30),
                zoneLabel: 'Europe/London · UTC+1',
                onSembleBlock: (start, end, {available = false}) async {
                  if (failure != null) throw failure;
                  blocked.add((start, end, available));
                },
              ),
            ),
          ),
          child: const Text('apri'),
        ),
      ),
    );

    testWidgets('dal nuovo evento: Blocco Semble con gli orari, sempre Other', (
      tester,
    ) async {
      final blocked = <(DateTime, DateTime, bool)>[];
      await tester.pumpWidget(editor(blocked));
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('agenda-event-semble-block')),
        findsNothing,
      );
      await tester.tap(find.text('Semble'));
      await tester.pumpAndSettle();
      // Only times and types: no title, calendar or repeat.
      expect(find.byKey(const ValueKey('agenda-event-title')), findsNothing);
      expect(find.byKey(const ValueKey('agenda-event-calendar')), findsNothing);
      // Always Other: no type to choose (build 300).
      expect(find.byType(ChoiceChip), findsNothing);
      await tester.tap(find.byKey(const ValueKey('agenda-event-semble-block')));
      await tester.pumpAndSettle();
      expect(blocked, [
        (DateTime(2026, 10, 23, 14), DateTime(2026, 10, 23, 15, 30), false),
      ]);
      expect(find.byType(AgendaEventEditor), findsNothing);
    });

    testWidgets('dal nuovo evento: anche una disponibilità (build 323)', (
      tester,
    ) async {
      final blocked = <(DateTime, DateTime, bool)>[];
      await tester.pumpWidget(editor(blocked));
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semble'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disponibile'));
      await tester.pumpAndSettle();
      expect(find.text('Aggiungi'), findsOne);
      await tester.tap(find.byKey(const ValueKey('agenda-event-semble-block')));
      await tester.pumpAndSettle();
      expect(blocked, [
        (DateTime(2026, 10, 23, 14), DateTime(2026, 10, 23, 15, 30), true),
      ]);
    });

    testWidgets('se Semble rifiuta il modulo resta aperto con il motivo', (
      tester,
    ) async {
      final blocked = <(DateTime, DateTime, bool)>[];
      await tester.pumpWidget(
        editor(
          blocked,
          failure: const SembleException(SembleFailure.forbidden),
        ),
      );
      await tester.tap(find.text('apri'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semble'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('agenda-event-semble-block')));
      await tester.pumpAndSettle();
      expect(find.byType(AgendaEventEditor), findsOne);
      expect(
        find.text(const SembleException(SembleFailure.forbidden).message),
        findsOne,
      );
    });

    testWidgets('evento con bordo ambra: un pulsante blocca in Semble', (
      tester,
    ) async {
      AgendaEventAction? chosen;
      final entry = AgendaEntry(
        instanceId: 'e',
        calendarIds: const ['g'],
        title: 'Riunione sintetica',
        start: DateTime(2026, 10, 23, 11),
        end: DateTime(2026, 10, 23, 12),
        allDay: false,
      );
      Future<void> open(bool offered) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => chosen = await showAgendaEventSheet(
                    context,
                    entry: entry,
                    calendarName: 'Personale',
                    editable: true,
                    zoneLabel: null,
                    canSembleBlock: offered,
                  ),
                  child: const Text('apri'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('apri'));
        await tester.pumpAndSettle();
      }

      await open(false);
      expect(find.text('Blocca in Semble'), findsNothing);
      await open(true);
      await tester.tap(find.byKey(const ValueKey('agenda-sheet-semble-block')));
      await tester.pumpAndSettle();
      expect(chosen, AgendaEventAction.sembleBlock);
    });
  });
}
