import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _open(WidgetTester tester, String entry) async {
  await tester.tap(find.byKey(const ValueKey('bar-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(entry)));
}

/// Settings sit in the menu of the app bar (build 407).
Future<void> openSettingsFromToday(WidgetTester tester) =>
    _open(tester, 'menu-settings');

/// Projects too, on the phone (build 410); the wide layout has the rail.
Future<void> openProjects(WidgetTester tester) async {
  final rail = find.text('Progetti');
  if (rail.evaluate().isNotEmpty) return tester.tap(rail);
  await _open(tester, 'menu-projects');
}

/// Back to Today: on the phone Projects have an arrow, not the bottom bar.
Future<void> leaveProjects(WidgetTester tester) async {
  for (var i = 0; i < 3 && find.text('Oggi').evaluate().isEmpty; i++) {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Oggi').last);
}
