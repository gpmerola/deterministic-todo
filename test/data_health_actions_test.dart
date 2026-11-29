import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/main.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('it'));

  testWidgets(
    'Salute dati hosts "Scollega questo dispositivo" (moved from Settings)',
    (tester) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      final repository = TaskRepository(db, deviceId: 'test-device');
      var disconnected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DataHealthView(
              repository: repository,
              onDisconnect: () async => disconnected++,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('health-disconnect')),
        200,
      );
      await tester.tap(find.byKey(const ValueKey('health-disconnect')));
      await tester.pump();
      expect(disconnected, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
      await db.close();
    },
  );
}
