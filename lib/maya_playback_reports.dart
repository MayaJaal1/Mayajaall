part of 'main.dart';

DateTime? _mayaSourcesChecked;
Future<void>? _mayaSourcesRequest;

Future<void> _mayaRefreshPlaybackSources(
  String uid, {
  bool force = false,
}) async {
  if (!_mayaAuthorized(uid)) return;
  final previous = _mayaSourcesChecked;
  if (!force &&
      previous != null &&
      DateTime.now().difference(previous) < const Duration(minutes: 5))
    return;
  final currentRequest = _mayaSourcesRequest;
  if (currentRequest != null) {
    await currentRequest;
    return;
  }
  final user = FirebaseAuth.instance.currentUser!;
  final endpoint = Uri.parse('$kBackendBaseUrl/api/playback-sources');
  final task = () async {
    try {
      final response = await _mayaCatalogRequest(
        user,
        (token) => http
            .get(endpoint, headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 8)),
      );
      if (response.statusCode != 200 || !_mayaAuthorized(uid)) return;
      final result = jsonDecode(response.body);
      if (result is! Map || result['sources'] is! List) return;
      final allowed = {
        ...MayaCatalogRepository.shared.playbackHosts,
        'terabox.com',
        'openfile.one',
      };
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
      _mayaSourcesChecked = DateTime.now();
    } catch (_) {}
  }();
  _mayaSourcesRequest = task;
  try {
    await task;
  } finally {
    _mayaSourcesRequest = null;
  }
}

Future<void> _mayaReportPlaybackStart(String uid, String host) async {
  if (!_mayaAuthorized(uid)) return;
  MayaPlaybackSources.record(host);
  final user = FirebaseAuth.instance.currentUser!;
  final endpoint = Uri.parse('$kBackendBaseUrl/api/playback-sources');
  try {
    await _mayaCatalogRequest(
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
                        : 'Playback starts · this session',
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
