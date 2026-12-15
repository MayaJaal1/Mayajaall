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
  static Future<List<MayaNativeAudioTrack>> audio(int? textureId, {bool quick = false}) async {
    if (textureId == null) return const [];
    // Adaptive streams can expose more audio renditions after the first player-ready
    // event, even when two tracks have already appeared. Sample the full short
    // discovery window and retain the largest genuine native track list.
    var best = <MayaNativeAudioTrack>[];
    for (var attempt = 0; attempt < (quick ? 1 : 6); attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 450));
      }
      try {
        final result = await channel.invokeMethod<List>(
          'mayaGetAudioTracks', {'textureId': textureId},
        ).timeout(const Duration(seconds: 3));
        final seen = <String>{};
        final tracks = (result ?? const [])
            .map(MayaNativeAudioTrack.fromMap)
            .whereType<MayaNativeAudioTrack>()
            .where((track) => seen.add(track.key))
            .toList();
        if (tracks.length >= best.length) best = tracks;
      } catch (_) {
        // Preserve a previously discovered track list if a later query fails.
      }
    }
    return best;
  }
  // A video-ready event alone is not enough. Wait for adaptive tracks and
  // require a decoder acknowledgement before accepting a silent-looking mirror.
  static Future<bool> ensureSelected(int? textureId, String preferred,
      {required bool Function() alive}) async {
    if (textureId == null || !alive()) return false;
    var tracks = await audio(textureId, quick: true);
    if (!alive()) return false;
    if (!tracks.any((t) => t.selected)) tracks = await audio(textureId);
    if (!alive()) return false;
    if (tracks.any((t) => t.selected)) return true;
    final wanted = preferred.isEmpty ? 'hi' : preferred.toLowerCase();
    bool matches(MayaNativeAudioTrack t) {
      final code = t.language.toLowerCase().split(RegExp('[-_]')).first;
      return code == wanted || (wanted == 'hi' &&
          (code == 'hin' || const {'hindi','हिंदी','हिन्दी'}.contains(t.label.toLowerCase())));
    }
    for (final track in [...tracks.where(matches), ...tracks.where((t)=>!matches(t))]) {
      if (!alive()) return false;
      if (await selectVerified(textureId, track)) return true;
    }
    return false;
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
  static Future<bool> selectVerified(int? textureId, MayaNativeAudioTrack track) async {
    if (textureId == null || !await select(textureId, track)) return false;
    bool matches(MayaNativeAudioTrack candidate) => candidate.key == track.key &&
        candidate.language == track.language && candidate.label == track.label;
    if (await confirm(textureId, matches)) return true;
    final current = await audio(textureId, quick:true);
    if (!current.any(matches) || !await select(textureId,track)) return false;
    return confirm(textureId,matches);
  }

  static Future<bool> confirm(int textureId, bool Function(MayaNativeAudioTrack) matches) async {
    for (var i = 0; i < 30; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 150));
      final tracks = await audio(textureId, quick: true);
      if (tracks.any((t) => t.selected && matches(t))) return true;
      if (tracks.isEmpty && i >= 2) return false;
    }
    return false;
  }
}
