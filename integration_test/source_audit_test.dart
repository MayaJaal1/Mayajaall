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
  const multimovies = bool.fromEnvironment('MAYA_MULTIMOVIES_AUDIT');
  const extended = bool.fromEnvironment('MAYA_EXTENDED_SITE_AUDIT');
  final cases =
      multimovies
          ? <String, String>{
            'MultiMovies Kauriburi':
                'https://m1.multimovies.bar/series/kauriburi-the-cursed-temple',
            'MultiMovies Dhai Chaal':
                'https://m1.multimovies.bar/series/dhai-chaal',
            'MultiMovies Watchmen':
                'https://m1.multimovies.bar/series/watchmen-105479',
            'MultiMovies Poison':
                'https://m1.multimovies.bar/series/poison-176378',
            'MultiMovies Indian Game Show':
                'https://m1.multimovies.bar/series/indian-game-show-172976',
          }
          : <String, String>{
            if (extended)
              'MultiMovies Dhai Chaal':
                  'https://m1.multimovies.bar/series/dhai-chaal',
            '7reels Odyssey': 'https://7reels.cc/movie/1368337/watch',
            'Nightflix Iron Man': 'https://nightflix.st/watch/movie/1726',
            'Cinegram Odyssey': 'https://cinegram.tv/movie/202607-the-odyssey',
            'CinemaLux Law Cafe':
                'https://cinemalux.motorcycles/series/the-law-cafe-2022/',
            '9xflix Bigg Boss S20E02':
                'https://9xflix.review/m/bigg-boss-2026-s20/?season=20&episode=2',
            'CinemaLux Bigg Boss S20E02':
                'https://cinemalux.motorcycles/series/bigg-boss-s20-episode-65-added-full-download-now-01/?season=20&episode=2',
            'LuxeDrive supplied file':
                'https://beta3.luxedrive.dad/file/ab45ab7db7169669',
            if (extended) 'Net11 catalog': 'https://net11.cc/home',
          };
  for (final entry in cases.entries) {
    testWidgets(
      'report playback and audio for ${entry.key}',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: Text('Checking video source')),
          ),
        );
        var source = Uri.parse(entry.value);
        MayaCatalogRepository? discoveredRepository;
        if (source.host == 'net11.cc') {
          final repository = MayaCatalogRepository(persist: false);
          try {
            final page = await waitWithLiveFrames(
              tester,
              repository.watchPage().last,
              timeout: const Duration(seconds: 25),
            );
            final candidate =
                page.items
                    .where(
                      (item) =>
                          item.uri.host == source.host &&
                          MayaCatalogSource.isWatchUri(item.uri),
                    )
                    .firstOrNull;
            if (candidate != null) {
              source = candidate.uri;
              discoveredRepository = repository;
            }
          } catch (_) {}
          if (discoveredRepository == null) {
            debugPrint(
              'MAYA_SOURCE_AUDIT ${jsonEncode({'name': entry.key, 'source': source.toString(), 'status': 'unavailable', 'reason': 'The catalog returned no supported playable title URL.'})}',
            );
            return;
          }
        }
        final session = MayaCinemaSession.prepare(
          source,
          force: true,
          repository:
              multimovies
                  ? MayaCatalogRepository(includeAdditionalSources: false)
                  : discoveredRepository,
        );
        final started = DateTime.now();
        void stage() => debugPrint(
          'MAYA_SOURCE_STAGE ${entry.key}: ${session.status.value}; lifecycle=${WidgetsBinding.instance.lifecycleState}',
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
        if (multimovies) {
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
  if (!multimovies) {
    test('report the recorded Ghostflix restriction', () {
      debugPrint(
        'MAYA_SOURCE_AUDIT ${jsonEncode({'name': 'Ghostflix', 'source': 'https://ghostflix.st/platforms/8/movie', 'status': 'blocked_not_retried', 'reason': 'The requested page explicitly denied access in the browser.'})}',
      );
    });
  }
}
