import 'dart:convert';

import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/preference_sync.dart';
import 'package:deterministic_todo/data/sync/synced_settings.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/services/agenda_mirror.dart';
import 'package:deterministic_todo/services/agenda_phone_sync.dart';
import 'package:deterministic_todo/services/agenda_tasks.dart';
import 'package:deterministic_todo/services/agenda_web_service.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sync_server.dart';

/// Build 366: the Calendar syncs both ways between phone and web.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);

  Future<Task> load(AppDatabase db, String id) =>
      (db.select(db.tasks)..where((t) => t.id.equals(id))).getSingle();

  test('the pre-366 list on the phone becomes shared flags, once', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final settings = SyncedSettings(db);
    await db
        .into(db.appSettings)
        .insert(
          AppSettingsCompanion.insert(
            key: AgendaTaskLinks.key,
            value: jsonEncode(['series:s', 'task:t']),
          ),
        );
    final links = AgendaTaskLinks(db, settings: settings);
    expect(await links.keys(), {'series:s', 'task:t'});
    expect(await settings.read('agenda_task_link:task:t'), '1');
    expect(
      [for (final p in await settings.pending()) p.key]..sort(),
      ['agenda_task_link:series:s', 'agenda_task_link:task:t'],
      reason: 'sent to the other devices like a local change',
    );
    final legacy = await (db.select(
      db.appSettings,
    )..where((s) => s.key.equals(AgendaTaskLinks.key))).getSingleOrNull();
    expect(legacy, isNull);
  });

  test('a flag set on the web reaches the phone, and its removal', () async {
    final server = SyntheticSyncServer()..preferences = true;
    var clock = 1000;
    Future<(AppDatabase, SyncedSettings, PreferenceSync)> device(
      String id,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final settings = SyncedSettings(
        db,
        clock: () => DateTime.fromMillisecondsSinceEpoch(clock),
      );
      return (
        db,
        settings,
        PreferenceSync(
          db,
          await server.client(),
          settings,
          deviceId: () async => id,
        ),
      );
    }

    final (phoneDb, phone, phoneSync) = await device('phone');
    final (webDb, web, webSync) = await device('web');
    addTearDown(phoneDb.close);
    addTearDown(webDb.close);
    final repo = TaskRepository(webDb, deviceId: 'synthetic-web');
    final task = await load(
      webDb,
      await repo.create('Sintetica', showDate: '2026-12-11'),
    );
    final webLinks = AgendaTaskLinks(webDb, settings: web);
    final phoneLinks = AgendaTaskLinks(phoneDb, settings: phone);

    await webLinks.setShown(task, true);
    await webSync.sync();
    await phoneSync.sync();
    expect(await phoneLinks.keys(), {'task:${task.id}'});

    clock = 2000;
    await phoneLinks.setShown(task, false);
    await phoneSync.sync();
    await webSync.sync();
    expect(await webLinks.keys(), isEmpty);
    expect(await webLinks.removedKeys(), {'task:${task.id}'});
  });

  test('the web drops mirrored flags removed through the shared ones', () {
    expect(
      webTaskLinkKeys(
        shared: {'task:new'},
        removed: {'task:gone'},
        mirrored: ['task:gone', 'series:old'],
      ),
      {'task:new', 'series:old'},
    );
  });

  test('the web copy keeps hidden events and words for the web', () {
    final user = AgendaFilter(
      hideUnanswered: true,
      hiddenWords: const ['broadcast'],
      hideHolidays: false,
      hiddenEvents: [
        HiddenAgendaEvent(
          key: 'k',
          title: 'Sintetico',
          start: DateTime(2026, 12, 10),
          allDay: false,
        ),
      ],
    );
    final mirror = agendaMirrorFilter(user);
    expect(mirror.hideUnanswered, isTrue);
    expect(mirror.hideHolidays, isFalse);
    expect(mirror.hiddenWords, isEmpty);
    expect(mirror.hiddenEvents, isEmpty);
  });

  test('only remote changes that alter the copy resend it', () {
    expect(AgendaPhoneSync.mirrorAffectedBy({'agenda_filter_flags'}), isTrue);
    expect(
      AgendaPhoneSync.mirrorAffectedBy({'agenda_task_link:task:t'}),
      isTrue,
    );
    // Applied by the web itself from the shared preferences.
    expect(AgendaPhoneSync.mirrorAffectedBy({'agenda_hidden:abc'}), isFalse);
    expect(AgendaPhoneSync.mirrorAffectedBy({'evening_routine:t'}), isFalse);
  });
}
