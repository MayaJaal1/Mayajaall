import 'dart:async';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:path_provider/path_provider.dart';
import 'live_wait.dart';
import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mayajaal/maya_catalog_card_script.dart';
import 'package:mayajaal/maya_document_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_session.dart';
import 'package:mayajaal/maya_cinema_episodes.dart';
import 'package:mayajaal/maya_media_tracks.dart';

Future<void> verifyPlaying(WidgetTester tester,MayaCinemaSession session) async {
  debugPrint('Cinema test lifecycle: ${WidgetsBinding.instance.lifecycleState}');
  void report()=>debugPrint('Cinema preparation: ${session.status.value}');
  session.status.addListener(report);
  addTearDown(()=>session.status.removeListener(report));
  final media=await waitWithLiveFrames(tester,session.media,timeout:const Duration(seconds:110));
  expect(media.headers[MayaCinemaSession.mediaHeader],isNotEmpty);
  expect(media.headers.keys.map((s)=>s.toLowerCase()),isNot(contains('cookie')));
  final prepared=await waitWithLiveFrames(tester,session.takeController(),timeout:const Duration(seconds:25));
  expect(prepared,isNotNull,reason:'The countdown should have initialized the native player.');
  final controller=prepared!;
  addTearDown(()=>controller.dispose(forceDispose:true));
  debugPrint('Cinema native controller ready; mounting playback surface');
  await tester.pumpWidget(MaterialApp(home:Scaffold(body:BetterPlayer(controller:controller)))).timeout(const Duration(seconds:15));
  debugPrint('Cinema playback surface mounted');
  await controller.setVolume(1);
  await controller.play();
  for(var i=0;i<30;i++) {
    await tester.pump(const Duration(milliseconds:250));
    if((controller.videoPlayerController?.value.position??Duration.zero)>const Duration(milliseconds:500))break;
  }
  final video=controller.videoPlayerController!.value;
  expect(video.hasError,isFalse);
  expect(video.position,greaterThan(const Duration(milliseconds:500)));
  expect(video.size?.width??0,greaterThan(0));
  expect(video.volume,1);
  final tracks=await MayaNativeMediaTracks.audio(controller.videoPlayerController?.textureId);
  expect(tracks,isNotEmpty,reason:'The native player must expose an actual audio track.');
  await controller.pause();
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android reward identity is stable and is not the firmware build label',(tester) async {
    const bridge=MethodChannel('mayajaal/share');
    final first=await bridge.invokeMethod<String>('rewardDeviceId');
    final second=await bridge.invokeMethod<String>('rewardDeviceId');
    expect(first,matches(RegExp(r'^[a-fA-F0-9]{16}$')));
    expect(first,isNot('0000000000000000'));
    expect(second,first);
  });
  testWidgets('public catalog resumes past twelve cards and follows the real next route',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Checking public catalog paging'))));
    const home='https://7reels.cc/movies?sort=recent&page=1',next='https://7reels.cc/movies?sort=recent&page=9';
    String card(int id)=>'<div data-movie-card="true" role="link" onclick="history.pushState({},\'\', \'/movie/$id/watch\')"><img alt="Movie $id" src="https://7reels.cc/poster$id.jpg"><p>2026</p></div>';
    final documents={home:'<html><body>'+List.generate(13,(i)=>card(424200+i)).join()+'<button onclick="history.pushState({},\'\', \'?sort=recent&page=9\')">Next</button></body></html>',
      next:'<html><body>'+card(999999)+'<button disabled>Next</button></body></html>'};
    final paging=MayaRenderedCatalog(),cache=MayaDocumentCache();final reads=<String>[];
    Future<String> read(Uri uri,int offset)=>cache.load(uri.replace(fragment:'offset-$offset'),(_) async {
      reads.add('${uri.queryParameters['page']}:$offset');
      return (await const MethodChannel('mayajaal/cinema').invokeMethod<String>('readDocument',{
        'source':uri.toString(),'documentMode':true,'titlePage':false,'documentGroup':'integration:cards:$uri:$offset',
        'catalogScript':mayaCatalogCardsAt(offset),'debugDocuments':documents,
      }))!;
    });
    final first=await waitWithLiveFrames(tester,paging.read(first:Uri.parse(home),page:1,kind:MayaCatalogKind.movies,read:read),timeout:const Duration(seconds:25));
    final rest=await waitWithLiveFrames(tester,paging.read(first:Uri.parse(home),page:2,kind:MayaCatalogKind.movies,read:read),timeout:const Duration(seconds:25));
    final further=await waitWithLiveFrames(tester,paging.read(first:Uri.parse(home),page:3,kind:MayaCatalogKind.movies,read:read),timeout:const Duration(seconds:25));
    expect(first.items.length,12);expect(rest.items.length,1);expect(further.items.length,1);
    expect(rest.items.single.uri.path,'/movie/424212/watch');expect(further.items.single.uri.path,'/movie/999999/watch');
    expect(first.items.every((e)=>e.year=='2026'&&e.poster.isNotEmpty),isTrue);
    expect(first.nextPage,2);expect(rest.nextPage,3);expect(further.nextPage,isNull);expect(reads,['1:0','1:12','9:0']);
  },timeout:const Timeout(Duration(seconds:90)));

  testWidgets('hidden preview resolves a nested frame and hands off buffered video with audio',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Ten-second preview'))));
    const revision=String.fromEnvironment('MAYA_CINEMA_TEST_REV',defaultValue:'main');
    final video='https://raw.githubusercontent.com/MayaJaal1/Mayajaall/$revision/integration_test/assets/dual_audio.mp4';
    final source=Uri.parse('https://m1.multimovies.courses/movie/maya-integration-fixture');
    const frame1='https://frame-one.maya-integration.invalid/start';
    const frame2='https://frame-two.maya-integration.invalid/player';
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>http.Response(
      '<h1 class="cinejoy-detail-title">Maya audio fixture</h1><div id="playerServerGrid">'
      '<button class="server-chip" data-server-index="0" data-url="$frame1"><span class="server-name">Public fixture</span></button></div>',200)));
    final session=MayaCinemaSession.prepare(source,force:true,repository:repo,debugMinimumDuration:.25,debugDocuments:{
      source.toString():'<html><body><iframe src="$frame1"></iframe></body></html>',
      frame1:'<html><body><iframe src="$frame2"></iframe></body></html>',
      frame2:'<html><body><video autoplay muted preload="auto" src="$video"></video></body></html>',
    });
    addTearDown(session.dispose);
    await verifyPlaying(tester,session);
    final media=await session.media;
    final context=media.headers[MayaCinemaSession.mediaHeader]!;
    final temp=await getTemporaryDirectory();final file=File('${temp.path}/maya-complete-download.part');
    addTearDown(() async{if(await file.exists())await file.delete();});
    final result=await waitWithLiveFrames(tester,MayaCinemaTransfer.download(context,media.url,file.path,'fixture-complete',(_){}),timeout:const Duration(seconds:30));
    final expected=await rootBundle.load('integration_test/assets/dual_audio.mp4');
    expect(result['format'],'mp4');expect(result['size'],expected.lengthInBytes);
    expect(crypto.sha256.convert(await file.readAsBytes()).toString(),crypto.sha256.convert(expected.buffer.asUint8List(expected.offsetInBytes,expected.lengthInBytes)).toString());
    final invalid=File('${temp.path}/maya-invalid-download.part');
    addTearDown(() async{if(await invalid.exists())await invalid.delete();});
    PlatformException? rejection;
    try {
      await waitWithLiveFrames(tester,MayaCinemaTransfer.download(context,Uri.parse('https://raw.githubusercontent.com/MayaJaal1/Mayajaall/$revision/pubspec.yaml'),invalid.path,'fixture-invalid',(_){}),timeout:const Duration(seconds:30));
    } on PlatformException catch(error) { rejection=error; }
    expect(rejection,isNotNull,reason:'A text page must not be accepted as a complete video.');
    expect(rejection!.code,'MEDIA_SOURCE');
    expect(rejection.message,contains('not a complete video file'));
    expect(await invalid.exists(),isFalse);
  },timeout:const Timeout(Duration(minutes:3)));

  testWidgets('an advertised player opens normally at top level after an unsupported frame',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Preparing advertised player'))));
    const revision=String.fromEnvironment('MAYA_CINEMA_TEST_REV',defaultValue:'main');
    final video='https://raw.githubusercontent.com/MayaJaal1/Mayajaall/$revision/integration_test/assets/dual_audio.mp4';
    final source=Uri.parse('https://7reels.cc/movie/424242/watch');
    const frame='https://vidfast.vc/movie/424242';
    final previous=MayaCatalogRepository.renderDocument;MayaCatalogRepository.renderDocument=null;
    addTearDown(()=>MayaCatalogRepository.renderDocument=previous);
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>http.Response('<h1>Advertised fixture</h1><iframe src="$frame"></iframe>',200)));
    final session=MayaCinemaSession.prepare(source,force:true,repository:repo,debugMinimumDuration:.25,debugDocuments:{
      source.toString():'<html><body><iframe src="$frame"></iframe></body></html>',
      frame:'''<html><body><script>if(top!==self){document.write("<h1>Please Disable Sandbox</h1>");}else{document.write('<video autoplay muted preload="auto" src="$video"></video>');}</script></body></html>''',
    });
    addTearDown(session.dispose);await verifyPlaying(tester,session);
  },timeout:const Timeout(Duration(minutes:3)));


  // Release gates use the repository's controlled, original test clip rather
  // than depending on the availability of a third-party movie provider.
  // The Android WebView, native decoder, playback surface and audio track
  // assertions are still exercised by verifyPlaying.
  testWidgets('a controlled movie source reaches the native decoder with audio',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Preparing movie fixture'))));
    const revision=String.fromEnvironment('MAYA_CINEMA_TEST_REV',defaultValue:'main');
    final video='https://raw.githubusercontent.com/MayaJaal1/Mayajaall/$revision/integration_test/assets/dual_audio.mp4';
    final source=Uri.parse('https://m1.multimovies.courses/movie/maya-controlled-movie');
    const frame='https://movie-fixture.maya-integration.invalid/player';
    final repo=MayaCatalogRepository(persist:false,client:MockClient((request) async {
      if(request.url!=source)throw StateError('Unexpected movie fixture request: ${request.url}');
      return http.Response('<h1 class="cinejoy-detail-title">Maya movie fixture</h1>'
        '<div id="playerServerGrid"><button class="server-chip" data-server-index="0" data-url="$frame">'
        '<span class="server-name">Test fixture</span></button></div>',200);
    }));
    final session=MayaCinemaSession.prepare(source,force:true,repository:repo,
      debugMinimumDuration:.25,debugDocuments:{
        source.toString():'<html><body><iframe src="$frame"></iframe></body></html>',
        frame:'<html><body><video autoplay muted preload="auto" src="$video"></video></body></html>',
      });
    addTearDown(session.dispose);
    await verifyPlaying(tester,session);
  },timeout:const Timeout(Duration(minutes:3)));

  testWidgets('published fixture episode order and native audio survive first-to-next handoff',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Preparing series fixture'))));
    const revision=String.fromEnvironment('MAYA_CINEMA_TEST_REV',defaultValue:'main');
    final video='https://raw.githubusercontent.com/MayaJaal1/Mayajaall/$revision/integration_test/assets/dual_audio.mp4';
    final first=Uri.parse('https://m1.multimovies.courses/series/maya-controlled-series/season/1/episode/1');
    final second=Uri.parse('https://m1.multimovies.courses/series/maya-controlled-series/season/1/episode/2');
    const firstFrame='https://episode-one.maya-integration.invalid/player';
    const secondFrame='https://episode-two.maya-integration.invalid/player';
    final repo=MayaCatalogRepository(persist:false,client:MockClient((request) async {
      if(request.url!=first&&request.url!=second)throw StateError('Unexpected episode fixture request: ${request.url}');
      final frame=request.url==first?firstFrame:secondFrame;
      return http.Response(
        '<h1 class="cinejoy-detail-title">Maya series fixture</h1>'
        '<select class="cinejoy-season-select"><option value="1" selected>Season 1</option></select>'
        '<div class="cinejoy-ep-card"><a class="cinejoy-ep-thumb-link" href="$first"><img src="https://example.invalid/first.jpg"></a>'
        '<a class="cinejoy-ep-name" href="$first">Episode One</a></div>'
        '<div class="cinejoy-ep-card"><a class="cinejoy-ep-thumb-link" href="$second"><img src="https://example.invalid/second.jpg"></a>'
        '<a class="cinejoy-ep-name" href="$second">Episode Two</a></div>'
        '<div id="playerServerGrid"><button class="server-chip" data-server-index="0" data-url="$frame">'
        '<span class="server-name">Test fixture</span></button></div>',200);
    }));
    final next=await MayaCinemaEpisodes(repository:repo).next(first);
    expect(next,isNotNull);expect(next!.season,1);expect(next.number,2);expect(next.uri,second);
    final documents={
      first.toString():'<html><body><iframe src="$firstFrame"></iframe></body></html>',
      second.toString():'<html><body><iframe src="$secondFrame"></iframe></body></html>',
      firstFrame:'<html><body><video autoplay muted preload="auto" src="$video"></video></body></html>',
      secondFrame:'<html><body><video autoplay muted preload="auto" src="$video"></video></body></html>',
    };
    final firstSession=MayaCinemaSession.prepare(first,force:true,repository:repo,
      debugMinimumDuration:.25,debugDocuments:documents);
    addTearDown(firstSession.dispose);
    await verifyPlaying(tester,firstSession);
    firstSession.dispose();
    final nextSession=MayaCinemaSession.prepare(next.uri,force:true,repository:repo,
      debugMinimumDuration:.25,debugDocuments:documents);
    addTearDown(nextSession.dispose);
    await verifyPlaying(tester,nextSession);
  },timeout:const Timeout(Duration(minutes:5)));
}
