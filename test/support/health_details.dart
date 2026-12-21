import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens «Dettagli» of Salute dati, where every line without a problem is.
Future<void> openHealthDetails(WidgetTester tester) async {
  final tile = find.byKey(const ValueKey('health-details'));
  await tester.scrollUntilVisible(tile, 200);
  await tester.tap(find.descendant(of: tile, matching: find.text('Dettagli')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}
