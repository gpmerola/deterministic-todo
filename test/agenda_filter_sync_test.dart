import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/synced_settings.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/services/agenda_service.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'the pre-352 filter is split into synced keys once, values preserved',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final hidden = HiddenAgendaEvent(
        key: 'riunione|1|2|false',
        title: 'Riunione',
        start: DateTime.utc(2026, 11, 1, 9),
        allDay: false,
      );
      await db
          .into(db.appSettings)
          .insert(
            AppSettingsCompanion.insert(
              key: AgendaService.filterKey,
              value: jsonEncode(
                AgendaService.filterToJson(
                  AgendaFilter(
                    hideUnanswered: true,
                    hiddenWords: const ['Live'],
                    hiddenEvents: [hidden],
                  ),
                ),
              ),
            ),
          );
      final service = AndroidAgendaService(db);

      final filter = await service.filter();
      expect(filter.hideUnanswered, isTrue);
      expect(filter.hiddenWords, ['Live']);
      expect(filter.hiddenEvents.single.key, hidden.key);

      // Legacy blob gone; one synced key for flags and one per event, all
      // pending so this device contributes them to the others.
      final settings = SyncedSettings(db);
      expect(await settings.read(AgendaService.filterKey), isNull);
      final pending = {for (final p in await settings.pending()) p.key};
      expect(pending, {
        AgendaService.filterFlagsKey,
        AgendaService.hiddenEventSettingKey(hidden.key),
      });
      expect((await service.filter()).hiddenEvents.single.title, 'Riunione');
      await db.close();
    },
  );

  test('showing a hidden event removes only its key', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final service = AndroidAgendaService(db);
    final a = HiddenAgendaEvent(
      key: 'a',
      title: 'A',
      start: DateTime.utc(2026, 11, 2),
      allDay: true,
    );
    final b = HiddenAgendaEvent(
      key: 'b',
      title: 'B',
      start: DateTime.utc(2026, 11, 3),
      allDay: true,
    );
    await service.saveFilter(AgendaFilter(hiddenEvents: [a, b]));
    await service.showHiddenEvent('a');
    final settings = SyncedSettings(db);
    expect(
      await settings.read(AgendaService.hiddenEventSettingKey('a')),
      isNull,
    );
    expect(
      await settings.read(AgendaService.hiddenEventSettingKey('b')),
      isNotNull,
    );
    expect((await service.filter()).hiddenEvents.map((e) => e.key), ['b']);
    // The removal is itself a change to send.
    expect(
      (await settings.pending()).any(
        (p) => p.key == AgendaService.hiddenEventSettingKey('a') && p.deleted,
      ),
      isTrue,
    );
    await db.close();
  });
}
