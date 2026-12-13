import 'package:deterministic_todo/data/local/database.dart';
import 'package:deterministic_todo/data/local_settings.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('una chiave locale: lettura, scrittura, osservazione e rimozione '
      '(build 381)', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final settings = LocalSettings(db);
    expect(await settings.read('k'), isNull);
    final seen = <String?>[];
    final subscription = settings.watch('k').listen(seen.add);
    await settings.write('k', '2026-12-13T00:00:00.000Z');
    await settings.write('k', '2026-12-13T00:00:00.000Z');
    expect(await settings.read('k'), '2026-12-13T00:00:00.000Z');
    expect(await settings.readInstant('k'), DateTime.utc(2026, 12, 13));
    await settings.remove('k');
    await pumpEventQueue();
    await subscription.cancel();
    expect(seen, [null, '2026-12-13T00:00:00.000Z', null]);
  });
}
