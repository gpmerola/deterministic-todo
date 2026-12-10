import 'dart:convert';

import 'package:drift/drift.dart';

import '../data/local/database.dart';
import '../data/sync/synced_settings.dart';
import '../domain/agenda.dart';
import '../domain/link_syntax.dart';
import '../domain/task.dart';

/// "Mostra in agenda" flags for Todo tasks. Since build 366 each flag is a
/// preference shared by the user's devices ([SyncedSettings], key
/// `agenda_task_link:task:<id>` or `agenda_task_link:series:<id>`, value
/// `1`), so it can be set on the phone or on the web and a removal reaches
/// the other side too. The synced task schema stays unchanged. Before 366
/// the flags were one JSON list kept on the phone (`agenda_task_links`):
/// it is split into the shared keys the first time it is read. A task of a
/// recurring series is flagged by series, so every occurrence follows.
class AgendaTaskLinks {
  AgendaTaskLinks(this._database, {SyncedSettings? settings})
    : _settings =
          settings ?? SyncedSettings.shared ?? SyncedSettings(_database);

  /// The pre-366 list, kept only on the phone.
  static const key = 'agenda_task_links';

  /// Shared flags (build 366).
  static const prefix = 'agenda_task_link:';
  final AppDatabase _database;
  final SyncedSettings _settings;

  static String _keyFor(Task task) =>
      task.seriesId != null ? 'series:${task.seriesId}' : 'task:${task.id}';

  /// Flag keys (`task:<id>`, `series:<id>`), also sent in the web copy for
  /// web pages older than 366.
  Future<Set<String>> keys() async {
    await _adoptLegacy();
    return {
      for (final stored in (await _settings.readPrefix(prefix)).keys)
        stored.substring(prefix.length),
    };
  }

  /// Keys whose latest change removed them, here or on another device.
  Future<Set<String>> removedKeys() async => {
    for (final stored in await _settings.removedWithPrefix(prefix))
      stored.substring(prefix.length),
  };

  /// One-time split of the pre-366 list into shared keys, sent to the
  /// other devices like any local change.
  Future<void> _adoptLegacy() async {
    final row = await (_database.select(
      _database.appSettings,
    )..where((setting) => setting.key.equals(key))).getSingleOrNull();
    if (row == null) return;
    var legacy = const <String>[];
    try {
      legacy = [for (final value in jsonDecode(row.value) as List) '$value'];
    } on FormatException {
      legacy = const [];
    } on TypeError {
      legacy = const [];
    }
    final removed = await removedKeys();
    await _settings.writeAll({
      for (final value in legacy)
        if (!removed.contains(value)) '$prefix$value': '1',
    });
    await (_database.delete(
      _database.appSettings,
    )..where((setting) => setting.key.equals(key))).go();
  }

  Future<bool> isShown(Task task) async =>
      (await keys()).contains(_keyFor(task));

  /// Adds flags restored from the Supabase backup; existing ones stay.
  Future<void> addKeys(Iterable<String> keys) async {
    final current = await this.keys();
    await _settings.writeAll({
      for (final value in keys)
        if (!current.contains(value)) '$prefix$value': '1',
    });
  }

  Future<void> setShown(Task task, bool shown) async {
    await _adoptLegacy();
    await _settings.write('$prefix${_keyFor(task)}', shown ? '1' : null);
  }

  /// Flagged, not deleted tasks dated in [first, first + days), completed
  /// ones included (shown struck through).
  Future<List<AgendaTaskItem>> tasksBetween(
    CivilDate first,
    int days, {
    Set<String>? withKeys,
  }) async {
    // The web passes its own union with the phone's mirrored keys.
    final keys = withKeys ?? await this.keys();
    if (keys.isEmpty) return const [];
    final ids = [
      for (final k in keys)
        if (k.startsWith('task:')) k.substring(5),
    ];
    final series = [
      for (final k in keys)
        if (k.startsWith('series:')) k.substring(7),
    ];
    final last = first.addDays(days - 1).toString();
    final rows =
        await (_database.select(_database.tasks)..where(
              (t) =>
                  t.deletedAt.isNull() &
                  t.showDate.isBiggerOrEqualValue(first.toString()) &
                  t.showDate.isSmallerOrEqualValue(last) &
                  (t.id.isIn(ids) | t.seriesId.isIn(series)),
            ))
            .get();
    return [
      for (final row in rows)
        AgendaTaskItem(
          id: row.id,
          // Plain text: the Calendar shows titles, not Markdown links.
          title: markdownToPlainText(row.title),
          date: CivilDate.parse(row.showDate!),
          completed: row.completedAt != null,
        ),
    ];
  }
}
