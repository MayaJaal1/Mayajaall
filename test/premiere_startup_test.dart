import 'package:flutter_test/flutter_test.dart';
import '../lib/maya_telegram_native.dart' show mayaTelegramReadSize;

void main() {
  test('Premiere serves a small first read on open and seek', () {
    const mib = 1024 * 1024;
    for (final length in [1, 999, 131072, mib, 5 * mib + 7]) {
      var sent = 0;
      while (sent < length) {
        final count = mayaTelegramReadSize(length - sent, sent, premiere: true);
        expect(count, inInclusiveRange(1, length - sent));
        if (sent == 0) expect(count, lessThanOrEqualTo(128 * 1024));
        if (sent >= mib && length - sent >= mib) expect(count, mib);
        sent += count;
      }
      expect(sent, length);
    }
    expect(mayaTelegramReadSize(2 * mib, 0, premiere: false), mib);
  });
}
