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

void mayaSpotlightDetails(BuildContext context, Map<String, dynamic> row) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder:
        (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row['title']}',
                  style: Theme.of(sheet).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  [
                    row['year'],
                    row['quality'],
                    row['language'],
                  ].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
                  style: const TextStyle(color: Colors.white60),
                ),
                const SizedBox(height: 18),
                const Text(
                  'This title is in your Spotlight collection. Playback becomes available when its source is connected.',
                  style: TextStyle(color: Colors.white70, height: 1.5),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheet);
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => const _MayaTelegramCinemaCatalog(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.video_library_outlined),
                  label: const Text('Open collection'),
                ),
              ],
            ),
          ),
        ),
  );
}

class MayaSpotlightShelf extends StatefulWidget {
  const MayaSpotlightShelf({super.key, this.active = true});
  final bool active;
  @override
  State<MayaSpotlightShelf> createState() => _MayaSpotlightShelfState();
}

class _MayaSpotlightShelfState extends State<MayaSpotlightShelf> {
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _rows = [];
  StreamSubscription<User?>? _auth;
  Timer? _motion, _refresh;
  bool _forward = true;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _auth = FirebaseAuth.instance.authStateChanges().listen((_) {
      if (mounted) {
        setState(() => _rows = []);
        unawaited(_load());
      }
    });
    _refresh = Timer.periodic(const Duration(seconds: 45), (_) {
      if (_visible) unawaited(_load());
    });
    _motion = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_visible ||
          !_scroll.hasClients ||
          MediaQuery.disableAnimationsOf(context))
        return;
      final max = _scroll.position.maxScrollExtent;
      if (max <= 0) return;
      if (_scroll.offset >= max - 2) _forward = false;
      if (_scroll.offset <= 2) _forward = true;
      unawaited(
        _scroll.animateTo(
          (_scroll.offset + (_forward ? 145 : -145)).clamp(0.0, max),
          duration: const Duration(milliseconds: 1800),
          curve: Curves.easeInOutCubic,
        ),
      );
    });
  }

  bool get _visible =>
      mounted &&
      widget.active &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      (ModalRoute.of(context)?.isCurrent ?? true);
  Future<void> _load() async {
    final generation = ++_generation;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final rows = await MayaSpotlightApi.titles(force: true);
    if (mounted &&
        generation == _generation &&
        FirebaseAuth.instance.currentUser?.uid == uid)
      setState(() => _rows = rows);
  }

  @override
  void dispose() {
    _motion?.cancel();
    _refresh?.cancel();
    unawaited(_auth?.cancel());
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(14, 4, 14, 14),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppThemes.kCardBg,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: Theme.of(context).colorScheme.primary.withOpacity(.28),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: 21,
            ),
            const SizedBox(width: 9),
            const Expanded(
              child: Text(
                'MayaJaal Spotlight',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.4,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Open collection',
              onPressed:
                  () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const _MayaTelegramCinemaCatalog(),
                    ),
                  ),
              icon: const Icon(Icons.arrow_forward_rounded),
            ),
          ],
        ),
        const Text(
          'Fresh stories. Your next favourite.',
          style: TextStyle(color: Colors.white60, fontSize: 12),
        ),
        if (_rows.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: TextButton.icon(
              onPressed:
                  () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const _MayaTelegramCinemaCatalog(),
                    ),
                  ),
              icon: const Icon(Icons.video_library_outlined),
              label: const Text('Explore your collection'),
            ),
          )
        else
          SizedBox(
            height: 244,
            child: GridView.builder(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(top: 14),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 9,
                crossAxisSpacing: 9,
                childAspectRatio: .69,
              ),
              itemCount: _rows.length,
              itemBuilder: (context, i) => _MayaSpotlightCard(row: _rows[i]),
            ),
          ),
      ],
    ),
  );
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
