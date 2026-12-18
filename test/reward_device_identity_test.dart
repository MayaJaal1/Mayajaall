import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart' show DeviceIdHelper;
import 'package:mayajaal/maya_cinema_media.dart' show MayaRewardWatchClock;

void main() {
  test('same model and build can still have separate reward identities', () {
    final first = DeviceIdHelper.androidKey('0123456789abcdef')!;
    expect(first, matches(RegExp(r'^and2-[0-9a-f]{32}$')));
    expect(first, isNot(contains('0123456789abcdef')));
    expect(first, DeviceIdHelper.androidKey(' 0123456789ABCDEF '));
    expect(first, isNot(DeviceIdHelper.androidKey('1123456789abcdef')));
  });

  test('invalid Android identifiers never become shared keys', () {
    for (final id in [null, '', '0', '0000000000000000', '9774d56d682e549c', 'Build-A']) {
      expect(DeviceIdHelper.androidKey(id), isNull);
    }
  });

  test('changing streams keeps watched time and excludes buffering and seeks', () {
    final clock = MayaRewardWatchClock();
    void sample(int t, int position, {bool active = true}) =>
        clock.sample(t * 1000, position * 1000, active: active, speed: 1);
    for (var i = 0; i <= 6; i++) {
      sample(i, i);
    }
    sample(7, 6, active: false);
    clock.interrupt();
    sample(8, 0);
    sample(9, 120);
    expect(clock.seconds, 6);
    for (var i = 1; i <= 4; i++) {
      sample(9 + i, 120 + i);
    }
    expect(clock.seconds, 10);
  });
}
