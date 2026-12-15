import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/maya_media_tracks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const target = MayaNativeAudioTrack(renderer: 1, group: 2, track: 0,
      label: 'English', language: 'eng');
  tearDown(() => messenger.setMockMethodCallHandler(MayaNativeMediaTracks.channel, null));

  test('selection waits for decoder acknowledgement on the requested texture', () async {
    var reads = 0;
    messenger.setMockMethodCallHandler(MayaNativeMediaTracks.channel, (call) async {
      expect(call.arguments['textureId'], 9);
      if (call.method == 'mayaSelectAudioTrack') {
        expect(call.arguments['group'], 2);
        return true;
      }
      expect(call.method, 'mayaGetAudioTracks');
      reads++;
      return [
        {'renderer':1,'group':1,'track':0,'language':'eng','label':'Commentary','selected':reads == 1},
        {'renderer':1,'group':2,'track':0,'language':'eng','label':'English','selected':reads > 1},
      ];
    });
    expect(await MayaNativeMediaTracks.selectVerified(9, target), isTrue);
    expect(reads, 2);
  });
  test('lost texture and rejected switch never report success', () async {
    messenger.setMockMethodCallHandler(MayaNativeMediaTracks.channel, (call) async =>
        call.method == 'mayaSelectAudioTrack' ? true : []);
    expect(await MayaNativeMediaTracks.selectVerified(null, target), isFalse);
    expect(await MayaNativeMediaTracks.selectVerified(9, target), isFalse);
    messenger.setMockMethodCallHandler(MayaNativeMediaTracks.channel, (call) async => false);
    expect(await MayaNativeMediaTracks.selectVerified(9, target), isFalse);
  });
}
