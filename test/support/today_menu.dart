import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens Settings from Today, where they sit in the menu (build 407).
Future<void> openSettingsFromToday(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('today-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('today-settings')));
}
