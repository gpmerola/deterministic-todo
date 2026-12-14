import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/agenda_tasks.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/ui/views/agenda_event_editor.dart';
import 'package:deterministic_todo/ui/views/agenda_view.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'agenda_fixture.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));
  const first = CivilDate(2026, 10, 5);
  test('sceglie il calendario per i nuovi eventi', () {
    const google = AgendaCalendar(
      id: 'g',
      name: 'me',
      accountName: 'me@example.invalid',
      writable: true,
      isGooglePrimary: true,
    );
    const outlook = AgendaCalendar(
      id: 'o',
      name: 'Calendario',
      accountName: 'k@example.invalid',
      writable: true,
    );
    const holidays = AgendaCalendar(
      id: 'h',
      name: 'Holidays',
      accountName: 'me@example.invalid',
    );
    expect(defaultEventCalendar([holidays, outlook, google], null), 'g');
    expect(defaultEventCalendar([holidays, outlook, google], 'o'), 'o');
    expect(defaultEventCalendar([holidays, outlook, google], 'h'), 'g');
    expect(defaultEventCalendar([holidays, outlook], null), 'o');
    expect(defaultEventCalendar([holidays], null), isNull);
    // Several Google accounts: the primary hidden in Agenda is skipped.
    const otherPrimary = AgendaCalendar(
      id: 'other',
      name: 'other',
      accountName: 'a@example.invalid',
      writable: true,
      isGooglePrimary: true,
    );
    expect(
      defaultEventCalendar(
        [otherPrimary, outlook, google],
        null,
        hidden: {'other'},
      ),
      'g',
    );
    expect(
      defaultEventCalendar(
        [otherPrimary, google],
        null,
        hidden: {'other', 'g'},
      ),
      'other',
    );
  });

  test('una bozza senza titolo o con fine prima dell inizio non si salva', () {
    final start = DateTime(2026, 10, 5, 9);
    AgendaEventDraft draft(String title, DateTime end) =>
        AgendaEventDraft(calendarId: 'g', title: title, start: start, end: end);
    expect(draft(' ', start.add(const Duration(hours: 1))).problem, isNotNull);
    expect(draft('Visita', start).problem, isNotNull);
    expect(
      draft('Visita', start.add(const Duration(hours: 1))).problem,
      isNull,
    );
  });

  testWidgets('il pulsante + crea un evento nel calendario Google', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, const [])..writableCalendars = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(
      tester.getCenter(find.byKey(const ValueKey('agenda-new-event'))).dy,
      tester.getCenter(find.byKey(const ValueKey('agenda-mode'))).dy,
    );
    await tester.tap(find.byKey(const ValueKey('agenda-new-event')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-event-save')));
    await tester.pumpAndSettle();
    expect(find.text('Inserisci un titolo.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('agenda-event-title')),
      'Palestra',
    );
    await tester.tap(find.byKey(const ValueKey('agenda-event-save')));
    await tester.pumpAndSettle();
    final draft = service.createdDrafts.single;
    expect(draft.title, 'Palestra');
    expect(draft.calendarId, 'gmail');
    expect(draft.end.difference(draft.start), const Duration(hours: 1));
    expect(find.text('Evento salvato in Personale.'), findsNothing);
  });

  testWidgets('il mese si sceglie dal titolo senza frecce doppie', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, const []);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    String range() =>
        tester.widget<Text>(find.byKey(const ValueKey('agenda-period'))).data!;
    expect(range(), isNotEmpty);
    expect(find.byKey(const ValueKey('agenda-month-next')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agenda-period')));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('il filtro si imposta dal selettore calendari', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final service = FakeAgendaService(db, [
      AgendaSourceEvent(
        instanceId: 'u',
        calendarId: 'kcl',
        title: 'Tentative',
        start: DateTime(2026, 10, 5, 9),
        end: DateTime(2026, 10, 5, 10),
        allDay: false,
        unanswered: true,
      ),
      event(
        'b',
        'kcl',
        'Live Broadcast: live from X',
        DateTime(2026, 10, 5, 13),
        DateTime(2026, 10, 5, 14),
      ),
      event(
        'k',
        'kcl',
        'Supervisione',
        DateTime(2026, 10, 5, 15),
        DateTime(2026, 10, 5, 16),
      ),
    ]);
    await service.saveViewMode(AgendaViewMode.twoWeeks);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgendaView(service: service, today: first),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Tentative'), findsOneWidget);
    expect(find.text('Aggiungi alla schermata Home'), findsNothing);
    expect(find.text('Backup del Calendario'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('agenda-choose-calendars')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-hide-unanswered')));
    await tester.tap(find.text('Filtri per parola'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda-hidden-word')),
      'live broadcast',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Applica'));
    await tester.pumpAndSettle();

    expect(find.text('Tentative'), findsNothing);
    expect(find.text('Live Broadcast: live from X'), findsNothing);
    expect(find.text('Supervisione'), findsOneWidget);
    expect(find.text('Aggiungi alla schermata Home'), findsNothing);
    expect(find.text('Backup del Calendario'), findsNothing);
    expect(find.byIcon(Icons.filter_alt), findsOneWidget);
    expect((await service.filter()).hiddenWords, ['live broadcast']);
  });

  test(
    'le attività nel Calendario mostrano il titolo senza Markdown',
    () async {
      // Build 273: «Arriva [chatgpt.com](https://…)» appeared raw.
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, deviceId: 'synthetic-device');
      final links = AgendaTaskLinks(db);
      final id = await repo.create(
        'Arriva [chatgpt.com](https://chatgpt.com/c/synthetic) e '
        '[Ufficio](mailto:synthetic@example.invalid)',
        showDate: '2026-10-06',
      );
      await links.setShown(
        await (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingle(),
        true,
      );
      final tasks = await links.tasksBetween(CivilDate(2026, 10, 5), 7);
      expect(tasks.single.title, 'Arriva chatgpt.com e Ufficio');
    },
  );

  test(
    'le attività segnate compaiono come giornata intera, serie compresa',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskRepository(db, deviceId: 'synthetic-device');
      final links = AgendaTaskLinks(db);
      final single = await repo.create(
        'Rinnovo passaporto',
        showDate: '2026-10-06',
      );
      final other = await repo.create('Non in agenda', showDate: '2026-10-06');
      final gone = await repo.create('Cancellata', showDate: '2026-10-07');
      Future<Task> load(String id) =>
          (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingle();
      await links.setShown(await load(single), true);
      await links.setShown(await load(gone), true);
      await repo.softDelete(await load(gone));
      // A recurring series is flagged once for every occurrence.
      await db
          .into(db.tasks)
          .insert(
            (await load(other)).copyWith(
              id: 'occ-1',
              title: 'Terapia',
              seriesId: const Value('series-a'),
              showDate: const Value('2026-10-08'),
            ),
          );
      await db
          .into(db.tasks)
          .insert(
            (await load(other)).copyWith(
              id: 'occ-2',
              title: 'Terapia',
              seriesId: const Value('series-a'),
              showDate: const Value('2026-10-15'),
            ),
          );
      await links.setShown(await load('occ-1'), true);
      expect(await links.isShown(await load('occ-2')), isTrue);
      expect(await links.isShown(await load(other)), isFalse);

      final tasks = await links.tasksBetween(first, 14);
      expect([for (final t in tasks) '${t.date} ${t.title}']..sort(), [
        '2026-10-06 Rinnovo passaporto',
        '2026-10-08 Terapia',
        '2026-10-15 Terapia',
      ]);
      final day = buildAgenda(
        events: [
          event(
            'e',
            'kcl',
            'Clinica',
            DateTime(2026, 10, 6, 9),
            DateTime(2026, 10, 6, 10),
          ),
        ],
        tasks: tasks,
        calendars: const [kcl],
        hiddenCalendarIds: const {},
        first: first.addDays(1),
        days: 1,
      ).single;
      expect(day.entries.map((e) => e.title), [
        'Rinnovo passaporto',
        'Clinica',
      ]);
      expect(day.entries.first.isTask, isTrue);
      expect(day.entries.first.allDay, isTrue);

      await links.setShown(await load(single), false);
      expect(await links.tasksBetween(first.addDays(1), 1), isEmpty);
    },
  );

  test('traduce la ripetizione in regola RRULE con fine inclusiva', () {
    AgendaEventDraft draft(AgendaRepeat repeat, {CivilDate? until}) =>
        AgendaEventDraft(
          calendarId: 'g',
          title: 'Corso',
          start: DateTime(2026, 10, 5, 9),
          end: DateTime(2026, 10, 5, 10),
          repeat: repeat,
          repeatUntil: until,
        );
    expect(
      AndroidAgendaService.recurrenceRuleFor(draft(AgendaRepeat.none)),
      isNull,
    );
    expect(
      AndroidAgendaService.recurrenceRuleFor(
        draft(AgendaRepeat.daily),
      )!.toRruleString(),
      'FREQ=DAILY',
    );
    final weekdays = AndroidAgendaService.recurrenceRuleFor(
      draft(AgendaRepeat.weekdays, until: const CivilDate(2026, 12, 18)),
    )!.toRruleString();
    expect(weekdays, contains('FREQ=WEEKLY'));
    expect(weekdays, contains('BYDAY=MO,TU,WE,TH,FR'));
    expect(weekdays, contains('UNTIL='));
    expect(
      agendaRepeatLabel(AgendaRepeat.weekly, DateTime(2026, 10, 5)),
      'Ogni settimana di lunedì',
    );
    expect(
      agendaRepeatLabel(AgendaRepeat.yearly, DateTime(2026, 10, 5)),
      'Ogni anno il 5 ottobre',
    );
    expect(
      draft(AgendaRepeat.daily, until: const CivilDate(2026, 10, 1)).problem,
      isNotNull,
    );
  });

  testWidgets('il modulo crea un evento ricorrente', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    AgendaEventDraft? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<AgendaEventDraft>(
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
                    initialStart: DateTime(2026, 10, 5, 9),
                    zoneLabel: 'Europe/London · UTC+1',
                  ),
                ),
              );
            },
            child: const Text('apri'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('apri'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('agenda-event-title')),
      'Corso',
    );
    await tester.tap(find.byKey(const ValueKey('agenda-event-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda-event-repeat')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ogni settimana di lunedì').last);
    await tester.pumpAndSettle();
    expect(find.text('Senza fine'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda-event-save')));
    await tester.pumpAndSettle();
    expect(result?.repeat, AgendaRepeat.weekly);
    expect(result?.repeatUntil, isNull);
  });
}
