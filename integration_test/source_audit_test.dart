import 'dart:async';
import 'live_wait.dart';
import 'dart:convert';
import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mayajaal/maya_catalog_browser.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_media.dart';
import 'package:mayajaal/maya_cinema_session.dart';
import 'package:mayajaal/maya_media_tracks.dart';

// Availability audit requested for this build. External source failures are
// recorded as failures, never asserted to be successes or used to bypass access
// controls. Separate pipeline/audio tests still gate the native player itself.
void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('report requested provider playback and native audio availability',(tester) async {
    final previous=MayaCatalogRepository.renderDocument;
    final previousDiagnostics=MayaCatalogRepository.diagnostics;
    MayaCatalogRepository.diagnostics=(host,stage)=>debugPrint('MAYA_SOURCE_STAGE $host $stage');
    addTearDown(()=>MayaCatalogRepository.diagnostics=previousDiagnostics);
    MayaCatalogRepository.renderDocument=MayaCatalogBrowser.load;
    addTearDown(()=>MayaCatalogRepository.renderDocument=previous);
    final cases=<String,String>{
      'MultiMovies Cult':'https://m1.multimovies.courses/movie/cult-1796098403',
      '7reels Ranabaali':'https://7reels.cc/movie/1389379/watch',
      '7reels Bridgerton S1E1':'https://7reels.cc/tv/91239/watch?s=1&e=1',
      '7reels Bridgerton S1E2':'https://7reels.cc/tv/91239/watch?s=1&e=2',
      '7reels Odyssey':'https://7reels.cc/movie/1368337/watch',
      'Nightflix Iron Man':'https://nightflix.st/watch/movie/1726',
      'Cinegram Odyssey':'https://cinegram.tv/movie/202607-the-odyssey',
      'CinemaLux Law Cafe':'https://cinemalux.motorcycles/series/the-law-cafe-2022/',
      '9xflix Bigg Boss S20E02':'https://9xflix.review/m/bigg-boss-2026-s20/?season=20&episode=2',
      'CinemaLux Bigg Boss S20E02':'https://cinemalux.motorcycles/series/bigg-boss-s20-episode-65-added-full-download-now-01/?season=20&episode=2',
      'LuxeDrive supplied file':'https://beta3.luxedrive.dad/file/ab45ab7db7169669',
    };
    for(final entry in cases.entries){
      await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Checking video source'))));
      final source=Uri.parse(entry.value);
      final session=MayaCinemaSession.prepare(source,force:true);
      final started=DateTime.now();
      void stage()=>debugPrint('MAYA_SOURCE_STAGE ${entry.key}: ${session.status.value}; lifecycle=${WidgetsBinding.instance.lifecycleState}');
      session.status.addListener(stage);stage();
      BetterPlayerController? controller;
      final result=<String,dynamic>{'name':entry.key,'source':entry.value,'status':'unavailable'};
      try{
        final media=await waitWithLiveFrames(tester,session.media,timeout:const Duration(seconds:85));
        result['format']=media.format;
        result['downloadVerification']=media.downloadable?'not_full_file_tested':'streaming_only_no_file_download';
        if(media.downloadable){
          try{await waitWithLiveFrames(tester,MayaCinemaSession.verifyMedia(media),timeout:const Duration(seconds:15));result['downloadVerification']='file_prefix_verified_full_download_not_tested';}
          catch(_){result['downloadVerification']='file_prefix_verification_failed';}
        }
        controller=await waitWithLiveFrames(tester,session.takeController(),timeout:const Duration(seconds:10));
        if(controller==null)throw const MayaCinemaSourceException('The source did not prepare a native player.');
        await tester.pumpWidget(MaterialApp(home:Scaffold(body:BetterPlayer(controller:controller))));
        await controller.setVolume(1);await controller.play();
        for(var i=0;i<32;i++){
          await tester.pump(const Duration(milliseconds:250));
          if((controller.videoPlayerController?.value.position??Duration.zero)>const Duration(milliseconds:500))break;
        }
        final video=controller.videoPlayerController?.value;
        final tracks=await MayaNativeMediaTracks.audio(controller.videoPlayerController?.textureId);
        final playing=video!=null&&!video.hasError&&video.position>const Duration(milliseconds:500)&&(video.size?.width??0)>0;
        result.addAll({
          'status':playing?(tracks.isNotEmpty?'playing_with_audio_track':'video_only'):'unavailable',
          'resolvedProvider':session.detail?.title.uri.host??source.host,
          'positionMs':video?.position.inMilliseconds??0,'durationMs':video?.duration?.inMilliseconds??0,
          'width':video?.size?.width??0,'height':video?.size?.height??0,'volume':video?.volume??0,
          'audioTracks':tracks.length,'selectedAudioTracks':tracks.where((t)=>t.selected).length,
        });
        await controller.pause();
      }catch(error){
        result['lastStage']=session.status.value;
        result['elapsedMs']=DateTime.now().difference(started).inMilliseconds;
        result['reason']=error is PlatformException?error.code:error is MayaCinemaSourceException?error.message:error is MayaCatalogException?error.message:
          error is TimeoutException?'Source preparation exceeded the audit limit.':error.runtimeType.toString();
      }finally{
        session.status.removeListener(stage);controller?.dispose(forceDispose:true);session.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      }
      debugPrint('MAYA_SOURCE_AUDIT ${jsonEncode(result)}');
    }
    // The confirmed Cloudflare denial is preserved rather than probing the same
    // blocked source from a different network/client to get around its controls.
    debugPrint('MAYA_SOURCE_AUDIT ${jsonEncode({'name':'Ghostflix','source':'https://ghostflix.st/platforms/8/movie','status':'blocked_not_retried','reason':'The requested page explicitly denied access in the browser.'})}');
  },timeout:const Timeout(Duration(minutes:20)));
  testWidgets('report catalog availability for each configured provider', (tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Checking configured catalog sources'))));
    for(final provider in MayaCatalogProviders.all){
      final uri=provider.pageUri(MayaCatalogKind.movies,'',1);
      final result=<String,dynamic>{'host':provider.host,'status':'unavailable','playback':'not_tested_by_catalog_check'};
      if(provider.host=='ghostflix.st'){
        result['status']='blocked_not_retried';
      }else{
        try{
          final document=await waitWithLiveFrames(tester,
            provider.host=='7reels.cc'?MayaCatalogBrowser.catalog(uri,0):MayaCatalogBrowser.load(uri),
            timeout:const Duration(seconds:25));
          final page=MayaCatalogProviders.parsePage(document,uri,kind:MayaCatalogKind.movies);
          result.addAll({'status':'catalog_read','titles':page.items.length});
        }catch(error){result['reason']=error is PlatformException?error.code:error is MayaCatalogException?error.message:error.runtimeType.toString();}
      }
      debugPrint('MAYA_PROVIDER_AUDIT ${jsonEncode(result)}');
    }
  },timeout:const Timeout(Duration(minutes:5)));
  testWidgets('report public 7reels catalog batches through source page nine',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Checking live catalog batches'))));
    final provider=MayaCatalogProviders.forUri(Uri.parse('https://7reels.cc/'))!;
    for(final kind in [MayaCatalogKind.movies,MayaCatalogKind.series]){
      final result=<String,dynamic>{'kind':kind.name,'status':'unavailable'};
      final paging=MayaRenderedCatalog(),ids=<String>{};var pages=0;String? sourcePage;
      Future<String> read(Uri uri,int offset){sourcePage=uri.queryParameters['page'];return MayaCatalogBrowser.catalog(uri,offset);}
      try{
        final first=provider.pageUri(kind,'',1);
        for(var index=1;index<=6;index++){
          final page=await waitWithLiveFrames(tester,paging.read(first:first,page:index,kind:kind,read:read),timeout:const Duration(seconds:25));
          pages++;ids.addAll(page.items.map((e)=>e.uri.toString()));if(page.nextPage==null)break;
        }
        result.addAll({'status':ids.isEmpty?'empty':'catalog_batches_read','titlesRead':ids.length,'appPages':pages,'lastSourcePage':sourcePage});
      }catch(error){result.addAll({'titlesRead':ids.length,'appPages':pages,'reason':error is MayaCatalogException?error.message:error.runtimeType.toString()});}
      debugPrint('MAYA_CATALOG_AUDIT ${jsonEncode(result)}');
    }
  },timeout:const Timeout(Duration(minutes:6)));

}
