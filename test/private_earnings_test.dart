import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/private_earnings.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/services/private_earnings_service.dart';
import 'package:deterministic_todo/ui/private_earnings_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final now = DateTime(2026, 10, 12, 18);
AgendaEntry entry(
  String title,
  int minutes, {
  DateTime? start,
  String id = '1',
  bool allDay = false,
  bool unanswered = false,
  String? taskId,
}) {
  final at = start ?? DateTime(2026, 10, 5, 10);
  return AgendaEntry(
    instanceId: id,
    calendarIds: const ['private'],
    title: title,
    start: at,
    end: at.add(Duration(minutes: minutes)),
    allDay: allDay,
    unanswered: unanswered,
    taskId: taskId,
  );
}

class _Agenda extends AndroidAgendaService {
  _Agenda(super.database);
  AgendaAccess permission = AgendaAccess.granted;
  bool fail = false;
  int reads = 0;
  DateTime? from;
  DateTime? until;
  List<String>? ids;
  List<AgendaCalendar> sources = const [
    AgendaCalendar(id: 'private', name: 'Semble', accountName: ''),
    AgendaCalendar(id: 'copy', name: 'heydoc', accountName: ''),
    AgendaCalendar(id: 'other', name: 'Other work', accountName: ''),
  ];
  @override
  Future<AgendaAccess> access() async => permission;
  @override
  Future<List<AgendaCalendar>> calendars() async => sources;
  @override
  Future<List<AgendaSourceEvent>> events(
    DateTime start,
    DateTime end,
    List<String> calendarIds,
  ) async {
    reads++;
    from = start;
    until = end;
    ids = calendarIds;
    if (fail) throw StateError('Synthetic provider failure');
    return [
      for (final id in ['private', 'copy'])
        AgendaSourceEvent(
          instanceId: id,
          calendarId: id,
          title: 'Follow-up',
          start: DateTime(2026, 10, 5, 10),
          end: DateTime(2026, 10, 5, 10, 15),
          allDay: false,
        ),
      AgendaSourceEvent(
        instanceId: 'scheduled',
        calendarId: 'private',
        title: 'Prima visita',
        start: DateTime(2026, 10, 20, 10),
        end: DateTime(2026, 10, 20, 11),
        allDay: false,
      ),
      AgendaSourceEvent(
        instanceId: 'canceled',
        calendarId: 'private',
        title: 'Prima visita',
        start: DateTime(2026, 10, 6, 10),
        end: DateTime(2026, 10, 6, 11),
        allDay: false,
        canceled: true,
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('it'));

  test('fee schedule and conservative unknowns', () {
    final cases = <(String, int, PrivateFee?)>[
      ('Prima visita adulti', 60, PrivateFee.initial),
      ('Initial consultation C&A', 90, PrivateFee.childInitial),
      ('Initial child consultation', 60, PrivateFee.initial),
      ('Follow-up', 15, PrivateFee.followUp15),
      ('Follow up urgente', 30, PrivateFee.followUp30),
      ('Repeat prescription', 5, PrivateFee.prescription),
      ('Report', 30, PrivateFee.letter),
      ('ADHD assessment', 90, PrivateFee.adhdAssessment),
      ('ADHD diagnostic feedback', 30, PrivateFee.adhdFeedback),
      ('ADHD follow-up', 30, PrivateFee.followUp30),
      ('ADHD assessment report', 30, null),
      ('ADHD feedback report', 30, null),
      ('ASD assessment', 90, null),
      ('Synthetic person', 60, null),
      ('Appointment', 60, null),
      ('Follow-up', 45, null),
      ('Follow-up consultation 30 minutes', 45, PrivateFee.followUp30),
      ('Urgent initial adult consultation 60 min', 75, PrivateFee.initial),
      ('Follow-up 15 min / 30 min', 45, null),
      ('Follow-up 30 min', 15, null),
      // Paid as adults until OPUK says otherwise (build 320).
      (
        'ADHD Assessment (Child & Adolescent) - Vitality (75 min)',
        75,
        PrivateFee.adhdAssessment,
      ),
      ('ADHD feedback child', 30, PrivateFee.adhdFeedback),
      ('Prima visita', 90, null),
    ];
    for (final (title, minutes, fee) in cases) {
      expect(privateFeeFor(entry(title, minutes)), fee, reason: title);
    }
  });

  test('ASD: solo il vecchio percorso ha una tariffa (build 424)', () {
    final before = DateTime(2026, 12, 6, 10);
    final after = DateTime(2026, 12, 7, 10);
    const old = 'ASD Assessments - 3rd Appointment (60 min) - OLD';
    const plain = 'ASD Assessments - 3rd Appointment (60 min)';
    for (final (title, minutes, start, fee)
        in <(String, int, DateTime, PrivateFee?)>[
          (old, 75, after, PrivateFee.asdAppointment),
          (plain, 60, before, PrivateFee.asdAppointment),
          (plain, 60, after, null),
          ('ASD assessment ADI-R', 150, after, null),
          ('ASD feedback', 30, after, null),
          ('ASD report - OLD', 60, before, null),
        ]) {
      expect(
        privateFeeFor(entry(title, minutes, start: start)),
        fee,
        reason: '$title, $start',
      );
    }
    expect(PrivateFee.asdAppointment.pence, 13800);
  });

  test('i non valorizzati sono elencati con data e titolo (build 319)', () {
    final result = estimatePrivateEarnings([
      entry('Follow-up', 15, id: 'priced'),
      entry('ASD assessment', 90, id: 'asd', start: DateTime(2026, 10, 6, 9)),
      entry('Follow-up', 45, id: 'odd', start: DateTime(2026, 10, 2, 9)),
    ], now);
    expect(result.unpriced, 2);
    expect(result.unpricedEntries, [
      (start: DateTime(2026, 10, 2, 9), title: 'Follow-up'),
      (start: DateTime(2026, 10, 6, 9), title: 'ASD assessment'),
    ]);
  });

  test(
    'current civil month, completed appointments only, no tasks or absences',
    () {
      final valid = entry('Follow-up', 15);
      final result = estimatePrivateEarnings([
        valid,
        valid,
        entry(
          'Prima visita',
          60,
          id: 'last-month',
          start: DateTime(2026, 9, 30, 23, 30),
        ),
        entry('Prima visita', 60, id: 'future', start: DateTime(2026, 10, 13)),
        entry(
          'Prima visita',
          60,
          id: 'ongoing',
          start: now.subtract(const Duration(minutes: 30)),
        ),
        entry('Prima visita', 60, id: 'all-day', allDay: true),
        entry('Prima visita', 60, id: 'unanswered', unanswered: true),
        entry('Prima visita', 60, id: 'task', taskId: 'task'),
        entry('Cancelled: Prima visita', 60, id: 'canceled'),
        entry('Follow-up - DNA', 30, id: 'dna'),
        entry('Unknown service', 30, id: 'unknown'),
        entry(
          'Follow-up',
          30,
          id: 'ends-now',
          start: now.subtract(const Duration(minutes: 30)),
        ),
        entry('Follow-up', 15, id: 'month-start', start: DateTime(2026, 10)),
      ], now);
      expect(result.pence, 24000);
      expect(result.visits, 3);
      expect(result.unpriced, 1);
      expect(result.scheduledPence, 34000);
      expect(result.scheduledVisits, 2);
      expect(result.monthPence, 58000);
      expect(estimatePrivateEarnings([valid], DateTime(2026, 11, 1)).pence, 0);
      expect(
        estimatePrivateEarnings([
          entry('Follow-up', 15, start: DateTime(2026, 12, 31)),
        ], DateTime(2027, 1, 1)).pence,
        0,
      );
    },
  );

  test(
    'scheduled excludes other months, canceled events and duplicate occurrences',
    () {
      final future = entry(
        'Follow-up',
        30,
        id: 'future',
        start: DateTime(2026, 10, 20),
      );
      final result = estimatePrivateEarnings([
        future,
        future,
        entry('Prima visita', 60, id: 'november', start: DateTime(2026, 11)),
        entry(
          'Prima visita',
          60,
          id: 'september',
          start: DateTime(2026, 9, 30, 23, 30),
        ),
        entry(
          'Cancelled: Prima visita',
          60,
          id: 'canceled',
          start: DateTime(2026, 10, 20),
        ),
        entry('Follow-up - DNA', 30, id: 'dna', start: DateTime(2026, 10, 20)),
        entry(
          'Unknown service',
          30,
          id: 'unknown',
          start: DateTime(2026, 10, 20),
        ),
        entry(
          'Prima visita',
          60,
          id: 'all-day',
          allDay: true,
          start: DateTime(2026, 10, 20),
        ),
        entry(
          'Prima visita',
          60,
          id: 'unanswered',
          unanswered: true,
          start: DateTime(2026, 10, 20),
        ),
        entry(
          'Follow-up',
          30,
          id: 'cross-month',
          start: DateTime(2026, 10, 31, 23, 45),
        ),
      ], now);
      expect(result.pence, 0);
      expect(result.unpriced, 0);
      expect(result.scheduledPence, 22000);
      expect(result.scheduledVisits, 2);
      expect(result.scheduledUnpriced, 1);
      expect(result.monthPence, 22000);
      final december = estimatePrivateEarnings([
        entry('Follow-up', 15, start: DateTime(2026, 12, 31, 23, 45)),
        entry('Follow-up', 30, id: 'january', start: DateTime(2027, 1)),
      ], DateTime(2026, 12, 1));
      expect(december.monthPence, 6500);
    },
  );

  test('appointment moves from scheduled to accrued exactly at its end', () {
    final appointment = entry(
      'Follow-up',
      30,
      start: DateTime(2026, 10, 12, 18),
    );
    final before = estimatePrivateEarnings([
      appointment,
    ], DateTime(2026, 10, 12, 18, 29));
    final after = estimatePrivateEarnings([
      appointment,
    ], DateTime(2026, 10, 12, 18, 30));
    expect(before.pence, 0);
    expect(before.scheduledPence, 11000);
    expect(after.pence, 11000);
    expect(after.scheduledPence, 0);
    expect(before.monthPence, after.monthPence);
  });

  test('ADHD package charged by stage without an extra report', () {
    final result = estimatePrivateEarnings([
      entry('ADHD assessment', 90),
      entry('ADHD feedback', 30, id: 'feedback'),
      entry('ADHD report', 30, id: 'report'),
    ], now);
    expect(result.pence, 30000);
    expect(result.unpriced, 1);
  });

  test(
    'provider reads only this month and private sources; exact duplicates merge',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final agenda = _Agenda(db);
      final result = await PrivateEarningsService(agenda).load(now: now);
      expect(agenda.from, DateTime(2026, 10));
      expect(agenda.until, DateTime(2026, 11));
      expect(agenda.ids, ['private', 'copy']);
      expect(agenda.reads, 1);
      expect(result.pence, 6500);
      expect(result.visits, 1);
      expect(result.scheduledPence, 17000);
      expect(result.monthPence, 23500);
    },
  );

  test(
    'missing permissions or calendars never masquerade as zero income',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final agenda = _Agenda(db)..permission = AgendaAccess.denied;
      final service = PrivateEarningsService(agenda);
      await expectLater(
        service.load(now: now),
        throwsA(isA<PrivateEarningsUnavailable>()),
      );
      agenda.permission = AgendaAccess.granted;
      agenda.sources = [];
      await expectLater(
        service.load(now: now),
        throwsA(isA<PrivateEarningsUnavailable>()),
      );
      expect(agenda.reads, 0);
    },
  );

