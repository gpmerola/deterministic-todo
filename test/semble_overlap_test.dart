import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/domain/task.dart';
import 'package:deterministic_todo/features/semble/domain/semble_availability.dart';
import 'package:deterministic_todo/features/semble/services/semble_conflicts.dart';
import 'package:deterministic_todo/features/semble/services/semble_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

// Synthetic events only.
AgendaEntry _event(String id, int hour, int minutes, {String cal = 'g'}) {
  final start = DateTime(2026, 10, 23, hour);
  return AgendaEntry(
    instanceId: id,
    calendarIds: [cal],
    title: id,
    start: start,
    end: start.add(Duration(minutes: minutes)),
    allDay: false,
  );
}

void main() {
  const day = CivilDate(2026, 10, 23);
  const bands = [
    SembleBand(SembleBandKind.available, 10 * 60, 13 * 60),
    SembleBand(SembleBandKind.unavailable, 13 * 60, 14 * 60),
  ];
  bool isVisit(AgendaEntry entry) => entry.calendarIds.contains('semble');

  test('evidenzia solo gli eventi non visite dentro la disponibilità', () {
    final overlaps = sembleOverlaps(
      [
        _event('dentro', 11, 30),
        _event('a cavallo', 9, 90),
        _event('visita', 11, 45, cal: 'semble'),
        _event('nel blocco', 13, 30),
        _event('prima', 8, 60),
        _event('fine esatta', 9, 60),
      ],
      day,
      bands,
      isVisit,
    );
    expect(overlaps, {'dentro', 'a cavallo'});
  });

  test('gli eventi già finiti non sono evidenziati (build 302)', () {
    final overlaps = sembleOverlaps(
      [_event('finito', 10, 30), _event('in corso', 11, 60)],
      day,
      bands,
      isVisit,
      now: DateTime(2026, 10, 23, 11, 30),
    );
    expect(overlaps, {'in corso'});
  });

  test('un invito senza risposta (Teams) ha comunque il bordo (build 307)', () {
    final start = DateTime(2026, 10, 23, 11);
    final invite = AgendaEntry(
      instanceId: 'invito',
      calendarIds: const ['g'],
      title: 'invito',
      start: start,
      end: start.add(const Duration(hours: 1)),
      allDay: false,
      unanswered: true,
    );
    expect(sembleOverlaps([invite], day, bands, isVisit), {'invito'});
    // The free bands drawn still ignore it, as before.
    expect(agendaBusyMinutes([invite], day), isEmpty);
  });

  test(
    'il bordo tolto resta tolto se il telefono cambia id (build 322)',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final settings = SembleSettings();
      final layer = SembleLayer(settings: settings);
      AgendaEntry teams(String id) => AgendaEntry(
        instanceId: id,
        calendarIds: const ['outlook'],
        title: 'Teams meeting',
        // Far ahead: finished occurrences drop out against the real clock.
        start: DateTime(2030, 11, 4, 12),
        end: DateTime(2030, 11, 4, 13),
        allDay: false,
        key: 'teams meeting|1919671200000|1919674800000|false',
      );
      final before = teams('101');
      final afterSync = teams('987');
      await layer.setIgnored(before, true);
      expect(layer.isIgnored(afterSync), isTrue);
      final stored = (await settings.ignoredOverlaps(
        now: DateTime(2030, 11, 4, 8),
      )).keys.single;
      expect(stored, startsWith('k:'));
      expect(stored, isNot(contains('Teams')), reason: 'solo hash, mai titolo');
      // Same notification id, so no second alert after the sync.
      expect(
        sembleConflictPlan([before]).single['id'],
        sembleConflictPlan([afterSync]).single['id'],
      );
      // Edges removed before build 322 are still honoured.
      await settings.setIgnored([
        sembleLegacyOverlapKey(afterSync),
      ], afterSync.end.millisecondsSinceEpoch);
      final fresh = SembleLayer(settings: settings);
      await fresh.refresh(today: const CivilDate(2030, 11, 4));
      expect(fresh.isIgnored(afterSync), isTrue);
      await fresh.setIgnored(afterSync, false);
      expect(fresh.isIgnored(afterSync), isFalse);
    },
  );

  test(
    'il bordo tolto a mano vale per una sola occorrenza (build 307)',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final settings = SembleSettings();
      final layer = SembleLayer(settings: settings);
      final first = _event('serie@1', 11, 30);
      final next = _event('serie@2', 12, 30);
      expect(layer.isIgnored(first), isFalse);
      await layer.setIgnored(first, true);
      expect(layer.isIgnored(first), isTrue);
      expect(layer.isIgnored(next), isFalse);
      // Moved to another time: the edge comes back.
      final moved = AgendaEntry(
        instanceId: 'serie@1',
        calendarIds: const ['g'],
        title: 'x',
        start: first.start.add(const Duration(hours: 1)),
        end: first.end.add(const Duration(hours: 1)),
        allDay: false,
      );
      expect(layer.isIgnored(moved), isFalse);
      expect(
        (await settings.ignoredOverlaps(now: DateTime(2026, 10, 23, 8))).keys,
        [sembleOverlapKey(first)],
      );
      // Finished occurrences drop out of the list.
      expect(await settings.ignoredOverlaps(now: DateTime(2026, 10, 24)), {});
      await layer.setIgnored(first, false);
      expect(layer.isIgnored(first), isFalse);
    },
  );

  test('giornate intere e attività non contano', () {
    final allDay = AgendaEntry(
      instanceId: 'ferie',
      calendarIds: const ['g'],
      title: 'ferie',
      start: DateTime(2026, 10, 23),
      end: DateTime(2026, 10, 24),
      allDay: true,
    );
    expect(sembleOverlaps([allDay], day, bands, isVisit), isEmpty);
    expect(
      sembleOverlaps([_event('x', 11, 30)], day, const [], isVisit),
      isEmpty,
    );
  });

  group('controllo in background (build 304)', () {
    // Synthetic weekly rule: Fridays 10:00–13:00 London.
    final rule = SembleRule.fromJson({
      'id': 'r',
      'unavailability': false,
      'startDate': '2026-10-02',
      'startTime': '10:00',
      'endTime': '13:00',
      'recurrence': {
        'frequency': 'weekly',
        'interval': 1,
        'daysOfTheWeek': [5],
      },
    })!;

    test('la regola sopravvive al salvataggio in cache', () {
      final copy = SembleRule.fromJson(rule.toJson())!;
      expect(copy.toJson(), rule.toJson());
      expect(copy.appliesOn(day), isTrue);
      expect(copy.appliesOn(const CivilDate(2026, 10, 22)), isFalse);
    });

    test('solo eventi futuri, non visite, in orario prenotabile', () {
      final found = sembleConflicts(
        entries: [
          _event('dentro', 11, 30),
          _event('visita', 12, 30, cal: 'semble'),
          _event('fuori', 15, 30),
          _event('passato', 10, 15),
        ],
        rules: [rule],
        first: const CivilDate(2026, 10, 20),
        last: const CivilDate(2026, 11, 20),
        now: DateTime(2026, 10, 23, 10, 30),
        until: DateTime(2026, 11, 6),
        isVisit: isVisit,
        zoneShift: (_) => 0,
      );
      expect(found.map((e) => e.instanceId), ['dentro']);
      final plan = sembleConflictPlan(found).single;
      expect(plan.keys.toSet(), {'id', 'start', 'end'});
      expect('$plan', isNot(contains('dentro')));
    });

    test(
      'con gli slot salvati conta solo l orario davvero libero (build 321)',
      () async {
        FlutterSecureStorage.setMockInitialValues({});
        final settings = SembleSettings();
        // Free only 11:00-12:00 on 23 October: 'dentro' at 11:30 stays,
        // 'occupato' at 13:30 is in the rules but no longer bookable.
        await settings.saveSlots(
          [
            (
              start: DateTime(2026, 10, 23, 11),
              end: DateTime(2026, 10, 23, 12),
            ),
          ],
          const CivilDate(2026, 10, 23),
          const CivilDate(2026, 10, 30),
        );
        final found = sembleConflicts(
          entries: [_event('dentro', 11, 30), _event('occupato', 13, 30)],
          rules: [rule],
          first: const CivilDate(2026, 10, 20),
          last: const CivilDate(2026, 11, 20),
          now: DateTime(2026, 10, 23, 10, 30),
          until: DateTime(2026, 11, 6),
          isVisit: isVisit,
          zoneShift: (_) => 0,
          slots: await settings.cachedSlots(),
        );
        expect(found.map((e) => e.instanceId), ['dentro']);
        await settings.clear();
        expect(await settings.cachedSlots(), isNull);
      },
    );

    test('fuori dalla finestra letta non segnala nulla', () {
      final found = sembleConflicts(
        entries: [_event('dentro', 11, 30)],
        rules: [rule],
        first: const CivilDate(2026, 10, 24),
        last: const CivilDate(2026, 11, 20),
        now: DateTime(2026, 10, 23, 9),
        until: DateTime(2026, 10, 24),
        isVisit: isVisit,
        zoneShift: (_) => 0,
      );
      expect(found, isEmpty);
    });

    test('cache delle regole e interruttore avvisi', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final settings = SembleSettings();
      expect(await settings.cachedRules(), isNull);
      expect(await settings.conflictAlerts(), isTrue);
      await settings.saveRules(
        [rule],
        const CivilDate(2026, 10, 1),
        const CivilDate(2026, 11, 30),
      );
      final cache = (await settings.cachedRules())!;
      expect(cache.first, const CivilDate(2026, 10, 1));
      expect(cache.last, const CivilDate(2026, 11, 30));
      expect(cache.rules.single.toJson(), rule.toJson());
      await settings.setConflictAlerts(false);
      expect(await settings.conflictAlerts(), isFalse);
      await settings.clear();
      expect(await settings.cachedRules(), isNull);
    });
  });
}
