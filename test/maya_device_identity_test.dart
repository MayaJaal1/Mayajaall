import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_device_identity.dart';

void main() {
  test(
    'different Android identifiers stay distinct even when build/model match',
    () {
      expect(
        MayaDeviceIdentity.android('1234567890abcdef'),
        isNot(MayaDeviceIdentity.android('abcdef1234567890')),
      );
      expect(
        MayaDeviceIdentity.android('1234567890ABCDEF'),
        'and-1234567890abcdef',
      );
    },
  );
  test(
    'missing, placeholder and known nonunique legacy identifiers are rejected',
    () {
      for (final value in [
        null,
        '',
        'unknown',
        'build-model',
        '0000000000000000',
        '9774d56d682e549c',
      ]) {
        expect(MayaDeviceIdentity.android(value), isNull);
      }
    },
  );
}
