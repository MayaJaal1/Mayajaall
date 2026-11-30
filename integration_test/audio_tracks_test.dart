import 'dart:io';
import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_media_tracks.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android discovers and switches real embedded English and Hindi audio', (tester) async {
    final bytes = await rootBundle.load('integration_test/assets/dual_audio.mp4');
    final file = File('${(await getTemporaryDirectory()).path}/maya-dual-audio.mp4');
    await file.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
    final controller = BetterPlayerController(const BetterPlayerConfiguration(
      autoPlay: true, looping: true, autoDispose: false,
      controlsConfiguration: BetterPlayerControlsConfiguration(showControls: false),
    ));
    addTearDown(() async { controller.dispose(forceDispose: true); await file.delete(); });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BetterPlayer(controller: controller))));
    await controller.setupDataSource(BetterPlayerDataSource(BetterPlayerDataSourceType.file, file.path));
    List<MayaNativeAudioTrack> tracks = [];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      tracks = await MayaNativeMediaTracks.audio(controller.videoPlayerController?.textureId);
      if (tracks.length >= 2 && tracks.any((t) => t.selected)) break;
    }
    expect(tracks.map((t) => MayaContentLanguage.code(t.language)), containsAll(['en', 'hi']));
    final hindi = tracks.firstWhere((t) => MayaContentLanguage.code(t.language) == 'hi');
    expect(await MayaNativeMediaTracks.select(controller.videoPlayerController?.textureId, hindi), isTrue);
    var switched = false;
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      final current = await MayaNativeMediaTracks.audio(controller.videoPlayerController?.textureId);
      switched = current.any((t) => t.key == hindi.key && t.selected);
      if (switched) break;
    }
    expect(switched, isTrue, reason: 'The Android decoder must actually select the Hindi format.');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