  testWidgets(
    'sheet shows named month, estimate, counts and a safe retry error',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final agenda = _Agenda(db);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PrivateEarningsSheet(
              service: _FixedService(agenda),
              now: () => DateTime(2026, 10, 12, 18),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lavoro privato · '), findsOneWidget);
      expect(find.text('Ottobre'), findsOneWidget);
      // Accrued total and the follow-up row.
      expect(find.text('£65'), findsNWidgets(2));
      expect(find.text('Maturato finora'), findsOneWidget);
      expect(find.text('Previsto a fine mese: £235'), findsOneWidget);
      expect(find.text('Future'), findsOneWidget);
      expect(find.text(PrivateFee.initial.label), findsOneWidget);
      expect(find.text('£170'), findsOneWidget);
      expect(find.byKey(const ValueKey('earnings-notes')), findsNothing);
      agenda.fail = true;
      await tester.ensureVisible(find.text('Aggiorna'));
      await tester.tap(find.text('Aggiorna'));
      await tester.pumpAndSettle();
      expect(
        find.text('Stima non disponibile. Riprova tra poco.'),
        findsOneWidget,
      );
      expect(find.text('£65'), findsNothing);
      expect(find.textContaining('£235'), findsNothing);
      expect(find.textContaining('Synthetic provider failure'), findsNothing);
    },
  );

