import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../data/local/database.dart';
import '../../../data/sync/synced_settings.dart';
import '../../../domain/clock.dart';
import '../../../domain/task.dart';
import '../domain/semble_availability.dart';
import '../domain/semble_cancellations.dart';
import '../domain/semble_ical.dart';
import '../domain/semble_time.dart';

final class SembleConfig {
  const SembleConfig({
    required this.maskedKey,
    required this.userId,
    required this.enabled,
    this.doctorName,
    this.roomId,
  });

  /// Semble room of the user's availability (build 297): required by
  /// `createAvailability`; the key cannot read rooms, so it is typed in.
  final String? roomId;

  /// Surname as Semble writes it in `doctorName` (build 288): picks the
  /// user's bookings, since the key cannot read the clinician's id.
  final String? doctorName;

  /// "…a1b2" or null; the key itself never returns to the UI.
  final String? maskedKey;
  final String? userId;

  /// Whether the Calendar draws the layer.
  final bool enabled;

  bool get ready => maskedKey != null && userId != null;
}

CivilDate? _civil(Object? value) {
  if (value is! String) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) return null;
  return CivilDate(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
}

/// Key and Semble user id in the Android Keystore, like the assistant key:
/// never in SQLite, backups, logs or Supabase.
class SembleSettings {
  SembleSettings({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _apiKey = 'semble_api_key';
  static const _userId = 'semble_user_id';
  static const _enabled = 'semble_layer_enabled';
  static const _doctorName = 'semble_doctor_name';
  static const _roomId = 'semble_room_id';
  static const _rulesCache = 'semble_rules_cache';
  static const _conflictAlerts = 'semble_conflict_alerts';
  static const _cancellationAlerts = 'semble_cancellation_alerts';
  static const _seenVisits = 'semble_seen_visits';
  static const _dnaEnabled = 'semble_dna_enabled';
  static const _dnaHistory = 'semble_dna_history';
  static const _ignoredOverlaps = 'semble_ignored_overlaps';
  static const _icalLink = 'semble_ical_link';
  static const _bookingsCache = 'semble_bookings_cache';
  static const _todoBlocks = 'semble_todo_blocks';
  static const _slotsCache = 'semble_slots_cache';

  final FlutterSecureStorage _storage;

  static String mask(String key) =>
      key.length <= 4 ? '…' : '…${key.substring(key.length - 4)}';

  Future<SembleConfig> read() async {
    final key = await _storage.read(key: _apiKey);
    final user = await _storage.read(key: _userId);
    return SembleConfig(
      maskedKey: key == null || key.isEmpty ? null : mask(key),
      userId: user == null || user.isEmpty ? null : user,
      enabled: await _storage.read(key: _enabled) != 'false',
      doctorName: switch (await _storage.read(key: _doctorName)) {
        final name? when name.trim().isNotEmpty => name.trim(),
        _ => null,
      },
      roomId: switch (await _storage.read(key: _roomId)) {
        final room? when room.trim().isNotEmpty => room.trim(),
        _ => null,
      },
    );
  }

  Future<String?> apiKey() => _storage.read(key: _apiKey);

  Future<void> save({
    String? key,
    required String userId,
    String? doctorName,
    String? roomId,
  }) async {
    final trimmedUser = userId.trim();
    if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(trimmedUser)) {
      throw const FormatException('User ID non valido');
    }
    if (key != null) {
      final trimmed = key.trim();
      if (trimmed.isEmpty) throw const FormatException('Chiave vuota');
      await _storage.write(key: _apiKey, value: trimmed);
    }
    await _storage.write(key: _userId, value: trimmedUser);
    if (doctorName != null) {
      await _storage.write(key: _doctorName, value: doctorName.trim());
    }
    if (roomId != null) {
      final room = roomId.trim();
      if (room.isNotEmpty && !RegExp(r'^[A-Za-z0-9]+$').hasMatch(room)) {
        throw const FormatException('ID stanza non valido');
      }
      await _storage.write(key: _roomId, value: room);
    }
  }

  Future<void> setEnabled(bool enabled) =>
      _storage.write(key: _enabled, value: '$enabled');

  /// Notifications for events that fall in bookable time (build 304); on
  /// unless switched off.
  Future<bool> conflictAlerts() async =>
      await _storage.read(key: _conflictAlerts) != 'false';

  Future<void> setConflictAlerts(bool enabled) =>
      _storage.write(key: _conflictAlerts, value: '$enabled');

  /// Notifications for visits cancelled after the clinic's deadline (build
  /// 428); on unless switched off.
  Future<bool> cancellationAlerts() async =>
      await _storage.read(key: _cancellationAlerts) != 'false';

  /// Switching off forgets the visits seen: switched on again, the check
  /// starts from the calendar of that day.
  Future<void> setCancellationAlerts(bool enabled) async {
    await _storage.write(key: _cancellationAlerts, value: '$enabled');
    if (!enabled) await _storage.delete(key: _seenVisits);
  }

  /// «DNA?» after each visit and the mark on the next ones (build 435); on
  /// unless switched off, and then what was read is deleted.
  Future<bool> dnaEnabled() async =>
      await _storage.read(key: _dnaEnabled) != 'false';

  Future<void> setDnaEnabled(bool enabled) async {
    await _storage.write(key: _dnaEnabled, value: '$enabled');
    if (!enabled) await _storage.delete(key: _dnaHistory);
  }

  Future<String?> dnaHistory() => _storage.read(key: _dnaHistory);

  Future<void> saveDnaHistory(String value) =>
      _storage.write(key: _dnaHistory, value: value);

  /// Visits of the Semble calendar at the last background read (build 428):
  /// opaque ids and instants only.
  Future<void> saveSeenVisits(List<SembleSeenVisit> visits, DateTime at) =>
      _storage.write(
        key: _seenVisits,
        value: jsonEncode({
          'at': at.millisecondsSinceEpoch,
          'visits': [
            for (final visit in visits)
              [
                visit.id,
                visit.start.millisecondsSinceEpoch,
                visit.end.millisecondsSinceEpoch,
              ],
          ],
        }),
      );

  Future<({List<SembleSeenVisit> visits, DateTime at})?> seenVisits() async {
    try {
      final raw = await _storage.read(key: _seenVisits);
      if (raw == null) return null;
      final json = jsonDecode(raw) as Map<String, Object?>;
      return (
        at: DateTime.fromMillisecondsSinceEpoch(json['at']! as int),
        visits: <SembleSeenVisit>[
          for (final item in json['visits']! as List<Object?>)
            if (item case [final String id, final int start, final int end])
              (
                id: id,
                start: DateTime.fromMillisecondsSinceEpoch(start),
                end: DateTime.fromMillisecondsSinceEpoch(end),
              ),
        ],
      );
    } on Object {
      return null;
    }
  }

  /// Synced key prefix of a removed amber edge (build 352): value is the
  /// end instant in milliseconds.
  static const ignoredPrefix = 'semble_ignored:';

  /// Occurrences whose amber edge the user removed (build 307):
  /// [sembleOverlapKey] to the end instant; finished ones drop out. Shared
  /// by the user's devices since build 352 ([SyncedSettings]); [database]
  /// is the background isolate's own copy.
  Future<Map<String, int>> ignoredOverlaps({
    DateTime? now,
    AppDatabase? database,
  }) async {
    final at = (now ?? AppClock.now()).millisecondsSinceEpoch;
    final legacy = await _legacyIgnored();
    final synced = _synced(database);
    if (synced == null) {
      return {
        for (final MapEntry(:key, :value) in legacy.entries)
          if (value > at) key: value,
      };
    }
    if (legacy.isNotEmpty) {
      // One-time move of the pre-352 device-local map.
      await synced.writeAll({
        for (final MapEntry(:key, :value) in legacy.entries)
          if (value > at) '$ignoredPrefix$key': '$value',
      });
      await _storage.delete(key: _ignoredOverlaps);
    }
    return {
      for (final MapEntry(:key, :value) in (await synced.readPrefix(
        ignoredPrefix,
      )).entries)
        if ((int.tryParse(value) ?? 0) > at)
          key.substring(ignoredPrefix.length): int.parse(value),
    };
  }

  /// Removes ([until] non-null) or restores the amber edge of [keys].
  Future<void> setIgnored(Iterable<String> keys, int? until) async {
    final synced = _synced(null);
    if (synced == null) {
      final map = await _legacyIgnored();
      for (final key in keys) {
        if (until == null) {
          map.remove(key);
        } else {
          map[key] = until;
        }
      }
      await _storage.write(key: _ignoredOverlaps, value: jsonEncode(map));
      return;
    }
    await synced.writeAll({
      for (final key in keys)
        '$ignoredPrefix$key': until == null ? null : '$until',
    });
  }

  Future<Map<String, int>> _legacyIgnored() async {
    try {
      final raw = await _storage.read(key: _ignoredOverlaps);
      if (raw == null) return {};
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(raw) as Map<String, Object?>).entries)
          if (value is int) key: value,
      };
    } on Object {
      return {};
    }
  }

  static SyncedSettings? _synced(AppDatabase? database) {
    return database == null
        ? SyncedSettings.shared
        : SyncedSettings.forDatabase(database);
  }

  /// Rules last read and their window, for the background conflict check:
  /// it never calls Semble (build 304). Dates and times only. From build
  /// 312 also the Calendar's fallback when Semble cannot be read, with the
  /// moment of the read ([savedAt]).
  Future<void> saveRules(
    List<SembleRule> rules,
    CivilDate first,
    CivilDate last, {
    DateTime? savedAt,
  }) => _storage.write(
    key: _rulesCache,
    value: jsonEncode({
      'first': '$first',
      'last': '$last',
      'savedAt': ?savedAt?.toUtc().toIso8601String(),
      'rules': [for (final rule in rules) rule.toJson()],
    }),
  );

  Future<
    ({
      List<SembleRule> rules,
      CivilDate first,
      CivilDate last,
      DateTime? savedAt,
    })?
  >
  cachedRules() async {
    try {
      final raw = await _storage.read(key: _rulesCache);
      if (raw == null) return null;
      final json = jsonDecode(raw) as Map<String, Object?>;
      final first = _civil(json['first']);
      final last = _civil(json['last']);
      if (first == null || last == null) return null;
      return (
        rules: [
          for (final item in (json['rules'] as List<Object?>? ?? const []))
            if (item is Map<String, Object?>) ?SembleRule.fromJson(item),
        ],
        first: first,
        last: last,
        savedAt: switch (json['savedAt']) {
          final String at => DateTime.tryParse(at)?.toLocal(),
          _ => null,
        },
      );
    } on Object {
      return null;
    }
  }

  /// The user's Semble iCal link (build 312): read without the API key
  /// when the key is missing or refused. Kept in the Keystore like the key,
  /// since anyone with it can read the visits.
  Future<String?> icalLink() async {
    final link = await _storage.read(key: _icalLink);
    return link == null || link.trim().isEmpty ? null : link.trim();
  }

  Future<void> saveIcalLink(String link) {
    final trimmed = link.trim();
    if (sembleIcalUri(trimmed) == null) {
      throw const FormatException('Link iCal non valido');
    }
    return _storage.write(key: _icalLink, value: trimmed);
  }

  Future<void> deleteIcalLink() => _storage.delete(key: _icalLink);

  /// Build 312 saved the last bookings; build 313 shows the Google copy
  /// instead and drops them.
  Future<void> deleteSavedBookings() => _storage.delete(key: _bookingsCache);

  Future<void> clear() async {
    await _storage.delete(key: _apiKey);
    await _storage.delete(key: _userId);
    await _storage.delete(key: _enabled);
    await _storage.delete(key: _doctorName);
    await _storage.delete(key: _roomId);
    await _storage.delete(key: _rulesCache);
    await _storage.delete(key: _conflictAlerts);
    await _storage.delete(key: _cancellationAlerts);
    await _storage.delete(key: _seenVisits);
    await _storage.delete(key: _dnaEnabled);
    await _storage.delete(key: _dnaHistory);
    await _storage.delete(key: _ignoredOverlaps);
    await _storage.delete(key: _todoBlocks);
    await _storage.delete(key: _slotsCache);
    // The iCal link stays: it is the fallback without a key (build 312).
    await deleteSavedBookings();
  }

  /// Free slots last read and the days they cover (build 321), for the
  /// background check: it never calls Semble. Instants only.
  Future<void> saveSlots(
    List<SembleSlot> slots,
    CivilDate first,
    CivilDate last,
  ) => _storage.write(
    key: _slotsCache,
    value: jsonEncode({
      'first': '$first',
      'last': '$last',
      'slots': [
        for (final slot in slots)
          [slot.start.millisecondsSinceEpoch, slot.end.millisecondsSinceEpoch],
      ],
    }),
  );

  Future<({List<SembleSlot> slots, CivilDate first, CivilDate last})?>
  cachedSlots() async {
    try {
      final raw = await _storage.read(key: _slotsCache);
      if (raw == null) return null;
      final json = jsonDecode(raw) as Map<String, Object?>;
      final first = _civil(json['first']);
      final last = _civil(json['last']);
      if (first == null || last == null) return null;
      return (
        slots: <SembleSlot>[
          for (final item in (json['slots'] as List<Object?>? ?? const []))
            if (item case [final int start, final int end])
              (
                start: DateTime.fromMillisecondsSinceEpoch(start),
                end: DateTime.fromMillisecondsSinceEpoch(end),
              ),
        ],
        first: first,
        last: last,
      );
    } on Object {
      return null;
    }
  }

  /// Blocks created from Todo (build 317), so they can be removed later and
  /// not only by the snackbar's «Annulla». Id, day and London times only.
  Future<List<SembleTodoBlock>> todoBlocks() async {
    try {
      final raw = await _storage.read(key: _todoBlocks);
      if (raw == null) return [];
      return [
        for (final item in jsonDecode(raw) as List<Object?>)
          if (item is Map<String, Object?>) ?SembleTodoBlock.fromJson(item),
      ]..sort((a, b) => a.start.compareTo(b.start));
    } on Object {
      return [];
    }
  }

  Future<void> _saveTodoBlocks(List<SembleTodoBlock> blocks) => _storage.write(
    key: _todoBlocks,
    value: jsonEncode([for (final block in blocks) block.toJson()]),
  );

  Future<void> addTodoBlock(SembleTodoBlock block) async =>
      _saveTodoBlocks([...await todoBlocks(), block]);

  Future<void> removeTodoBlock(String id) async => _saveTodoBlocks([
    for (final block in await todoBlocks())
      if (block.id != id) block,
  ]);

  /// Drops blocks that are over at [now], and those Semble no longer has: a day
  /// inside [first]–[last], the window just read, without its id among
  /// [ruleIds] (removed in Semble itself).
  Future<void> pruneTodoBlocks({
    required Set<String> ruleIds,
    required CivilDate first,
    required CivilDate last,
    required DateTime now,
  }) async {
    final blocks = await todoBlocks();
    final kept = [
      for (final block in blocks)
        if (block.end.isAfter(now) &&
            (ruleIds.contains(block.id) ||
                block.date.compareTo(first) < 0 ||
                block.date.compareTo(last) > 0))
          block,
    ];
    if (kept.length != blocks.length) await _saveTodoBlocks(kept);
  }
}

