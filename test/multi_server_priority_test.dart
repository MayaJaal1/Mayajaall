import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_session.dart';
import 'package:mayajaal/maya_media_tracks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final path in ['/movie/maharaja-55664','/series/money-heist/season/1/episode/1']) {
    test('MultiMovies priority wins over remembered servers for $path', () {
      final source = Uri.https('m1.multimovies.living', path);
      const names = ['GD mirror','VIDOUT','HubCloud','Vidrift','Nexus',' CineVerse ','Vidbolt'];
      final servers = List.generate(names.length,(i)=>MayaCatalogServer(i,names[i],source));
      List<int> order(List<MayaCatalogServer> list) =>
          MayaCinemaSession.orderedServers(source,list,lastWorking:'GD mirror',titleServer:'VIDOUT')
          .map((s)=>s.index).toList();
      expect(order(servers),[5,3,1,0,2,4,6]);
      expect(order(servers.take(4).toList()),[3,1,0,2]);
      expect(order(servers.take(1).toList()),[0]);
    });
  }
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MayaNativeMediaTracks.channel;
  tearDown(()=>messenger.setMockMethodCallHandler(channel,null));
  test('reject video without audio and accept late Hindi after confirmation', () async {
    var empty = true;
    var reads = 0;
    var selected = -1;
    messenger.setMockMethodCallHandler(channel,(call) async {
      if (call.method == 'mayaSelectAudioTrack') {
        selected = call.arguments['group'] as int;
        return true;
      }
      if (empty || ++reads < 3) return [];
      return [
        for (final i in [0,1])
          {'renderer':1,'group':i,'track':0,'label':i==1?'Hindi':'English',
           'language':i==1?'hin':'eng','selected':selected==i}
      ];
    });
    expect(await MayaNativeMediaTracks.ensureSelected(2,'',alive:()=>true),isFalse);
    empty=false;
    expect(await MayaNativeMediaTracks.ensureSelected(2,'',alive:()=>true),isTrue);
    expect(selected,1);
    expect(await MayaNativeMediaTracks.ensureSelected(2,'',alive:()=>false),isFalse);
  });
}
