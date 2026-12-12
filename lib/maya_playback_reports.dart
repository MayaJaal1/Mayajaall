part of 'main.dart';

_MayaDeviceSourceHistory? _mayaDeviceSourceHistory;

Set<String> _mayaCountedHosts() => {
  ...MayaCatalogRepository.shared.playbackHosts,
  'terabox.com',
  'openfile.one',
};

void _mayaSetPlaybackAccount(String? uid) {
  final history = uid == null ? null : _MayaDeviceSourceHistory(uid);
  _mayaDeviceSourceHistory = history;
  MayaPlaybackSources.setVerificationOwner(uid);
  MayaPlaybackSources.replaceDeviceTotals(const {});
  if (history != null) unawaited(history.updateTotals());
}

class _MayaDeviceSourceHistory {
  final String uid;
  final _days = <int, Map<String, int>>{};
  late final Future<SharedPreferences?> _prefs = _restore();
  DateTime? checked;
  Future<void>? request;
  Future<void> _write = Future.value();

  _MayaDeviceSourceHistory(this.uid);

  String get _key => 'maya_playback_sources_v1_$uid';
  int get _today =>
      DateTime.now().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  Future<SharedPreferences?> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString(_key) ?? '{}');
      final allowed = _mayaCountedHosts();
      final today = _today;
      if (saved is Map) {
        for (final entry in saved.entries) {
          final day = int.tryParse(entry.key.toString());
          final counts = entry.value;
          if (day == null || day < today - 6 || day > today || counts is! Map)
            continue;
          _days[day] = {
            for (final host in allowed)
              if (counts[host] case final int starts when starts > 0)
                host: starts,
          };
        }
      }
      return prefs;
    } catch (_) {
      return null;
    }
  }

  Future<void> updateTotals([String? host]) async {
    final prefs = await _prefs;
    if (_mayaDeviceSourceHistory != this || !_mayaAuthorized(uid)) return;
    final today = _today;
    _days.removeWhere((day, _) => day < today - 6 || day > today);
    if (host != null) {
      _days
          .putIfAbsent(today, () => {})
          .update(host, (n) => n + 1, ifAbsent: () => 1);
    }
    final totals = <String, int>{};
    for (final rows in _days.values) {
      rows.forEach(
        (host, starts) =>
            totals.update(host, (n) => n + starts, ifAbsent: () => starts),
      );
    }
    MayaPlaybackSources.replaceDeviceTotals(totals);
    if (prefs == null || host == null) return;
    final payload = jsonEncode(
      _days.map((day, rows) => MapEntry('$day', rows)),
    );
    _write = _write.then((_) async {
      try {
        await prefs.setString(_key, payload);
      } catch (_) {}
    });
    await _write;
  }
}

Future<void> _mayaRefreshPlaybackSources(
  String uid, {
  bool force = false,
}) async {
  final history = _mayaDeviceSourceHistory;
  if (!_mayaAuthorized(uid) || history == null || history.uid != uid) return;
  final previous = history.checked;
  if (!force &&
      previous != null &&
      DateTime.now().difference(previous) < const Duration(minutes: 5))
    return;
  final currentRequest = history.request;
  if (currentRequest != null) {
    await currentRequest;
    return;
  }
  final user = FirebaseAuth.instance.currentUser!;
  final endpoint = Uri.parse('$kBackendBaseUrl/api/playback-sources');
  history.checked = DateTime.now();
  unawaited(history.updateTotals());
  final task = () async {
    try {
      final response = await _mayaCatalogRequest(
        user,
        (token) => http
            .get(endpoint, headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 8)),
      );
      if (!_mayaAuthorized(uid) || _mayaDeviceSourceHistory != history) return;
      if (response.statusCode == 404)
        MayaPlaybackSources.replaceTotals(const {});
      if (response.statusCode != 200) return;
      final result = jsonDecode(response.body);
      if (result is! Map || result['sources'] is! List) return;
      final allowed = _mayaCountedHosts();
      final counts = <String, int>{};
      for (final row in (result['sources'] as List).whereType<Map>()) {
        final host = row['host'], starts = row['starts'];
        if (host is String &&
            allowed.contains(host) &&
            starts is int &&
            starts >= 0) {
          counts[host] = starts;
        }
      }
      MayaPlaybackSources.replaceTotals(counts);
    } catch (_) {}
  }();
  history.request = task;
  try {
    await task;
  } finally {
    history.request = null;
  }
}

Future<void> _mayaReportPlaybackStart(String uid, String host) async {
  final history = _mayaDeviceSourceHistory;
  if (!_mayaAuthorized(uid) ||
      history == null ||
      history.uid != uid ||
      !_mayaCountedHosts().contains(host))
    return;
  unawaited(history.updateTotals(host));
  final user = FirebaseAuth.instance.currentUser!;
  final endpoint = Uri.parse('$kBackendBaseUrl/api/playback-sources');
  try {
    final response = await _mayaCatalogRequest(
      user,
      (token) => http
          .post(
            endpoint,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'host': host}),
          )
          .timeout(const Duration(seconds: 8)),
    );
    if (response.statusCode == 204) unawaited(_mayaRefreshPlaybackSources(uid));
  } catch (_) {}
}

Future<void> _showMayaPlaybackSources(BuildContext context) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return;
  final request = _mayaRefreshPlaybackSources(uid, force: true);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder:
        (context) => FutureBuilder<void>(
          future: request,
          builder: (context, snapshot) {
            final counts = MayaPlaybackSources.totals;
            final primary = MayaPlaybackSources.primary(
              MayaCatalogRepository.shared.playbackHosts,
            );
            final ordered = MayaPlaybackSources.preferred(
              counts.keys,
            ).where((host) => counts[host]! > 0);
            return SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                children: [
                  Text(
                    'Playback sources',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    MayaPlaybackSources.hasNetworkTotals
                        ? 'Playback starts · last 7 days'
                        : 'Playback starts · this device, last 7 days',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const LinearProgressIndicator(),
                  if (ordered.isEmpty &&
                      snapshot.connectionState != ConnectionState.waiting)
                    const ListTile(
                      title: Text('No playback starts recorded yet'),
                    ),
                  for (final host in ordered)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.play_circle_outline_rounded),
                      title: Text(host),
                      subtitle:
                          host == primary
                              ? const Text('Preferred for matching titles')
                              : null,
                      trailing: Text(counts[host].toString()),
                    ),
                ],
              ),
            );
          },
        ),
  );
}
