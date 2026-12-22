import 'dart:async';
import 'package:mayajaal/maya_catalog_player_script.dart' show qaSource;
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
  const multimovies = false;
  final cases = {
    'GhostFlix Ray Gunn':'https://ghostflix.uk/watch/movie/940009',
    'GhostFlix 3 Idiots':'https://ghostflix.uk/watch/movie/20453',
    'GhostFlix Dangal':'https://ghostflix.uk/watch/movie/360814',
    'GhostFlix Drishyam':'https://ghostflix.uk/watch/movie/352173',
  };
  for (final server in ['CineSrc','Vidrift']) for (final entry in cases.entries) {
    testWidgets(
      '$server playback and audio for ${entry.key}',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: Text('Checking video source')),
          ),
        );
        qaSource=server;
        final source = Uri.parse(entry.value);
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
          'name': entry.key, 'server':server,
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
          await controller.setVolume(1);
          await controller.play();
          for (var i = 0; i < 32; i++) {
            await tester.pump(const Duration(milliseconds: 250));
            if ((controller.videoPlayerController?.value.position ??
                    Duration.zero) >
                const Duration(milliseconds: 500))
              break;
          }
          final video = controller.videoPlayerController?.value;
          final tracks = await MayaNativeMediaTracks.audio(
            controller.videoPlayerController?.textureId,
          );
          final playing =
              video != null &&
              !video.hasError &&
              video.position > const Duration(milliseconds: 500) &&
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
            'selectedLanguages': tracks.where((t)=>t.selected).map((t)=>t.language).toList(),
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
        {
          expect(
            result['status'],
            'playing_with_audio_track',
            reason: (result['reason'] ?? result['status']).toString(),
          );
        }
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }
}
