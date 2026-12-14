import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:mayajaal/maya_media_tracks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('better_player_channel');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('native audio bridge returns every available language track', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'mayaGetAudioTracks');
      expect(call.arguments, {'textureId': 42});
      return [
        {'renderer': 1, 'group': 0, 'track': 0, 'label': 'Hindi', 'language': 'hi', 'selected': true},
        {'renderer': 1, 'group': 0, 'track': 1, 'label': 'English', 'language': 'en'},
        {'renderer': 1, 'group': 0, 'track': 2, 'label': 'Tamil', 'language': 'ta'},
      ];
    });
    final tracks = await MayaNativeMediaTracks.audio(42);
    expect(tracks.map((track) => track.language).toList(), ['hi', 'en', 'ta']);
    expect(tracks.map((track) => track.key).toSet().length, 3);
    expect(tracks.first.selected, isTrue);
  });

  test('native bridge preserves every track with no three-language limit', () async {
    final languages = ['hi', 'en', 'ta', 'te', 'ml', 'bn', 'mr', 'ja'];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'mayaGetAudioTracks');
      return [
        for (var i = 0; i < languages.length; i++)
          {'renderer': 1, 'group': 0, 'track': i, 'label': languages[i], 'language': languages[i]},
        {'renderer': 1, 'group': 0, 'track': 8, 'label': 'Hindi commentary', 'language': 'hi'},
      ];
    });
    final tracks = await MayaNativeMediaTracks.audio(42);
    expect(tracks.length, 9);
    expect(tracks.map((track) => track.key).toSet().length, 9);
    expect(tracks.where((track) => track.language == 'hi').length, 2);
    expect(tracks.last.label, 'Hindi commentary');
  });

  test('late audio tracks survive a shorter final native response', () async {
    var requests = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      requests++;
      return [
        {'renderer': 1, 'group': 0, 'track': 0, 'label': 'Hindi', 'language': 'hi'},
        if (requests > 1)
          {'renderer': 1, 'group': 0, 'track': 1, 'label': 'English', 'language': 'en'},
        if (requests == 5)
          {'renderer': 1, 'group': 0, 'track': 2, 'label': 'Tamil', 'language': 'ta'},
      ];
    });
    final tracks = await MayaNativeMediaTracks.audio(42);
    expect(requests, 6);
    expect(tracks.map((track) => track.language).toList(), ['hi', 'en', 'ta']);
  });

  test('native audio selection sends the selected renderer group and track', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'mayaSelectAudioTrack');
      expect(call.arguments, {'textureId': 42, 'renderer': 1, 'group': 0, 'track': 2});
      return true;
    });
    const tamil = MayaNativeAudioTrack(renderer: 1, group: 0, track: 2, label: 'Tamil', language: 'ta');
    expect(await MayaNativeMediaTracks.select(42, tamil), isTrue);
  });

  test('invalid track entries cannot become fake language choices', () {
    expect(MayaNativeAudioTrack.fromMap({'renderer': -1, 'group': 0, 'track': 0}), isNull);
    expect(MayaNativeAudioTrack.fromMap({'renderer': 1, 'group': 0, 'track': '2'}), isNull);
    expect(MayaNativeAudioTrack.fromMap(null), isNull);
  });
}
