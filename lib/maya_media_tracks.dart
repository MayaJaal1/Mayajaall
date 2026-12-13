import 'package:flutter/services.dart';

class MayaNativeAudioTrack {
  final int renderer, group, track;
  final String label, language;
  final bool selected;
  const MayaNativeAudioTrack({required this.renderer, required this.group, required this.track,
    required this.label, required this.language, this.selected = false});
  String get key => '$renderer:$group:$track';
  static MayaNativeAudioTrack? fromMap(dynamic value) {
    if (value is! Map) return null;
    final renderer = value['renderer'], group = value['group'], track = value['track'];
    if (renderer is! int || group is! int || track is! int || renderer < 0 || group < 0 || track < 0) return null;
    String clean(Object? raw) { final text = '${raw ?? ''}'.replaceAll(RegExp(r'[\x00-\x1f]'), '').trim(); return text.length > 160 ? text.substring(0, 160) : text; }
    return MayaNativeAudioTrack(renderer: renderer, group: group, track: track,
      label: clean(value['label']), language: clean(value['language']), selected: value['selected'] == true);
  }
}
class MayaNativeMediaTracks {
  static const channel = MethodChannel('better_player_channel');
  static Future<List<MayaNativeAudioTrack>> audio(int? textureId) async {
    if (textureId == null) return const [];
    try {
      final result = await channel.invokeMethod<List>('mayaGetAudioTracks', {'textureId': textureId}).timeout(const Duration(seconds: 3));
      return (result ?? const []).map(MayaNativeAudioTrack.fromMap).whereType<MayaNativeAudioTrack>().toList();
    } catch (_) { return const []; }
  }
  static Future<bool> select(int? textureId, MayaNativeAudioTrack track) async {
    if (textureId == null) return false;
    try {
      return await channel.invokeMethod<bool>('mayaSelectAudioTrack', {'textureId': textureId,
        'renderer': track.renderer, 'group': track.group, 'track': track.track}).timeout(const Duration(seconds: 3)) == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } on Exception {
      return false;
    }
  }
}
