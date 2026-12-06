import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_ads.dart';

void main() {
  test('Start.io schedule uses foreground elapsed playback only', () {
    final clock = MayaVideoAdSchedule();
    expect(MayaVideoAdSchedule.seconds, [10,60,300,900,1800,3600,7200,14400,18000,30000]);
    expect(clock.add(9999), isNull);
    expect(clock.add(0), isNull);
    expect(clock.add(1), 10);
    expect(clock.add(1), isNull);
    expect(clock.add(49999), 60);
    expect(clock.add(240000), 300);
    expect(clock.add(600000), 900);
  });
  test('diagnostic does not request ads on unsupported platforms', () async {
    expect(await MayaAds.checkStartDelivery(), 'Start.io unavailable or not permitted');
  });
  test('InMobi remains disabled', () {
    expect(MayaAds.inmobiEnabled, isFalse);
  });
}
