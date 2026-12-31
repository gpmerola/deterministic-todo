import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../data/sync/synced_settings.dart';
import '../domain/agenda.dart';

/// Events the user highlighted with «Evidenzia» (build 353): a star in front
/// of the title in every Calendar view. Display only, the event in its
/// calendar is untouched. Shared by the user's devices through
/// [SyncedSettings] (`agenda_marked:<hash of the event key>`, value
/// `{"title", "start"}`).
abstract final class AgendaMarks {
  static const prefix = 'agenda_marked:';
  static const star = '★';

  /// Before a visit whose patient missed an earlier one (build 435).
  static const missed = '⚑';

  /// Setting keys of the highlighted events; views listen to it.
  static final keys = ValueNotifier<Set<String>>(const {});

  static final _hashes = <String, String>{};

  static String settingKey(String entryKey) => _hashes.putIfAbsent(
    entryKey,
    () =>
        '$prefix${sha256.convert(utf8.encode(entryKey)).toString().substring(0, 40)}',
  );

  static bool isMarked(AgendaEntry entry) =>
      entry.key.isNotEmpty &&
      keys.value.isNotEmpty &&
      keys.value.contains(settingKey(entry.key));

  /// Title as shown in lists and grids.
  static String displayTitle(AgendaEntry entry) {
    final title = [
      if (entry.missedBefore > 0) missed,
      entry.title.isEmpty ? '(senza titolo)' : entry.title,
    ].join(' ');
    return isMarked(entry) ? '$star $title' : title;
  }

  static Future<void> load(SyncedSettings settings) async {
    keys.value = (await settings.readPrefix(prefix)).keys.toSet();
  }

  static Future<void> setMarked(
    SyncedSettings settings,
    AgendaEntry entry,
    bool marked,
  ) async {
    if (entry.key.isEmpty) return;
    final key = settingKey(entry.key);
    await settings.write(
      key,
      marked
          ? jsonEncode({
              'title': entry.title,
              'start': entry.start.toUtc().toIso8601String(),
            })
          : null,
    );
    keys.value = {
      for (final k in keys.value)
        if (k != key) k,
      if (marked) key,
    };
  }

  /// Keeps [keys] current when another device changes a highlight.
  static void follow(SyncedSettings settings) {
    SyncedSettings.remoteChanges.addListener(() {
      if (SyncedSettings.remoteChanges.value.any((k) => k.startsWith(prefix))) {
        unawaited(load(settings));
      }
    });
  }
}
