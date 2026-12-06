import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android PiP eligibility can be armed during local video and reset', (tester) async {
    const bridge = MethodChannel('mayajaal/pip');
    final data = await rootBundle.load('integration_test/assets/dual_audio.mp4');
    final file = File('${(await getTemporaryDirectory()).path}/maya-pip-fixture.mp4');
    await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final player = VideoPlayerController.file(file,
      videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true));
    addTearDown(() async {
      await bridge.invokeMethod<bool>('configure', {'enabled': false, 'ratio': 16 / 9});
      await player.dispose();
      if (await file.exists()) await file.delete();
    });
    await player.initialize();
    await player.setLooping(true);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player)),
    ))));
    await player.play();
    final armed = await bridge.invokeMethod<bool>('configure', {
      'enabled': true, 'ratio': player.value.aspectRatio,
    });
    // Some Android images lack the platform feature; never fake availability.
    expect(armed, isNotNull);
    expect(await bridge.invokeMethod<bool>('active'), isFalse);
    for (var i = 0; i < 30 && player.value.position <= const Duration(milliseconds: 200); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(player.value.hasError, isFalse);
    expect(player.value.position, greaterThan(Duration.zero));
    await player.pause();
    expect(await bridge.invokeMethod<bool>('configure', {'enabled': false, 'ratio': 16 / 9}), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
