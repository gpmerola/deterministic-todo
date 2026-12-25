import 'dart:async';
import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/ai_proposal.dart';
import 'package:deterministic_todo/domain/clock.dart';
import 'package:deterministic_todo/domain/email_draft.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/dashboard_journal.dart';
import 'package:deterministic_todo/services/dashboard_sheet.dart';
import 'package:deterministic_todo/ui/dashboard_row_sheets.dart';
import 'package:deterministic_todo/ui/task_widgets.dart';
import 'package:deterministic_todo/ui/views/proposals_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

// A synthetic sheet: nothing leaves this machine.
const _notes =
    'Attesa da controllare dal 28/10/2026. Modulo: chiedere il numero\n'
    '[Apri foglio](https://drive.google.com/open?id=S1)\n'
    'Da: DASHBOARD AZIONI';
final _due = DashboardSheet.serial(const CivilDate(2026, 10, 28));
final _today = DashboardSheet.serial(const CivilDate(2026, 12, 25));

final class _Sheet {
  String title = 'DASHBOARD AZIONI: prova';
  int refuse = 0;
  String refusal = '';
  bool failWrite = false;
  final writes = <Map<String, dynamic>>[];
  List<List<Object>> rows = [
    [
      'Data controllo',
      'Tipo',
      'Azione o attesa',
      'Responsabile',
      'Stato',
      'Fonte canonica',
      'Promemoria in Calendar',
      'Ultima verifica',
      'Note',
    ],
    [46000, 'Da fare', 'Altra', 'Io', 'aperto'],
    [_due, 'In attesa', 'Modulo:  chiedere il numero', 'Anna', '[VER]'],
  ];

  List<List<Object>> closed = [
    [
      'Data chiusura',
      'Azione o attesa',
      'Esito',
      'Evidenza',
      'Fonte canonica',
      'Note',
    ],
    [46001, 'Vecchia', 'completato', 'Email'],
  ];

  void _apply(Map<String, dynamic> request) {
    List<Object> cells(Map<String, dynamic> body) => [
      for (final cell
          in ((body['rows'] as List).single as Map)['values'] as List)
        ((cell as Map)['userEnteredValue'] as Map?)?.values.single as Object? ??
            '',
    ];
    final MapEntry(:key, :value) = request.entries.single;
    final body = value as Map<String, dynamic>;
    final range = (body['range'] ?? body['start'] ?? body) as Map;
    final table = range['sheetId'] == 0 ? rows : closed;
    switch (key) {
      case 'appendCells':
        table.add(cells(body));
      case 'deleteDimension':
        expect(range['endIndex'], (range['startIndex'] as int) + 1);
        expect(range['startIndex'], greaterThan(0));
        table.removeAt(range['startIndex'] as int);
      case 'insertDimension':
        table.insert(range['startIndex'] as int, []);
      case 'updateCells':
        table[range['rowIndex'] as int] = cells(body);
      default:
        fail(key);
    }
  }

