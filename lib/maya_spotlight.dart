part of 'main.dart';

class MayaSpotlightApi {
  static final _cache =
      <String, (DateTime, Future<List<Map<String, dynamic>>>)>{};
  static Future<List<Map<String, dynamic>>> titles({
    String query = '',
    bool force = false,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return [];
    final key = '${user.uid}|${query.trim()}';
    final cached = _cache[key];
    if (!force &&
        cached != null &&
        DateTime.now().difference(cached.$1) < const Duration(seconds: 30))
      return cached.$2;
    final task = () async {
      final token = await user.getIdToken();
      if (token == null) return <Map<String, dynamic>>[];
      final response = await http
          .get(
            Uri.https('www.mayajaal.online', '/api/telegram-cinema/catalog', {
              'category': 'all',
              'q': query.trim(),
              'page': '1',
            }),
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (FirebaseAuth.instance.currentUser?.uid != user.uid ||
          response.statusCode != 200 ||
          response.bodyBytes.length > 512 * 1024)
        return <Map<String, dynamic>>[];
      final data = jsonDecode(response.body);
      if (data is! Map || data['success'] != true || data['items'] is! List)
        return <Map<String, dynamic>>[];
      return (data['items'] as List)
          .whereType<Map>()
          .where(
            (r) =>
                r['id'] is String && r['title'] is String && r['draft'] != true,
          )
          .map((r) => Map<String, dynamic>.from(r))
          .take(12)
          .toList();
    }();
    if (_cache.length >= 40) _cache.remove(_cache.keys.first);
    _cache[key] = (DateTime.now(), task);
    try {
      return await task;
    } catch (_) {
      _cache.remove(key);
      return [];
    }
  }
}

final _mayaPremiereOpening = <String>{};

void mayaSpotlightDetails(BuildContext context, Map<String, dynamic> row) {
  unawaited(_mayaOpenPremiere(context,row));
}

Future<void> _mayaOpenPremiere(BuildContext context, Map<String, dynamic> row) async {
  final user = FirebaseAuth.instance.currentUser;
  if (row['draft'] != true && row['playbackAvailable'] == true) {
    if (user == null || row['id'] is! String) return;
    final key = '${user.uid}:${row['id']}';
    if (!_mayaPremiereOpening.add(key)) return;
    try {
      final token = await user.getIdToken();
      if(token == null) throw StateError('Sign in required');
      final response = await http.get(Uri.https('www.mayajaal.online',
        '/api/telegram-cinema/catalog', {'playback':row['id'] as String}),
        headers:{'Authorization':'Bearer $token','Accept':'application/json'})
        .timeout(const Duration(seconds:18));
      if(!context.mounted || FirebaseAuth.instance.currentUser?.uid != user.uid)return;
      if(response.statusCode != 200 || response.bodyBytes.length > 16384)throw StateError('Hosted video unavailable');
      final data=jsonDecode(response.body);
      final url=data is Map && data['success']==true && data['playbackUrl'] is String
        ? Uri.tryParse(data['playbackUrl'] as String):null;
      if(url==null || url.scheme!='https' || url.host!='www.mayajaal.online' ||
        url.hasPort || url.userInfo.isNotEmpty || url.hasFragment ||
        !RegExp(r'^/v/[a-f0-9]{8}$').hasMatch(url.path) ||
        url.queryParametersAll.length!=1 || url.queryParametersAll['t']?.length!=1 ||
        !RegExp(r'^\d{9,12}\.[a-f0-9]{6,64}$').hasMatch(url.queryParameters['t']??''))
        throw StateError('Invalid playback link');
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_mayaLinkScreen(url.toString())));
    } catch (_) {
      if(context.mounted && FirebaseAuth.instance.currentUser?.uid==user.uid)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Video unavailable. Refresh the catalog or try again later.')));
    } finally { _mayaPremiereOpening.remove(key); }
    return;
  }
  final uid = FirebaseAuth.instance.currentUser?.uid;
  final raw = row['telegramMessageUrl'];
  final url = raw is String ? Uri.tryParse(raw) : null;
  if(uid != null && url != null && url.scheme == 'https' && url.host == 't.me' &&
      !url.hasPort && url.userInfo.isEmpty && !url.hasQuery && !url.hasFragment &&
      RegExp(r'^/c/[1-9]\d{0,15}/[1-9]\d{0,15}$').hasMatch(url.path)) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
      MayaTelegramNativeScreen(uid:uid,messageUrl:url.toString(),title:'${row['title']}')));
    return;
  }
  Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const _MayaTelegramCinemaCatalog()));
}

class _MayaSpotlightCard extends StatelessWidget {
  const _MayaSpotlightCard({required this.row});
  final Map<String, dynamic> row;
  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => mayaSpotlightDetails(context, row),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: Color(0xff14221c)),
            if (row['thumbnailAvailable'] == true && uid != null)
              _MayaOwnerCatalogThumb(
                key: ValueKey(
                  '$uid:${row['id']}:${row['thumbnailVersion'] ?? 0}',
                ),
                uid: uid,
                id: '${row['id']}',
                version: '${row['thumbnailVersion'] ?? 0}',
                ownerPreview: false,
                width: double.infinity,
                height: double.infinity,
                fit: BoxFit.cover,
              )
            else
              const Icon(
                Icons.movie_filter_outlined,
                color: Colors.white30,
                size: 32,
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
            ),
            Positioned(
              left: 9,
              right: 9,
              bottom: 9,
              child: Text(
                '${row['title']}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MayaSpotlightSearch extends StatelessWidget {
  const MayaSpotlightSearch({super.key, required this.query});
  final String query;
  @override
  Widget build(BuildContext context) {
    String? uid;
    try {
      uid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return const SizedBox.shrink();
    }
    if (uid == null) return const SizedBox.shrink();
    return FutureBuilder<List<Map<String, dynamic>>>(
      key: ValueKey('$uid|$query'),
      future: MayaSpotlightApi.titles(query: query),
      builder: (context, snapshot) {
        final rows = snapshot.data ?? [];
        if (rows.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 126,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(width: 9),
            itemBuilder:
                (_, i) => SizedBox(
                  width: 160,
                  child: _MayaSpotlightCard(row: rows[i]),
                ),
          ),
        );
      },
    );
  }
}