/// A Semble unavailability created from Todo (build 317): its id, its
/// London day and wall-clock times as sent to Semble.
final class SembleTodoBlock {
  const SembleTodoBlock({
    required this.id,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.available = false,
  });

  final String id;

  /// An extra availability rather than a block (build 323).
  final bool available;
  final CivilDate date;
  final String startTime;
  final String endTime;

  DateTime _at(String time) {
    final parts = time.split(':');
    return londonWallClock(
      DateTime.utc(
        date.year,
        date.month,
        date.day,
        int.parse(parts[0]),
        int.parse(parts[1]),
      ),
    ).toLocal();
  }

  /// Start and end in the phone's time.
  DateTime get start => _at(startTime);
  DateTime get end => _at(endTime);

  Map<String, Object?> toJson() => {
    'id': id,
    'date': '$date',
    'start': startTime,
    'end': endTime,
    if (available) 'available': true,
  };

  static SembleTodoBlock? fromJson(Map<String, Object?> json) {
    final date = _civil(json['date']);
    final time = RegExp(r'^\d{2}:\d{2}$');
    return switch (json) {
      {
        'id': final String id,
        'start': final String start,
        'end': final String end,
      }
          when date != null && time.hasMatch(start) && time.hasMatch(end) =>
        SembleTodoBlock(
          id: id,
          date: date,
          startTime: start,
          endTime: end,
          available: json['available'] == true,
        ),
      _ => null,
    };
  }
}
