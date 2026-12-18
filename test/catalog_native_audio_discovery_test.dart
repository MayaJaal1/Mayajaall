import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_media_tracks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('late audio tracks and same-language commentary survive a shorter snapshot', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MayaNativeMediaTracks.channel;
    var calls = 0;
    Map<String,dynamic> row(int id,String language,String label) => {
      'renderer':1,'group':id,'track':0,'selected':id==0,
      'language':language,'label':label,
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'mayaGetAudioTracks');
      expect(call.arguments['textureId'], 11);
      calls++;
      return [
        row(0,'hi','Hindi'),
        if (calls == 3) ...[
          row(1,'en','English'),row(2,'en','Commentary'),row(1,'en','English'),
        ],
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel,null));
    final tracks = await MayaNativeMediaTracks.audio(11);
    expect(tracks.map((t)=>t.label), ['Hindi','English','Commentary']);
    expect(tracks.first.selected,isTrue);
  });
}
