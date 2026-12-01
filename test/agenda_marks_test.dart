import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/sync/synced_settings.dart';
import 'package:deterministic_todo/domain/agenda.dart';
import 'package:deterministic_todo/services/agenda_marks.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

AgendaEntry _entry(String key, {String title = 'CBD'}) => AgendaEntry(
  instanceId: key,
  calendarIds: const ['work'],
  title: title,
  start: DateTime.utc(2027, 1, 12, 12),
  end: DateTime.utc(2027, 1, 12, 13),
  allDay: false,
  key: key,
);

void main() {
  tearDown(() => AgendaMarks.keys.value = const {});

  test('a highlighted event gets a star, synced, and can be removed', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final settings = SyncedSettings(db);
    final january = _entry('cbd|jan');
    final february = _entry('cbd|feb');

    await AgendaMarks.setMarked(settings, january, true);
    expect(AgendaMarks.displayTitle(january), '★ CBD');
    expect(AgendaMarks.displayTitle(february), 'CBD');
    // Stored as a synced preference: the other devices receive it.
    expect(
      (await settings.pending()).single.key,
      startsWith(AgendaMarks.prefix),
    );
    // The title in the calendar is never changed, only its display.
    expect(january.title, 'CBD');

    // Reloaded from storage (e.g. after a restart or a remote change).
    AgendaMarks.keys.value = const {};
    await AgendaMarks.load(settings);
    expect(AgendaMarks.isMarked(january), isTrue);

    await AgendaMarks.setMarked(settings, january, false);
    expect(AgendaMarks.isMarked(january), isFalse);
    await AgendaMarks.load(settings);
    expect(AgendaMarks.keys.value, isEmpty);
    await db.close();
  });

  test('events without a stable key cannot be highlighted', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await AgendaMarks.setMarked(SyncedSettings(db), _entry(''), true);
    expect(AgendaMarks.keys.value, isEmpty);
    expect(AgendaMarks.displayTitle(_entry('', title: '')), '(senza titolo)');
    await db.close();
  });
}
