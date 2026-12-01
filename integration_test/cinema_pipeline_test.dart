import 'dart:async';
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
  testWidgets('rendered catalog follows public card routes and keeps their posters',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Checking public catalog cards'))));
    const home='https://7reels.cc/';
    const document="""<html><body><div data-movie-card="true" role="link" aria-label="Movie fixture" onclick="history.pushState({},'', '/movie/424242/watch')"><img alt="Movie fixture" src="https://7reels.cc/poster.jpg"><p>2026</p></div></body></html>""";
    final nativeRead=const MethodChannel('mayajaal/cinema').invokeMethod<String>('readDocument',{
      'source':home,'documentMode':true,'titlePage':false,'documentGroup':'integration:public-cards',
      'catalogScript':mayaCatalogCardScript,'debugDocuments':{home:document},
    });
    final html=await waitWithLiveFrames(tester,MayaDocumentCache().load(Uri.parse(home),(_) async=>(await nativeRead)!),timeout:const Duration(seconds:25));
    final page=MayaCatalogProviders.parsePage(html,Uri.parse(home));
    expect(page.items.length,1);expect(page.items.single.uri.toString(),'https://7reels.cc/movie/424242/watch');
    expect(page.items.single.poster,'https://7reels.cc/poster.jpg');expect(page.items.single.year,'2026');
  },timeout:const Timeout(Duration(seconds:40)));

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

  testWidgets('a real movie source reaches the MayaJaal native decoder with audio',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Preparing a real movie source'))));
    final session=MayaCinemaSession.prepare(Uri.parse('https://m1.multimovies.courses/movie/drishyam-the-conclusion'),force:true);
    addTearDown(session.dispose);
    await verifyPlaying(tester,session);
  },timeout:const Timeout(Duration(minutes:3)));
  testWidgets('Nine to Six plays its published first and next episodes with native audio',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Preparing web series'))));
    final first=Uri.parse('https://m1.multimovies.courses/series/nine-to-six/season/1/episode/1');
    final next=await MayaCinemaEpisodes().next(first);
    expect(next,isNotNull);expect(next!.season,1);expect(next.number,2);
    final firstSession=MayaCinemaSession.prepare(first,force:true);
    addTearDown(firstSession.dispose);
    await verifyPlaying(tester,firstSession);
    final nextSession=MayaCinemaSession.prepare(next.uri,force:true);
    addTearDown(nextSession.dispose);
    await verifyPlaying(tester,nextSession);
  },timeout:const Timeout(Duration(minutes:5)));
}
