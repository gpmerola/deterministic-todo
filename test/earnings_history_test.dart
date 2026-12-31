import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local_settings.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/earnings_history.dart';
import 'package:deterministic_todo/domain/private_earnings.dart';
import 'package:deterministic_todo/domain/visit_outcome.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/services/earnings_history.dart';
import 'package:deterministic_todo/services/export_service.dart';
import 'package:deterministic_todo/services/private_earnings_service.dart';
import 'package:deterministic_todo/ui/earnings_history_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

AgendaEntry _entry(String title, {String id = 'v', DateTime? start}) {
  final at = start ?? DateTime(2026, 12, 10, 10);
  return AgendaEntry(
    instanceId: id,
    calendarIds: const ['semble'],
    title: title,
    start: at,
    end: at.add(const Duration(minutes: 45)),
    allDay: false,
  );
}

class _Earnings extends PrivateEarningsService {
  _Earnings(super.agenda);
  final asked = <DateTime>[];
  String? problem;
  bool fail = false;
  bool empty = false;

  @override
  Future<PrivateEarnings> read(DateTime asOf) async {
    asked.add(asOf);
    if (fail) throw StateError('synthetic');
    final result = estimatePrivateEarnings(
      [
        if (!empty)
          _entry(
            'Follow-up Consultation (15 min) - WPA',
            start: DateTime(asOf.year, asOf.month, 5, 10),
          ),
      ],
      asOf,
      outcome: (_) => VisitOutcome.unknown,
    );
    return problem == null
        ? result.withSembleVisits(1)
        : result.withSembleProblem(problem!);
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('tipo, età e pagatore dalle etichette di Semble', () {
    void expectSource(
      String title,
      String type,
      int minutes,
      String age,
      String payer, {
      bool urgent = false,
    }) => expect(visitSource(_entry(title), typeOnly: true), (
      type: type,
      minutes: minutes,
      urgent: urgent,
      age: age,
      payer: payer,
    ), reason: title);
    const self = selfPay;
    const generic = 'Assicurazione non specificata';
    const none = 'Non indicata';
    expectSource(
      'Follow-up Consultation (15 min) - WPA',
      'FU',
      15,
      none,
      'WPA',
    );
    expectSource(
      'Follow-up Consultation - 30 min (PLE)',
      'FU',
      30,
      none,
      'PLE',
    );
    expectSource(
      'Follow-up Consultation - 30 min (R)',
      'FU',
      30,
      none,
      referral,
    );
    expectSource(
      'Urgent Follow-up Consultation (15 min) ',
      'FU',
      15,
      none,
      self,
      urgent: true,
    );
    expectSource(
      'Initial Consultation (Child And Adolescent) - 60 min',
      'IA',
      60,
      'Minore',
      self,
    );
    expectSource(
      'Initial Consultation (Child & Adolescent) (90 minutes) - AVIVA',
      'IA',
      90,
      'Minore',
      'AVIVA',
    );
    expectSource(
      'Initial Consultation (Adult) - 60 min - Other Insurances',
      'IA',
      60,
      'Adulto',
      'Altra assicurazione',
    );
    expectSource(
      'ADHD Assessment - Diagnostic Feedback (Insurance) (30 min)',
      'ADHD feedback',
      30,
      none,
      generic,
    );
    expectSource(
      'ADHD Assessment (Adult) (75 minutes) - (PLE)',
      'ADHD valutazione',
      75,
      'Adulto',
      'PLE',
    );
    expectSource(
      "ASD Assessments (Adult & child and Adolescent) Vitality 60'",
      'ASD',
      60,
      none,
      'Vitality',
    );
    expectSource(
      "ASD Assessments 60' · 3rd Appointment · OLD",
      'ASD',
      60,
      none,
      self,
    );
    expectSource(
      'Follow-up 15 min - Nuova Cassa',
      'FU',
      15,
      none,
      'NUOVA CASSA',
    );
    expect(payerGroup('WPA'), 'assicurazione');
    expect(payerGroup(self), 'self pay');
    expect(payerGroup('PLE'), 'assicurazione');
    expect(payerGroup(referral), 'da chiarire');
    expect(payerGroup('Kove'), 'assicurazione');
  });

  test('fuori da Semble un testo ignoto non si salva: può essere un nome', () {
    final source = visitSource(
      _entry('Follow-up 30 min Persona Sintetica'),
      typeOnly: false,
    );
    expect(source.payer, unknownPayer);
    expect(source.type, 'FU');
  });

  test('i gruppi della stima tornano con i totali, escluse comprese', () {
    final outcomes = {
      'a': VisitOutcome.unknown,
      'b': VisitOutcome.dna,
      'c': VisitOutcome.cancelled,
      'd': VisitOutcome.incomplete,
      'e': VisitOutcome.unknown,
      'f': VisitOutcome.unknown,
    };
    final result = estimatePrivateEarnings(
      [
        for (final (index, id) in outcomes.keys.indexed)
          _entry(
            id == 'f'
                ? 'Sconosciuto 45 min'
                : 'Follow-up Consultation - 30 min (PLE)',
            id: id,
            start: DateTime(2026, 12, id == 'e' ? 31 : 2 + index, 20),
          ),
      ],
      DateTime(2026, 12, 31, 18),
      outcome: (entry) => outcomes[entry.instanceId]!,
    );
    final month = EarningsMonth(
      month: '2026-12',
      savedAt: DateTime(2026, 12, 31, 18),
      complete: true,
      groups: result.groups,
    );
    expect(result.groups.values.fold(0, (a, b) => a + b), 6);
    expect(month.pence, result.monthPence);
    expect(month.pence, 22000);
    expect(month.visits, 3);
    expect(month.byPayer.first.key, 'PLE');
    final copy = EarningsMonth.decode(month.encode())!;
    expect(copy.groups, month.groups);
    expect(copy.savedAt, month.savedAt);
    // Months saved by build 430.
    final old = EarningsMonth.decode(
      month.encode().replaceAll('"PLE"', '"Self pay (presunto)"'),
    )!;
    expect(old.byPayer.first.key, selfPay);
    expect(old.pence, month.pence);
    expect(EarningsMonth.decode('{"v":2}'), isNull);
    expect(EarningsMonth.decode('non json'), isNull);

    final rows = earningsCsv([month]).split('\r\n');
    expect(rows, hasLength(7));
    expect(
      rows,
      contains(
        '"2026-12","provvisorio","FU","30","no","Non indicata","PLE",'
        '"assicurazione","prevista","1","110","110","2026-12-31","si"',
      ),
    );
    expect(
      rows.where((row) => row.contains('"DNA"')).single,
      contains('"110","0"'),
    );
    expect(
      rows.where((row) => row.contains('"SCONOSCIUTO"')).single,
      contains('"1","","",'),
    );
  });

  group('salvataggio', () {
    late AppDatabase db;
    late _Earnings earnings;
    late EarningsHistory history;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      earnings = _Earnings(AndroidAgendaService(db));
      history = EarningsHistory(earnings);
    });
    tearDown(() => db.close());
    Future<void> run(DateTime at) => history.saveIfDue(now: () => at);
    Future<List<String>> saved() async => [
      for (final month in await history.months()) month.month,
    ];
    Future<void> savePast() async {
      for (var hour = 0; hour < 3; hour++) {
        await run(DateTime(2026, 12, 20, hour));
      }
      earnings.asked.clear();
    }

    test('recupera i tre mesi precedenti, uno alla volta', () async {
      await run(DateTime(2026, 12, 20, 9));
      expect(await saved(), ['2026-11']);
      await run(DateTime(2026, 12, 20, 10));
      await run(DateTime(2026, 12, 20, 11));
      expect(await saved(), ['2026-11', '2026-10', '2026-09']);
      await run(DateTime(2026, 12, 20, 12));
      expect(earnings.asked, hasLength(3));
    });

    test('ultima sera, poi una sola lettura definitiva', () async {
      await savePast();
      await run(DateTime(2026, 12, 31, 17, 59));
      expect(earnings.asked, isEmpty);
      await run(DateTime(2026, 12, 31, 18));
      await run(DateTime(2026, 12, 31, 19));
      expect(earnings.asked, [DateTime(2026, 12, 31, 18)]);
      expect((await history.months()).first.provisional, isTrue);
      await run(DateTime(2027, 1, 1, 9));
      expect(earnings.asked, hasLength(1));
      await run(DateTime(2027, 1, 2, 9));
      await run(DateTime(2027, 1, 2, 10));
      expect(earnings.asked, hasLength(2));
      final month = (await history.months()).first;
      expect(month.month, '2026-12');
      expect(month.provisional, isFalse);
    });

    test('telefono spento l ultima sera: salva appena può', () async {
      await savePast();
      await run(DateTime(2027, 1, 1, 8));
      expect((await saved()).first, '2026-12');
      await run(DateTime(2027, 1, 2, 8));
      expect(earnings.asked, hasLength(1));
    });

    test('senza Semble riprova, e non peggiora un mese completo', () async {
      await savePast();
      earnings.problem = 'Semble non risponde';
      await run(DateTime(2026, 12, 31, 18));
      expect((await history.months()).first.complete, isFalse);
      // The same run again at once: not yet.
      await run(DateTime(2026, 12, 31, 18, 10));
      expect(earnings.asked, hasLength(1));
      earnings.problem = null;
      await run(DateTime(2026, 12, 31, 19));
      expect((await history.months()).first.complete, isTrue);

      earnings.problem = 'Semble non risponde';
      await run(DateTime(2027, 1, 2, 9));
      expect((await history.months()).first.complete, isTrue);
      earnings
        ..problem = null
        ..empty = true;
      await run(DateTime(2027, 1, 3, 9));
      expect((await history.months()).first.visits, 1);
      expect((await history.months()).first.provisional, isTrue);
    });

    test('un errore non ferma il resto e si riprova con calma', () async {
      earnings.fail = true;
      await run(DateTime(2026, 12, 20, 9));
      await run(DateTime(2026, 12, 20, 10));
      expect(earnings.asked, hasLength(1));
      earnings.fail = false;
      await run(DateTime(2026, 12, 20, 21));
      expect(await saved(), ['2026-11']);
      expect(await LocalSettings(db).read(EarningsHistory.attemptKey), isNull);
    });

    test('il riepilogo affianca i mesi e aggiunge quello in corso', () async {
      await run(DateTime(2026, 12, 20, 9));
      final months = await history.monthsSoFar(
        now: () => DateTime(2026, 12, 20, 12),
      );
      expect(months.map((m) => m.month), ['2026-12', '2026-11']);
      expect(await saved(), ['2026-11']);
      final rows = earningsSummaryCsv(months).split('\r\n');
      expect(
        rows.first,
        '"sezione","voce","2026-11 visite","2026-11 gbp",'
        '"2026-12 visite","2026-12 gbp","totale visite","totale gbp"',
      );
      expect(rows[1], contains('"definitivo","","provvisorio",""'));
      expect(rows[2], '"Totale","Tutte le visite","1","65","1","65","2","130"');
      expect(rows, contains('"Pagatore","WPA","1","65","1","65","2","130"'));
      expect(rows, contains('"Tipo","FU 15 min","1","65","1","65","2","130"'));

      // No estimate now: the saved months are still exported.
      earnings.fail = true;
      final later = await history.monthsSoFar(now: () => DateTime(2027, 2, 3));
      expect(later.map((m) => m.month), ['2026-11']);
    });

    test('nel backup, e un ripristino non sostituisce un mese', () async {
      await run(DateTime(2026, 12, 20, 9));
      final json = await ExportService(db).exportJson();
      final keys = [
        for (final row in (jsonDecode(json) as Map)['settings'] as List)
          (row as Map)['key'],
      ];
      expect(keys, ['${earningsMonthPrefix}2026-11']);

      final other = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(other.close);
      final restored = EarningsHistory(_Earnings(AndroidAgendaService(other)));
      await ExportService(other).importValidated(json);
      expect((await restored.months()).single.month, '2026-11');
      const key = '${earningsMonthPrefix}2026-11';
      final newer = EarningsMonth(
        month: '2026-11',
        savedAt: DateTime(2026, 12, 25),
        complete: true,
        groups: const {},
      ).encode();
      await LocalSettings(other).write(key, newer);
      await ExportService(other).importValidated(json);
      expect(await LocalSettings(other).read(key), newer);
    });

    testWidgets('lo storico mostra i pagatori ed esporta il CSV', (
      tester,
    ) async {
      Map<String, String>? files;
      await tester.runAsync(() => run(DateTime(2026, 12, 20, 9)));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EarningsHistorySheet(
              history: history,
              share: (value) async => files = value,
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(find.textContaining('Novembre'), findsOneWidget);
      expect(find.text('1 visita · WPA £65'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('earnings-export')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(files!.keys, [
        'lavoro-privato-riepilogo.csv',
        'lavoro-privato-dettaglio.csv',
      ]);
      expect(
        files!['lavoro-privato-dettaglio.csv'],
        contains('"2026-11","definitivo","FU","15"'),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  });
}
