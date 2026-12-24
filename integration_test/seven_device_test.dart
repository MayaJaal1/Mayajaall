import 'dart:async';
import 'live_wait.dart';
import 'dart:convert';
import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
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
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final previous = MayaCatalogRepository.renderDocument;
    final previousDiagnostics = MayaCatalogRepository.diagnostics;
    MayaCatalogRepository.diagnostics =
        (host, stage) => debugPrint('MAYA_SOURCE_STAGE $host $stage');
    addTearDown(() => MayaCatalogRepository.diagnostics = previousDiagnostics);
    MayaCatalogRepository.renderDocument = MayaCatalogBrowser.load;
    addTearDown(() => MayaCatalogRepository.renderDocument = previous);
  });
  const multimovies = true;
  testWidgets('check published platform names',(tester)async{
    final series=const ['netflix','sony'].contains(const String.fromEnvironment('CASE'));
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Reading public platforms'))));
    final names=await waitWithLiveFrames(tester,MayaCatalogBrowser.sevenPlatforms(series:series),timeout:const Duration(seconds:25));
    debugPrint('7REELS platforms ${names.length} ${names.take(12).join(", ")}');
    expect(names,isNotEmpty);
  });
  const cases = {
    '7Reels prime': 'Amazon Prime Video',
    '7Reels hotstar': 'JioHotstar',
    '7Reels sony': 'Sony Liv',
    '7Reels zee': 'Zee5',
    '7Reels netflix': 'Netflix',
  };
  for (final entry in cases.entries) {
    if(entry.key != '7Reels ${const String.fromEnvironment("CASE")}')continue;
    testWidgets(
      'report playback and audio for ${entry.key}',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: Text('Checking video source')),
          ),
        );
        final series=entry.key.endsWith('netflix')||entry.key.endsWith('sony');
        final id=await waitWithLiveFrames(tester,MayaCatalogBrowser.sevenFilter(entry.value,series:series),timeout:const Duration(seconds:25));
        debugPrint('7REELS ${entry.value} provider=$id');
        var source = Uri.https('7reels.cc',series?'/series':'/movies',{'genre':'0','sort':'popular','country':'ALL','lang':'ALL','provider':id,'page':'1'});
        if(source.path=='/series'||source.path=='/movies'){
          final doc=await waitWithLiveFrames(tester,MayaCatalogBrowser.load(source),timeout:const Duration(seconds:25));
          final items=MayaCatalogProviders.parsePage(doc,source,kind:source.path=="/movies"?MayaCatalogKind.movies:MayaCatalogKind.series).items;
          debugPrint('7REELS ${entry.key} COUNT ${items.length}');
          source=items.first.uri;
          debugPrint('7REELS route ${source.path}');
          if(source.path.startsWith('/tv/'))source=source.replace(queryParameters:{'s':'1','e':'1'});
        }
        final session = MayaCinemaSession.prepare(
          source,
          force: true,
          repository:
              multimovies
                  ? MayaCatalogRepository(includeAdditionalSources: false)
                  : null,
        );
        final started = DateTime.now();
        void stage() => debugPrint(
          'MAYA_SOURCE_STAGE ${entry.key}: ${session.status.value}; '
          'elapsedMs=${DateTime.now().difference(started).inMilliseconds}; '
          'lifecycle=${WidgetsBinding.instance.lifecycleState}',
        );
        session.status.addListener(stage);
        stage();
        BetterPlayerController? controller;
        final result = <String, dynamic>{
          'name': entry.key,
          'source': entry.value,
          'status': 'unavailable',
        };
        try {
          await waitWithLiveFrames(
            tester,
            session.media,
            timeout: const Duration(seconds: 85),
          );
          result['readyMs'] = DateTime.now().difference(started).inMilliseconds;
          controller = await waitWithLiveFrames(
            tester,
            session.takeController(),
            timeout: const Duration(seconds: 10),
          );
          if (controller == null)
            throw const MayaCinemaSourceException(
              'The source did not prepare a native player.',
            );
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(body: BetterPlayer(controller: controller)),
            ),
          );
          await controller.setVolume(0);
          await controller.play();
          for (var i = 0; i < 80; i++) {
            await tester.pump(const Duration(milliseconds: 250));
            if ((controller.videoPlayerController?.value.position ??
                    Duration.zero) >
                const Duration(seconds: 10))
              break;
          }
          final video = controller.videoPlayerController?.value;
          final tracks = await MayaNativeMediaTracks.audio(
            controller.videoPlayerController?.textureId,
          );
          final playing =
              video != null &&
              !video.hasError &&
              video.position > const Duration(seconds: 10) &&
              (video.size?.width ?? 0) > 0;
          result.addAll({
            'status':
                playing
                    ? (tracks.isNotEmpty
                        ? 'playing_with_audio_track'
                        : 'video_only')
                    : 'unavailable',
            'resolvedProvider': session.detail?.title.uri.host ?? source.host,
            'positionMs': video?.position.inMilliseconds ?? 0,
            'durationMs': video?.duration?.inMilliseconds ?? 0,
            'width': video?.size?.width ?? 0,
            'height': video?.size?.height ?? 0,
            'volume': video?.volume ?? 0,
            'audioTracks': tracks.length,
            'siteAudio': session.audioLabels,
            'siteActive': session.activeAudio,
            'nativeLanguages': tracks.map((t) => t.language).toList(),
            'selectedAudioTracks': tracks.where((t) => t.selected).length,
          });
          await controller.pause();
        } catch (error) {
          result['lastStage'] = session.status.value;
          result['elapsedMs'] =
              DateTime.now().difference(started).inMilliseconds;
          result['reason'] =
              error is MayaCinemaSourceException
                  ? error.message
                  : error is MayaCatalogException
                  ? error.message
                  : error is TimeoutException
                  ? 'Source preparation exceeded the audit limit.'
                  : error.runtimeType.toString();
        } finally {
          session.status.removeListener(stage);
          controller?.dispose(forceDispose: true);
          session.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
        }
        debugPrint('MAYA_SOURCE_AUDIT ${jsonEncode(result)}');
        expect(result['resolvedProvider'],'7reels.cc');
        expect(result['selectedAudioTracks'],greaterThan(0));
        if (multimovies) {
          expect(
            result['status'],
            'playing_with_audio_track',
            reason: (result['reason'] ?? result['status']).toString(),
          );
        }
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
