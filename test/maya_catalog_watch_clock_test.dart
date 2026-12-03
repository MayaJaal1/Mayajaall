import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_watch_clock.dart';

void main() {
  test('only ten seconds of advancing foreground playback qualify', () {
    final clock = MayaCatalogWatchClock();
    for (var n = 0; n <= 9; n++) {
      clock.tick(nowMilliseconds: n * 1000, position: Duration(seconds: n), playing: true, eligible: true);
    }
    expect(clock.qualified, isFalse);
    clock.tick(nowMilliseconds: 10000, position: const Duration(seconds: 10), playing: true, eligible: true);
    expect(clock.qualified, isTrue);
  });
  test('pause, buffering, background, a seek and delayed timer ticks do not qualify', () {
    final clock = MayaCatalogWatchClock();
    clock.tick(nowMilliseconds: 0, position: Duration.zero, playing: true, eligible: true);
    clock.tick(nowMilliseconds: 1000, position: Duration.zero, playing: true, eligible: true);
    clock.tick(nowMilliseconds: 2000, position: const Duration(seconds: 90), playing: true, eligible: true);
    clock.tick(nowMilliseconds: 3000, position: const Duration(seconds: 91), playing: false, eligible: true);
    clock.tick(nowMilliseconds: 4000, position: const Duration(seconds: 92), playing: true, eligible: false);
    clock.tick(nowMilliseconds: 5000, position: const Duration(seconds: 93), playing: true, eligible: true);
    clock.tick(nowMilliseconds: 20000, position: const Duration(seconds: 108), playing: true, eligible: true);
    expect(clock.watchedMilliseconds, 0);
    clock.tick(nowMilliseconds: 21000, position: const Duration(seconds: 109), playing: true, eligible: true);
    expect(clock.watchedMilliseconds, 1000);
    clock.reset();
    expect(clock.watchedMilliseconds, 0);
  });
  test('faster playback cannot turn five wall seconds into ten reward seconds', () {
    final clock = MayaCatalogWatchClock();
    for (var n = 0; n <= 5; n++) {
      clock.tick(nowMilliseconds: n * 1000, position: Duration(seconds: n * 2), playing: true, eligible: true);
    }
    expect(clock.watchedMilliseconds, 5000);
    expect(clock.qualified, isFalse);
  });
}
