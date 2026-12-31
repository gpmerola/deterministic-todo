// Run by `make check-flags-off` with
// `--dart-define=SEMBLE=false --dart-define=H96_REMOTE=false`. In the
// ordinary suite the flags are on and every test here is skipped.
import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/task_repository.dart';
import 'package:deterministic_todo/features/h96_remote/h96_remote.dart';
import 'package:deterministic_todo/features/semble/semble.dart';
import 'package:deterministic_todo/main.dart';
import 'package:deterministic_todo/services/android_agenda_service.dart';
import 'package:deterministic_todo/ui/bar_menu.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/today_menu.dart';

/// Any use of the stored Semble settings fails the test.
class _UntouchedSettings implements SembleSettings {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Semble settings read with the feature off');
}

void main() {
  const off = !sembleEnabled && !h96RemoteEnabled;
  const skip = off ? null : 'needs make check-flags-off';
  setUpAll(() => initializeDateFormatting('it'));

  test('both features report themselves unavailable', () {
    expect(sembleEnabled, isFalse);
    expect(sembleAvailable, isFalse);
    expect(h96RemoteEnabled, isFalse);
    expect(h96RemoteAvailable, isFalse);
  }, skip: skip);

  test('the Semble conflict check does nothing and reads nothing', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await SembleConflicts(
      AndroidAgendaService(db),
      settings: _UntouchedSettings(),
    ).check();
    await SembleCancellations(
      AndroidAgendaService(db),
      settings: _UntouchedSettings(),
    ).check();
  }, skip: skip);

  test('the DNA question reads nothing', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await SembleDnaQuestions(
      AndroidAgendaService(db),
      settings: _UntouchedSettings(),
    ).check();
  }, skip: skip);

  testWidgets('without the remote the menu gets nothing', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => BarMenu(entries: h96MenuEntries(context)),
          ),
        ),
      ),
    );
    expect(tester.widget<BarMenu>(find.byType(BarMenu)).entries, isEmpty);
  }, skip: !off);

  testWidgets('the app starts and Settings has no Semble entry', (
    tester,
  ) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final repository = TaskRepository(db, deviceId: 'synthetic');
    await tester.pumpWidget(
      TodoApp(repository: repository, enablePlatformServices: false),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TaskShell), findsOneWidget);
    await openSettingsFromToday(tester);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('settings-semble'), skipOffstage: false),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(db.close);
  }, skip: !off);
}
