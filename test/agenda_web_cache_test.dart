import 'package:deterministic_todo/services/agenda_web_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Build 368: the web reads the copy's events again only when they changed.
void main() {
  final week = (DateTime.utc(2026, 12, 7), DateTime.utc(2026, 12, 14));
  final next = (DateTime.utc(2026, 12, 14), DateTime.utc(2026, 12, 21));

  test('same digest: no new read; new digest: read again', () async {
    final cache = MirroredEventCache<String>();
    var version = 'a';
    Future<List<String>> load() async => ['event $version'];

    expect(await cache.read('d1', week, load), ['event a']);
    version = 'b';
    // Phone resent the same events, or only calendars/flags changed.
    expect(await cache.read('d1', week, load), ['event a']);
    expect(cache.reads, 1);
    // Another range is read once.
    expect(await cache.read('d1', next, load), ['event b']);
    expect(cache.reads, 2);
    // Events changed (delta or whole copy): everything is read again.
    expect(await cache.read('d2', week, load), ['event b']);
    expect(cache.reads, 3);
  });

  test('a copy from an older phone, without digest, is always read', () async {
    final cache = MirroredEventCache<String>();
    Future<List<String>> load() async => ['x'];
    await cache.read(null, week, load);
    await cache.read(null, week, load);
    expect(cache.reads, 2);
  });

  test('at most a few ranges are kept', () async {
    final cache = MirroredEventCache<int>();
    for (var i = 0; i <= MirroredEventCache.maxRanges; i++) {
      final day = DateTime.utc(2026, 12, 1 + i);
      await cache.read('d', (day, day), () async => [i]);
    }
    final first = DateTime.utc(2026, 12, 1);
    await cache.read('d', (first, first), () async => [-1]);
    expect(cache.reads, MirroredEventCache.maxRanges + 2, reason: 'evicted');
  });
}
