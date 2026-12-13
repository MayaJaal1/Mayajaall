import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Recent decoder starts, counted by website rather than media CDN.
class MayaPlaybackSources {
  static final _updates = StreamController<void>.broadcast();
  static Map<String, int> _device = {};
  static Map<String, int> _network = {};
  static final _readyTitles = <String, int>{};
  static String? _proofOwner;
  static int _proofGeneration = 0;
  static Future<void> _proofLoad = Future.value();
  static Future<void> _proofWrite = Future.value();
  static const _proofLifetime = Duration(hours: 24);

  static String _proofKey(String uid) => 'maya_playable_titles_v1_$uid';
  static int get verificationGeneration => _proofGeneration;

  static void setVerificationOwner(String? uid) {
    if (uid == _proofOwner) return;
    _proofOwner = uid;
    _proofGeneration++;
    _readyTitles.clear();
    _updates.add(null);
    _proofLoad = uid == null ? Future.value() : _restoreProofs(uid, _proofGeneration);
  }

  static Future<void> _restoreProofs(String uid, int generation) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = jsonDecode(prefs.getString(_proofKey(uid)) ?? '{}');
      if (_proofGeneration != generation || data is! Map) return;
      for (final entry in data.entries.take(256)) {
        final key = entry.key;
        final at = entry.value;
        if (key is String && at is int && _fresh(at)) {
          _readyTitles.putIfAbsent(key, () => at);
        }
      }
      _updates.add(null);
    } on Exception {}
  }

  static bool _fresh(int at) {
    final age = DateTime.now().millisecondsSinceEpoch - at;
    return age >= 0 && age < _proofLifetime.inMilliseconds;
  }

  static bool isPlayable(String key) {
    final at = _readyTitles[key];
    return at != null && _fresh(at);
  }

  static void markPlayable(String key) {
    final uid = _proofOwner;
    if (uid == null) return;
    final wasReady = isPlayable(key);
    _readyTitles.remove(key);
    _readyTitles[key] = DateTime.now().millisecondsSinceEpoch;
    if (!wasReady) _updates.add(null);
    _saveProofs(uid);
  }

  static void markUnavailable(String key) {
    final uid = _proofOwner;
    if (uid == null || _readyTitles.remove(key) == null) return;
    _updates.add(null);
    _saveProofs(uid);
  }

  static void _saveProofs(String uid) {
    final loaded = _proofLoad;
    final generation = _proofGeneration;
    _proofWrite = _proofWrite.then((_) async {
      try {
        await loaded;
        final prefs = await SharedPreferences.getInstance();
        if (_proofGeneration != generation) return;
        _readyTitles.removeWhere((_, at) => !_fresh(at));
        while (_readyTitles.length > 256) {
          _readyTitles.remove(_readyTitles.keys.first);
        }
        await prefs.setString(_proofKey(uid), jsonEncode(_readyTitles));
      } on Exception {}
    });
  }

  static Stream<void> get changes => _updates.stream;
  static bool get hasNetworkTotals => _network.values.any((n) => n > 0);
  static bool hasRecentStarts(String host) => (_network[host] ?? 0) > 0 || (_device[host] ?? 0) > 0;
  static Map<String, int> get totals =>
      Map.unmodifiable(hasNetworkTotals ? _network : _device);

  static void replaceTotals(Map<String, int> totals) {
    if (_sameCounts(_network, totals)) return;
    _network = Map.of(totals);
    _updates.add(null);
  }

  static void replaceDeviceTotals(Map<String, int> totals) {
    if (_sameCounts(_device, totals)) return;
    _device = Map.of(totals);
    _updates.add(null);
  }

  static bool _sameCounts(Map<String, int> a, Map<String, int> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  static Map<String, int> _countsFor(Iterable<String> hosts) =>
      hosts.any((host) => (_network[host] ?? 0) > 0) ? _network : _device;

  static List<String> preferred(Iterable<String> hosts) {
    final order = hosts.toSet().toList();
    final counts = _countsFor(order);
    final original = {for (var i = 0; i < order.length; i++) order[i]: i};
    int priority(String host) {
      final normalized = host.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (normalized.contains('cineverse')) return 0;
      if (normalized.contains('vidrift') || normalized.contains('vdrift')) return 1;
      return 2;
    }
    order.sort((a, b) {
      final byPriority = priority(a).compareTo(priority(b));
      if (byPriority != 0) return byPriority;
      final byStarts = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      return byStarts == 0 ? original[a]!.compareTo(original[b]!) : byStarts;
    });
    return order;
  }

  static String? primary(Iterable<String> hosts) {
    final order = preferred(hosts);
    if (order.isEmpty) return null;
    final counts = _countsFor(order);
    // Preference alone is not evidence that a server has ever played.
    // Choose the first preferred host with a confirmed successful start.
    for (final host in order) {
      if ((counts[host] ?? 0) > 0) return host;
    }
    return null;
  }
}
