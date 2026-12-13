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
import 'package:mayajaal/maya_matchdekho_live.dart';
import 'package:mayajaal/live_adventures.dart';
import 'package:webview_flutter/webview_flutter.dart';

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
  final catalog=MayaCatalogSource.canonicalUri(MayaCatalogSource.base);
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('MayaJaal Live renders video and switches channels in the native player', (tester) async {
    const revision = String.fromEnvironment('MAYA_CINEMA_TEST_REV', defaultValue: 'main');
    final clip = Uri.https('raw.githubusercontent.com',
        '/MayaJaal1/Mayajaall/$revision/integration_test/assets/dual_audio.mp4');
    await tester.pumpWidget(MaterialApp(home: MayaLivePlayer(
      title: 'Live fixture',
      sourceName: 'Controlled source',
      channels: [
        MayaMatchDekhoChannel(clip, 'Channel One', 'Hindi', 'mp4'),
        MayaMatchDekhoChannel(clip, 'Channel Two', 'English', 'mp4'),
      ],
    )));

    final playerFinder = find.byType(BetterPlayer);
    Future<BetterPlayerController> waitForPlayer() async {
      final deadline = Stopwatch()..start();
      while (!tester.any(playerFinder) && deadline.elapsed < const Duration(seconds: 20)) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(playerFinder, findsOneWidget);
      return tester.widget<BetterPlayer>(playerFinder).controller;
    }
    final first = await waitForPlayer();
    for (var i = 0; i < 28; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      if ((first.videoPlayerController?.value.position ?? Duration.zero) > const Duration(milliseconds: 500)) break;
    }
    expect(first.videoPlayerController!.value.position, greaterThan(const Duration(milliseconds: 500)));
    expect(await MayaNativeMediaTracks.audio(first.videoPlayerController?.textureId), isNotEmpty);
    expect(find.byType(WebViewWidget), findsNothing);
    expect(find.textContaining('WhatsApp'), findsNothing);

    final english = find.widgetWithText(ChoiceChip, 'English · Channel Two');
    await tester.tap(english);
    await tester.pump();
    final second = await waitForPlayer();
    expect(identical(first, second), isFalse);
    expect(tester.widget<ChoiceChip>(english).selected, isTrue);
    expect(find.byType(WebViewWidget), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  }, timeout: const Timeout(Duration(seconds: 65)));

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
    final source=catalog.resolve('/movie/maya-integration-fixture');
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


  // Release gates use the repository's controlled, original test clip rather
  // than depending on the availability of a third-party movie provider.
  // The Android WebView, native decoder, playback surface and audio track
  // assertions are still exercised by verifyPlaying.
  testWidgets('a backup mirror reaches the native decoder while the first movie server stalls',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Preparing movie fixture'))));
    const revision=String.fromEnvironment('MAYA_CINEMA_TEST_REV',defaultValue:'main');
    final video='https://raw.githubusercontent.com/MayaJaal1/Mayajaall/$revision/integration_test/assets/dual_audio.mp4';
    final source=catalog.resolve('/movie/maya-controlled-movie');
    const stalled = 'https://slow-mirror.maya-integration.invalid/player';
    const frame = 'https://movie-fixture.maya-integration.invalid/player';
    const mirrors = '''
      <div id="playerServerGrid">
        <button class="server-chip" data-server-index="0" data-url="$stalled" onclick="selectMirror(this)">
          <span class="server-name">Stalled fixture</span>
        </button>
        <button class="server-chip" data-server-index="1" data-url="$frame" onclick="selectMirror(this)">
          <span class="server-name">Playable fixture</span>
        </button>
      </div>
    ''';
    final repo=MayaCatalogRepository(persist:false,client:MockClient((request) async {
      if(request.url!=source)throw StateError('Unexpected movie fixture request: ${request.url}');
      return http.Response('<h1 class="cinejoy-detail-title">Maya movie fixture</h1>$mirrors', 200);
    }));
    final session=MayaCinemaSession.prepare(source,force:true,repository:repo,
      debugMinimumDuration:.25,debugDocuments:{
        source.toString(): '''
          <html><body>
            <script>
              function selectMirror(button) {
                document.querySelectorAll('.server-chip').forEach(chip =>
                  chip.classList.toggle('active', chip === button));
                document.getElementById('mainPlayerIframe').src = button.dataset.url;
              }
              function openPlayer() {
                document.getElementById('cinejoyPlayerArea').style.display = 'block';
                selectMirror(document.querySelector('.server-chip'));
              }
            </script>
            <button class="cinejoy-btn-play" onclick="openPlayer()">Play</button>
            <div id="cinejoyPlayerArea" style="display:none">
              <iframe id="mainPlayerIframe"></iframe>
              $mirrors
            </div>
          </body></html>
        ''',
        stalled: '<html><body>Waiting for video</body></html>',
        frame:'<html><body><video autoplay muted preload="auto" src="$video"></video></body></html>',
      });
    addTearDown(session.dispose);
    await verifyPlaying(tester,session);
  },timeout:const Timeout(Duration(minutes:3)));

  testWidgets('published fixture episode order and native audio survive first-to-next handoff',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Preparing series fixture'))));
    const revision=String.fromEnvironment('MAYA_CINEMA_TEST_REV',defaultValue:'main');
    final video='https://raw.githubusercontent.com/MayaJaal1/Mayajaall/$revision/integration_test/assets/dual_audio.mp4';
    final first=catalog.resolve('/series/maya-controlled-series/season/1/episode/1');
    final second=catalog.resolve('/series/maya-controlled-series/season/1/episode/2');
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
