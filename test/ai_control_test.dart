import 'package:deterministic_todo/services/ai_control.dart';
import 'package:deterministic_todo/services/ai_settings.dart';
import 'package:deterministic_todo/ui/ai_control_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final class _Control implements AiControl {
  bool enabled = true, offline = false, migrated = true;

  @override
  Future<AiStatus?> read() async =>
      migrated ? AiStatus(enabled: enabled, month: 0.4321, balance: 4.2) : null;

  @override
  Future<void> setEnabled(bool value) async {
    if (offline) throw Exception('offline');
    enabled = value;
  }

  @override
  Future<void> addCost(double usd) async {}
}

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  test('script and app are added, and January looks back to December', () {
    final status = aiStatusFromRows(
      {'enabled': false, 'balance': '4.20', 'balance_currency': 'USD'},
      [
        {'month': '2027-01', 'script_usd': 0.5, 'app_usd': '0.25'},
        {'month': '2026-12', 'script_usd': 2, 'app_usd': 0},
        {'month': '2026-11', 'script_usd': 9, 'app_usd': 0},
      ],
      DateTime(2027, 1, 3),
    );
    expect(status.enabled, isFalse);
    expect((status.month, status.previous, status.balance), (0.75, 2.0, 4.2));
    expect(aiStatusFromRows(null, [], DateTime(2027)).enabled, isTrue);
  });

  test('cost follows cache and time of day like the script', () {
    double cost(String at) => AiClient.costOf(AiProvider.deepseek, {
      'prompt_tokens': 2000000,
      'prompt_cache_hit_tokens': 1000000,
      'completion_tokens': 1000000,
    }, DateTime.parse(at));
    expect(cost('2026-12-23T02:00:00Z'), closeTo(1.506, 1e-9));
    expect(cost('2026-12-23T04:00:00Z'), closeTo(0.753, 1e-9));
    expect(cost('2026-12-26T02:00:00Z'), closeTo(0.753, 1e-9));
  });

  testWidgets('the switch shows what the server holds', (tester) async {
    final control = _Control();
    await tester.pumpWidget(MaterialApp(home: AiControlView(control: control)));
    await tester.pumpAndSettle();
    expect(find.text('Accese'), findsOneWidget);
    expect(find.textContaining('0,432'), findsOneWidget);
    expect(find.textContaining('4,20'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-enabled')));
    await tester.pumpAndSettle();
    expect(control.enabled, isFalse);
    expect(find.text('Spente'), findsOneWidget);

    control.offline = true;
    await tester.tap(find.byKey(const ValueKey('ai-enabled')));
    await tester.pumpAndSettle();
    expect(find.text('Spente'), findsOneWidget);
    expect(find.textContaining('Non salvato'), findsOneWidget);
  });

  testWidgets('without the migration there is no switch', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: AiControlView(control: _Control()..migrated = false)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-enabled')), findsNothing);
    expect(find.textContaining('aggiornamento del server'), findsOneWidget);
  });
}