  late final service = DashboardSheet(
    accessToken: () async => 'token',
    client: MockClient((request) async {
      expect(request.url.host, 'sheets.googleapis.com');
      expect(request.url.path, startsWith('/v4/spreadsheets/S1'));
      if (refuse != 0) return http.Response(refusal, refuse);
      if (request.method == 'GET') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(
              request.url.path.contains('/values/')
                  ? {
                      'values': request.url.path.contains('Chiuse')
                          ? closed
                          : rows,
                    }
                  : {
                      'properties': {'title': title},
                      'sheets': [
                        for (final (id, name) in ['Aperte', 'Chiuse'].indexed)
                          {
                            'properties': {'sheetId': id, 'title': name},
                          },
                      ],
                    },
            ),
          ),
          200,
        );
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path.endsWith('/S1:batchUpdate')) {
        writes.add(body);
        (body['requests'] as List).cast<Map<String, dynamic>>().forEach(_apply);
        return http.Response('{}', failWrite ? 503 : 200);
      }
      expect(request.url.path, endsWith('/values:batchUpdate'));
      expect(body['valueInputOption'], 'RAW');
      writes.add(body);
      for (final item in (body['data'] as List).cast<Map>()) {
        final cell = RegExp(
          r'^Aperte!([A-I])(\d+)$',
        ).firstMatch(item['range'] as String)!;
        final row = rows[int.parse(cell[2]!) - 1];
        final column = cell[1]!.codeUnitAt(0) - 65;
        while (row.length <= column) {
          row.add('');
        }
        row[column] =
            ((item['values'] as List).single as List).single as Object;
      }
      return http.Response('{}', failWrite ? 503 : 200);
    }),
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  setUp(() => AppClock.source = () => DateTime(2026, 12, 25, 9));
  tearDown(AppClock.reset);
  final row = DashboardRow.of(_notes)!;
  Matcher fails(DashboardFailure failure) => throwsA(
    isA<DashboardException>().having((e) => e.failure, 'failure', failure),
  );

  test('the row is read from the notes, never guessed', () {
    expect(row.sheetId, 'S1');
    expect(row.action, 'Modulo: chiedere il numero');
    expect(row.date, const CivilDate(2026, 10, 28));
    final passed = DashboardRow.of(
      _notes.replaceFirst(
        'Attesa da controllare dal 28/10/2026.',
        "La data era il 28/10/2026 e il foglio non riporta l'esito.",
      ),
    )!;
    expect(passed.action, row.action);
    final soon = DashboardRow.of(
      'Rinnovare\nScadenza indicata: 30/12/2026\n'
      '[Apri foglio](https://drive.google.com/open?id=S1)',
    )!;
    expect(
      (soon.action, soon.date),
      ('Rinnovare', const CivilDate(2026, 12, 30)),
    );
    final closing = DashboardRow.of(
      'Riga: Rimborso\nNuovo testo: Accolto.\n'
      '[Apri documento](https://drive.google.com/open?id=S1)',
    )!;
    expect((closing.action, closing.outcome), ('Rimborso', 'Accolto.'));
    // Words from an email that look like a link name no row.
    expect(
      DashboardRow.of(
        '[Apri foglio](https://drive.google.com/open?id=X)\nDa: x',
      ),
      isNull,
    );
    expect(
      DashboardRow.of(
        'Testo\n[Apri foglio](https://drive.google.com/open?id=X)',
      ),
      isNull,
    );
  });

  test('done moves that row to Chiuse, undo puts it back', () async {
    final sheet = _Sheet();
    sheet.rows[2] = [...sheet.rows[2], 'AREA', 'no', 46000, 'Nota'];
    sheet.rows.add([50000, 'Da fare', 'Dopo', 'Io', 'aperto']);
    final before = jsonEncode([sheet.rows, sheet.closed]);
    final change = await sheet.service.done(row, note: ' =Sentita\n Anna ');
    expect(sheet.rows.map((r) => r[2]), ['Azione o attesa', 'Altra', 'Dopo']);
    expect(sheet.closed, hasLength(3));
    expect(sheet.closed.last, [
      _today,
      'Modulo:  chiedere il numero',
      'completato; =Sentita Anna',
      'Riferito in Todo il 2026-12-25',
      'AREA',
      'Nota',
    ]);
    // Again after an uncertain answer: nothing more is written.
    expect(await sheet.service.done(row), isNull);
    expect(sheet.writes, hasLength(1));
    // Kept on the device and read again, as after closing the app.
    final kept = DashboardChange.fromJson(
      jsonDecode(jsonEncode(change)) as Map<String, dynamic>,
    );
    await sheet.service.undo(kept);
    expect(jsonEncode([sheet.rows, sheet.closed]), before);
    await sheet.service.undo(kept);
    expect(sheet.writes, hasLength(2));
  });

  test('a closed row changed by hand is never moved back', () async {
    final sheet = _Sheet();
    final change = await sheet.service.done(row);
    sheet.closed.last[2] = 'altro esito';
    await expectLater(
      sheet.service.undo(change!),
      fails(DashboardFailure.changed),
    );
    expect(sheet.writes, hasLength(1));
    expect(sheet.closed, hasLength(3));
  });

  test('postpone writes a date; a later change is never undone', () async {
    final sheet = _Sheet();
    const day = CivilDate(2027, 1, 4);
    final change = await sheet.service.postpone(row, day);
    expect(sheet.rows[2][0], DashboardSheet.serial(day));
    expect(await sheet.service.postpone(row, day), isNull);
    sheet.rows[2][0] = 50000;
    await expectLater(
      sheet.service.undo(change!),
      fails(DashboardFailure.changed),
    );
    expect(sheet.rows[2][0], 50000);
  });

  test('a doubt never writes', () async {
    Future<void> refused(
      DashboardFailure failure,
      void Function(_Sheet sheet) prepare,
    ) async {
      final sheet = _Sheet();
      prepare(sheet);
      await expectLater(sheet.service.done(row), fails(failure));
      expect(sheet.writes, isEmpty);
    }

    await refused(DashboardFailure.changed, (s) => s.rows[2][0] = 46001);
    await refused(DashboardFailure.changed, (s) => s.rows[2][2] = 'Altro');
    await refused(DashboardFailure.changed, (s) => s.rows.add([...s.rows[2]]));
    await refused(DashboardFailure.changed, (s) => s.rows[0][4] = 'Esito');
    await refused(DashboardFailure.changed, (s) => s.closed[0][3] = 'Prove');
    await refused(DashboardFailure.otherSheet, (s) => s.title = 'Bilancio');
    await refused(DashboardFailure.noAccess, (s) => s.refuse = 403);
    await refused(DashboardFailure.apiOff, (s) {
      s.refuse = 403;
      s.refusal = '{"reason": "SERVICE_DISABLED"}';
    });
    await refused(DashboardFailure.offline, (s) => s.refuse = 500);
    final sheet = _Sheet()..failWrite = true;
    await expectLater(
      sheet.service.done(row),
      fails(DashboardFailure.uncertain),
    );
    await expectLater(
      DashboardSheet(
        accessToken: () async => null,
        client: MockClient((_) async => fail('no request')),
      ).done(row),
      fails(DashboardFailure.noAccess),
    );
  });

  group('card', () {
    late AppDatabase db;
    late TaskRepository repo;
    late String id;
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = TaskRepository(db, deviceId: 'fixture');
      id = await repo.create(
        'Sollecitare Anna: Modulo: chiedere…',
        notes: _notes,
        status: TaskStatus.proposed,
        externalSource: emailTaskSource,
        externalId: 'aaaaaa1:x',
      );
    });
    tearDown(() => db.close());
    Future<Task> read() =>
        (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingle();
    Future<void> pump(WidgetTester tester, DashboardSheet? sheet) async {
      final task = await read();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProposalsView(
              tasks: [task],
              today: const CivilDate(2026, 12, 25),
              repository: repo,
              onOpen: (_) {},
              dashboard: sheet,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('done after its confirmation, with undo', (tester) async {
      final sheet = _Sheet();
      await pump(tester, sheet.service);
      expect(find.text('Modulo: chiedere il numero'), findsOneWidget);
      expect(find.text('Sollecitare Anna · Data: 28 ott'), findsOneWidget);
      await tester.tap(find.text('Già fatto'));
      await tester.pumpAndSettle();
      expect(sheet.writes, isEmpty);
      await tester.tap(find.byKey(const ValueKey('dashboard-done')));
      await tester.pumpAndSettle();
      expect(sheet.rows, hasLength(2));
      expect(sheet.closed.last[2], 'completato');
      expect((await read()).status, TaskStatus.completed.name);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(sheet.rows[2][4], '[VER]');
      expect(isProposal((await read()).status), isTrue);
      await close(tester);
    });

    testWidgets('postponed; a failure keeps the proposal', (tester) async {
      final sheet = _Sheet()..refuse = 500;
      await pump(tester, sheet.service);
      Future<void> later() async {
        await tester.tap(find.text('Rimanda'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tra una settimana'));
        await tester.pumpAndSettle();
      }

      await later();
      expect(find.text(DashboardFailure.offline.message), findsOneWidget);
      expect((await read()).deletedAt, isNull);
      sheet.refuse = 0;
      await later();
      expect(
        sheet.rows[2][0],
        DashboardSheet.serial(const CivilDate(2027, 1, 1)),
      );
      expect((await read()).deletedAt, isNotNull);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('Annullato: la riga è come prima'), findsOneWidget);
      expect(sheet.rows[2][0], _due);
      expect((await read()).deletedAt, isNull);
      expect(isProposal((await read()).status), isTrue);
      expect(await DashboardJournal(repo).read(), isEmpty);
      await close(tester);
    });

    testWidgets('a completed task asks before closing its row', (tester) async {
      final sheet = _Sheet();
      final journal = DashboardJournal(repo);
      await repo.acceptProposal(await read());
      Future<void> tick() async {
        final task = await read();
        expect(DashboardJournal.fromDashboard(task), isTrue);
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TaskTile(
                  key: UniqueKey(),
                  task: task,
                  repository: repo,
                  onCompleted: () => unawaited(
                    askToCloseRow(context, sheet.service, repo, task),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();
      }

      await tick();
      expect(find.textContaining('Chiudere anche la riga'), findsOneWidget);
      expect(sheet.writes, isEmpty);
      await tester.tapAt(const Offset(400, 4)); // Left without an answer.
      await tester.pumpAndSettle();
      expect(sheet.writes, isEmpty);
      expect(await journal.pending(), hasLength(1));

      await repo.setCompleted(await read(), false);
      await tick();
      await tester.tap(find.text('Sposta in Chiuse'));
      await tester.pumpAndSettle();
      expect(sheet.closed, hasLength(3));
      expect(await journal.pending(), isEmpty);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(sheet.closed, hasLength(2));
      // It was accepted: it comes back as a task, not as a proposal.
      expect(isProposal((await read()).status), isFalse);
      expect((await read()).status, isNot(TaskStatus.completed.name));

      await tick();
      await tester.tap(find.text('Lascia aperta la riga'));
      await tester.pumpAndSettle();
      expect(sheet.closed, hasLength(2));
      expect(await journal.pending(), isEmpty);
      await close(tester);
    });

    testWidgets('undone later from the register', (tester) async {
      final sheet = _Sheet();
      final journal = DashboardJournal(repo);
      await pump(tester, sheet.service);
      await tester.tap(find.text('Rimanda'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tra una settimana'));
      await tester.pumpAndSettle();
      await close(tester); // «Annulla» is gone, as after closing the app.
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (found) {
              context = found;
              return const Scaffold();
            },
          ),
        ),
      );
      unawaited(showDashboardJournal(context, journal, sheet.service));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rimandata al 1 gen'), findsOneWidget);
      sheet.refuse = 500;
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Non annullato'), findsOneWidget);
      expect(await journal.read(), hasLength(1));
      sheet.refuse = 0;
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('Annullato: la riga è come prima'), findsOneWidget);
      expect((sheet.rows[2][0], sheet.rows[2][7]), (_due, ''));
      expect(isProposal((await read()).status), isTrue);
      expect((await read()).deletedAt, isNull);
      await close(tester);
    });

    testWidgets('an uncertain answer never loses the old values', (
      tester,
    ) async {
      final sheet = _Sheet()..failWrite = true; // Written, but not confirmed.
      await pump(tester, sheet.service);
      Future<void> done() async {
        await tester.tap(find.text('Già fatto'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('dashboard-done')));
        await tester.pumpAndSettle();
      }

      await done();
      expect(find.text(DashboardFailure.uncertain.message), findsOneWidget);
      sheet.failWrite = false;
      await done();
      expect(sheet.writes, hasLength(1));
      // The undo is written but not confirmed either: repeating it is safe.
      sheet.failWrite = true;
      final journal = DashboardJournal(repo);
      final entry = (await journal.read()).single;
      await expectLater(
        journal.undo(sheet.service, id, entry.change),
        fails(DashboardFailure.uncertain),
      );
      await journal.undo(sheet.service, id, entry.change);
      expect(sheet.rows[2][4], '[VER]');
      expect(sheet.closed, hasLength(2));
      expect(isProposal((await read()).status), isTrue);
      expect(await journal.read(), isEmpty);
      await close(tester);
    });

    testWidgets('fits a narrow phone with large letters', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pump(tester, _Sheet().service);
      for (final name in ['Rimanda', 'Già fatto']) {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(180, 4));
        await tester.pumpAndSettle();
      }
      // A tap on the card shows the whole row with every choice.
      await tester.tap(find.text('Modulo: chiedere il numero'));
      await tester.pumpAndSettle();
      expect(find.text('Già fatto'), findsNWidgets(2));
      expect(find.text('Modifica'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('without access to the sheet nothing changes', (tester) async {
      await pump(tester, null);
      expect(find.text('Già fatto'), findsNothing);
      expect(find.text('Aggiungi a Oggi'), findsOneWidget);
      await close(tester);
    });
  });
}
