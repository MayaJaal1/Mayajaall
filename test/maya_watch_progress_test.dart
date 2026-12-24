import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mayajaal/maya_watch_progress.dart';
import 'dart:convert';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  final root=Uri.parse('https://m1.multimovies.courses/series/demo');
  Uri episode(int season,int number)=>root.replace(path:'${root.path}/season/$season/episode/$number');
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  test('retired-domain progress and audio survive reopening through the current domain',() async {
    final old=episode(2,3),current=old.replace(host:'m1.multimovies.living');
    final currentRoot=root.replace(host:'m1.multimovies.living');
    final point=MayaWatchPoint(source:old,position:const Duration(minutes:12),audio:'hi',updated:7);
    SharedPreferences.setMockInitialValues({'maya_watch_progress_v1_ajay':jsonEncode({
      'episode:$old':point.toJson(),'series:$root':point.toJson(),'audio:$root':'hi',
    })});
    expect((await MayaWatchProgress.episode('ajay',current))?.position,const Duration(minutes:12));
    expect((await MayaWatchProgress.last('ajay',currentRoot))?.source,old);
    expect(await MayaWatchProgress.audio('ajay',currentRoot),'hi');
    await MayaWatchProgress.save('ajay',MayaWatchPoint(source:current,position:const Duration(minutes:15),updated:8));
    expect((await MayaWatchProgress.last('ajay',root))?.position,const Duration(minutes:15));
    expect(await MayaWatchProgress.last('another',currentRoot),isNull);
  });
  test('returns to the exact unfinished episode and timestamp with its chosen audio',() async {
    final source=episode(2,3);
    await MayaWatchProgress.setAudio('ajay',root,'hi');
    await MayaWatchProgress.save('ajay',MayaWatchPoint(source:source,position:const Duration(minutes:12,seconds:34),duration:const Duration(minutes:45),audio:'hi',updated:123));
    final resumed=await MayaWatchProgress.last('ajay',root);
    expect(resumed?.source,source);
    expect(resumed?.resume,const Duration(minutes:12,seconds:34));
    expect(await MayaWatchProgress.audio('ajay',episode(2,4)),'hi');
    expect(await MayaWatchProgress.last('other',root),isNull);
  });
  test('season and episode identities survive simultaneous saves without losing audio',() async {
    final one=episode(1,1),two=episode(2,1);
    await Future.wait([
      MayaWatchProgress.save('ajay',MayaWatchPoint(source:one,position:const Duration(seconds:50))),
      MayaWatchProgress.save('ajay',MayaWatchPoint(source:two,position:const Duration(seconds:80))),
      MayaWatchProgress.setAudio('ajay',root,'en'),
    ]);
    expect((await MayaWatchProgress.episode('ajay',one))?.position.inSeconds,50);
    expect((await MayaWatchProgress.episode('ajay',two))?.position.inSeconds,80);
    expect(await MayaWatchProgress.audio('ajay',root),'en');
  });
  test('tracking parameters do not split progress and real episode parameters do',(){
    final clean=Uri.parse('https://cinegram.tv/tv/123-demo?season=1&episode=2');
    expect(MayaWatchProgress.identity(clean.replace(query:'season=1&episode=2&utm_source=test#ignored')),MayaWatchProgress.identity(clean));
    expect(MayaWatchProgress.identity(root.replace(query:'utm_source=test')),MayaWatchProgress.identity(root));
    expect(MayaWatchProgress.family(clean),MayaWatchProgress.family(clean.replace(query:'season=3&episode=9')));
    expect(MayaWatchProgress.identity(clean),isNot(MayaWatchProgress.identity(clean.replace(query:'season=2&episode=2'))));
  });
  test('completed episodes restart and corrupted persisted data does not crash',() async {
    final point=MayaWatchPoint(source:episode(1,1),position:const Duration(minutes:45),duration:const Duration(minutes:45));
    expect(point.completed,isTrue);expect(point.resume,Duration.zero);
    final prefs=await SharedPreferences.getInstance();
    await prefs.setString('maya_watch_progress_v1_ajay','{bad json');
    expect(await MayaWatchProgress.last('ajay',root),isNull);
    await MayaWatchProgress.save('ajay',point);
    expect((await MayaWatchProgress.last('ajay',root))?.completed,isTrue);
  });
  test('a provider fallback keeps continuation and audio across the next episode',() async {
    final imported=Uri.parse('https://cinegram.tv/tv/123-demo');
    await MayaWatchProgress.setAudio('ajay',imported,'hi');
    await MayaWatchProgress.save('ajay',MayaWatchPoint(source:imported.replace(query:'season=1&episode=1'),position:const Duration(seconds:45),updated:1));
    await MayaWatchProgress.linkSeries('ajay',imported,episode(1,1));
    expect(await MayaWatchProgress.audio('ajay',episode(1,2)),'hi');
    await MayaWatchProgress.save('ajay',MayaWatchPoint(source:episode(1,2),position:const Duration(minutes:7),audio:'hi',updated:2));
    final resumed=await MayaWatchProgress.last('ajay',imported);
    expect(resumed?.source,episode(1,2));expect(resumed?.resume,const Duration(minutes:7));
    expect(await MayaWatchProgress.last('other',imported),isNull);
    await MayaWatchProgress.linkSeries('ajay',episode(1,2),imported);
    expect((await MayaWatchProgress.last('ajay',imported))?.source,episode(1,2));
  });

}
