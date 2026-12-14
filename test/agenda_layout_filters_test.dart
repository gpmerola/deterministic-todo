import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_day_view.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'agenda_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  const first = CivilDate(2026, 10, 5);
  AgendaEntry entryAt(String id, int startHour, int startMinute, int minutes) {
    final start = DateTime(2026, 10, 5, startHour, startMinute);
    return AgendaEntry(
      instanceId: id,
      calendarIds: const ['kcl'],
      title: id,
      start: start,
      end: start.add(Duration(minutes: minutes)),
      allDay: false,
    );
  }

  test('impagina la giornata in proporzione e affianca le sovrapposte', () {
    final blocks = layoutDayTimeline([
      entryAt('a', 9, 0, 60),
      entryAt('b', 9, 30, 60),
      entryAt('c', 10, 0, 30),
      entryAt('d', 14, 0, 0),
      AgendaEntry(
        instanceId: 'night',
        calendarIds: const ['kcl'],
        title: 'night',
        start: DateTime(2026, 10, 5, 23),
        end: DateTime(2026, 10, 6, 2),
        allDay: false,
      ),
      AgendaEntry(
        instanceId: 'allday',
        calendarIds: const ['kcl'],
        title: 'allday',
        start: DateTime(2026, 10, 5),
        end: DateTime(2026, 10, 6),
        allDay: true,
      ),
    ], first);
    final byId = {for (final block in blocks) block.entry.instanceId: block};
    expect(byId.keys, ['a', 'b', 'c', 'd', 'night']);
    expect((byId['a']!.startMinute, byId['a']!.endMinute), (540, 600));
    // b starts 30 minutes after a: drawn over it, one step to the right,
    // not squeezed beside it; c overlaps only b and cascades over b.
    expect(
      (byId['a']!.indent, byId['b']!.indent, byId['c']!.indent),
      (0, 1, 2),
    );
    expect(
      (byId['a']!.columns, byId['b']!.columns, byId['c']!.columns),
      (1, 1, 1),
    );
    // Zero-length events still get a visible minimum height.
    expect((byId['d']!.startMinute, byId['d']!.endMinute), (840, 860));
    expect(byId['d']!.columns, 1);
    // Crossing midnight is clipped to the day.
    expect(
      (byId['night']!.startMinute, byId['night']!.endMinute),
      (1380, 1440),
    );
  });

  test(
    'eventi che iniziano insieme stanno affiancati, gli altri a cascata',
    () {
      final blocks = layoutDayTimeline([
        entryAt('nads', 14, 0, 120),
        entryAt('call', 15, 0, 60),
        entryAt('beppe', 15, 45, 45),
        entryAt('case', 11, 0, 60),
        entryAt('tng', 11, 0, 60),
        entryAt('later', 11, 20, 30),
      ], first);
      final byId = {for (final block in blocks) block.entry.instanceId: block};
      // Same start (or within 30 minutes): side by side.
      expect(
        (byId['case']!.column, byId['tng']!.column, byId['later']!.column),
        (0, 1, 2),
      );
      expect(byId['case']!.columns, 3);
      expect(byId['case']!.indent, 0);
      // Staggered starts: a cascade, every block keeps the full width.
      expect(
        (byId['nads']!.indent, byId['call']!.indent, byId['beppe']!.indent),
        (0, 1, 2),
      );
      expect(byId['beppe']!.columns, 1);
    },
  );

  test('filtra inviti senza risposta e parole, senza maiuscole', () {
    final days = buildAgenda(
      events: [
        event(
          'b',
          'kcl',
          'All Staff Live Broadcast',
          DateTime(2026, 10, 5, 13, 30),
          DateTime(2026, 10, 5, 14),
        ),
        AgendaSourceEvent(
          instanceId: 't',
          calendarId: 'kcl',
          title: 'Tentative',
          start: DateTime(2026, 10, 5, 9),
          end: DateTime(2026, 10, 5, 10),
          allDay: false,
          unanswered: true,
        ),
        event(
          'r',
          'kcl',
          'Ward round',
          DateTime(2026, 10, 5, 11),
          DateTime(2026, 10, 5, 12),
        ),
      ],
      calendars: const [kcl],
      hiddenCalendarIds: const {},
      filter: const AgendaFilter(
        hideUnanswered: true,
        hiddenWords: ['live broadcast', '  '],
      ),
      first: first,
      days: 1,
    );
    expect(days.single.entries.map((entry) => entry.title), ['Ward round']);
    expect(const AgendaFilter(hiddenWords: ['x']).isActive, isTrue);
    expect(AgendaFilter.none.isActive, isFalse);
  });

  test('ricorda i filtri solo in locale', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = AndroidAgendaService(db);
    expect((await service.filter()).isActive, isFalse);
    await service.saveFilter(
      const AgendaFilter(hideUnanswered: true, hiddenWords: ['Live Broadcast']),
    );
    final restored = await AndroidAgendaService(db).filter();
    expect(restored.hideUnanswered, isTrue);
    expect(restored.hiddenWords, ['Live Broadcast']);
  });

  testWidgets('la vista giorno mostra i vuoti in proporzione', (tester) async {
    final created = <DateTime>[];
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final days = [
      AgendaDay(first, [
        entryAt('early', 9, 0, 30),
        entryAt('late', 11, 0, 60),
      ]),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: AgendaDayPage(
          initialDay: first,
          today: first,
          loadDays: (_, _) async => days,
          peekDays: (_, _) => days,
          colors: const {},
          onOpen: (_) async {},
          onCreate: (start, {end}) async => created.add(start),
          now: () => DateTime(2026, 10, 5, 10),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final early = tester.getTopLeft(
      find.byKey(const ValueKey('agenda-block-early')),
    );
    final late = tester.getTopLeft(
      find.byKey(const ValueKey('agenda-block-late')),
    );
    // Two hours apart on the clock: two hour-heights apart on screen.
    expect(late.dy - early.dy, closeTo(2 * AgendaDayPage.hourHeight, 0.5));
    final earlySize = tester.getSize(
      find.byKey(const ValueKey('agenda-block-early')),
    );
    expect(earlySize.height, closeTo(AgendaDayPage.hourHeight / 2 - 2, 0.5));

    // Free time between the meetings creates an event at that half hour.
    await tester.tapAt(
      early.translate(
        40,
        AgendaDayPage.hourHeight * 1.25, // 10:15 → slot 10:00
      ),
    );
    await tester.pumpAndSettle();
    expect(created, [DateTime(2026, 10, 5, 10)]);
  });
}
