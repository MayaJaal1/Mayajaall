import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';

class MayaPlaybackEvidence {
  const MayaPlaybackEvidence(this.playable, this.at, {this.prepared = false});
  final bool playable;
  final bool prepared;
  final DateTime at;
  int rank(DateTime now) {
    final age = now.difference(at);
    if (age.isNegative ||
        age >
            (playable
                ? (prepared
                    ? const Duration(minutes: 30)
                    : const Duration(days: 2))
                : const Duration(minutes: 10)))
      return 0;
    return playable ? (prepared ? 1 : 2) : -1;
  }
}

/// Observed playback evidence, not a promise based on a catalog poster.
/// Failures expire quickly so temporary upstream problems do not hide a title.
class MayaPlaybackHealth {
  static const _key = 'maya_playback_health_v1';
  static final changes = ValueNotifier<int>(0);
  static final _rows = <String, MayaPlaybackEvidence>{};
  static Future<void>? _loading;
  static bool _loaded = false;
  static Future<void> _writes = Future<void>.value();
  static Future<void> load() {
    if (_loaded) return Future<void>.value();
    return _loading ??= () async {
      try {
        final raw = jsonDecode(
          (await SharedPreferences.getInstance()).getString(_key) ?? '{}',
        );
        if (raw is Map)
          for (final e in raw.entries) {
            final v = e.value;
            if (v is Map && v['ok'] is bool && v['at'] is int) {
              _rows['${e.key}'] = MayaPlaybackEvidence(
                v['ok'] as bool,
                DateTime.fromMillisecondsSinceEpoch(v['at'] as int),
                prepared: v['prepared'] == true,
              );
            }
          }
      } catch (_) {
      } finally {
        _loaded = true;
      }
    }();
  }

  static int rank(Uri uri) => _rows[uri.toString()]?.rank(DateTime.now()) ?? 0;
  static Future<void> record(
    Uri uri,
    bool playable, {
    bool prepared = false,
  }) async {
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.hasFragment)
      return;
    await load();
    if (prepared && rank(uri) == 2) return;
    _rows.remove(uri.toString());
    _rows[uri.toString()] = MayaPlaybackEvidence(
      playable,
      DateTime.now(),
      prepared: prepared,
    );
    changes.value++;
    while (_rows.length > 2000) _rows.remove(_rows.keys.first);
    final text = jsonEncode(
      _rows.map(
        (k, v) => MapEntry(k, {
          'ok': v.playable,
          'at': v.at.millisecondsSinceEpoch,
          'prepared': v.prepared,
        }),
      ),
    );
    _writes = _writes.catchError((Object _) {}).then((_) async {
      await (await SharedPreferences.getInstance()).setString(_key, text);
    });
    await _writes;
  }
}
