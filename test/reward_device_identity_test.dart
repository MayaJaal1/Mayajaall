import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart' show DeviceIdHelper;
import 'package:mayajaal/maya_cinema_media.dart' show MayaRewardWatchClock;

void main() {
  test('separate installations stay distinct across repeated reads', () async {
    final root = await Directory.systemTemp.createTemp('mj_identity_');
    addTearDown(() async { await root.delete(recursive: true); });
    final first = Directory('${root.path}/first');
    final second = Directory('${root.path}/second');
    final key = await DeviceIdHelper.installationKey(first);
    expect(key, matches(RegExp(r'^and2-[a-f0-9]{48}$')));
    expect(await DeviceIdHelper.installationKey(first), key);
    expect(await DeviceIdHelper.installationKey(second), isNot(key));
    await File('${first.path}/mj_install_v2').writeAsString('bad');
    await expectLater(DeviceIdHelper.installationKey(first), throwsFormatException);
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
