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

  /// Someone else edits the sheet just before the write arrives.
  void Function(_Sheet sheet)? meanwhile;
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
        final line = table[range['rowIndex'] as int];
        final at = range['columnIndex'] as int;
        final values = cells(body);
        while (line.length < at + values.length) {
          line.add('');
        }
        line.setAll(at, values);
      default:
        fail(key);
    }
  }

  late final service = DashboardSheet(
    accessToken: ({required ask}) async => 'token',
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
        final edit = meanwhile;
        meanwhile = null;
        edit?.call(this);
        writes.add(body);
        (body['requests'] as List).cast<Map<String, dynamic>>().forEach(_apply);
        return http.Response('{}', failWrite ? 503 : 200);
      }
      expect(request.url.path, endsWith('/values:batchUpdate'));
      expect(body['valueInputOption'], 'RAW');
      writes.add(body);
      for (final item in (body['data'] as List).cast<Map>()) {
        final cell = RegExp(
          r'^(?:Aperte|Chiuse)!([A-I])(\d+)$',
        ).firstMatch(item['range'] as String)!;
        final table = '${item['range']}'.startsWith('Aperte') ? rows : closed;
        final row = table[int.parse(cell[2]!) - 1];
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

  test('a day written as text is still that day', () async {
    final sheet = _Sheet();
    sheet.rows[2] = [
      '2026-10-28',
      ...sheet.rows[2].skip(1),
      'AREA',
      'no',
      '2026-10-20',
    ];
    final before = jsonEncode([sheet.rows, sheet.closed]);
    final done = await sheet.service.done(row);
    expect(sheet.closed.last[1], 'Modulo:  chiedere il numero');
    await sheet.service.undo(done!);
    expect(jsonEncode([sheet.rows, sheet.closed]), before);

    const day = CivilDate(2027, 1, 4);
    final postponed = await sheet.service.postpone(row, day);
    expect(
      (sheet.rows[2][0], sheet.rows[2][7]),
      (DashboardSheet.serial(day), _today),
    );
    // Without a format the sheet would show 46391.
    for (final request in sheet.writes.last['requests'] as List) {
      expect(
        jsonEncode(request),
        contains('"numberFormat":{"type":"DATE","pattern":"yyyy-mm-dd"}'),
      );
    }
    await sheet.service.undo(postponed!);
    expect(jsonEncode([sheet.rows, sheet.closed]), before);
    sheet.rows[2][0] = '$day';
    expect(await sheet.service.postpone(row, day), isNull);
    // Another day, or words that are not a day, still stop it.
    for (final other in ['2026-10-29', '28 ottobre', '']) {
      sheet.rows[2][0] = other;
      await expectLater(
        sheet.service.done(row),
        fails(DashboardFailure.changed),
      );
    }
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
        accessToken: ({required ask}) async => null,
        client: MockClient((_) async => fail('no request')),
      ).done(row),
      fails(DashboardFailure.noAccess),
    );
  });

  test('a row moved by someone else in that instant comes back', () async {
    final sheet = _Sheet();
    sheet.rows.insert(2, [46001, 'Da fare', 'Vicina', 'Io', 'aperto']);
    sheet.meanwhile = (s) => s.rows.insert(1, [46002, 'Da fare', 'Nuova']);
    await expectLater(
      sheet.service.done(row),
      fails(DashboardFailure.restored),
    );
    expect(sheet.rows.skip(1).map((r) => r[2]).toSet(), {
      'Nuova',
      'Altra',
      'Vicina',
      'Modulo:  chiedere il numero',
    });
    expect(sheet.closed, hasLength(2));
    // Trying again closes the right one.
    expect(await sheet.service.done(row), isNotNull);
    expect(sheet.rows.skip(1).map((r) => r[2]).toSet(), {
      'Nuova',
      'Altra',
      'Vicina',
    });
    expect(sheet.closed, hasLength(3));
  });

  test('undo too never takes away another closed row', () async {
    final sheet = _Sheet();
    final change = await sheet.service.done(row);
    sheet.closed.add([_today, 'Dopo', 'completato', 'Email']);
    sheet.meanwhile = (s) => s.closed.removeAt(1);
    await expectLater(
      sheet.service.undo(change!),
      fails(DashboardFailure.check),
    );
  });

  test('words added later; undo still finds the row', () async {
    final sheet = _Sheet();
    final before = jsonEncode(sheet.rows);
    final change = (await sheet.service.done(row))!;
    await sheet.service.describe(change, 'Sentita Anna');
    expect(sheet.closed.last[2], 'completato; Sentita Anna');
    await sheet.service.undo(change);
    expect(jsonEncode(sheet.rows), before);
    expect(sheet.closed, hasLength(2));
  });

  group('journal', () {
    late AppDatabase db;
    late TaskRepository repo;
    late _Sheet sheet;
    late DashboardJournal journal;
    late String id;
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = TaskRepository(db, deviceId: 'fixture');
      sheet = _Sheet();
      journal = DashboardJournal(repo, sheet.service);
      id = await repo.create(
        'Sollecitare Anna: Modulo: chiedere…',
        notes: _notes,
        status: TaskStatus.proposed,
        externalSource: emailTaskSource,
        externalId: 'aaaaaa1:x',
      );
    });
    tearDown(() async {
      journal.dispose();
      await db.close();
    });
    Future<Task> read() =>
        (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingle();

    test('without network the tap is kept and written later', () async {
      sheet.refuse = 500;
      final done = await journal.done(await read(), row);
      await journal.flush();
      expect((await read()).status, TaskStatus.completed.name);
      var entry = (await journal.entry(done))!;
      expect(
        (entry.state, entry.error),
        (JournalState.waiting, DashboardFailure.offline),
      );
      await journal.describe(done, 'Sentita');
      // The app closes and opens again.
      final again = DashboardJournal(repo, sheet.service);
      addTearDown(again.dispose);
      sheet.refuse = 0;
      await again.flush();
      entry = (await again.entry(done))!;
      expect((entry.state, entry.error), (JournalState.written, null));
      expect(sheet.closed.last[2], 'completato; Sentita');
      await again.flush();
      expect(sheet.closed, hasLength(3));
    });

    test('undone before the network is back, nothing is written', () async {
      sheet.refuse = 500;
      final done = await journal.done(await read(), row);
      await journal.flush();
      await journal.undo(done);
      sheet.refuse = 0;
      await journal.flush();
      expect(sheet.writes, isEmpty);
      expect(await journal.read(), isEmpty);
      expect(isProposal((await read()).status), isTrue);
    });

    test('an uncertain answer is repeated without writing twice', () async {
      sheet.failWrite = true;
      final done = await journal.done(await read(), row);
      await journal.flush();
      expect((await journal.entry(done))!.error, DashboardFailure.uncertain);
      sheet.failWrite = false;
      await journal.flush();
      expect(sheet.writes, hasLength(1));
      expect((await journal.entry(done))!.state, JournalState.written);
      sheet.failWrite = true;
      await journal.undo(done);
      await journal.flush();
      sheet.failWrite = false;
      await journal.flush();
      expect(await journal.read(), isEmpty);
      expect(sheet.rows, hasLength(3));
      expect(sheet.closed, hasLength(2));
    });

    test('a changed row gives the proposal back and says so', () async {
      sheet.rows[2][2] = 'Altro';
      final done = await journal.done(await read(), row);
      await journal.flush();
      final entry = (await journal.entry(done))!;
      expect(
        (entry.state, entry.error),
        (JournalState.blocked, DashboardFailure.changed),
      );
      expect(isProposal((await read()).status), isTrue);
      expect(sheet.writes, isEmpty);
    });

    test('what build 414 kept can still be undone', () async {
      final change = await sheet.service.done(row);
      await repo.setCompleted(await read(), true);
      await db.writeState(
        'dashboard_changes',
        jsonEncode([
          {
            'task': id,
            'proposal': true,
            'at': AppClock.nowUtc().toIso8601String(),
            'change': change!.toJson(),
          },
        ]),
      );
      final entry = (await journal.read()).single;
      expect(entry.state, JournalState.written);
      await journal.undo(entry.id);
      await journal.flush();
      expect(sheet.rows, hasLength(3));
      expect(isProposal((await read()).status), isTrue);
    });

    Widget app(Widget Function(BuildContext context) body) => MaterialApp(
      home: Builder(builder: (context) => Scaffold(body: body(context))),
    );
    Future<void> pump(WidgetTester tester, {bool writable = true}) async {
      final task = await read();
      await tester.pumpWidget(
        app(
          (_) => Column(
            children: [
              DashboardStatus(journal: journal),
              Expanded(
                child: ProposalsView(
                  key: UniqueKey(),
                  tasks: [if (isProposal(task.status)) task],
                  today: const CivilDate(2026, 12, 25),
                  repository: repo,
                  onOpen: (_) {},
                  dashboard: writable ? journal : null,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('one tap closes the row, with details and undo', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Sollecitare Anna · Data: 28 ott'), findsOneWidget);
      await tester.tap(find.text('Già fatto'));
      await tester.pumpAndSettle();
      expect(sheet.closed.last[2], 'completato');
      expect((await read()).status, TaskStatus.completed.name);
      await tester.tap(find.text('Aggiungi dettagli'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('dashboard-note')),
        'Sentita',
      );
      await tester.tap(find.byKey(const ValueKey('dashboard-save')));
      await tester.pumpAndSettle();
      expect(sheet.closed.last[2], 'completato; Sentita');
      expect(find.byKey(const ValueKey('dashboard-status')), findsNothing);
      await close(tester);
    });

    testWidgets('postponed, then undone from the message', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Rimanda'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tra una settimana'));
      await tester.pumpAndSettle();
      expect(
        sheet.rows[2][0],
        DashboardSheet.serial(const CivilDate(2027, 1, 1)),
      );
      expect((await read()).deletedAt, isNotNull);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(find.text('Annullato'), findsOneWidget);
      expect(sheet.rows[2][0], _due);
      expect((await read()).deletedAt, isNull);
      expect(isProposal((await read()).status), isTrue);
      await close(tester);
    });

    testWidgets('a waiting change shows above, and its register', (
      tester,
    ) async {
      sheet.refuse = 500;
      await pump(tester);
      await tester.tap(find.text('Già fatto'));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 modifica in attesa'), findsOneWidget);
      sheet.refuse = 0;
      await tester.tap(find.byKey(const ValueKey('dashboard-status')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Già fatto · '), findsOneWidget);
      expect(sheet.closed, hasLength(3));
      await tester.tap(find.widgetWithText(TextButton, 'Annulla').last);
      await tester.pumpAndSettle();
      expect(sheet.closed, hasLength(2));
      expect(find.textContaining('Nessuna modifica'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a completed task asks before closing its row', (tester) async {
      await repo.acceptProposal(await read());
      Future<void> tick() async {
        final task = await read();
        expect(DashboardJournal.fromDashboard(task), isTrue);
        await tester.pumpWidget(
          app(
            (context) => TaskTile(
              key: UniqueKey(),
              task: task,
              repository: repo,
              onCompleted: () =>
                  unawaited(askToCloseRow(context, journal, task)),
            ),
          ),
        );
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();
      }

      await tick();
      expect(find.textContaining('Chiudere anche la riga'), findsOneWidget);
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
      await tester.tap(find.text('Lascia aperta'));
      await tester.pumpAndSettle();
      expect(sheet.closed, hasLength(2));
      expect(await journal.pending(), isEmpty);
      await close(tester);
    });

    testWidgets('sheets stay above the system buttons and the keyboard', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await pump(tester);
      void above(Finder last, double limit) {
        expect(tester.takeException(), isNull);
        expect(tester.getRect(last).bottom, lessThanOrEqualTo(limit));
      }

      await tester.tap(find.text('Rimanda'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Scegli il giorno'));
      await tester.pumpAndSettle();
      above(find.text('Scegli il giorno'), 592);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Già fatto'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Aggiungi dettagli'));
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('dashboard-save'));
      above(save, 592);
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      tester.view.padding = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      above(save, 390);
      await close(tester);
    });

    testWidgets('without access to the sheet nothing changes', (tester) async {
      await pump(tester, writable: false);
      expect(find.text('Già fatto'), findsNothing);
      expect(find.text('Aggiungi a Oggi'), findsOneWidget);
      await close(tester);
    });
  });
}
