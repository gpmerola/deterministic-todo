import 'dart:convert';

import '../data/local_settings.dart';
import '../domain/clock.dart';

/// DeepSeek Flash USD per million tokens, 2026-12-21.
/// https://api-docs.deepseek.com/quick_start/pricing/
/// Chinese public holidays are not inferred locally.
double flashCost(DateTime instant, int input, int output, {int cached = 0}) {
  final utc = instant.toUtc();
  final peak =
      utc.weekday <= 5 &&
      ((utc.hour >= 1 && utc.hour < 4) || (utc.hour >= 6 && utc.hour < 10));
  return ((input - cached) * 0.15 + cached * 0.003 + output * 0.60) *
      (peak ? 2 : 1) /
      1000000;
}

String usd(double cost) => 'USD ${cost.toStringAsFixed(6)}';

class ReorganizationCosts {
  ReorganizationCosts(this.settings);
  final LocalSettings settings;
  static const key = 'local_reorganization_cost_v1';

  Stream<List<Map<String, dynamic>>> watch() =>
      settings.watch(key).map(_decode);

  static List<Map<String, dynamic>> _decode(String? raw) =>
      raw == null ? [] : (jsonDecode(raw) as List).cast<Map<String, dynamic>>();

  /// Write before dispatch, then replace that estimate if usage arrives.
  /// No user text, project, task identifier or provider credentials.
  Future<void> record(
    DateTime at,
    int count,
    int input,
    int output, {
    int cached = 0,
    bool measured = false,
  }) => settings.db.transaction(() async {
    final rows = _decode(await settings.read(key));
    final stamp = at.toUtc().toIso8601String();
    rows.removeWhere((r) => r['at'] == stamp);
    rows.insert(0, {
      'at': stamp,
      'count': count,
      'input': input,
      'output': output,
      'cached': cached,
      'measured': measured,
      'usd': flashCost(at, input, output, cached: cached),
    });
    await settings.write(key, jsonEncode(rows.take(100).toList()));
  });
}

class ReorganizationMeter {
  ReorganizationMeter(this.count, String prompt, this.costs)
    : input = (utf8.encode(prompt).length / 3).ceil() + 20,
      output = 20 + count.clamp(1, 35).toInt() * 65;
  final int input;
  final int output;
  final int count;
  final ReorganizationCosts? costs;
  DateTime? sent;

  double estimate() => flashCost(AppClock.nowUtc(), input, output);

  Future<void> start() async {
    sent = AppClock.nowUtc();
    await costs?.record(sent!, count, input, output);
  }

  Future<void> finish(Map<String, dynamic> usage) async {
    final i = usage['prompt_tokens'];
    final o = usage['completion_tokens'];
    final c = usage['prompt_cache_hit_tokens'] ?? 0;
    if (sent == null ||
        i is! int ||
        o is! int ||
        c is! int ||
        i < 0 ||
        o < 0 ||
        c < 0 ||
        c > i) {
      return;
    }
    await costs?.record(sent!, count, i, o, cached: c, measured: true);
  }
}