  testWidgets('menu dei mesi: corrente e 3 precedenti, mese passato chiuso', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = _MonthService(_Agenda(db));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrivateEarningsSheet(
            service: service,
            now: () => DateTime(2026, 11, 3, 10),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(service.asked.single, DateTime(2026, 11, 3, 10));
    await tester.tap(find.byKey(const ValueKey('earnings-month')));
    await tester.pumpAndSettle();
    for (final month in ['Ottobre', 'Settembre', 'Agosto']) {
      expect(find.text(month).last, findsOneWidget);
    }
    expect(find.text('Luglio'), findsNothing);
    await tester.tap(find.text('Settembre').last);
    await tester.pumpAndSettle();
    expect(
      service.asked.last,
      DateTime(2026, 10).subtract(const Duration(milliseconds: 1)),
    );
    expect(find.text('Maturato nel mese'), findsOneWidget);
    expect(find.textContaining('Previsto a fine mese'), findsNothing);
    expect(find.text('Future'), findsNothing);
  });

  testWidgets('riaprendo si vede subito l ultima stima (build 425)', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = _SlowService(_Agenda(db));
    Future<void> open(Key key) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrivateEarningsSheet(
            key: key,
            service: service,
            now: () => now,
          ),
        ),
      ),
    );
    await open(const ValueKey(1));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Previsto a fine mese: £235'), findsOneWidget);
    await open(const ValueKey(2));
    await tester.pump();
    expect(find.text('Previsto a fine mese: £235'), findsOneWidget);
    expect(find.byKey(const ValueKey('earnings-refreshing')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byKey(const ValueKey('earnings-refreshing')), findsNothing);
  });

  testWidgets('una riga chiusa riassume le esclusioni (build 422)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    EarningsVisit visit(int day, PrivateFee? fee, {DateTime? cancelledAt}) => (
      start: DateTime(2026, 10, day, 10),
      title: 'ASD assessment',
      fee: fee,
      cancelledAt: cancelledAt,
    );
    final service = _ReadyService(
      _Agenda(db),
      PrivateEarnings(
        asOf: now,
        counts: const {PrivateFee.childInitial: 4, PrivateFee.followUp30: 35},
        unpriced: 1,
        scheduledCounts: const {PrivateFee.followUp30: 4},
        scheduledUnpriced: 0,
        unpricedEntries: [
          (start: DateTime(2026, 10, 2, 10), title: 'ASD assessment'),
        ],
        dna: [visit(3, PrivateFee.followUp15)],
        cancelled: [
          visit(4, PrivateFee.initial, cancelledAt: DateTime(2026, 10, 3)),
          visit(5, PrivateFee.followUp15),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PrivateEarningsSheet(service: service, now: () => now),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('35'), findsOneWidget);
    expect(find.text('£4,290'), findsOneWidget);
    final summary = find.text('1 DNA · 2 cancellate · 1 senza prezzo');
    expect(summary, findsOneWidget);
    expect(find.textContaining('cancellata il'), findsNothing);
    await tester.ensureVisible(summary);
    await tester.tap(summary);
    await tester.pumpAndSettle();
    expect(find.text('Cancellate in Semble, escluse · £235'), findsOneWidget);
    expect(
      find.text(
        '4 ott, 10:00 · ${PrivateFee.initial.label} · £170 · '
        'cancellata il 3 ott',
      ),
      findsOneWidget,
    );
    expect(find.text('2 ott, 10:00 · ASD assessment'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _SlowService extends PrivateEarningsService {
  _SlowService(super.agenda);
  @override
  Future<PrivateEarnings> read(DateTime asOf) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    return super.read(asOf);
  }
}

class _ReadyService extends PrivateEarningsService {
  _ReadyService(super.agenda, this.result);
  final PrivateEarnings result;
  @override
  Future<PrivateEarnings> load({DateTime? now}) async => result;
}

class _MonthService extends PrivateEarningsService {
  _MonthService(super.agenda);
  final asked = <DateTime?>[];
  @override
  Future<PrivateEarnings> load({DateTime? now}) {
    asked.add(now);
    return super.load(now: now);
  }
}

class _FixedService extends PrivateEarningsService {
  _FixedService(super.agenda);
  @override
  Future<PrivateEarnings> load({DateTime? now}) =>
      super.load(now: DateTime(2026, 10, 12, 18));
}
