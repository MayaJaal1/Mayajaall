import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mayajaal/maya_catalog_browser.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_session.dart';
import 'package:mayajaal/maya_media_tracks.dart';
import 'live_wait.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const cases = {
    'maharaja-55664': ['hi','ta'],
    'colombiana': ['hi','en'],
    'the-paradise-176946': ['hi','te'],
  };
  for (final movie in cases.entries) {
  testWidgets('${movie.key} exposes and plays ${movie.value} in BetterPlayer', (tester) async {
    MayaCatalogRepository.renderDocument = MayaCatalogBrowser.load;
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Audio check'))));
    final source = Uri.parse('https://m1.multimovies.living/movie/${movie.key}');
    final session = MayaCinemaSession.prepare(source, exclusive: true, audioLanguage:'hi',
        repository: MayaCatalogRepository(includeAdditionalSources: false));
    addTearDown(session.dispose);
    final released = <BetterPlayerController>{};
    Future<BetterPlayerController> prepare(MayaCinemaSession s) async {
      final c = await waitWithLiveFrames(tester, s.takeController(), timeout: const Duration(seconds:100));
      if (c == null) throw StateError('No native player');
      addTearDown(() { if (released.add(c)) c.dispose(forceDispose:true); });
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: BetterPlayer(controller:c))));
      return c;
    }
    Future<void> checkPlay(BetterPlayerController c) async {
      final before = c.videoPlayerController!.value.position;
      await c.play();
      for(var i=0;i<36;i++) {
        await tester.pump(const Duration(milliseconds:250));
        if(c.videoPlayerController!.value.position > before + const Duration(milliseconds:500)) break;
      }
      expect(c.videoPlayerController!.value.position, greaterThan(before + const Duration(milliseconds:500)));
      await c.pause();
    }
    final c = await prepare(session);
    final id = c.videoPlayerController?.textureId;
    final tracks = await MayaNativeMediaTracks.audio(id);
    String code(MayaNativeAudioTrack t) => MayaContentLanguage.code(t.language).isEmpty ?
      MayaContentLanguage.code(t.label) : MayaContentLanguage.code(t.language);
    debugPrint('AUDIO_CHECK site=${session.audioLabels} selected=${session.activeAudio} native=${tracks.map(code).toList()} count=${tracks.length}');
    final labels = session.audioLabels.map(MayaContentLanguage.code);
    expect({...labels,...tracks.map(code)}, containsAll(movie.value));
    for (final lang in movie.value) {
      final matching=tracks.where((t)=>code(t)==lang);
      if (matching.isNotEmpty && await MayaNativeMediaTracks.selectVerified(id,matching.first)) {
        await checkPlay(c);
      } else if (matching.isEmpty && MayaContentLanguage.code(session.activeAudio)==lang) {
        expect(tracks,isNotEmpty);
        await checkPlay(c);
      } else {
        final labelsForLanguage = session.audioLabels.where((s)=>MayaContentLanguage.code(s)==lang);
        final site = labelsForLanguage.length == 1 && labelsForLanguage.single != session.activeAudio;
        final next = site ? session.withAudio(labelsForLanguage.single,lang) : session.nextServer(lang);
        if (next == null) throw StateError('Missing requested language');
        addTearDown(next.dispose);
        final alternate=await prepare(next);
        if (site) {
          expect(next.activeAudio,labelsForLanguage.single);
          expect(next.resolved?.url,isNot(session.resolved?.url));
        }
        final changed = await MayaNativeMediaTracks.audio(alternate.videoPlayerController?.textureId);
        expect(changed.any((t)=>t.selected && (code(t)==lang || (site && changed.length==1 && code(t).isEmpty))),isTrue);
        await checkPlay(alternate);
        await tester.pumpWidget(const SizedBox.shrink());
        if (released.add(alternate)) alternate.dispose(forceDispose:true);
      }
      debugPrint('AUDIO_CHECK ${movie.key} confirmed $lang');
    }
      if (movie.key == 'colombiana') {
        expect(c.isPlaying(),isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        if (released.add(c)) c.dispose(forceDispose:true);
        final alternate = session.nextServer('hi');
        if (alternate == null) throw StateError('No alternate server');
        addTearDown(alternate.dispose);
        final next = await waitWithLiveFrames(tester,alternate.takeController(),timeout:const Duration(seconds:85));
        if (next == null) throw StateError('Backup did not initialize');
        addTearDown(()=>next.dispose(forceDispose:true));
        expect(alternate.selectedServerName,isNot(session.selectedServerName));
        expect(next,isNot(same(c)));

        await tester.pumpWidget(MaterialApp(home: Scaffold(body: BetterPlayer(controller:next))));
        const resume = Duration(minutes:11,seconds:23);
        await next.seekTo(resume);
        await next.play();
        for(var i=0;i<60 && next.videoPlayerController!.value.position <= resume;i++) {
          await tester.pump(const Duration(milliseconds:250));
        }
        expect(next.videoPlayerController!.value.position,greaterThan(resume));
        expect((await MayaNativeMediaTracks.audio(next.videoPlayerController?.textureId)).any((t)=>t.selected),isTrue);
        await next.pause();
        debugPrint('AUDIO_CHECK recovered ${session.selectedServerName} to ${alternate.selectedServerName} at ${next.videoPlayerController!.value.position}');
      }
  },timeout:const Timeout(Duration(minutes:4)));
  }
  for (final korea in [false,true]) {
    testWidgets('Money Heist ${korea ? "Korea" : "original"} S1E1 starts with audio', (tester) async {
      MayaCatalogRepository.renderDocument = MayaCatalogBrowser.load;
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Episode check'))));
      final repo = MayaCatalogRepository(includeAdditionalSources:false);
      final results = await waitWithLiveFrames(tester,
          repo.page(kind:MayaCatalogKind.series, query:'Money Heist'), timeout:const Duration(seconds:40));
      final title = results.items.firstWhere((item) {
        final name = item.title.toLowerCase().trim();
        return korea ? name.contains('money heist') && name.contains('korea') : name == 'money heist';
      });
      final info = await waitWithLiveFrames(tester,repo.detail(title.uri),timeout:const Duration(seconds:40));
      final episode = info.episodes.firstWhere((e)=>e.season==1 && e.number==1);
      final session = MayaCinemaSession.prepare(episode.uri,repository:repo,exclusive:true,audioLanguage:'hi');
      addTearDown(session.dispose);
      final c = await waitWithLiveFrames(tester,session.takeController(),timeout:const Duration(seconds:120));
      if (c == null) throw StateError('No native player');
      final released = <BetterPlayerController>{};
      addTearDown(() { if (released.add(c)) c.dispose(forceDispose:true); });
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: BetterPlayer(controller:c))));
      await c.play();
      final tracks = await MayaNativeMediaTracks.audio(c.videoPlayerController?.textureId);
      final available = tracks.map((t)=>MayaContentLanguage.code(t.language)).toSet();
      expect(available,containsAll(korea ? ['hi','en','ko'] : ['hi','en']));
      expect(tracks.any((track)=>track.selected && MayaContentLanguage.code(track.language)=='hi'),isTrue);
      for(var i=0;i<48 && c.videoPlayerController!.value.position.inMilliseconds<1000;i++) {
        await tester.pump(const Duration(milliseconds:250));
      }
      expect(c.videoPlayerController!.value.position.inMilliseconds,greaterThanOrEqualTo(1000));
      await c.pause();
      if (!korea) {
        expect(c.isPlaying(),isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        if (released.add(c)) c.dispose(forceDispose:true);
        final alternate = session.nextServer('hi');
        if (alternate == null) throw StateError('No alternate server');
        addTearDown(alternate.dispose);
        final next = await waitWithLiveFrames(tester,alternate.takeController(),timeout:const Duration(seconds:85));
        if (next == null) throw StateError('Backup did not initialize');
        addTearDown(()=>next.dispose(forceDispose:true));
        expect(alternate.selectedServerName,isNotEmpty);
        expect(next,isNot(same(c)));

        await tester.pumpWidget(MaterialApp(home: Scaffold(body: BetterPlayer(controller:next))));
        const resume = Duration(minutes:11,seconds:23);
        await next.seekTo(resume);
        await next.play();
        for(var i=0;i<60 && next.videoPlayerController!.value.position <= resume;i++) {
          await tester.pump(const Duration(milliseconds:250));
        }
        expect(next.videoPlayerController!.value.position,greaterThan(resume));
        expect((await MayaNativeMediaTracks.audio(next.videoPlayerController?.textureId)).any((t)=>t.selected),isTrue);
        await next.pause();
        debugPrint('AUDIO_CHECK recovered ${session.selectedServerName} to ${alternate.selectedServerName} at ${next.videoPlayerController!.value.position}');
      }
      debugPrint('AUDIO_CHECK ${title.title} S1E1 playing site=${session.audioLabels} native=${tracks.map((t)=>t.language).toList()}');
    },timeout:const Timeout(Duration(minutes:4)));
  }
}
