import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/ui/views/task_order.dart';
import 'package:deterministic_todo/ui/views/today_view.dart';
import 'package:deterministic_todo/ui/views/upcoming_view.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

Task _task(String id, {String? showDate, int priority = 1, int position = 0}) =>
    Task(
      id: id,
      title: 'Sintetica $id',
      itemKind: 'task',
      status: 'available',
      showDate: showDate,
      priority: priority,
      position: position,
      createdAt: 0,
      updatedAt: 0,
      logicalVersion: 1,
      deviceId: 'fixture',
    );

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('it'),
  supportedLocales: const [Locale('it')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('retap Today or Upcoming to return to the first row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskRepository(db, deviceId: 'fixture');
    final date = CivilDate.fromDateTime(DateTime.now());
    for (var i = 0; i < 24; i++) {
      await repo.create('Today $i', showDate: date.toString());
      await repo.create('Next $i', showDate: date.addDays(1).toString());
    }
    await tester.pumpWidget(
      TodoApp(repository: repo, enablePlatformServices: false),
    );
    await tester.pumpAndSettle();
    for (final (label, type) in [
      ('Oggi', TodayTaskList),
      ('Prossime', UpcomingTaskList),
    ]) {
      final destination = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      );
      await tester.tap(destination);
      await tester.pumpAndSettle();
      final list = find.descendant(
        of: find.byType(type),
        matching: find.byType(ListView),
      );
      final controller = tester.widget<ListView>(list).controller!;
      await tester.drag(list, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(0));
      await tester.tap(destination);
      await tester.pumpAndSettle();
      expect(controller.offset, 0);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  setUpAll(() => initializeDateFormatting('it'));

  test('ordine: priorità, poi oggi, posizione e id', () {
    final tasks = [
      _task('c', showDate: '2026-09-01', position: 1),
      _task('b', showDate: '2026-09-27', position: 2),
      _task('a', showDate: '2026-09-01', priority: 4, position: 3),
    ]..sort((x, y) => compareByPriority(x, y, '2026-09-27'));
    expect(tasks.map((t) => t.id), ['a', 'b', 'c']);
    final upcoming = [
      _task('late', showDate: '2026-10-02', priority: 4),
      _task('soon', showDate: '2026-09-28'),
    ]..sort((x, y) => compareByDateThenPriority(x, y, '2026-09-27'));
    expect(upcoming.map((t) => t.id), ['soon', 'late']);
  });

  testWidgets('Oggi separa le arretrate con intestazioni', (tester) async {
    await tester.pumpWidget(
      _host(
        TodayTaskList(
          today: '2026-09-27',
          tasks: [
            _task('old', showDate: '2026-09-20'),
            _task('now', showDate: '2026-09-27'),
            _task('inbox'),
          ],
          tileBuilder: (task) => Text(task.id),
        ),
      ),
    );
    final order = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .toList();
    expect(order, ['Arretrate', 'old', 'Oggi', 'now', 'inbox']);
  });

  testWidgets('Oggi mette solo ogni giorno in fondo, con una linea', (
    tester,
  ) async {
    final daily = _task(
      'daily',
      showDate: '2026-09-27',
    ).copyWith(recurrence: const Value(everyDayRecurrence));
    final weekly = _task(
      'weekly',
      showDate: '2026-09-27',
    ).copyWith(recurrence: const Value('calendar:week:1'));
    Future<void> show(List<Task> tasks) => tester.pumpWidget(
      _host(
        TodayTaskList(
          today: '2026-09-27',
          tasks: tasks,
          tileBuilder: (task) => Text(task.id),
        ),
      ),
    );
    await show([
      daily,
      _task('old', showDate: '2026-09-20'),
      weekly,
      _task('inbox'),
    ]);
    expect(tester.widgetList<Text>(find.byType(Text)).map((t) => t.data), [
      'Arretrate',
      'old',
      'Oggi',
      'weekly',
      'inbox',
      'daily',
    ]);
    expect(find.byKey(const ValueKey('today-daily-divider')), findsOneWidget);
    await show([daily]);
    expect(find.byKey(const ValueKey('today-daily-divider')), findsNothing);
    await show([weekly]);
    expect(find.byKey(const ValueKey('today-daily-divider')), findsNothing);
  });

  testWidgets('quotidiane riportate a oggi ad avvio e mezzanotte', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'fixture');
    await repository.create(
      'Quotidiana sintetica',
      showDate: '2026-09-20',
      recurrence: everyDayRecurrence,
    );
    var now = DateTime(2026, 9, 27, 23, 59);
    await tester.pumpWidget(
      TodoApp(
        repository: repository,
        enablePlatformServices: false,
        clock: () => now,
      ),
    );
    await tester.pumpAndSettle();
    expect((await db.select(db.tasks).getSingle()).showDate, '2026-09-27');
    now = DateTime(2026, 9, 28, 0, 0, 2);
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect((await db.select(db.tasks).getSingle()).showDate, '2026-09-28');
    expect(find.text('Arretrate'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });

  test('le attività arretrate mostrano da quando aspettano (build 380)', () {
    const today = CivilDate(2026, 11, 29);
    expect(overdueLabel(_task('y', showDate: '2026-11-28'), today), 'Ieri');
    expect(
      overdueLabel(_task('a', showDate: '2026-11-27'), today),
      '2 giorni fa',
    );
    expect(
      overdueLabel(_task('w', showDate: '2026-11-22'), today),
      '7 giorni fa',
    );
    expect(
      overdueLabel(_task('z', showDate: '2026-11-21'), today),
      'dal 21 nov',
    );
    expect(
      overdueLabel(_task('x', showDate: '2025-12-30'), today),
      'dal 30 dic 2025',
    );
    expect(overdueLabel(_task('b', showDate: '2026-11-29'), today), isNull);
    expect(overdueLabel(_task('c', showDate: '2026-12-01'), today), isNull);
    expect(overdueLabel(_task('d'), today), isNull);
  });

  testWidgets('Prossime mostra i giorni vuoti e carica altri giorni', (
    tester,
  ) async {
    var loads = 0;
    await tester.pumpWidget(
      _host(
        UpcomingTaskList(
          today: const CivilDate(2026, 9, 27),
          start: const CivilDate(2026, 9, 28),
          days: 2,
          tasks: [_task('x', showDate: '2026-09-29')],
          onLoadMore: () => loads++,
          tileBuilder: (task) => Text(task.id),
        ),
      ),
    );
    // today is 27 September: the 28th is tomorrow (build 350).
    expect(find.text('Domani · lunedì 28 settembre'), findsOneWidget);
    expect(find.text('Dopodomani · martedì 29 settembre'), findsOneWidget);
    expect(find.text('Nessuna attività'), findsNothing);
    expect(find.text('x'), findsOneWidget);
    expect(loads, 0);
    await tester.drag(find.byType(ListView), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(loads, 1);
  });

  testWidgets('Prossime non supera 180 giorni anche con elenco vuoto', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        UpcomingTaskList(
          today: const CivilDate(2026, 9, 27),
          start: const CivilDate(2026, 9, 28),
          days: 180,
          tasks: const [],
          onLoadMore: () => fail('limite superato'),
          tileBuilder: (_) => const SizedBox(),
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(find.textContaining('Vai a data'), findsOneWidget);
  });
  testWidgets('empty runs expand, stop at tasks and respect year boundaries', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        UpcomingTaskList(
          today: const CivilDate(2026, 12, 29),
          start: const CivilDate(2026, 12, 30),
          days: 6,
          tasks: [_task('A', showDate: '2027-01-02')],
          onLoadMore: () {},
          tileBuilder: (t) => Text(t.id),
        ),
      ),
    );
    expect(find.text('A'), findsOneWidget);
    final range = find.textContaining('30 dic → 1 gen 2027');
    expect(range, findsOneWidget);
    expect(find.textContaining('3 gen → 4 gen 2027'), findsOneWidget);
    expect(find.textContaining('Domani ·'), findsNothing);
    await tester.tap(range);
    await tester.pumpAndSettle();
    expect(find.textContaining('Domani ·'), findsOneWidget);
    expect(find.textContaining('1 gennaio'), findsOneWidget);
    await tester.tap(range);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 gennaio'), findsNothing);
  });

  testWidgets('a mezzanotte Oggi si aggiorna senza scritture', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'fixture');
    await repository.create('Domani sintetico', showDate: '2026-09-28');
    await db.delete(db.outboxEntries).go();
    final before = await db.select(db.tasks).getSingle();
    var now = DateTime(2026, 9, 27, 23, 59);
    await tester.pumpWidget(
      TodoApp(
        repository: repository,
        enablePlatformServices: false,
        clock: () => now,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Domani sintetico'), findsNothing);

    now = DateTime(2026, 9, 28, 0, 0, 2);
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(find.text('Domani sintetico'), findsOneWidget);
    expect(await db.select(db.outboxEntries).get(), isEmpty);
    expect(await db.select(db.tasks).getSingle(), before);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
    await db.close();
  });
}
