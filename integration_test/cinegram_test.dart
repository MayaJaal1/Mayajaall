import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mayajaal/maya_catalog_browser.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_session.dart';
import 'package:mayajaal/maya_media_tracks.dart';
import 'package:http/http.dart' as http;
import 'live_wait.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Cinegram movies and shows have distinct subsequent pages', (tester) async {
    const provider=MayaCatalogProvider('cinegram.tv','/home');
    for(final kind in [MayaCatalogKind.movies,MayaCatalogKind.series]){
      final seen=<String>{};
      for(final page in [1,2]){
        final address=provider.pageUri(kind,'',page);
        final response=await http.get(address).timeout(const Duration(seconds:20));
        expect(response.statusCode,200);
        final data=MayaCatalogProviders.parsePage(response.body,address,kind:kind,page:page);
        final fresh=data.items.where((e)=>seen.add(e.uri.path)).length;
        debugPrint('CINEGRAM_LIST ${address.path} new=$fresh count=${data.items.length} next=${data.nextPage}');
        expect(fresh,greaterThan(0));
        if(page==1) expect(data.nextPage,2);
      }
    }
  },timeout:const Timeout(Duration(minutes:2)));
  for(final name in ['53584-toy-story','53675-toy-story-2']){
    testWidgets('Cinegram $name starts with selected audio',(tester) async {
      MayaCatalogRepository.renderDocument=MayaCatalogBrowser.load;
      final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:false);
      await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Cinegram playback'))));
      final uri=Uri.https('cinegram.tv','/movie/$name');
      MayaCatalogRepository.diagnostics=(host,stage)=>debugPrint('CINEGRAM_STAGE $host $stage');
      addTearDown(()=>MayaCatalogRepository.diagnostics=null);
      final listing=await repo.cinegramPage(MayaCatalogKind.movies,query:'Toy Story');
      final card=listing.items.firstWhere((item)=>item.uri.path==uri.path);
      expect(card.poster,isNotEmpty);
      expect(card.year,isNotEmpty);
      debugPrint('CINEGRAM_CARD ${card.title} ${card.year}');
      final clock=Stopwatch()..start();
      final session=MayaCinemaSession.prepare(uri,exclusive:true,audioLanguage:'hi',repository:repo);
      addTearDown(session.dispose);
      final controller=await waitWithLiveFrames(tester,session.takeController(),timeout:const Duration(seconds:70));
      if(controller==null) throw StateError('No native player');
      addTearDown(()=>controller.dispose(forceDispose:true));
      final detail=session.detail!;
      expect(MayaCatalogLibrary.name(detail.title.title),MayaCatalogLibrary.name(card.title));
      expect(detail.title.year,card.year);
      if(detail.title.uri.host=='cinegram.tv') expect(detail.title.uri.path,uri.path);
      expect(detail.title.title,isNotEmpty);
      expect(detail.title.poster,isNotEmpty);
      expect(detail.title.year,isNotEmpty);
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:BetterPlayer(controller:controller))));
      await controller.play();
      for(var i=0;i<60 && controller.videoPlayerController!.value.position.inMilliseconds<750;i++){
        await tester.pump(const Duration(milliseconds:250));
      }
      final elapsed=clock.elapsedMilliseconds;
      expect(controller.videoPlayerController!.value.position.inMilliseconds,greaterThanOrEqualTo(750));
      final id=controller.videoPlayerController?.textureId;
      final tracks=await MayaNativeMediaTracks.audio(id);
      debugPrint('CINEGRAM_PLAY $name provider=${detail.title.uri.host} ms=$elapsed title=${detail.title.title} year=${detail.title.year} quality=${detail.quality} runtime=${detail.runtime} site=${session.audioLabels} tracks=${tracks.map((t)=>t.language).toList()}');
      expect(tracks.any((t)=>t.selected),isTrue);
      for(final track in tracks){
        if (!track.selected) expect(await MayaNativeMediaTracks.selectVerified(id,track),isTrue);
      }
      await controller.pause();
    },timeout:const Timeout(Duration(minutes:2)));
  }
}
