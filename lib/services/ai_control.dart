import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/clock.dart';

/// The switch of the AI functions and what they cost
/// (docs/architecture/EMAIL_TASKS.md). Amounts are in dollars.
final class AiStatus {
  const AiStatus({
    this.enabled = true,
    this.month = 0,
    this.previous = 0,
    this.balance,
    this.currency = 'USD',
    this.balanceAt,
    this.seenAt,
  });

  final bool enabled;

  /// Spent this month and the one before, script and app together.
  final double month, previous;

  /// Credit left, as DeepSeek declares it.
  final double? balance;
  final String currency;
  final DateTime? balanceAt;

  /// Last time the email script asked whether it may run.
  final DateTime? seenAt;
}

AiStatus aiStatusFromRows(
  Map<String, dynamic>? control,
  List<Map<String, dynamic>> usage,
  DateTime now,
) {
  double number(Object? value) => switch (value) {
    final num value => value.toDouble(),
    _ => double.tryParse('$value') ?? 0,
  };
  double spent(DateTime month) {
    final id = '${month.year}-${'${month.month}'.padLeft(2, '0')}';
    return [
      for (final row in usage)
        if (row['month'] == id)
          number(row['script_usd']) + number(row['app_usd']),
    ].fold(0, (sum, value) => sum + value);
  }

  DateTime? time(String key) =>
      DateTime.tryParse('${control?[key]}')?.toLocal();
  return AiStatus(
    enabled: control?['enabled'] != false,
    month: spent(now),
    previous: spent(DateTime(now.year, now.month - 1)),
    balance: control?['balance'] == null ? null : number(control!['balance']),
    currency: control?['balance_currency'] as String? ?? 'USD',
    balanceAt: time('balance_at'),
    seenAt: time('script_seen_at'),
  );
}

abstract interface class AiControl {
  /// Null while the server migration is not applied.
  Future<AiStatus?> read();
  Future<void> setEnabled(bool enabled);

  /// Adds the cost of one request made by this app.
  Future<void> addCost(double usd);
}

final class SupabaseAiControl implements AiControl {
  SupabaseAiControl(this.client);
  final SupabaseClient client;

  @override
  Future<AiStatus?> read() async {
    if (client.auth.currentUser == null) return null;
    try {
      final control = await client.from('ai_control').select().maybeSingle();
      final usage = await client.from('ai_usage').select();
      return aiStatusFromRows(control, usage, AppClock.now());
    } on PostgrestException catch (error) {
      if (const {'PGRST205', '42P01'}.contains(error.code)) return null;
      rethrow;
    }
  }

  @override
  Future<void> setEnabled(bool enabled) =>
      client.rpc<bool>('ai_set_enabled_v1', params: {'p_enabled': enabled});

  @override
  Future<void> addCost(double usd) =>
      client.rpc<void>('ai_usage_add_v1', params: {'p_usd': usd});
}
