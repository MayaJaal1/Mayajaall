import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import '../lib/maya_telegram_native.dart' show MayaRangeStatus,mayaTelegramReadSize,MayaTelegramStartBuffer;

void main() {
  test('Telegram read diagnostics recover and stay isolated',(){
    final first=MayaRangeStatus(), second=MayaRangeStatus();
    first.error='Timed out';
    expect(first.waiting,'Timed out');
    first.delivered();
    expect(first.waiting,contains('Receiving'));
    expect(second.waiting,contains('Waiting'));
  });
  test('MayaGram header cache is contiguous, bounded and isolated per stream',(){
    final a=MayaTelegramStartBuffer(), b=MayaTelegramStartBuffer();
    a.append(3,Uint8List.fromList([99]));
    expect(a.read(3,1),isNull);
    a.append(0,Uint8List.fromList([1,2,3]));
    a.append(3,Uint8List.fromList([4,5]));
    expect(a.read(1,3),[2,3,4]);
    expect(a.read(4,99),[5]);
    expect(b.read(0,1),isNull);
    a.append(5,Uint8List(300000));
    expect(a.read(0,300000)!.length,256*1024);
    a.clear();
    expect(a.read(0,1),isNull);
  });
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
    expect(mayaTelegramReadSize(2 * mib, 0, premiere: false), 64*1024);
  });
}
