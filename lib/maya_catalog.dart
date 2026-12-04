part of 'main.dart';

Color _cinemaAccent(BuildContext context) => Theme.of(context).colorScheme.primary;

class MayaCatalogScreen extends StatefulWidget {
  final MayaCatalogKind initialKind;
  final String initialQuery;
  final MayaCatalogRepository? repository;
  final bool focusSearch;
  const MayaCatalogScreen({
    super.key, this.initialKind = MayaCatalogKind.all,
    this.initialQuery = '', this.repository,this.focusSearch=false,
  });
  @override
  State<MayaCatalogScreen> createState() => _MayaCatalogScreenState();
}

class _MayaCatalogScreenState extends State<MayaCatalogScreen> with MayaCinemaLocaleState<MayaCatalogScreen>, MayaResumeRoute<MayaCatalogScreen> {
  @override Map<String,dynamic> get resumePlace=>{'type':'catalog','kind':_kind.name,'query':_query,'tab':mayaResumeObserver.tab};
  late final TextEditingController _search = TextEditingController(text: widget.initialQuery);
  late MayaCatalogKind _kind = widget.initialKind;
  late String _query = widget.initialQuery.trim();
  String _contentLanguage = mayaCinemaContentLanguage.value;
  Timer? _debounce;
  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppThemes.kBg,
    appBar: AppBar(
      title: const MayaSectionTitle('Cinema', Icons.movie_filter_rounded),
      actions: [
        IconButton(tooltip: 'Official Hindi movies and series', icon: const Icon(Icons.verified_outlined),
          onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const _MayaOfficialHindiScreen()))),
        IconButton(tooltip: tr('language'), onPressed: () => mayaShowAppLanguage(context), icon: const Icon(Icons.translate_rounded)),
        PopupMenuButton<String>(icon: const Icon(Icons.more_vert),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'downloads', child: Text('Downloads')),
            if (MayaAds.startEnabled) const PopupMenuItem(value: 'offers', child: Text('Sponsored offers')),
            if (MayaAds.startEnabled || MayaAds.inmobiEnabled) const PopupMenuItem(value: 'reward', child: Text('Watch a video · 2 minute ad break')),
          ],
          onSelected: (option) async {
            if (option == 'downloads') { await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const MayaDownloadsScreen())); return; }
            final messenger = ScaffoldMessenger.of(context);
            messenger.showSnackBar(const SnackBar(content: Text('Checking available ads…')));
            if (option == 'offers') {
              final status = await MayaAds.offers(context);
              if (mounted && status != 'closed') messenger.showSnackBar(const SnackBar(content: Text('No offers are available right now.')));
            } else {
              final earned = await MayaAds.rewardedBreak(context);
              if (mounted) messenger.showSnackBar(SnackBar(content: Text(earned ? 'Your 2 minute ad break is active.' : 'A rewarded video is not available right now.')));
            }
          }),
        IconButton(
          tooltip: 'Saved videos',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const SavedVideosScreen(),
          )),
          icon: const Icon(Icons.bookmarks_outlined),
        ),
      ],
    ),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: TextField(
          autofocus: widget.focusSearch,
          controller: _search,
          textInputAction: TextInputAction.search,
          maxLength: 200,
          onChanged: (value) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 180), () {
              if (mounted){setState(() => _query = value.trim());rememberPlace();}
            });
          },
          onSubmitted: (value) {
            _debounce?.cancel();
            setState(() => _query = value.trim());rememberPlace();
          },
          decoration: InputDecoration(
            counterText: '', hintText: cinemaText('search'),
            prefixIcon: Icon(Icons.search_rounded, color: _cinemaAccent(context)),
            suffixIcon: _search.text.isEmpty ? null : IconButton(
              tooltip: 'Clear search',
              onPressed: () {
                _debounce?.cancel();
                _search.clear();
                setState(() => _query = '');
              },
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ),
      ),
      ListTile(
        leading: Icon(Icons.video_library_outlined, color: _cinemaAccent(context)),
        title: const Text('Telegram Cinema'),
        subtitle: const Text('Approved channel videos'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => const _MayaTelegramCinemaCatalog())),
      ),
      _CinemaFilters(value: _kind, onChanged: (kind) => setState(() => _kind = kind)),
      MayaCinemaLanguageFilter(value: _contentLanguage, onChanged: (value) => setState(() => _contentLanguage = value)),
      const MayaAdSlot(key: ValueKey('cinema_search_banner')),
      Expanded(child: MayaCatalogGrid(
        kind: _kind, query: _query, language: _contentLanguage, repository: widget.repository,
      )),
    ]),
  );
}

class _CinemaFilters extends StatelessWidget {
  final MayaCatalogKind value;
  final ValueChanged<MayaCatalogKind> onChanged;
  const _CinemaFilters({required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Row(children: MayaCatalogKind.values.map((kind) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ChoiceChip(
          label: Center(child: Text(kind == MayaCatalogKind.all ? kind.label : cinemaText(kind == MayaCatalogKind.movies ? 'movies' : 'series'), maxLines: 1)),
          selected: value == kind, showCheckmark: false,
          selectedColor: _cinemaAccent(context).withOpacity(.17),
          labelStyle: TextStyle(
            color: value == kind ? _cinemaAccent(context) : Colors.white70,
            fontSize: 12, fontWeight: FontWeight.w600,
          ),
          onSelected: (_) => onChanged(kind),
        ),
      ),
    )).toList()),
  );
}

class MayaCatalogGrid extends StatefulWidget {
  final MayaCatalogKind kind;
  final String query;
  final String language;
  final MayaCatalogRepository? repository;
  const MayaCatalogGrid({
    super.key, this.kind = MayaCatalogKind.all, this.query = '', this.language = '', this.repository,
  });
  @override
  State<MayaCatalogGrid> createState() => _MayaCatalogGridState();
}

class _MayaCatalogGridState extends State<MayaCatalogGrid> with WidgetsBindingObserver, MayaCinemaLocaleState<MayaCatalogGrid> {
  final _scroll = ScrollController();
  final _items = <MayaCatalogTitle>[];
  MayaCatalogRepository get _repo => widget.repository ?? MayaCatalogRepository.shared;
  int _generation = 0;
  int? _next, _total;
  bool _loading = true, _more = false, _stale = false;
  bool _loadedMore = false;
  String _error = '';
  Timer? _refresh;
  StreamSubscription<MayaCatalogPage>? _feed;
  Completer<void>? _feedDone;
  DateTime _checked = DateTime.fromMillisecondsSinceEpoch(0);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_nearEnd);
    _load();
    _refresh = Timer.periodic(const Duration(minutes: 2), (_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false) &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          (!_scroll.hasClients || _scroll.position.pixels < 80)) {
        _load(force: true, quiet: true);
      }
    });
  }
  @override
  void didUpdateWidget(covariant MayaCatalogGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind || oldWidget.query != widget.query || oldWidget.language != widget.language ||
        oldWidget.repository != widget.repository) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _load();
    }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        DateTime.now().difference(_checked) > const Duration(minutes: 1) &&
        (ModalRoute.of(context)?.isCurrent ?? false)) _load(force: true, quiet: true);
  }
  void _nearEnd() {
    if (_scroll.hasClients && _scroll.position.extentAfter < 650 &&
        _next != null && !_loading && !_more && _error.isEmpty) _loadMore();
  }
  Future<void> _load({bool force = false, bool quiet = false}) async {
    // A first-page background refresh must not discard later pages or
    // invalidate a pagination request already in progress.
    if (quiet && (_loadedMore || _more)) return;
    final generation = ++_generation;
    if(_feedDone?.isCompleted==false)_feedDone!.complete();
    await _feed?.cancel();
    if (!mounted || generation!=_generation) return;
    setState(() {
      if (!quiet) { _loading=true;_items.clear();_next=null;_loadedMore=false; }
      _error='';_more=false;
    });
    final done=Completer<void>();
    _feedDone=done;
    _feed=_repo.watchPage(kind:widget.kind,query:widget.query,language:widget.language,force:force).listen((result) {
      if (!mounted || generation!=_generation) return;
      setState(() {
        _items..clear()..addAll(result.items);_next=result.nextPage;_total=result.total;
        _stale=result.stale;_checked=DateTime.now();_loading=false;
      });
    },onError:(Object error) {
      if(mounted && generation==_generation)setState(() {
        _loading=false;_error=error is MayaCatalogException?error.message:'Could not load the library. Pull down to retry.';
      });
    },onDone:() {
      if(!done.isCompleted)done.complete();
      if(mounted && generation==_generation) {
        setState(()=>_loading=false);
        // A scroll near the end may have happened while the first feed was
        // still running. Recheck after the final page has been laid out.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && generation==_generation && _items.isNotEmpty) _nearEnd();
        });
      }
    });
    await done.future;
  }
  Future<void> _loadMore() async {
    final next = _next;
    if (next == null || _more || _feedDone?.isCompleted == false) return;
    final generation = _generation;
    setState(() { _more = true; _error = ''; });
    try {
      final result = await _repo.page(
        kind: widget.kind, query: widget.query, language: widget.language, page: next,
      );
      if (!mounted || generation != _generation) return;
      final existing = _items.map((e) => e.uri.toString()).toSet();
      setState(() {
        _items.addAll(result.items.where((e) => existing.add(e.uri.toString())));
        _loadedMore = true;
        _next = result.nextPage != null && result.nextPage! > next ? result.nextPage : null;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'Could not load more titles. Tap Retry to continue.');
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _more = false);
    }
  }
  @override
  void dispose() {
    _generation++;
    _refresh?.cancel();
    _feed?.cancel();
    if(_feedDone?.isCompleted==false)_feedDone!.complete();
    _scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    if (_loading && _items.isEmpty) {
      return Center(child: CircularProgressIndicator(color: _cinemaAccent(context)));
    }
    return RefreshIndicator(
      onRefresh: () => _load(force: true),
      color: _cinemaAccent(context),
      child: CustomScrollView(
        key: const PageStorageKey('maya_cinema_grid'),
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
            child: Row(children: [
              Icon(Icons.auto_awesome_rounded, color: _cinemaAccent(context), size: 16),
              const SizedBox(width: 8),
              Expanded(child: Text(
                widget.query.isEmpty ? 'Recently added' : 'Search results',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              )),
              Text('${_items.length} loaded',
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
            ]),
          )),
          if (_total != null && _total! > _items.length) SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Text('Source reports $_total titles; more may be available.',
              style: const TextStyle(color: Colors.white54, fontSize: 11)),
          )),
          if (_stale) const SliverToBoxAdapter(child: Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Text('Showing saved titles. Pull down to refresh.',
              style: TextStyle(color: Colors.amber, fontSize: 12)),
          )),
          if (_error.isNotEmpty) SliverToBoxAdapter(child: _CinemaMessage(
            message: _error,
            onRetry: () {
              setState(() => _error = '');
              if (_items.isEmpty) { _load(force: true); } else { _loadMore(); }
            },
          )),
          if (_items.isEmpty && _error.isEmpty && !_loading) SliverToBoxAdapter(
            child: Center(child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text(_next == null ? 'No matching titles. Try another name.'
                : 'No matching titles on this page. Load more to continue.',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60)),
            )),
          ),
          for (var offset = 0; offset < _items.length; offset += 12) ...[
            if (offset > 0) SliverToBoxAdapter(child: MayaAdSlot(
              key: ValueKey('catalog_feed_banner_'+offset.toString()), placement: 'catalog between titles')),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverLayoutBuilder(builder: (context, constraints) {
                final count = (constraints.crossAxisExtent / 145).floor().clamp(2, 6).toInt();
                final base=offset;
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: count, crossAxisSpacing: 12, mainAxisSpacing: 18,
                    childAspectRatio: .56,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _CinemaPoster(item: _items[base+i], repository: widget.repository),
                    childCount: math.min(12,_items.length-base),
                  ),
                );
              }),
            ),
          ],
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Center(child: _more
                ? CircularProgressIndicator(color: _cinemaAccent(context))
                : _next != null ? TextButton.icon(
                    onPressed: _feedDone?.isCompleted == false ? null : _loadMore,
                    icon: const Icon(Icons.expand_more_rounded),
                    label: const Text('Load more'),
                  ) : const SizedBox(height: 8)),
          )),
        ],
      ),
    );
  }
}

class _CinemaMessage extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _CinemaMessage({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.cloud_off_rounded, size: 32, color: Colors.white38),
      const SizedBox(height: 12),
      Text(message, textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70, fontSize: 13)),
      const SizedBox(height: 8),
      TextButton.icon(onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded), label: const Text('Retry')),
    ]),
  );
}

class _CinemaPoster extends StatelessWidget {
  final MayaCatalogTitle item;
  final MayaCatalogRepository? repository;
  const _CinemaPoster({required this.item, this.repository});
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: () => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MayaCatalogDetailScreen(
        source: item.uri, initialTitle: item, repository: repository,
      ),
    )),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(fit: StackFit.expand, children: [
          _CinemaImage(url: item.poster),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.transparent, Color(0xCC000000)],
          ))),
          Positioned(left: 8, bottom: 8, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
            child: Text(item.kind == MayaCatalogKind.series ? 'SERIES' : 'MOVIE',
              style: TextStyle(color: _cinemaAccent(context), fontSize: 9, fontWeight: FontWeight.w800)),
          )),
          if (item.rating.isNotEmpty) Positioned(right: 7, top: 7, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
            child: Text('★ ' + item.rating,
              style: const TextStyle(color: AppThemes.kGold, fontSize: 10, fontWeight: FontWeight.w700)),
          )),
        ]),
      )),
      const SizedBox(height: 8),
      Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.25)),
      const SizedBox(height: 4),
      Text(item.year, style: const TextStyle(color: Colors.white38, fontSize: 10)),
    ]),
  );
}

class _CinemaImage extends StatelessWidget {
  final String url;
  final BoxFit fit;
  const _CinemaImage({required this.url, this.fit = BoxFit.cover});
  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: AppThemes.kCardBg,
      child: Center(child: Icon(Icons.movie_filter_outlined, color: Colors.white24, size: 38)),
    );
    if (url.isEmpty) return placeholder;
    return Image.network(
      url, fit: fit, gaplessPlayback: true,
      errorBuilder: (_, __, ___) => placeholder,
      loadingBuilder: (_, child, progress) => progress == null ? child : placeholder,
    );
  }
}

class MayaCatalogSearchPanel extends StatefulWidget {
  final String query;
  final Widget Function() peopleBuilder;
  final MayaCatalogRepository? repository;
  const MayaCatalogSearchPanel({
    super.key, required this.query, required this.peopleBuilder, this.repository,
  });
  @override
  State<MayaCatalogSearchPanel> createState() => _MayaCatalogSearchPanelState();
}

class _MayaCatalogSearchPanelState extends State<MayaCatalogSearchPanel> with MayaCinemaLocaleState<MayaCatalogSearchPanel> {
  int _tab = 0;
  String _contentLanguage = mayaCinemaContentLanguage.value;
  late String _query = widget.query;
  Timer? _debounce;
  @override
  void didUpdateWidget(covariant MayaCatalogSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 180), () {
        if (mounted) setState(() => _query = widget.query);
      });
    }
  }
  @override
  void dispose() { _debounce?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppThemes.kBg,
    child: Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Row(children: ['Movies', 'Web Series', 'People'].asMap().entries.map((e) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: ChoiceChip(
              selected: _tab == e.key, showCheckmark: false,
              label: Center(child: Text(e.value)),
              onSelected: (_) => setState(() => _tab = e.key),
            ),
          ),
        )).toList()),
      ),
      if (_tab != 2) MayaCinemaLanguageFilter(value: _contentLanguage,
        onChanged: (value) => setState(() => _contentLanguage = value)),
      Expanded(child: _tab == 2 ? widget.peopleBuilder() : MayaCatalogGrid(
        kind: _tab == 0 ? MayaCatalogKind.movies : MayaCatalogKind.series,
        query: _query, language: _contentLanguage, repository: widget.repository,
      )),
    ]),
  );
}

class MayaCatalogShelf extends StatelessWidget {
  final bool active;
  const MayaCatalogShelf({super.key,this.active=true});
  @override Widget build(BuildContext context)=>MayaCinemaHomeShelf(active:active,title:'New on MayaJaal',startIndex:8);
}

Map<String, dynamic> _cinemaRecord(MayaCatalogTitle item, {Uri? source, String? name}) {
  final uri = source ?? item.uri;
  final episode = uri.queryParameters['episode'];
  final identity = crypto.sha256.convert(utf8.encode(uri.origin + uri.path +
    (episode == null ? '' : '?episode=$episode'))).toString();
  return {
    'id': 'cinema_' + identity.substring(0, 32),
    'url': uri.toString(), 'title': name ?? item.title,
    'thumbnail': item.poster, 'streamUrl': '',
    'uploader': 'Cinema', 'time': DateTime.now().toIso8601String(),
    'savedAt': DateTime.now().millisecondsSinceEpoch,
  };
}

String _mayaCinemaProgressKey(Uri source) =>
    'maya_cinema_position_v1_${MayaJaalAccount.cachedUid ?? 'guest'}_${MayaCinemaEpisodes.identity(source)}';


// Official publisher uploads retain YouTube's own player, controls and ads.
// Other streaming services are opened on their own sites, not extracted.
class _MayaOfficialHindiScreen extends StatefulWidget {
  const _MayaOfficialHindiScreen();
  @override
  State<_MayaOfficialHindiScreen> createState() => _MayaOfficialHindiScreenState();
}

class _MayaOfficialHindiScreenState extends State<_MayaOfficialHindiScreen> {
  static const _channels = <(String, String, bool)>[
    ('Shemaroo Movies', 'UCBOmfqgTZi7yDp4-3Lr_3lA', false),
    ('Ultra Movie Parlour', 'UCYauDsl-rswjQGpA0_-Z9Pw', false),
    ('Goldmines', 'UCyoXW-Dse7fURq30EWl_CUA', false),
    ('The Viral Fever', 'UCNJcSUSzUeFm8W9P7UUlSeQ', true),
    ('Muse India', 'UCYYhAzgWuxPauRXdPpLAX3Q', true),
    ('Muse Asia', 'UCGbshtvS9t-8CW11W7TooQg', true),
    ('Ani-One India', 'UC67pLBZ_z4Gd46t6mW7uHjA', true),
    ('Ani-One Asia', 'UC0wNSTMWIL3qaorLx0jie6A', true),
    ('Korean Film Archive', 'UCvH6u_Qzn5RQdz9W198umDw', false),
    ('Mosfilm', 'UCm5U4zqpahzyNXBv5ZT51Jw', false),
    ('Rajshri', 'UCEKWXRsfUHkan-D_ljU8Asw', false),
    ('Pen Movies', 'UC3ar28GS6o1p0m_wabfk2zw', false),
    ('Aditya Movies', 'UCX_uPA_dGf7wXjuMEaSKLJA', false),
    ('Wamindia Movies', 'UCt7_pnSRPKU3bu2GqmgH8gQ', false),
    ('RKD Studios', 'UCjBwQ6M9QyCgO5Pp-TQRFUA', false),
    ('Dice Media', 'UCC89oVFqenaffhBoyqxd6qw', true),
    ('RVCJ Media', 'UCGyEq-EoY4Gn4RfknRQxWYw', true),
    ('Arré', 'UC2O-N1R4x56XhndL4qqfKcw', true),
  ];
  List<(String, String, String, DateTime)> _videos = [];
  Timer? _refresh;
  bool _loading = false;
  int _unavailable = 0;
  @override void initState() {
    super.initState();
    unawaited(_load());
    _refresh = Timer.periodic(const Duration(minutes: 2), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) unawaited(_load());
    });
  }
  @override void dispose() { _refresh?.cancel(); super.dispose(); }

  String _field(String entry, String name) =>
      RegExp('<$name(?:\\s[^>]*)?>([\\s\\S]*?)</$name>').firstMatch(entry)?.group(1)?.trim() ?? '';
  String _decode(String text) => text.replaceAll('&lt;', '<').replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"').replaceAll('&apos;', "'").replaceAll('&amp;', '&');

  Future<void> _load() async {
    if (!mounted || _loading) return;
    setState(() => _loading = true);
    final client = http.Client();
    final found = <(String, String, String, DateTime)>[];
    var failed = 0;
    try {
      await Future.wait(_channels.map((channel) async {
        try {
          final uri = Uri.https('www.youtube.com', '/feeds/videos.xml', {'channel_id':channel.$2});
          final response = await client.get(uri).timeout(const Duration(seconds: 12));
          if (response.statusCode != 200 || response.bodyBytes.length > 2 * 1024 * 1024) { failed++; return; }
          final xml = utf8.decode(response.bodyBytes, allowMalformed: true);
          if (!xml.contains('<feed')) { failed++; return; }
          for (final match in RegExp(r'<entry(?:\s[^>]*)?>[\s\S]*?</entry>').allMatches(xml)) {
            final entry = match.group(0)!;
            final id = _field(entry, 'yt:videoId');
            final owner = _field(entry, 'yt:channelId');
            final title = _decode(_field(entry, 'title'));
            final date = DateTime.tryParse(_field(entry, 'published'));
            if (owner != channel.$2 || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ||
                date == null || title.isEmpty) continue;
            if (RegExp(r'\b(trailers?|teasers?|promos?|promotional|shorts?|clips?|songs?|previews?|highlights?|recaps?|reactions?|interviews?|behind.the.scenes|making.of|mini.animation|sneak.peek|pv\d*|op|ed|opening|ending|announcement|coming.soon|countdown|part\s*\d+|explained|review)\b', caseSensitive:false).hasMatch(title)) continue;
            // RSS carries title metadata, not runtime or embedding rights.
            // Reject obvious partial films, sketches and scene compilations.
            if (RegExp(r'\b(scenes?|compilation|sketch|in\s+parts?|movie\s+parts?|best\s+moments|reaction|bloopers?|deleted\s+scene)\b',caseSensitive:false).hasMatch(title)) continue;
            final relevant = channel.$3
              ? RegExp(r'\b(full\s+episodes?|episode\s*\d+|ep\.?\s*\d+|s\d{1,2}\s*e\d{1,3}|e\d{2,3}|complete\s+(?:binge|season|series)|all\s+episodes)\b', caseSensitive:false).hasMatch(title)
              : RegExp(r'\b(full\s+(?:(?:hindi|english|korean|russian|tamil|telugu|malayalam|bengali|marathi|dubbed)\s+){0,2}(?:movie|film)|(?:movie|film)\s+(?:dubbed\s+in\s+)?(?:hindi\s+)?(?:\d{4}\s+)?full|hindi\s+dubbed\s+full\s+movie)\b|полный\s+фильм|장편\s*영화|पूरी\s+फिल्म|फुल\s+मूवी', caseSensitive:false).hasMatch(title);
            if (relevant) found.add((title, channel.$1 + ' · YouTube', id, date));
          }
        } catch (_) { failed++; }
      }));
      final ids = <String>{};
      if (mounted) setState(() {
        if (failed < _channels.length) {
          final previous = failed == 0 ? <(String, String, String, DateTime)>[] : _videos;
          _videos = [...found, ...previous].where((v) => ids.add(v.$3)).toList()
            ..sort((a,b) => b.$4.compareTo(a.$4));
        }
        _unavailable = failed;
      });
    } finally {
      client.close();
      if (mounted) setState(() => _loading = false);
    }
  }
  static const _sources = <(String, String, String)>[
    ('Rajshri', 'Hindi films and playlists', 'https://www.youtube.com/channel/UCEKWXRsfUHkan-D_ljU8Asw'),
    ('Pen Movies', 'Hindi and Hindi-dubbed movies', 'https://www.youtube.com/channel/UC3ar28GS6o1p0m_wabfk2zw'),
    ('Aditya Movies', 'Hindi and Hindi-dubbed movies', 'https://www.youtube.com/channel/UCX_uPA_dGf7wXjuMEaSKLJA'),
    ('Wamindia Movies', 'Hindi and Hindi-dubbed movies', 'https://www.youtube.com/channel/UCt7_pnSRPKU3bu2GqmgH8gQ'),
    ('RKD Studios', 'Hindi and Hindi-dubbed movies', 'https://www.youtube.com/channel/UCjBwQ6M9QyCgO5Pp-TQRFUA'),
    ('Dice Media', 'Hindi web series · official episodes', 'https://www.youtube.com/channel/UCC89oVFqenaffhBoyqxd6qw'),
    ('RVCJ Media', 'Hindi web series · official episodes', 'https://www.youtube.com/channel/UCGyEq-EoY4Gn4RfknRQxWYw'),
    ('Arré', 'Hindi web series · official episodes', 'https://www.youtube.com/channel/UC2O-N1R4x56XhndL4qqfKcw'),
    ('Korean Film Archive', 'Official Korean classic films', 'https://www.youtube.com/channel/UCvH6u_Qzn5RQdz9W198umDw'),
    ('Mosfilm', 'Official Russian films and subtitled editions', 'https://www.youtube.com/channel/UCm5U4zqpahzyNXBv5ZT51Jw'),
    ('Shemaroo Movies', 'Hindi films', 'https://www.youtube.com/channel/UCBOmfqgTZi7yDp4-3Lr_3lA'),
    ('Ultra Movie Parlour', 'Hindi films', 'https://www.youtube.com/channel/UCYauDsl-rswjQGpA0_-Z9Pw'),
    ('Goldmines Movies', 'Hindi and Hindi-dubbed films', 'https://www.youtube.com/channel/UCyoXW-Dse7fURq30EWl_CUA'),
    ('The Viral Fever', 'Hindi web series', 'https://www.youtube.com/channel/UCNJcSUSzUeFm8W9P7UUlSeQ'),
    ('Indian Movie Hour', 'Full Hindi films · publisher playback', 'https://indianmoviehour.com/browse/hindi/'),
    ('Indian Movie Hour Marathi', 'Full Marathi films · publisher playback', 'https://indianmoviehour.com/browse/marathi/'),
    ('AniLove India', 'Anime, movies and series · full films and listed episodes', 'https://aniloveindia.com/catalogue/'),
    ('Anime World', 'Hindi dub, English audio and subtitled editions', 'https://aniloveindia.com/discover/anime-world/'),
    ('Hindi anime movies', 'Full Hindi-dubbed animated films', 'https://aniloveindia.com/discover/hindi-anime-movies/'),
  ];
  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppThemes.kBg,
    appBar: AppBar(title: const Text('Official Movies, Series & Anime'), actions: [
      IconButton(
        tooltip: 'Convert copied MayaJaal catalog link',
        icon: const Icon(Icons.link),
        onPressed: () => _mayaConvertCopiedCatalogLink(context),
      ),
    ]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const SizedBox(height: 18),
      Card(child: ListTile(
        leading: const Icon(Icons.public),
        title: const Text('Open-license world cinema'),
        subtitle: const Text('Licensed full films · native playback and file download'),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const _MayaOpenFilmsScreen())),
      )),
      ListTile(leading: const Icon(Icons.language), title: const Text('WikiFlix · world classics'),
        subtitle: const Text('Public-domain film discovery · publisher website'),
        onTap: () => _mayaOpenOfficialLink(context, Uri.parse('https://wikiflix.toolforge.org/'))),
      const Text('Browse publisher catalogs', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('Full-film and episode websites open in the in-app browser. Catalogs and playback remain controlled by their publishers.', style: TextStyle(color: Colors.white70)),
      for (final source in _sources)
        ListTile(leading: const Icon(Icons.language), title: Text(source.$1), subtitle: Text(source.$2),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => _mayaOpenOfficialCatalog(context, Uri.parse(source.$3))),
      const SizedBox(height: 20),
      const Text('Additional catalog discovery', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const Text('Browse title information. Native playback and distribution permissions have not been verified for these sources.', style: TextStyle(color: Colors.white70)),
      for (final source in const <(String, String)>[
        ('FilmyHub', 'https://filmyhub.org/'),
        ('SayaFilm', 'https://sayafilm.in/'),
      ])
        ListTile(
          leading: const Icon(Icons.video_library_outlined),
          title: Text(source.$1),
          subtitle: const Text('Catalog discovery only'),
          trailing: const Icon(Icons.open_in_new),
          onTap: () async {
            try {
              if (await launchUrl(Uri.parse(source.$2), mode: LaunchMode.inAppBrowserView)) return;
            } catch (_) {}
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('This catalog is currently unavailable.')));
          },
        ),
      const SizedBox(height: 20),
      Row(children: [
        const Expanded(child: Text('Latest matching official uploads', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
        IconButton(tooltip: 'Refresh uploads', onPressed: _loading ? null : () => unawaited(_load()), icon: const Icon(Icons.refresh)),
      ]),
      if (_loading) const LinearProgressIndicator(),
      if (_unavailable > 0) Text('$_unavailable publisher feeds unavailable. Try refresh.', style: const TextStyle(color: Colors.amber)),
      if (!_loading && _videos.isEmpty) const Text('No matching recent uploads. Browse the publisher catalogs below.'),
      const SizedBox(height: 8),
      const Text('Upload titles are filtered for movies and episodes; runtime and region availability are not verified. For curated full films and episodes, browse the full-film websites below.', style: TextStyle(color: Colors.white70)),
      const SizedBox(height: 12),
      for (final video in _videos)
        Card(child: ListTile(
          contentPadding: const EdgeInsets.all(10),
          leading: SizedBox(width: 128, height: 72, child: _CinemaImage(url: 'https://i.ytimg.com/vi/${video.$3}/hqdefault.jpg')),
          title: Text(video.$1),
          subtitle: Text(video.$2),
          trailing: IconButton(tooltip: 'Share title', icon: const Icon(Icons.share_outlined),
            onPressed: () => _mayaCatalogShareSheet(context, Uri.https('www.youtube.com', '/watch', {'v': video.$3}), video.$1)),
          onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _MayaOfficialYouTubeScreen(title: video.$1, id: video.$3))),
        )),

    ]),
  );
}

Future<void> _mayaOpenOfficialCatalog(BuildContext context, Uri uri) async {
  if (const {'indianmoviehour.com', 'aniloveindia.com'}.contains(uri.host)) {
    try {
      if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return;
    } catch (_) {}
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('The in-app catalog browser could not open.')));
    return;
  }
  if (context.mounted) await _mayaOpenOfficialLink(context, uri);
}


bool _mayaCatalogReferralLink(Uri? uri, {bool hostedOnly = false}) {
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
      uri.port != 443 || uri.hasFragment ||
      !const {'www.mayajaal.online', 'mayajaal.online'}.contains(uri.host)) return false;
  final hosted = RegExp(r'^/v/[a-f0-9]{8}$').hasMatch(uri.path) &&
      uri.queryParametersAll.length == 2 &&
      uri.queryParametersAll['t']?.length == 1 &&
      uri.queryParametersAll['ref']?.length == 1 &&
      RegExp(r'^\d{9,12}\.[a-f0-9]{6,64}$', caseSensitive: false).hasMatch(uri.queryParameters['t'] ?? '') &&
      RegExp(r'^[a-f0-9]{36}$').hasMatch(uri.queryParameters['ref'] ?? '');
  return hosted || (!hostedOnly && !uri.hasQuery &&
      RegExp(r'^/cinema-share/[a-f0-9]{36}$').hasMatch(uri.path));
}

Future<void> _mayaConvertCopiedCatalogLink(BuildContext context) async {
  final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
  if (!context.mounted) return;
  final uri = Uri.tryParse(clipboard?.text?.trim() ?? '');
  if (uri == null || !_mayaCatalogReferralLink(uri)) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Copy a MayaJaal catalog referral link first.')));
    return;
  }
  await _mayaCatalogShareSheet(context, uri, 'MayaJaal Cinema', allowOriginal: false);
}

Future<void> _mayaCatalogShareSheet(BuildContext context, Uri source, String title, {bool allowOriginal = false}) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const ListTile(title: Text('Share title'), subtitle: Text('Eligible hosted titles can earn from verified playback only. Other titles do not earn.')),
      ListTile(leading: const Icon(Icons.copy), title: const Text('Copy MayaJaal referral link'),
        onTap: () => Navigator.pop(sheet, 'copy')),
      ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Share MayaJaal referral link'),
        onTap: () => Navigator.pop(sheet, 'share')),
    ])),
  );
  if (action == null || !context.mounted) return;
  if (action != 'copy' && action != 'share') return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Login required');
    final token = await user.getIdToken();
    if (token == null || token.isEmpty) throw Exception('Login required');
    final response = await http.post(Uri.parse('$kBackendBaseUrl/api/catalog-share'),
      headers: {'Authorization':'Bearer $token','Content-Type':'application/json'},
      body: jsonEncode({'source':source.toString()})).timeout(const Duration(seconds: 15));
    final data = jsonDecode(response.body);
    if (response.statusCode != 200 || data is! Map || data['success'] != true) {
      if (response.statusCode == 403) throw Exception('This title is not approved for referral sharing.');
      throw Exception('Referral service is not available.');
    }
    final link = Uri.tryParse(data['url'].toString());
    final eligible = data['earningsEnabled'] == true;
    if (link == null || link.host != 'www.mayajaal.online' ||
        !_mayaCatalogReferralLink(link, hostedOnly: eligible) ||
        (!eligible && _mayaCatalogReferralLink(link, hostedOnly: true))) {
      throw Exception('Invalid referral link');
    }
    if (!context.mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text:link.toString()));
      if (context.mounted) messenger.showSnackBar(SnackBar(content:Text(eligible ? 'Eligible referral copied. Verified views may earn; payouts require approval.' : 'Referral copied. This title does not earn.')));
    } else {
      await Share.share('$title\n$link');
    }
  } catch (error) {
    if (context.mounted) messenger.showSnackBar(SnackBar(content: Text(
      error.toString().replaceFirst('Exception: ', '').startsWith('This title')
        ? 'MayaJaal sharing is unavailable for this title. No link was shared.'
        : 'Could not create a MayaJaal referral link. Check your login and try again.')));
  }
}

Future<void> _mayaOpenOfficialLink(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {}
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the official source.')));
}

class _MayaOfficialYouTubeScreen extends StatefulWidget {
  final String title, id;
  const _MayaOfficialYouTubeScreen({required this.title, required this.id});
  @override State<_MayaOfficialYouTubeScreen> createState() => _MayaOfficialYouTubeScreenState();
}
class _MayaOfficialYouTubeScreenState extends State<_MayaOfficialYouTubeScreen> {
  late final WebViewController _player;
  @override void initState() {
    super.initState();
    _player = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..loadRequest(Uri.https('www.youtube.com', '/embed/${widget.id}', {'autoplay':'0','playsinline':'1'}),
        headers: const {'Referer':'https://com.mayajaal.online'});
  }
  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(child: Column(children: [
      Expanded(child: WebViewWidget(controller: _player)),
      TextButton.icon(
        onPressed: () => _mayaOpenOfficialLink(context, Uri.https('www.youtube.com','/watch',{'v':widget.id})),
        icon: const Icon(Icons.open_in_new), label: const Text('Watch on YouTube'),
      ),
    ])),
  );
}


// Independent, open-license film catalog. Do not extract videos from
// subscription sites or treat a metadata-only result as playable.
class _MayaOpenFilm {
  final String title, credit, license, licenseUrl, page, poster;
  final Uri media;
  final int height;
  const _MayaOpenFilm(this.title,this.credit,this.license,this.licenseUrl,this.page,this.poster,this.media,this.height);
}

class _MayaOpenFilmsScreen extends StatefulWidget {
  const _MayaOpenFilmsScreen();
  @override State<_MayaOpenFilmsScreen> createState()=>_MayaOpenFilmsScreenState();
}
class _MayaOpenFilmsScreenState extends State<_MayaOpenFilmsScreen> {
  static const _categories=['Reviewed sources','Category:Blender movies','Category:Videos of films in the public domain'];
  // Specific full-length files checked against the publisher's credits and
  // reusable license. No arbitrary Archive.org upload is treated as licensed.
  static List<_MayaOpenFilm> _reviewedFilms()=>[
    _MayaOpenFilm('Big Buck Bunny (2008) · 4K','© Blender Foundation · www.bigbuckbunny.org','CC BY 3.0',
      'https://creativecommons.org/licenses/by/3.0/','https://commons.wikimedia.org/wiki/File:Big_Buck_Bunny_4K.webm','',
      Uri.parse('https://upload.wikimedia.org/wikipedia/commons/c/c0/Big_Buck_Bunny_4K.webm'),2250),
    _MayaOpenFilm('Morevna · Episode 3 · English','Morevna Project · Konstantin Dmitriev · original credits retained','CC BY-SA 4.0',
      'https://creativecommons.org/licenses/by-sa/4.0/','https://commons.wikimedia.org/wiki/File:Morevna_Episode_3.0.2_(English).webm','',
      Uri.parse('https://upload.wikimedia.org/wikipedia/commons/a/a7/Morevna_Episode_3.0.2_(English).webm'),1080),
    _MayaOpenFilm('Pepper & Carrot · Episode 6 · English','Animation: Morevna Project · Music: Grégoire Lourme · Illustrations: David Revoy','CC BY-SA 4.0',
      'https://creativecommons.org/licenses/by-sa/4.0/','https://commons.wikimedia.org/wiki/File:Morevna_Project_-_Pepper%26Carrot_(animated_comic)_-_Episode_6_-_The_Potion_Contest.webm','',
      Uri.parse('https://upload.wikimedia.org/wikipedia/commons/7/79/Morevna_Project_-_Pepper%26Carrot_(animated_comic)_-_Episode_6_-_The_Potion_Contest.webm'),1080),
    _MayaOpenFilm('Pepper & Carrot · Episode 6 · Russian','Animation: Morevna Project · Music: Grégoire Lourme · Illustrations: David Revoy','CC BY-SA 4.0',
      'https://creativecommons.org/licenses/by-sa/4.0/','https://commons.wikimedia.org/wiki/File:Morevna_Project_-_Pepper%26Carrot_(animated_comic)_-_Episode_6_-_The_Potion_Contest_(Russian_variant).webm','',
      Uri.parse('https://upload.wikimedia.org/wikipedia/commons/8/8d/Morevna_Project_-_Pepper%26Carrot_(animated_comic)_-_Episode_6_-_The_Potion_Contest_(Russian_variant).webm'),1080),
    _MayaOpenFilm('Tears of Steel (2012)','© Blender Foundation · mango.blender.org','CC BY 3.0',
      'https://creativecommons.org/licenses/by/3.0/',
      'https://commons.wikimedia.org/wiki/File:Tears_of_Steel_1080p.webm','',
      Uri.parse('https://media.xiph.org/tearsofsteel/tears_of_steel_1080p.webm'),800),
    _MayaOpenFilm('Elephants Dream (2006)','© Blender Foundation / Netherlands Media Art Institute · Orange Open Movie Project',
      'CC BY','https://creativecommons.org/licenses/by/3.0/us/',
      'https://archive.org/details/ElephantsDream','',
      Uri.parse('https://archive.org/download/ElephantsDream/ed_hd_512kb.mp4'),0),
  ];
  final _films=<_MayaOpenFilm>[];
  final _cursor=<String,Map<String,String>>{};
  final _finished=<String>{};
  bool _busy=false;
  String _error='';
  int _category=0;
  @override void initState(){super.initState();unawaited(_load());}
  String _plain(dynamic raw)=>raw.toString().replaceAll(RegExp(r'<[^>]*>'),' ').replaceAll(RegExp(r'\s+'),' ').trim();
  bool _mediaHost(Uri? u)=>u!=null&&u.scheme=='https'&&u.host=='upload.wikimedia.org'&&u.userInfo.isEmpty&&u.port==443;
  Future<void> _load({bool refresh=false}) async {
    if(_busy)return;
    if(refresh){_cursor.clear();_finished.clear();_films.clear();}
    final category=_categories[_category];
    if(_finished.contains(category))return;
    if(_category==0){
      setState((){
        _films..clear()..addAll(_reviewedFilms());
        _finished.add(category);
        _error='';
      });
      return;
    }
    setState((){_busy=true;_error='';});
    try{
      final uri=Uri.https('commons.wikimedia.org','/w/api.php',{
        'action':'query','format':'json','formatversion':'2',
        'generator':'categorymembers','gcmtitle':category,'gcmtype':'file',
        'gcmlimit':'10','gcmsort':'timestamp','gcmdir':'desc',
        'prop':'videoinfo','viprop':'url|size|mime|extmetadata',
        'viurlwidth':'320','viextmetadatafilter':'Artist|LicenseShortName|LicenseUrl|Attribution',
        ...?_cursor[category],
      });
      final response=await http.get(uri,headers:{'User-Agent':'MayaJaal/1.0 (https://www.mayajaal.online; open film viewer)'}).timeout(const Duration(seconds:20));
      if(response.statusCode!=200)throw Exception('Source unavailable');
      final data=jsonDecode(utf8.decode(response.bodyBytes));
      if(data is! Map || data.containsKey('error'))throw Exception('Source unavailable');
      final pages=data['query'] is Map ? data['query']['pages'] : null;
      final found=<_MayaOpenFilm>[];
      if(pages is List)for(final row in pages.whereType<Map>()){
        final videos=row['videoinfo'];
        if(videos is! List||videos.isEmpty||videos.first is! Map)continue;
        final v=videos.first as Map;
        final meta=v['extmetadata'];
        if(meta is! Map)continue;
        String field(String key)=>meta[key] is Map ? _plain(meta[key]['value']??'') : '';
        final license=field('LicenseShortName'), licenseUrl=field('LicenseUrl');
        final l=Uri.tryParse(licenseUrl);
        // Permit only explicit CC BY or CC0 license grants; don't infer
        // worldwide rights from a site's public-domain category alone.
        if(l==null||l.scheme!='https'||
          !const {'creativecommons.org','www.creativecommons.org'}.contains(l.host)||
          !(RegExp(r'^/licenses/by/(?:2\.0|2\.5|3\.0|4\.0)/?$').hasMatch(l.path)||l.path=='/publicdomain/zero/1.0/'))continue;
        final title=(row['title']??'').toString().replaceFirst(RegExp(r'^File:'),'').replaceFirst(RegExp(r'\.(webm|ogv|mp4)$',caseSensitive:false),'').replaceAll('_',' ');
        if(title.isEmpty||RegExp(r'\b(trailer|teaser|preview|clip|excerpt|making.of|behind.the.scenes|test|promo)\b',caseSensitive:false).hasMatch(title))continue;
        final duration=double.tryParse(v['duration'].toString());
        if(duration==null||duration<(_category==1?180:2400))continue;
        // Blender category also contains assets and excerpts; accept full-film labels only.
        if(_category==1&&!RegExp(r'\b(full.movie|full.film|big.buck.bunny|sintel|tears.of.steel|elephants.dream)\b',caseSensitive:false).hasMatch(title))continue;
        final media=Uri.tryParse(v['url']?.toString()??'');
        if(!_mediaHost(media)||!const {'video/webm','video/mp4'}.contains(v['mime']))continue;
        final artist=field('Attribution').isNotEmpty?field('Attribution'):field('Artist');
        if(artist.isEmpty)continue;
        final page=Uri.tryParse(v['descriptionurl']?.toString()??'');
        if(page==null||page.scheme!='https'||page.host!='commons.wikimedia.org')continue;
        final poster=Uri.tryParse(v['thumburl']?.toString()??'');
        found.add(_MayaOpenFilm(title,artist,license,licenseUrl,page.toString(),_mediaHost(poster)?poster.toString():'',media!,int.tryParse(v['height'].toString())??0));
      }
      if(!mounted)return;
      setState((){
        final seen=_films.map((f)=>f.media.toString()).toSet();
        _films.addAll(found.where((f)=>seen.add(f.media.toString())));
        final continuation=data['continue'];
        if(continuation is Map){
          _cursor[category]={for(final entry in continuation.entries) entry.key.toString():entry.value.toString()};
        }else{_finished.add(category);}
      });
    }catch(_){if(mounted)setState(()=>_error='Film catalog could not load. Retry to continue.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  bool _openingFilm=false;
  Future<void> _open(_MayaOpenFilm film,{required bool download}) async {
    if(_openingFilm)return;
    _openingFilm=true;
    try {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder:(_)=>_MayaOpenFilmPlayer(film:film,downloadOnly:download)));
    } finally { _openingFilm=false; }
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Open-license world cinema'),actions:[IconButton(icon:const Icon(Icons.refresh),onPressed:_busy?null:()=>unawaited(_load(refresh:true)))]),
    body:ListView(padding:const EdgeInsets.all(12),children:[
      const Text('Full films and selected complete episodes · explicit reusable license required. Original audio and quality depend on the source.'),
      const SizedBox(height:12),
      Wrap(spacing:8,children:List.generate(_categories.length,(i)=>ChoiceChip(label:Text(i==0?'Reviewed films':i==1?'Open animation':'World feature films'),selected:_category==i,onSelected:_busy?null:(_){_category=i;unawaited(_load(refresh:true));}))),
      if(_busy)const LinearProgressIndicator(),
      if(_error.isNotEmpty)Text(_error),
      for(final film in _films) Card(child:Column(children:[
        ListTile(leading:SizedBox(width:80,child:_CinemaImage(url:film.poster)),title:Text(film.title),subtitle:Text(film.license+' · '+(film.height>0?film.height.toString()+'p':'Original quality'))),
        Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Text(film.credit,style:const TextStyle(fontSize:12))),
        Wrap(children:[
          TextButton.icon(onPressed:()=>_open(film,download:false),icon:const Icon(Icons.play_arrow),label:const Text('Play')),
          TextButton.icon(onPressed:()=>_open(film,download:true),icon:const Icon(Icons.download),label:const Text('Download')),
          TextButton(onPressed:()=>_mayaOpenOfficialLink(context,Uri.parse(film.page)),child:const Text('Source & credits')),
          TextButton(onPressed:()=>_mayaOpenOfficialLink(context,Uri.parse(film.licenseUrl)),child:const Text('License')),
        ]),
      ])),
      if(!_busy&&!_finished.contains(_categories[_category]))TextButton(onPressed:()=>unawaited(_load()),child:const Text('Load more / retry')),
      if(!_busy&&_films.isEmpty&&_finished.contains(_categories[_category]))const Text('No films with a qualifying license and video file were found.'),
    ]),
  );
}
class _MayaOpenFilmPlayer extends StatefulWidget {
  final _MayaOpenFilm film;
  final bool downloadOnly;
  const _MayaOpenFilmPlayer({required this.film,this.downloadOnly=false});
  @override State<_MayaOpenFilmPlayer> createState()=>_MayaOpenFilmPlayerState();
}
class _MayaOpenFilmPlayerState extends State<_MayaOpenFilmPlayer> with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  MayaCinemaMedia? _verified;
  http.Client? _probeClient;
  Timer? _clock;
  int _generation=0,_remaining=10;
  bool _ready=false,_failed=false,_downloadStarted=false,_foreground=true,_autoStarted=false;
  String _status='Checking authorized video source…';
  Duration _resume=Duration.zero;
  bool _current(int id)=>mounted&&id==_generation;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground=WidgetsBinding.instance.lifecycleState==null||
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    _clock=Timer.periodic(const Duration(seconds:1),(_){
      if(!mounted||!_foreground||!(ModalRoute.of(context)?.isCurrent??true)||_remaining==0)return;
      setState(()=>_remaining--);
      if(_remaining==0)unawaited(_maybePlay());
    });
    unawaited(_prepare());
  }
  void _message(int id,String value){if(_current(id))setState(()=>_status=value);}
  Future<void> _prepare() async {
    final id=++_generation;
    _probeClient?.close();
    final old=_controller;
    _controller=null;
    if(old!=null){old.removeListener(_playerChanged);unawaited(old.dispose());}
    setState((){_ready=false;_failed=false;_autoStarted=false;_verified=null;_status='Checking authorized video source…';});
    for(var attempt=0;attempt<3&&_current(id);attempt++){
      final client=http.Client();
      _probeClient=client;
      try {
        _message(id,attempt==0?'Verifying video format and availability…':'Reconnecting to video source ('+(attempt+1).toString()+'/3)…');
        final verified=await MayaCinemaProbe.verify(MayaCinemaMedia(url:widget.film.media),client:client);
        if(!_current(id))return;
        setState(()=>_verified=verified);
        if(widget.downloadOnly){
          if(!verified.downloadable||FirebaseAuth.instance.currentUser==null){
            setState((){_failed=true;_status='Sign in and use a downloadable video format.';});return;
          }
          await _download();return;
        }
        _message(id,'Preparing video and audio decoder…');
        final controller=VideoPlayerController.networkUrl(verified.url,httpHeaders:verified.headers);
        _controller=controller;
        await controller.initialize().timeout(const Duration(seconds:20));
        if(!_current(id)||!identical(_controller,controller))return;
        if(_resume>Duration.zero&&_resume<controller.value.duration)await controller.seekTo(_resume);
        if(!_current(id)||!identical(_controller,controller))return;
        controller.addListener(_playerChanged);
        setState((){_ready=true;_status='Video ready';});
        await _maybePlay();
        return;
      }catch(error){
        if(!_current(id))return;
        final failed=_controller;
        _controller=null;
        if(failed!=null){failed.removeListener(_playerChanged);unawaited(failed.dispose());}
        final terminal=error is MayaCinemaSourceException&&
          RegExp(r'HTTP (400|401|403|404|410)\b|invalid stream|supported video address').hasMatch(error.message);
        if(terminal||attempt==2)break;
        _message(id,'Source not ready. Retrying…');
        await Future<void>.delayed(Duration(seconds:attempt+1));
      }finally{
        client.close();
        if(identical(_probeClient,client))_probeClient=null;
      }
    }
    if(_current(id))setState((){_ready=false;_failed=true;_status='Video could not be prepared. Retry or download if available.';});
  }
  Future<void> _maybePlay() async {
    final controller=_controller;
    if(!mounted||!_foreground||!_ready||_failed||_remaining>0||_autoStarted||
      !(ModalRoute.of(context)?.isCurrent??true)||controller==null)return;
    _autoStarted=true;
    try{await controller.play();}
    catch(_){if(mounted&&identical(_controller,controller))setState((){_failed=true;_status='Playback failed. Retry to reconnect.';});}
  }
  void _playerChanged(){
    final value=_controller?.value;
    if(!mounted||value==null)return;
    if(value.position>Duration.zero)_resume=value.position;
    if(value.hasError&&!_failed)setState((){_failed=true;_status='Playback interrupted. Retry to resume.';});
  }
  Future<void> _download() async {
    final media=_verified,user=FirebaseAuth.instance.currentUser;
    if(!mounted||_downloadStarted||media==null||!media.downloadable||user==null)return;
    setState(()=>_downloadStarted=true);
    try{
      await _controller?.pause();
      if(!mounted)return;
      unawaited(MayaDownloads.start(user.uid,media.url,widget.film.title,thumbnail:widget.film.poster,verifiedFormat:media.format));
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaDownloadsScreen()));
    }finally{
      if(mounted)setState((){_downloadStarted=false;if(widget.downloadOnly)_status='Download requested. Open Downloads to check progress.';});
    }
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    _foreground=state==AppLifecycleState.resumed;
    if(!_foreground){final c=_controller;if(c!=null)unawaited(c.pause().catchError((Object _){}));}
    else {unawaited(_maybePlay());}
  }
  @override void dispose(){
    _generation++;_clock?.cancel();_probeClient?.close();
    WidgetsBinding.instance.removeObserver(this);
    final c=_controller;
    c?.removeListener(_playerChanged);
    if(c!=null)unawaited(c.dispose());
    super.dispose();
  }
  @override Widget build(BuildContext context){
    final c=_controller,playable=_ready&&!_failed&&_remaining==0;
    return Scaffold(
      backgroundColor:Colors.black,appBar:AppBar(title:Text(widget.film.title)),
      body:SafeArea(child:Column(children:[
        Expanded(child:Center(child:playable&&c!=null?
          AspectRatio(aspectRatio:c.value.aspectRatio,child:VideoPlayer(c)):
          Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[
            if(!_failed&&!_downloadStarted&&!widget.downloadOnly)const CircularProgressIndicator(),
            const SizedBox(height:20),
            Text(_failed?'Video unavailable':widget.downloadOnly?'Preparing download':_remaining>0?'Preparing video · $_remaining s':'Still checking video source…',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold),textAlign:TextAlign.center),
            const SizedBox(height:12),Text(_status,textAlign:TextAlign.center),
            if(_failed)TextButton.icon(onPressed:()=>unawaited(_prepare()),icon:const Icon(Icons.refresh),label:const Text('Retry')),
            if(!_failed)TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Cancel')),
          ])))),
        if(playable&&c!=null)ValueListenableBuilder<VideoPlayerValue>(valueListenable:c,builder:(_,value,__)=>
          Column(children:[if(value.isBuffering)const LinearProgressIndicator(),VideoProgressIndicator(c,allowScrubbing:true),
            IconButton(icon:Icon(value.isPlaying?Icons.pause:Icons.play_arrow),onPressed:()=>value.isPlaying?c.pause():c.play())])),
        if(_verified?.downloadable==true&&FirebaseAuth.instance.currentUser!=null)
          TextButton.icon(onPressed:_downloadStarted?null:()=>unawaited(_download()),icon:const Icon(Icons.download),label:const Text('Download')),
        Text(widget.film.credit+' · '+widget.film.license,textAlign:TextAlign.center),
        Wrap(children:[
          TextButton(onPressed:()=>_mayaOpenOfficialLink(context,Uri.parse(widget.film.page)),child:const Text('Source & credits')),
          TextButton(onPressed:()=>_mayaOpenOfficialLink(context,Uri.parse(widget.film.licenseUrl)),child:const Text('License')),
        ]),
      ])),
    );
  }
}


Future<void> _mayaOpenVerifiedPremiere(BuildContext context, Map<String,dynamic> row, String uid) async {
  if(FirebaseAuth.instance.currentUser?.uid!=uid)return;
  if(row['draft']==true){
    final link=Uri.tryParse(row['messageUrl']?.toString()??'');
    final allowed=link!=null&&link.scheme=='https'&&link.host=='t.me'&&!link.hasPort&&link.userInfo.isEmpty&&!link.hasQuery&&!link.hasFragment&&RegExp(r'^/c/[1-9][0-9]{4,15}/[1-9][0-9]{0,15}$').hasMatch(link.path);
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(uid:uid,
      messageUrl:allowed?link.toString():'',title:row['title']?.toString()??'Telegram',videosOnly:true)));
    return;
  }
  if(row['playbackAvailable']!=true)return;
  try {
    final user=FirebaseAuth.instance.currentUser;
    if(user==null||user.uid!=uid)return;
    final token=await user.getIdToken();
    if(token==null)return;
    final endpoint=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'playback':row['id'] as String});
    final response=await http.get(endpoint,headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:18));
    if(!context.mounted||FirebaseAuth.instance.currentUser?.uid!=uid)return;
    if(response.statusCode!=200||response.bodyBytes.length>16384)throw StateError('Source unavailable');
    final data=jsonDecode(response.body);
    if(data is Map&&data['success']==true&&data['playbackMode']=='telegram'){
      final message=Uri.tryParse(data['messageUrl']?.toString()??'');
      final invite=Uri.tryParse(data['inviteLink']?.toString()??'');
      bool valid(Uri? u,RegExp path)=>u!=null&&u.scheme=='https'&&u.host=='t.me'&&!u.hasPort&&u.userInfo.isEmpty&&!u.hasQuery&&!u.hasFragment&&path.hasMatch(u.path);
      if(!valid(message,RegExp(r'^/c/[1-9][0-9]{4,15}/[1-9][0-9]{0,15}
    if(url==null||url.scheme!='https'||url.host!='www.mayajaal.online'||url.hasPort||url.userInfo.isNotEmpty||url.hasFragment||
       !RegExp(r'^/v/[a-f0-9]{8}$').hasMatch(url.path)||url.queryParametersAll.length!=1||
       url.queryParametersAll['t']?.length!=1||!RegExp(r'^\d{9,12}\.[a-f0-9]{6,64}$').hasMatch(url.queryParameters['t']??''))throw StateError('Invalid link');
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_mayaLinkScreen(url.toString())));
  }catch(_){
    if(context.mounted&&FirebaseAuth.instance.currentUser?.uid==uid){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Video source unavailable. Refresh and try again.')));
    }
  }
}

class _MayaTelegramCinemaCatalog extends StatefulWidget {
  const _MayaTelegramCinemaCatalog();
  @override
  State<_MayaTelegramCinemaCatalog> createState() => _MayaTelegramCinemaCatalogState();
}

class _MayaTelegramCinemaCatalogState extends State<_MayaTelegramCinemaCatalog> {
  final _search = TextEditingController();
  final _rows = <Map<String, dynamic>>[];
  String _category = 'all', _error = '';
  bool _loading = true;
  bool _ownerAvailable = false, _ownerPreview = false;
  String _catalogStatus = '';
  Timer? _autoRefresh;
  int _generation = 0;
  int? _nextPage;
  Timer? _debounce;
  StreamSubscription<User?>? _catalogAuth;
  String? _catalogUid;

  @override
  void initState() {
    super.initState();
    _catalogUid = FirebaseAuth.instance.currentUser?.uid;
    _catalogAuth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == _catalogUid) return;
      _catalogUid = user?.uid;
      setState(() {
        _rows.clear();
        _ownerAvailable = false;
        _ownerPreview = false;
        _category = 'all';
        _search.clear();
      });
      unawaited(_load());
    });
    unawaited(_load());
    _autoRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_loading && _search.text.isEmpty &&
          _rows.length <= 60) unawaited(_load(quiet: true));
    });
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _autoRefresh?.cancel();
    unawaited(_catalogAuth?.cancel());
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false, bool quiet = false}) async {
    if (more && (_loading || _nextPage == null)) return;
    final page = more ? _nextPage! : 1;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = '';
      _catalogStatus = '';
      if (!more && !quiet) {
        _rows.clear();
        _nextPage = null;
      }
    });
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      if (token == null) throw StateError('Sign in required');
      Future<http.Response> request(bool owner)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{
        'category':_category,'q':_search.text.trim(),'page':'$page',
        if(owner)'view':'owner' else 'ready':'1',if(!owner)'sort':'release',
      }),headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
      // Everyone starts with the same public, reviewed catalog. Owner preview is explicit.
      final response=await request(_ownerPreview);
      if (response.statusCode != 200 || response.bodyBytes.length > 512 * 1024) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _loading = false;
          if ((!quiet && !more) || response.statusCode == 401 || response.statusCode == 403) {
            _rows.clear();
            _nextPage = null;
          }
          _error = switch (response.statusCode) {
            401 => 'Catalog login not accepted. Sign in with your MayaJaal Google account.',
            403 => 'Private preview is not permitted for this account. Check the configured owner UID.',
            404 => 'Catalog API route not found.',
            503 => 'Catalog server cannot read the data. Refresh or contact support.',
            _ => 'Catalog request unsuccessful (HTTP ' + response.statusCode.toString() + ').',
          };
          if (response.statusCode == 403) _ownerAvailable = false;
        });
        return;
      }
      final data = jsonDecode(response.body);
      if (data is! Map || data['success'] != true || data['items'] is! List) {
        throw StateError('Catalog unavailable');
      }
      if (!mounted || generation != _generation) return;
      if (FirebaseAuth.instance.currentUser?.uid != user?.uid) {
        throw StateError('Account changed');
      }
      if (_ownerPreview && data['ownerPreview']!=true) throw StateError('Owner preview not authorized');
      final rows = (data['items'] as List).whereType<Map>().where((row) =>
        (_ownerPreview ? row['draft']==true : row['draft']!=true&&row['playbackAvailable']==true) && row['id'] is String && row['title'] is String &&
        (_category=='all'||row['category']==_category))
        .map((row) => Map<String, dynamic>.from(row)).toList();
      setState(() {
        _ownerAvailable = data['ownerPreviewAvailable'] == true;
        if (!more) _rows.clear();
        final ids = _rows.map((row) => row['id']).toSet();
        _rows.addAll(rows.where((row) => ids.add(row['id'])));
        final next = data['nextPage'];
        _nextPage = next is int && next > page ? next : null;
        _loading = false;
        _catalogStatus = _ownerPreview
            ? 'Private preview connected · ' + (data['total'] ?? _rows.length).toString() + ' imported records'
            : 'Published catalog · ' + _rows.length.toString() + ' loaded';
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if ((!quiet && !more) || FirebaseAuth.instance.currentUser?.uid != _catalogUid) {
          _rows.clear();
          _nextPage = null;
        }
        _error = 'Catalog connection failed. Check your internet connection and retry.';
        _loading = false;
      });
    }
  }

  String _duration(dynamic seconds) {
    final n = seconds is num ? seconds.toInt().clamp(0, 86400).toInt() : 0;
    return (n ~/ 3600).toString() + 'h ' + ((n % 3600) ~/ 60).toString() + 'm';
  }

  String? _seriesKey(Map<String, dynamic> row) {
    final name = row['seriesTitle'];
    if (name is! String || name.trim().isEmpty ||
        !const {'series', 'anime'}.contains(row['category'])) return null;
    return jsonEncode([row['category'], name.trim().toLowerCase(), row['year'] ?? 0]);
  }

  String _episodeLabel(Map<String, dynamic> row) {
    final first = row['episodeStart'];
    final last = row['episodeEnd'];
    if (first is! int) return row['title'] as String;
    if (last is int && last > first) return 'Episodes $first–$last (combined)';
    return 'Episode $first';
  }

  String _details(Map<String, dynamic> row) {
    final bytes = row['size'];
    final size = bytes is num && bytes > 0
        ? (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MiB' : '';
    final quality = row['quality'];
    return [
      if (quality is String && quality.isNotEmpty) quality,
      _duration(row['duration']),
      if (size.isNotEmpty) size,
    ].join(' · ');
  }

  Future<void> _openTelegramNative(Map<String,dynamic> row) async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null||uid!=_catalogUid)return;
    await _mayaOpenVerifiedPremiere(context,row,uid);
  }

  List<Widget> _catalogCards(BuildContext context) {
    final widgets=<Widget>[];
    final cards=<Widget>[];
    String? previousGroup;
    int? previousSeason;
    void flush(){
      if(cards.isEmpty)return;
      widgets.add(SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[for(final card in cards) Padding(padding:const EdgeInsets.only(right:12),child:card)])));
      cards.clear();
    }
    final available=MediaQuery.sizeOf(context).width-24;
    final width=available<248?((available-12)/2).clamp(72.0,118.0).toDouble():118.0;
    final height=width*161/118;
    String? previousCategory;
    final ordered=[for(final kind in const ['movies','series','anime','video']) ..._rows.where((row)=>row['category']==kind)];
    for(final row in ordered){
      final category=row['category'] as String;
      if(category!=previousCategory){
        flush();previousGroup=null;previousSeason=null;previousCategory=category;
        final label=switch(category){'movies'=>'Movies','series'=>'Web Series','anime'=>'Anime',_=>'Videos'};
        widgets.add(Padding(padding:const EdgeInsets.fromLTRB(0,18,0,12),child:Text(label,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800))));
      }
      final group=_seriesKey(row);
      final season=row['season'] is int?row['season'] as int:null;
      if(group!=previousGroup||(group!=null&&season!=previousSeason)){
        flush();
        if(group!=null&&group!=previousGroup)widgets.add(Padding(
          padding:const EdgeInsets.fromLTRB(4,18,4,8),
          child:Text(row['seriesTitle'] as String,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))));
        if(group!=null)widgets.add(Padding(padding:const EdgeInsets.fromLTRB(4,4,4,10),
          child:Text(season==null?'Season unspecified':'Season '+season.toString(),style:const TextStyle(color:Colors.white60,fontSize:13))));
      }
      final id=row['id'] as String,version=row['thumbnailVersion']?.toString()??'0';
      cards.add(SizedBox(key:ValueKey(id),width:width,child:InkWell(
        onTap:()=>_openTelegramNative(row),borderRadius:BorderRadius.circular(13),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:width,height:height,child:Stack(fit:StackFit.expand,children:[
            const ColoredBox(color:AppThemes.kCardBg),
            if(row['thumbnailAvailable']==true&&_catalogUid!=null)
              _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_catalogUid,id,row['draft'],version])),
                uid:_catalogUid!,id:id,version:version,ownerPreview:row['draft']==true,width:width,height:height)
            else const Center(child:Icon(Icons.movie_outlined,color:Colors.white38,size:32)),
            const Positioned(right:8,bottom:8,child:Icon(Icons.play_circle_fill,color:Colors.white,size:27,shadows:[Shadow(color:Colors.black,blurRadius:8)])),
          ]))),
          const SizedBox(height:7),
          Text(group==null?row['title'] as String:_episodeLabel(row),maxLines:2,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
          if(row['releaseDate'] is String) Text(row['releaseDate'] as String,style:const TextStyle(fontSize:10,color:Colors.white70)),
          const SizedBox(height:4),
          Text(_details(row),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,color:Colors.white54)),
          if(row['draft']==true)const Text('Private preview',style:TextStyle(fontSize:10,color:AppThemes.kDimGreen)),
        ]),
      )));
      previousGroup=group;previousSeason=season;
    }
    flush();
    return widgets;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppThemes.kBg,
    appBar: AppBar(title: const MayaBrandTitle(section: 'Premiere'), actions: [
      IconButton(
        tooltip: 'Connect Telegram',
        icon: const Icon(Icons.login_rounded),
        onPressed: () {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid == null || uid != _catalogUid) return;
          Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
            MayaTelegramNativeScreen(uid: uid)));
        },
      ),
      IconButton(tooltip: 'Refresh catalog', icon: const Icon(Icons.refresh),
        onPressed: () => unawaited(_load())),
    ]),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(controller: _search, maxLength: 200,
          decoration: const InputDecoration(hintText: 'Search movies, series or anime',
            prefixIcon: Icon(Icons.search), counterText: ''),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 350), () {
              if (mounted) unawaited(_load());
            });
          }),
      ),
      SingleChildScrollView(scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final item in const [('all','All'),('movies','Movies'),
            ('series','Web Series'),('anime','Anime'),('video','Videos')])
            Padding(padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(item.$2), selected: _category == item.$1,
                onSelected: (_) {
                  setState(() => _category = item.$1);
                  unawaited(_load());
                })),
        ]),
      ),
      Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),child:OutlinedButton.icon(
        icon:const Icon(Icons.video_library_outlined),label:const Text('My Telegram channel videos'),
        onPressed:(){
          final uid=FirebaseAuth.instance.currentUser?.uid;
          if(uid==null||uid!=_catalogUid)return;
          Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(uid:uid,videosOnly:true)));
        })),
      if (_ownerAvailable) Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:TextButton.icon(
        icon:Icon(_ownerPreview?Icons.public:Icons.lock_outline),
        label:Text(_ownerPreview?'View public Premiere':'Owner preview (private)'),
        onPressed:_loading?null:(){
          setState(()=>_ownerPreview=!_ownerPreview);
          unawaited(_load());
        })),
      if (_loading) const LinearProgressIndicator(),
      if (_catalogStatus.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text(_catalogStatus, style: const TextStyle(fontSize: 12, color: Colors.white60))),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(_error)),
      Expanded(child: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12), children: [
          if (_rows.isEmpty && !_loading && _error.isEmpty)
            Padding(padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Text('No verified playable titles on this page.'),
                const SizedBox(height: 8),
                const Text('Your own Telegram channels are available separately after you connect your Telegram account.'),
                TextButton.icon(icon: const Icon(Icons.login), label: const Text('Connect Telegram'),
                  onPressed: () {
                    final uid = FirebaseAuth.instance.currentUser?.uid;
                    if (uid == null || uid != _catalogUid) return;
                    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => MayaTelegramNativeScreen(uid: uid)));
                  }),
              ])),
          ..._catalogCards(context),
          if (_nextPage != null)
            TextButton(onPressed: _loading ? null : () => unawaited(_load(more: true)),
              child: const Text('Load more')),
        ]),
      )),
    ]),
  );
}

// Home uses published catalog records only; private previews remain owner-only.
class _MayaPremiereShelf extends StatefulWidget {
  final bool active;
  const _MayaPremiereShelf({this.active=true});
  @override State<_MayaPremiereShelf> createState()=>_MayaPremiereShelfState();
}
class _MayaPremiereShelfState extends State<_MayaPremiereShelf> with WidgetsBindingObserver {
  final _scroll=ScrollController();
  List<Map<String,dynamic>> _items=[];
  StreamSubscription<User?>? _auth;
  Timer? _refresh,_motion;
  String? _uid;
  bool _busy=false,_foreground=true,_touching=false,_reduce=false;
  int _generation=0;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _uid=FirebaseAuth.instance.currentUser?.uid;
    _auth=FirebaseAuth.instance.authStateChanges().listen((user){
      if(!mounted||user?.uid==_uid)return;
      _generation++;_busy=false;
      setState((){_uid=user?.uid;_items=[];});
      unawaited(_load());
    });
    unawaited(_load());
    _refresh=Timer.periodic(const Duration(seconds:30),(_){
      if(widget.active&&_foreground)unawaited(_load());
    });
    _motion=Timer.periodic(const Duration(milliseconds:40),(_){
      if(!mounted||!widget.active||!_foreground||_touching||_reduce||
          !(ModalRoute.of(context)?.isCurrent??false)||!_scroll.hasClients)return;
      final p=_scroll.position;
      if(!p.hasContentDimensions||p.maxScrollExtent<=0||p.isScrollingNotifier.value)return;
      if(_items.length<2)return;
      final cycle=_items.length*112.0;
      // Decreasing the scroll offset moves posters from left to right.
      // Repeated identical cycles make the wrap visually continuous.
      if(p.maxScrollExtent<cycle*2)return;
      final x=p.pixels<=1.0?cycle+p.pixels-1.0:p.pixels-1.0;
      _scroll.jumpTo(x.clamp(0.0,p.maxScrollExtent).toDouble());
    });
  }
  @override void didChangeDependencies(){super.didChangeDependencies();_reduce=MediaQuery.of(context).disableAnimations;}
  @override void didUpdateWidget(covariant _MayaPremiereShelf oldWidget){
    super.didUpdateWidget(oldWidget);if(widget.active&&!oldWidget.active)unawaited(_load());
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){_foreground=state==AppLifecycleState.resumed;if(_foreground&&widget.active)unawaited(_load());}
  Future<void> _load()async{
    if(_busy||!mounted||_uid==null)return;
    final generation=++_generation,uid=_uid;
    _busy=true;
    try{
      final user=FirebaseAuth.instance.currentUser;
      final token=await user?.getIdToken();
      if(token==null||user?.uid!=uid)return;
      Future<http.Response> getPage(Map<String,String> query)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',query),
        headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
      // Use the public feed for every account, including the owner. An empty
      // verification batch does not mean there are no playable later entries.
      final seen=<String>{};
      final rows=<Map<String,dynamic>>[];
      int? page=1;
      for(var attempt=0;attempt<4&&page!=null&&rows.length<12;attempt++){
        final current=page;
        final response=await getPage({'category':'all','page':'$current','ready':'1','sort':'release'});
        if(!mounted||generation!=_generation||FirebaseAuth.instance.currentUser?.uid!=uid)return;
        if(response.statusCode==401||response.statusCode==403){setState(()=>_items=[]);return;}
        if(response.statusCode!=200||response.bodyBytes.length>512*1024)return;
        final data=jsonDecode(response.body);
        if(data is! Map||data['success']!=true||data['items'] is! List||data['ownerPreview']==true)return;
        rows.addAll((data['items'] as List).whereType<Map>().where((row)=>row['draft']!=true&&row['playbackAvailable']==true&&row['id'] is String&&row['title'] is String&&seen.add(row['id'] as String)).map((row)=>Map<String,dynamic>.from(row)));
        final next=data['nextPage'];
        page=next is int&&next>current?next:null;
      }
      setState(()=>_items=rows.take(12).toList());
    }catch(_){}finally{if(generation==_generation)_busy=false;}
  }
  void _open([Map<String,dynamic>? row]){
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(row!=null&&uid!=null&&uid==_uid){
      unawaited(_mayaOpenVerifiedPremiere(context,row,uid));
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const _MayaTelegramCinemaCatalog()));
  }
  @override void dispose(){_generation++;_motion?.cancel();_refresh?.cancel();unawaited(_auth?.cancel());_scroll.dispose();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override Widget build(BuildContext context){
    if(_uid!=FirebaseAuth.instance.currentUser?.uid)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(14,8,14,12),child:Material(
      color:AppThemes.kCardBg,borderRadius:BorderRadius.circular(16),
      clipBehavior:Clip.antiAlias,
      child:SizedBox(height:_items.isEmpty?82:178,child:Column(children:[
        SizedBox(height:35,child:InkWell(onTap:()=>_open(),child:Padding(
          padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
            const Icon(Icons.auto_awesome_rounded,color:AppThemes.kGreen,size:15),
            const SizedBox(width:7),
            const Expanded(child:Text('MayaJaal Premiere',maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:14,fontWeight:FontWeight.w800,letterSpacing:-.2))),
            const Text('View all',style:TextStyle(fontSize:11,color:AppThemes.kDimGreen)),
            const SizedBox(width:4),const Icon(Icons.chevron_right_rounded,size:16,color:AppThemes.kDimGreen),
          ]),
        ))),
        if(_items.isEmpty) Expanded(child:InkWell(onTap:()=>_open(),child:const Center(
          child:Text('No verified releases available yet',style:TextStyle(fontSize:12,color:Colors.white60))))),
        if(_items.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(12,0,12,4),child:Align(alignment:Alignment.centerLeft,child:Text('TOP 12 · LATEST VERIFIED RELEASES',style:const TextStyle(color:AppThemes.kDimGreen,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:.6)))),
        if(_items.isNotEmpty) Expanded(child:LayoutBuilder(builder:(context,box){
          final repeat=_items.length<2?1:(box.maxWidth/(_items.length*112)).ceil()+4;
          return Listener(
            onPointerDown:(_)=>_touching=true,onPointerUp:(_)=>_touching=false,onPointerCancel:(_)=>_touching=false,
            child:ListView.builder(controller:_scroll,scrollDirection:Axis.horizontal,
              padding:const EdgeInsets.only(left:10,right:10,bottom:7),itemExtent:112,
              itemCount:_items.length*repeat,itemBuilder:(context,index){
                final row=_items[index%_items.length];final id=row['id'] as String;final version=row['thumbnailVersion']?.toString()??'0';
                return AnimatedBuilder(animation:_scroll,builder:(context,child){
                  final offset=_scroll.hasClients?_scroll.offset:0.0;
                  final x=index*112.0-offset;
                  final wave=math.sin(x/85.0);
                  final transform=Matrix4.identity()..setEntry(3,2,.0015)..translate(0.0,wave*5.0)..rotateY(wave*.20)..scale(0.94+wave*.035);
                  return Transform(transform:transform,alignment:Alignment.center,child:child);
                },child:Padding(padding:const EdgeInsets.only(right:8),child:Tooltip(message:row['title'] as String,child:InkWell(
                  onTap:()=>_open(row),borderRadius:BorderRadius.circular(8),
                  child:ClipRRect(borderRadius:BorderRadius.circular(8),child:Stack(fit:StackFit.expand,children:[
                    const ColoredBox(color:AppThemes.kBg),
                    if(row['thumbnailAvailable']==true&&_uid!=null)
                      _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_uid,id,version,index])),uid:_uid!,id:id,version:version,ownerPreview:row['draft']==true,width:104,height:116,fit:BoxFit.contain)
                    else const Center(child:Icon(Icons.movie_outlined,color:Colors.white38,size:20)),
                    const Positioned(bottom:3,right:3,child:Icon(Icons.play_circle_fill,color:Colors.white,size:15,shadows:[Shadow(color:Colors.black,blurRadius:5)])),
                  ])),
                ))));
              }),
          );
        })),
      ])),
    ));
  }
}

class _MayaOwnerCatalogThumb extends StatefulWidget {
  const _MayaOwnerCatalogThumb({super.key, required this.uid,
    required this.id, required this.version, required this.ownerPreview,this.width=86,this.height=56,this.fit=BoxFit.contain});
  final String uid, id, version;
  final bool ownerPreview;
  final double width,height;
  final BoxFit fit;
  @override
  State<_MayaOwnerCatalogThumb> createState() => _MayaOwnerCatalogThumbState();
}

class _MayaOwnerCatalogThumbState extends State<_MayaOwnerCatalogThumb> {
  late final Future<Uint8List?> _image = _fetch();
  final _client = http.Client();
  Future<Uint8List?> _fetch() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.uid != widget.uid) return null;
      final token = await user.getIdToken();
      if (token == null || !mounted ||
          FirebaseAuth.instance.currentUser?.uid != widget.uid) return null;
      final request = http.Request('GET', Uri.https('www.mayajaal.online',
          '/api/telegram-cinema/catalog', {
        if (widget.ownerPreview) 'view': 'owner',
        'thumbnail': widget.id, 'v': widget.version,
      }))..followRedirects = false;
      request.headers['Authorization'] = 'Bearer $token';
      final result = await _client.send(request).timeout(const Duration(seconds: 20));
      if (result.statusCode != 200 ||
          !(result.headers['content-type'] ?? '').startsWith('image/') ||
          (result.contentLength ?? 0) > 1024 * 1024) return null;
      final bytes = <int>[];
      await for (final chunk in result.stream.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > 1024 * 1024) return null;
        bytes.addAll(chunk);
      }
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != widget.uid) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    } finally {
      _client.close();
    }
  }
  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width, height: widget.height,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<Uint8List?>(
        future: _image,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null || FirebaseAuth.instance.currentUser?.uid != widget.uid) {
            return const Icon(Icons.movie_outlined);
          }
          return Image.memory(data, fit: widget.fit,
            errorBuilder: (_, __, ___) => const Icon(Icons.movie_outlined));
        },
      ),
    ),
  );
}
)))throw StateError('Invalid Telegram source');
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(uid:uid,messageUrl:message.toString(),
        inviteLink:valid(invite,RegExp(r'^/(?:\+|joinchat/)[A-Za-z0-9_-]{8,128}
    if(url==null||url.scheme!='https'||url.host!='www.mayajaal.online'||url.hasPort||url.userInfo.isNotEmpty||url.hasFragment||
       !RegExp(r'^/v/[a-f0-9]{8}$').hasMatch(url.path)||url.queryParametersAll.length!=1||
       url.queryParametersAll['t']?.length!=1||!RegExp(r'^\d{9,12}\.[a-f0-9]{6,64}$').hasMatch(url.queryParameters['t']??''))throw StateError('Invalid link');
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_mayaLinkScreen(url.toString())));
  }catch(_){
    if(context.mounted&&FirebaseAuth.instance.currentUser?.uid==uid){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Video source unavailable. Refresh and try again.')));
    }
  }
}

class _MayaTelegramCinemaCatalog extends StatefulWidget {
  const _MayaTelegramCinemaCatalog();
  @override
  State<_MayaTelegramCinemaCatalog> createState() => _MayaTelegramCinemaCatalogState();
}

class _MayaTelegramCinemaCatalogState extends State<_MayaTelegramCinemaCatalog> {
  final _search = TextEditingController();
  final _rows = <Map<String, dynamic>>[];
  String _category = 'all', _error = '';
  bool _loading = true;
  bool _ownerAvailable = false, _ownerPreview = false;
  String _catalogStatus = '';
  Timer? _autoRefresh;
  int _generation = 0;
  int? _nextPage;
  Timer? _debounce;
  StreamSubscription<User?>? _catalogAuth;
  String? _catalogUid;

  @override
  void initState() {
    super.initState();
    _catalogUid = FirebaseAuth.instance.currentUser?.uid;
    _catalogAuth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == _catalogUid) return;
      _catalogUid = user?.uid;
      setState(() {
        _rows.clear();
        _ownerAvailable = false;
        _ownerPreview = false;
        _category = 'all';
        _search.clear();
      });
      unawaited(_load());
    });
    unawaited(_load());
    _autoRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_loading && _search.text.isEmpty &&
          _rows.length <= 60) unawaited(_load(quiet: true));
    });
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _autoRefresh?.cancel();
    unawaited(_catalogAuth?.cancel());
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false, bool quiet = false}) async {
    if (more && (_loading || _nextPage == null)) return;
    final page = more ? _nextPage! : 1;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = '';
      _catalogStatus = '';
      if (!more && !quiet) {
        _rows.clear();
        _nextPage = null;
      }
    });
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      if (token == null) throw StateError('Sign in required');
      Future<http.Response> request(bool owner)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{
        'category':_category,'q':_search.text.trim(),'page':'$page',
        if(owner)'view':'owner' else 'ready':'1',if(!owner)'sort':'release',
      }),headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
      // Everyone starts with the same public, reviewed catalog. Owner preview is explicit.
      final response=await request(_ownerPreview);
      if (response.statusCode != 200 || response.bodyBytes.length > 512 * 1024) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _loading = false;
          if ((!quiet && !more) || response.statusCode == 401 || response.statusCode == 403) {
            _rows.clear();
            _nextPage = null;
          }
          _error = switch (response.statusCode) {
            401 => 'Catalog login not accepted. Sign in with your MayaJaal Google account.',
            403 => 'Private preview is not permitted for this account. Check the configured owner UID.',
            404 => 'Catalog API route not found.',
            503 => 'Catalog server cannot read the data. Refresh or contact support.',
            _ => 'Catalog request unsuccessful (HTTP ' + response.statusCode.toString() + ').',
          };
          if (response.statusCode == 403) _ownerAvailable = false;
        });
        return;
      }
      final data = jsonDecode(response.body);
      if (data is! Map || data['success'] != true || data['items'] is! List) {
        throw StateError('Catalog unavailable');
      }
      if (!mounted || generation != _generation) return;
      if (FirebaseAuth.instance.currentUser?.uid != user?.uid) {
        throw StateError('Account changed');
      }
      if (_ownerPreview && data['ownerPreview']!=true) throw StateError('Owner preview not authorized');
      final rows = (data['items'] as List).whereType<Map>().where((row) =>
        (_ownerPreview ? row['draft']==true : row['draft']!=true&&row['playbackAvailable']==true) && row['id'] is String && row['title'] is String &&
        (_category=='all'||row['category']==_category))
        .map((row) => Map<String, dynamic>.from(row)).toList();
      setState(() {
        _ownerAvailable = data['ownerPreviewAvailable'] == true;
        if (!more) _rows.clear();
        final ids = _rows.map((row) => row['id']).toSet();
        _rows.addAll(rows.where((row) => ids.add(row['id'])));
        final next = data['nextPage'];
        _nextPage = next is int && next > page ? next : null;
        _loading = false;
        _catalogStatus = _ownerPreview
            ? 'Private preview connected · ' + (data['total'] ?? _rows.length).toString() + ' imported records'
            : 'Published catalog · ' + _rows.length.toString() + ' loaded';
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if ((!quiet && !more) || FirebaseAuth.instance.currentUser?.uid != _catalogUid) {
          _rows.clear();
          _nextPage = null;
        }
        _error = 'Catalog connection failed. Check your internet connection and retry.';
        _loading = false;
      });
    }
  }

  String _duration(dynamic seconds) {
    final n = seconds is num ? seconds.toInt().clamp(0, 86400).toInt() : 0;
    return (n ~/ 3600).toString() + 'h ' + ((n % 3600) ~/ 60).toString() + 'm';
  }

  String? _seriesKey(Map<String, dynamic> row) {
    final name = row['seriesTitle'];
    if (name is! String || name.trim().isEmpty ||
        !const {'series', 'anime'}.contains(row['category'])) return null;
    return jsonEncode([row['category'], name.trim().toLowerCase(), row['year'] ?? 0]);
  }

  String _episodeLabel(Map<String, dynamic> row) {
    final first = row['episodeStart'];
    final last = row['episodeEnd'];
    if (first is! int) return row['title'] as String;
    if (last is int && last > first) return 'Episodes $first–$last (combined)';
    return 'Episode $first';
  }

  String _details(Map<String, dynamic> row) {
    final bytes = row['size'];
    final size = bytes is num && bytes > 0
        ? (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MiB' : '';
    final quality = row['quality'];
    return [
      if (quality is String && quality.isNotEmpty) quality,
      _duration(row['duration']),
      if (size.isNotEmpty) size,
    ].join(' · ');
  }

  Future<void> _openTelegramNative(Map<String,dynamic> row) async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null||uid!=_catalogUid)return;
    await _mayaOpenVerifiedPremiere(context,row,uid);
  }

  List<Widget> _catalogCards(BuildContext context) {
    final widgets=<Widget>[];
    final cards=<Widget>[];
    String? previousGroup;
    int? previousSeason;
    void flush(){
      if(cards.isEmpty)return;
      widgets.add(SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[for(final card in cards) Padding(padding:const EdgeInsets.only(right:12),child:card)])));
      cards.clear();
    }
    final available=MediaQuery.sizeOf(context).width-24;
    final width=available<248?((available-12)/2).clamp(72.0,118.0).toDouble():118.0;
    final height=width*161/118;
    String? previousCategory;
    final ordered=[for(final kind in const ['movies','series','anime','video']) ..._rows.where((row)=>row['category']==kind)];
    for(final row in ordered){
      final category=row['category'] as String;
      if(category!=previousCategory){
        flush();previousGroup=null;previousSeason=null;previousCategory=category;
        final label=switch(category){'movies'=>'Movies','series'=>'Web Series','anime'=>'Anime',_=>'Videos'};
        widgets.add(Padding(padding:const EdgeInsets.fromLTRB(0,18,0,12),child:Text(label,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800))));
      }
      final group=_seriesKey(row);
      final season=row['season'] is int?row['season'] as int:null;
      if(group!=previousGroup||(group!=null&&season!=previousSeason)){
        flush();
        if(group!=null&&group!=previousGroup)widgets.add(Padding(
          padding:const EdgeInsets.fromLTRB(4,18,4,8),
          child:Text(row['seriesTitle'] as String,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))));
        if(group!=null)widgets.add(Padding(padding:const EdgeInsets.fromLTRB(4,4,4,10),
          child:Text(season==null?'Season unspecified':'Season '+season.toString(),style:const TextStyle(color:Colors.white60,fontSize:13))));
      }
      final id=row['id'] as String,version=row['thumbnailVersion']?.toString()??'0';
      cards.add(SizedBox(key:ValueKey(id),width:width,child:InkWell(
        onTap:()=>_openTelegramNative(row),borderRadius:BorderRadius.circular(13),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:width,height:height,child:Stack(fit:StackFit.expand,children:[
            const ColoredBox(color:AppThemes.kCardBg),
            if(row['thumbnailAvailable']==true&&_catalogUid!=null)
              _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_catalogUid,id,row['draft'],version])),
                uid:_catalogUid!,id:id,version:version,ownerPreview:row['draft']==true,width:width,height:height)
            else const Center(child:Icon(Icons.movie_outlined,color:Colors.white38,size:32)),
            const Positioned(right:8,bottom:8,child:Icon(Icons.play_circle_fill,color:Colors.white,size:27,shadows:[Shadow(color:Colors.black,blurRadius:8)])),
          ]))),
          const SizedBox(height:7),
          Text(group==null?row['title'] as String:_episodeLabel(row),maxLines:2,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
          if(row['releaseDate'] is String) Text(row['releaseDate'] as String,style:const TextStyle(fontSize:10,color:Colors.white70)),
          const SizedBox(height:4),
          Text(_details(row),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,color:Colors.white54)),
          if(row['draft']==true)const Text('Private preview',style:TextStyle(fontSize:10,color:AppThemes.kDimGreen)),
        ]),
      )));
      previousGroup=group;previousSeason=season;
    }
    flush();
    return widgets;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppThemes.kBg,
    appBar: AppBar(title: const MayaBrandTitle(section: 'Premiere'), actions: [
      IconButton(
        tooltip: 'Connect Telegram',
        icon: const Icon(Icons.login_rounded),
        onPressed: () {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid == null || uid != _catalogUid) return;
          Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
            MayaTelegramNativeScreen(uid: uid)));
        },
      ),
      IconButton(tooltip: 'Refresh catalog', icon: const Icon(Icons.refresh),
        onPressed: () => unawaited(_load())),
    ]),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(controller: _search, maxLength: 200,
          decoration: const InputDecoration(hintText: 'Search movies, series or anime',
            prefixIcon: Icon(Icons.search), counterText: ''),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 350), () {
              if (mounted) unawaited(_load());
            });
          }),
      ),
      SingleChildScrollView(scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final item in const [('all','All'),('movies','Movies'),
            ('series','Web Series'),('anime','Anime'),('video','Videos')])
            Padding(padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(item.$2), selected: _category == item.$1,
                onSelected: (_) {
                  setState(() => _category = item.$1);
                  unawaited(_load());
                })),
        ]),
      ),
      Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),child:OutlinedButton.icon(
        icon:const Icon(Icons.video_library_outlined),label:const Text('My Telegram channel videos'),
        onPressed:(){
          final uid=FirebaseAuth.instance.currentUser?.uid;
          if(uid==null||uid!=_catalogUid)return;
          Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(uid:uid,videosOnly:true)));
        })),
      if (_ownerAvailable) Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:TextButton.icon(
        icon:Icon(_ownerPreview?Icons.public:Icons.lock_outline),
        label:Text(_ownerPreview?'View public Premiere':'Owner preview (private)'),
        onPressed:_loading?null:(){
          setState(()=>_ownerPreview=!_ownerPreview);
          unawaited(_load());
        })),
      if (_loading) const LinearProgressIndicator(),
      if (_catalogStatus.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text(_catalogStatus, style: const TextStyle(fontSize: 12, color: Colors.white60))),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(_error)),
      Expanded(child: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12), children: [
          if (_rows.isEmpty && !_loading && _error.isEmpty)
            Padding(padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Text('No verified playable titles on this page.'),
                const SizedBox(height: 8),
                const Text('Your own Telegram channels are available separately after you connect your Telegram account.'),
                TextButton.icon(icon: const Icon(Icons.login), label: const Text('Connect Telegram'),
                  onPressed: () {
                    final uid = FirebaseAuth.instance.currentUser?.uid;
                    if (uid == null || uid != _catalogUid) return;
                    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => MayaTelegramNativeScreen(uid: uid)));
                  }),
              ])),
          ..._catalogCards(context),
          if (_nextPage != null)
            TextButton(onPressed: _loading ? null : () => unawaited(_load(more: true)),
              child: const Text('Load more')),
        ]),
      )),
    ]),
  );
}

// Home uses published catalog records only; private previews remain owner-only.
class _MayaPremiereShelf extends StatefulWidget {
  final bool active;
  const _MayaPremiereShelf({this.active=true});
  @override State<_MayaPremiereShelf> createState()=>_MayaPremiereShelfState();
}
class _MayaPremiereShelfState extends State<_MayaPremiereShelf> with WidgetsBindingObserver {
  final _scroll=ScrollController();
  List<Map<String,dynamic>> _items=[];
  StreamSubscription<User?>? _auth;
  Timer? _refresh,_motion;
  String? _uid;
  bool _busy=false,_foreground=true,_touching=false,_reduce=false;
  int _generation=0;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _uid=FirebaseAuth.instance.currentUser?.uid;
    _auth=FirebaseAuth.instance.authStateChanges().listen((user){
      if(!mounted||user?.uid==_uid)return;
      _generation++;_busy=false;
      setState((){_uid=user?.uid;_items=[];});
      unawaited(_load());
    });
    unawaited(_load());
    _refresh=Timer.periodic(const Duration(seconds:30),(_){
      if(widget.active&&_foreground)unawaited(_load());
    });
    _motion=Timer.periodic(const Duration(milliseconds:40),(_){
      if(!mounted||!widget.active||!_foreground||_touching||_reduce||
          !(ModalRoute.of(context)?.isCurrent??false)||!_scroll.hasClients)return;
      final p=_scroll.position;
      if(!p.hasContentDimensions||p.maxScrollExtent<=0||p.isScrollingNotifier.value)return;
      if(_items.length<2)return;
      final cycle=_items.length*112.0;
      // Decreasing the scroll offset moves posters from left to right.
      // Repeated identical cycles make the wrap visually continuous.
      if(p.maxScrollExtent<cycle*2)return;
      final x=p.pixels<=1.0?cycle+p.pixels-1.0:p.pixels-1.0;
      _scroll.jumpTo(x.clamp(0.0,p.maxScrollExtent).toDouble());
    });
  }
  @override void didChangeDependencies(){super.didChangeDependencies();_reduce=MediaQuery.of(context).disableAnimations;}
  @override void didUpdateWidget(covariant _MayaPremiereShelf oldWidget){
    super.didUpdateWidget(oldWidget);if(widget.active&&!oldWidget.active)unawaited(_load());
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){_foreground=state==AppLifecycleState.resumed;if(_foreground&&widget.active)unawaited(_load());}
  Future<void> _load()async{
    if(_busy||!mounted||_uid==null)return;
    final generation=++_generation,uid=_uid;
    _busy=true;
    try{
      final user=FirebaseAuth.instance.currentUser;
      final token=await user?.getIdToken();
      if(token==null||user?.uid!=uid)return;
      Future<http.Response> getPage(Map<String,String> query)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',query),
        headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
      // Use the public feed for every account, including the owner. An empty
      // verification batch does not mean there are no playable later entries.
      final seen=<String>{};
      final rows=<Map<String,dynamic>>[];
      int? page=1;
      for(var attempt=0;attempt<4&&page!=null&&rows.length<12;attempt++){
        final current=page;
        final response=await getPage({'category':'all','page':'$current','ready':'1','sort':'release'});
        if(!mounted||generation!=_generation||FirebaseAuth.instance.currentUser?.uid!=uid)return;
        if(response.statusCode==401||response.statusCode==403){setState(()=>_items=[]);return;}
        if(response.statusCode!=200||response.bodyBytes.length>512*1024)return;
        final data=jsonDecode(response.body);
        if(data is! Map||data['success']!=true||data['items'] is! List||data['ownerPreview']==true)return;
        rows.addAll((data['items'] as List).whereType<Map>().where((row)=>row['draft']!=true&&row['playbackAvailable']==true&&row['id'] is String&&row['title'] is String&&seen.add(row['id'] as String)).map((row)=>Map<String,dynamic>.from(row)));
        final next=data['nextPage'];
        page=next is int&&next>current?next:null;
      }
      setState(()=>_items=rows.take(12).toList());
    }catch(_){}finally{if(generation==_generation)_busy=false;}
  }
  void _open([Map<String,dynamic>? row]){
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(row!=null&&uid!=null&&uid==_uid){
      unawaited(_mayaOpenVerifiedPremiere(context,row,uid));
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const _MayaTelegramCinemaCatalog()));
  }
  @override void dispose(){_generation++;_motion?.cancel();_refresh?.cancel();unawaited(_auth?.cancel());_scroll.dispose();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override Widget build(BuildContext context){
    if(_uid!=FirebaseAuth.instance.currentUser?.uid)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(14,8,14,12),child:Material(
      color:AppThemes.kCardBg,borderRadius:BorderRadius.circular(16),
      clipBehavior:Clip.antiAlias,
      child:SizedBox(height:_items.isEmpty?82:178,child:Column(children:[
        SizedBox(height:35,child:InkWell(onTap:()=>_open(),child:Padding(
          padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
            const Icon(Icons.auto_awesome_rounded,color:AppThemes.kGreen,size:15),
            const SizedBox(width:7),
            const Expanded(child:Text('MayaJaal Premiere',maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:14,fontWeight:FontWeight.w800,letterSpacing:-.2))),
            const Text('View all',style:TextStyle(fontSize:11,color:AppThemes.kDimGreen)),
            const SizedBox(width:4),const Icon(Icons.chevron_right_rounded,size:16,color:AppThemes.kDimGreen),
          ]),
        ))),
        if(_items.isEmpty) Expanded(child:InkWell(onTap:()=>_open(),child:const Center(
          child:Text('No verified releases available yet',style:TextStyle(fontSize:12,color:Colors.white60))))),
        if(_items.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(12,0,12,4),child:Align(alignment:Alignment.centerLeft,child:Text('TOP 12 · LATEST VERIFIED RELEASES',style:const TextStyle(color:AppThemes.kDimGreen,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:.6)))),
        if(_items.isNotEmpty) Expanded(child:LayoutBuilder(builder:(context,box){
          final repeat=_items.length<2?1:(box.maxWidth/(_items.length*112)).ceil()+4;
          return Listener(
            onPointerDown:(_)=>_touching=true,onPointerUp:(_)=>_touching=false,onPointerCancel:(_)=>_touching=false,
            child:ListView.builder(controller:_scroll,scrollDirection:Axis.horizontal,
              padding:const EdgeInsets.only(left:10,right:10,bottom:7),itemExtent:112,
              itemCount:_items.length*repeat,itemBuilder:(context,index){
                final row=_items[index%_items.length];final id=row['id'] as String;final version=row['thumbnailVersion']?.toString()??'0';
                return AnimatedBuilder(animation:_scroll,builder:(context,child){
                  final offset=_scroll.hasClients?_scroll.offset:0.0;
                  final x=index*112.0-offset;
                  final wave=math.sin(x/85.0);
                  final transform=Matrix4.identity()..setEntry(3,2,.0015)..translate(0.0,wave*5.0)..rotateY(wave*.20)..scale(0.94+wave*.035);
                  return Transform(transform:transform,alignment:Alignment.center,child:child);
                },child:Padding(padding:const EdgeInsets.only(right:8),child:Tooltip(message:row['title'] as String,child:InkWell(
                  onTap:()=>_open(row),borderRadius:BorderRadius.circular(8),
                  child:ClipRRect(borderRadius:BorderRadius.circular(8),child:Stack(fit:StackFit.expand,children:[
                    const ColoredBox(color:AppThemes.kBg),
                    if(row['thumbnailAvailable']==true&&_uid!=null)
                      _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_uid,id,version,index])),uid:_uid!,id:id,version:version,ownerPreview:row['draft']==true,width:104,height:116,fit:BoxFit.contain)
                    else const Center(child:Icon(Icons.movie_outlined,color:Colors.white38,size:20)),
                    const Positioned(bottom:3,right:3,child:Icon(Icons.play_circle_fill,color:Colors.white,size:15,shadows:[Shadow(color:Colors.black,blurRadius:5)])),
                  ])),
                ))));
              }),
          );
        })),
      ])),
    ));
  }
}

class _MayaOwnerCatalogThumb extends StatefulWidget {
  const _MayaOwnerCatalogThumb({super.key, required this.uid,
    required this.id, required this.version, required this.ownerPreview,this.width=86,this.height=56,this.fit=BoxFit.contain});
  final String uid, id, version;
  final bool ownerPreview;
  final double width,height;
  final BoxFit fit;
  @override
  State<_MayaOwnerCatalogThumb> createState() => _MayaOwnerCatalogThumbState();
}

class _MayaOwnerCatalogThumbState extends State<_MayaOwnerCatalogThumb> {
  late final Future<Uint8List?> _image = _fetch();
  final _client = http.Client();
  Future<Uint8List?> _fetch() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.uid != widget.uid) return null;
      final token = await user.getIdToken();
      if (token == null || !mounted ||
          FirebaseAuth.instance.currentUser?.uid != widget.uid) return null;
      final request = http.Request('GET', Uri.https('www.mayajaal.online',
          '/api/telegram-cinema/catalog', {
        if (widget.ownerPreview) 'view': 'owner',
        'thumbnail': widget.id, 'v': widget.version,
      }))..followRedirects = false;
      request.headers['Authorization'] = 'Bearer $token';
      final result = await _client.send(request).timeout(const Duration(seconds: 20));
      if (result.statusCode != 200 ||
          !(result.headers['content-type'] ?? '').startsWith('image/') ||
          (result.contentLength ?? 0) > 1024 * 1024) return null;
      final bytes = <int>[];
      await for (final chunk in result.stream.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > 1024 * 1024) return null;
        bytes.addAll(chunk);
      }
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != widget.uid) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    } finally {
      _client.close();
    }
  }
  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width, height: widget.height,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<Uint8List?>(
        future: _image,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null || FirebaseAuth.instance.currentUser?.uid != widget.uid) {
            return const Icon(Icons.movie_outlined);
          }
          return Image.memory(data, fit: widget.fit,
            errorBuilder: (_, __, ___) => const Icon(Icons.movie_outlined));
        },
      ),
    ),
  );
}
))?invite.toString():'',
        title:row['title']?.toString()??'Telegram',videosOnly:true)));
      return;
    }
    final url=data is Map&&data['success']==true&&data['playbackUrl'] is String?Uri.tryParse(data['playbackUrl'] as String):null;
    if(url==null||url.scheme!='https'||url.host!='www.mayajaal.online'||url.hasPort||url.userInfo.isNotEmpty||url.hasFragment||
       !RegExp(r'^/v/[a-f0-9]{8}$').hasMatch(url.path)||url.queryParametersAll.length!=1||
       url.queryParametersAll['t']?.length!=1||!RegExp(r'^\d{9,12}\.[a-f0-9]{6,64}$').hasMatch(url.queryParameters['t']??''))throw StateError('Invalid link');
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_mayaLinkScreen(url.toString())));
  }catch(_){
    if(context.mounted&&FirebaseAuth.instance.currentUser?.uid==uid){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Video source unavailable. Refresh and try again.')));
    }
  }
}

class _MayaTelegramCinemaCatalog extends StatefulWidget {
  const _MayaTelegramCinemaCatalog();
  @override
  State<_MayaTelegramCinemaCatalog> createState() => _MayaTelegramCinemaCatalogState();
}

class _MayaTelegramCinemaCatalogState extends State<_MayaTelegramCinemaCatalog> {
  final _search = TextEditingController();
  final _rows = <Map<String, dynamic>>[];
  String _category = 'all', _error = '';
  bool _loading = true;
  bool _ownerAvailable = false, _ownerPreview = false;
  String _catalogStatus = '';
  Timer? _autoRefresh;
  int _generation = 0;
  int? _nextPage;
  Timer? _debounce;
  StreamSubscription<User?>? _catalogAuth;
  String? _catalogUid;

  @override
  void initState() {
    super.initState();
    _catalogUid = FirebaseAuth.instance.currentUser?.uid;
    _catalogAuth = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == _catalogUid) return;
      _catalogUid = user?.uid;
      setState(() {
        _rows.clear();
        _ownerAvailable = false;
        _ownerPreview = false;
        _category = 'all';
        _search.clear();
      });
      unawaited(_load());
    });
    unawaited(_load());
    _autoRefresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && !_loading && _search.text.isEmpty &&
          _rows.length <= 60) unawaited(_load(quiet: true));
    });
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _autoRefresh?.cancel();
    unawaited(_catalogAuth?.cancel());
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false, bool quiet = false}) async {
    if (more && (_loading || _nextPage == null)) return;
    final page = more ? _nextPage! : 1;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = '';
      _catalogStatus = '';
      if (!more && !quiet) {
        _rows.clear();
        _nextPage = null;
      }
    });
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await user?.getIdToken();
      if (token == null) throw StateError('Sign in required');
      Future<http.Response> request(bool owner)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{
        'category':_category,'q':_search.text.trim(),'page':'$page',
        if(owner)'view':'owner' else 'ready':'1',if(!owner)'sort':'release',
      }),headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
      // Everyone starts with the same public, reviewed catalog. Owner preview is explicit.
      final response=await request(_ownerPreview);
      if (response.statusCode != 200 || response.bodyBytes.length > 512 * 1024) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _loading = false;
          if ((!quiet && !more) || response.statusCode == 401 || response.statusCode == 403) {
            _rows.clear();
            _nextPage = null;
          }
          _error = switch (response.statusCode) {
            401 => 'Catalog login not accepted. Sign in with your MayaJaal Google account.',
            403 => 'Private preview is not permitted for this account. Check the configured owner UID.',
            404 => 'Catalog API route not found.',
            503 => 'Catalog server cannot read the data. Refresh or contact support.',
            _ => 'Catalog request unsuccessful (HTTP ' + response.statusCode.toString() + ').',
          };
          if (response.statusCode == 403) _ownerAvailable = false;
        });
        return;
      }
      final data = jsonDecode(response.body);
      if (data is! Map || data['success'] != true || data['items'] is! List) {
        throw StateError('Catalog unavailable');
      }
      if (!mounted || generation != _generation) return;
      if (FirebaseAuth.instance.currentUser?.uid != user?.uid) {
        throw StateError('Account changed');
      }
      if (_ownerPreview && data['ownerPreview']!=true) throw StateError('Owner preview not authorized');
      final rows = (data['items'] as List).whereType<Map>().where((row) =>
        (_ownerPreview ? row['draft']==true : row['draft']!=true&&row['playbackAvailable']==true) && row['id'] is String && row['title'] is String &&
        (_category=='all'||row['category']==_category))
        .map((row) => Map<String, dynamic>.from(row)).toList();
      setState(() {
        _ownerAvailable = data['ownerPreviewAvailable'] == true;
        if (!more) _rows.clear();
        final ids = _rows.map((row) => row['id']).toSet();
        _rows.addAll(rows.where((row) => ids.add(row['id'])));
        final next = data['nextPage'];
        _nextPage = next is int && next > page ? next : null;
        _loading = false;
        _catalogStatus = _ownerPreview
            ? 'Private preview connected · ' + (data['total'] ?? _rows.length).toString() + ' imported records'
            : 'Published catalog · ' + _rows.length.toString() + ' loaded';
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if ((!quiet && !more) || FirebaseAuth.instance.currentUser?.uid != _catalogUid) {
          _rows.clear();
          _nextPage = null;
        }
        _error = 'Catalog connection failed. Check your internet connection and retry.';
        _loading = false;
      });
    }
  }

  String _duration(dynamic seconds) {
    final n = seconds is num ? seconds.toInt().clamp(0, 86400).toInt() : 0;
    return (n ~/ 3600).toString() + 'h ' + ((n % 3600) ~/ 60).toString() + 'm';
  }

  String? _seriesKey(Map<String, dynamic> row) {
    final name = row['seriesTitle'];
    if (name is! String || name.trim().isEmpty ||
        !const {'series', 'anime'}.contains(row['category'])) return null;
    return jsonEncode([row['category'], name.trim().toLowerCase(), row['year'] ?? 0]);
  }

  String _episodeLabel(Map<String, dynamic> row) {
    final first = row['episodeStart'];
    final last = row['episodeEnd'];
    if (first is! int) return row['title'] as String;
    if (last is int && last > first) return 'Episodes $first–$last (combined)';
    return 'Episode $first';
  }

  String _details(Map<String, dynamic> row) {
    final bytes = row['size'];
    final size = bytes is num && bytes > 0
        ? (bytes / (1024 * 1024)).toStringAsFixed(1) + ' MiB' : '';
    final quality = row['quality'];
    return [
      if (quality is String && quality.isNotEmpty) quality,
      _duration(row['duration']),
      if (size.isNotEmpty) size,
    ].join(' · ');
  }

  Future<void> _openTelegramNative(Map<String,dynamic> row) async {
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null||uid!=_catalogUid)return;
    await _mayaOpenVerifiedPremiere(context,row,uid);
  }

  List<Widget> _catalogCards(BuildContext context) {
    final widgets=<Widget>[];
    final cards=<Widget>[];
    String? previousGroup;
    int? previousSeason;
    void flush(){
      if(cards.isEmpty)return;
      widgets.add(SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[for(final card in cards) Padding(padding:const EdgeInsets.only(right:12),child:card)])));
      cards.clear();
    }
    final available=MediaQuery.sizeOf(context).width-24;
    final width=available<248?((available-12)/2).clamp(72.0,118.0).toDouble():118.0;
    final height=width*161/118;
    String? previousCategory;
    final ordered=[for(final kind in const ['movies','series','anime','video']) ..._rows.where((row)=>row['category']==kind)];
    for(final row in ordered){
      final category=row['category'] as String;
      if(category!=previousCategory){
        flush();previousGroup=null;previousSeason=null;previousCategory=category;
        final label=switch(category){'movies'=>'Movies','series'=>'Web Series','anime'=>'Anime',_=>'Videos'};
        widgets.add(Padding(padding:const EdgeInsets.fromLTRB(0,18,0,12),child:Text(label,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w800))));
      }
      final group=_seriesKey(row);
      final season=row['season'] is int?row['season'] as int:null;
      if(group!=previousGroup||(group!=null&&season!=previousSeason)){
        flush();
        if(group!=null&&group!=previousGroup)widgets.add(Padding(
          padding:const EdgeInsets.fromLTRB(4,18,4,8),
          child:Text(row['seriesTitle'] as String,style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))));
        if(group!=null)widgets.add(Padding(padding:const EdgeInsets.fromLTRB(4,4,4,10),
          child:Text(season==null?'Season unspecified':'Season '+season.toString(),style:const TextStyle(color:Colors.white60,fontSize:13))));
      }
      final id=row['id'] as String,version=row['thumbnailVersion']?.toString()??'0';
      cards.add(SizedBox(key:ValueKey(id),width:width,child:InkWell(
        onTap:()=>_openTelegramNative(row),borderRadius:BorderRadius.circular(13),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:width,height:height,child:Stack(fit:StackFit.expand,children:[
            const ColoredBox(color:AppThemes.kCardBg),
            if(row['thumbnailAvailable']==true&&_catalogUid!=null)
              _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_catalogUid,id,row['draft'],version])),
                uid:_catalogUid!,id:id,version:version,ownerPreview:row['draft']==true,width:width,height:height)
            else const Center(child:Icon(Icons.movie_outlined,color:Colors.white38,size:32)),
            const Positioned(right:8,bottom:8,child:Icon(Icons.play_circle_fill,color:Colors.white,size:27,shadows:[Shadow(color:Colors.black,blurRadius:8)])),
          ]))),
          const SizedBox(height:7),
          Text(group==null?row['title'] as String:_episodeLabel(row),maxLines:2,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
          if(row['releaseDate'] is String) Text(row['releaseDate'] as String,style:const TextStyle(fontSize:10,color:Colors.white70)),
          const SizedBox(height:4),
          Text(_details(row),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10,color:Colors.white54)),
          if(row['draft']==true)const Text('Private preview',style:TextStyle(fontSize:10,color:AppThemes.kDimGreen)),
        ]),
      )));
      previousGroup=group;previousSeason=season;
    }
    flush();
    return widgets;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppThemes.kBg,
    appBar: AppBar(title: const MayaBrandTitle(section: 'Premiere'), actions: [
      IconButton(
        tooltip: 'Connect Telegram',
        icon: const Icon(Icons.login_rounded),
        onPressed: () {
          final uid = FirebaseAuth.instance.currentUser?.uid;
          if (uid == null || uid != _catalogUid) return;
          Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
            MayaTelegramNativeScreen(uid: uid)));
        },
      ),
      IconButton(tooltip: 'Refresh catalog', icon: const Icon(Icons.refresh),
        onPressed: () => unawaited(_load())),
    ]),
    body: Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(controller: _search, maxLength: 200,
          decoration: const InputDecoration(hintText: 'Search movies, series or anime',
            prefixIcon: Icon(Icons.search), counterText: ''),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 350), () {
              if (mounted) unawaited(_load());
            });
          }),
      ),
      SingleChildScrollView(scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          for (final item in const [('all','All'),('movies','Movies'),
            ('series','Web Series'),('anime','Anime'),('video','Videos')])
            Padding(padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(item.$2), selected: _category == item.$1,
                onSelected: (_) {
                  setState(() => _category = item.$1);
                  unawaited(_load());
                })),
        ]),
      ),
      Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:4),child:OutlinedButton.icon(
        icon:const Icon(Icons.video_library_outlined),label:const Text('My Telegram channel videos'),
        onPressed:(){
          final uid=FirebaseAuth.instance.currentUser?.uid;
          if(uid==null||uid!=_catalogUid)return;
          Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(uid:uid,videosOnly:true)));
        })),
      if (_ownerAvailable) Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:TextButton.icon(
        icon:Icon(_ownerPreview?Icons.public:Icons.lock_outline),
        label:Text(_ownerPreview?'View public Premiere':'Owner preview (private)'),
        onPressed:_loading?null:(){
          setState(()=>_ownerPreview=!_ownerPreview);
          unawaited(_load());
        })),
      if (_loading) const LinearProgressIndicator(),
      if (_catalogStatus.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text(_catalogStatus, style: const TextStyle(fontSize: 12, color: Colors.white60))),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(_error)),
      Expanded(child: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12), children: [
          if (_rows.isEmpty && !_loading && _error.isEmpty)
            Padding(padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Text('No verified playable titles on this page.'),
                const SizedBox(height: 8),
                const Text('Your own Telegram channels are available separately after you connect your Telegram account.'),
                TextButton.icon(icon: const Icon(Icons.login), label: const Text('Connect Telegram'),
                  onPressed: () {
                    final uid = FirebaseAuth.instance.currentUser?.uid;
                    if (uid == null || uid != _catalogUid) return;
                    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => MayaTelegramNativeScreen(uid: uid)));
                  }),
              ])),
          ..._catalogCards(context),
          if (_nextPage != null)
            TextButton(onPressed: _loading ? null : () => unawaited(_load(more: true)),
              child: const Text('Load more')),
        ]),
      )),
    ]),
  );
}

// Home uses published catalog records only; private previews remain owner-only.
class _MayaPremiereShelf extends StatefulWidget {
  final bool active;
  const _MayaPremiereShelf({this.active=true});
  @override State<_MayaPremiereShelf> createState()=>_MayaPremiereShelfState();
}
class _MayaPremiereShelfState extends State<_MayaPremiereShelf> with WidgetsBindingObserver {
  final _scroll=ScrollController();
  List<Map<String,dynamic>> _items=[];
  StreamSubscription<User?>? _auth;
  Timer? _refresh,_motion;
  String? _uid;
  bool _busy=false,_foreground=true,_touching=false,_reduce=false;
  int _generation=0;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _uid=FirebaseAuth.instance.currentUser?.uid;
    _auth=FirebaseAuth.instance.authStateChanges().listen((user){
      if(!mounted||user?.uid==_uid)return;
      _generation++;_busy=false;
      setState((){_uid=user?.uid;_items=[];});
      unawaited(_load());
    });
    unawaited(_load());
    _refresh=Timer.periodic(const Duration(seconds:30),(_){
      if(widget.active&&_foreground)unawaited(_load());
    });
    _motion=Timer.periodic(const Duration(milliseconds:40),(_){
      if(!mounted||!widget.active||!_foreground||_touching||_reduce||
          !(ModalRoute.of(context)?.isCurrent??false)||!_scroll.hasClients)return;
      final p=_scroll.position;
      if(!p.hasContentDimensions||p.maxScrollExtent<=0||p.isScrollingNotifier.value)return;
      if(_items.length<2)return;
      final cycle=_items.length*112.0;
      // Decreasing the scroll offset moves posters from left to right.
      // Repeated identical cycles make the wrap visually continuous.
      if(p.maxScrollExtent<cycle*2)return;
      final x=p.pixels<=1.0?cycle+p.pixels-1.0:p.pixels-1.0;
      _scroll.jumpTo(x.clamp(0.0,p.maxScrollExtent).toDouble());
    });
  }
  @override void didChangeDependencies(){super.didChangeDependencies();_reduce=MediaQuery.of(context).disableAnimations;}
  @override void didUpdateWidget(covariant _MayaPremiereShelf oldWidget){
    super.didUpdateWidget(oldWidget);if(widget.active&&!oldWidget.active)unawaited(_load());
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){_foreground=state==AppLifecycleState.resumed;if(_foreground&&widget.active)unawaited(_load());}
  Future<void> _load()async{
    if(_busy||!mounted||_uid==null)return;
    final generation=++_generation,uid=_uid;
    _busy=true;
    try{
      final user=FirebaseAuth.instance.currentUser;
      final token=await user?.getIdToken();
      if(token==null||user?.uid!=uid)return;
      Future<http.Response> getPage(Map<String,String> query)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',query),
        headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
      // Use the public feed for every account, including the owner. An empty
      // verification batch does not mean there are no playable later entries.
      final seen=<String>{};
      final rows=<Map<String,dynamic>>[];
      int? page=1;
      for(var attempt=0;attempt<4&&page!=null&&rows.length<12;attempt++){
        final current=page;
        final response=await getPage({'category':'all','page':'$current','ready':'1','sort':'release'});
        if(!mounted||generation!=_generation||FirebaseAuth.instance.currentUser?.uid!=uid)return;
        if(response.statusCode==401||response.statusCode==403){setState(()=>_items=[]);return;}
        if(response.statusCode!=200||response.bodyBytes.length>512*1024)return;
        final data=jsonDecode(response.body);
        if(data is! Map||data['success']!=true||data['items'] is! List||data['ownerPreview']==true)return;
        rows.addAll((data['items'] as List).whereType<Map>().where((row)=>row['draft']!=true&&row['playbackAvailable']==true&&row['id'] is String&&row['title'] is String&&seen.add(row['id'] as String)).map((row)=>Map<String,dynamic>.from(row)));
        final next=data['nextPage'];
        page=next is int&&next>current?next:null;
      }
      setState(()=>_items=rows.take(12).toList());
    }catch(_){}finally{if(generation==_generation)_busy=false;}
  }
  void _open([Map<String,dynamic>? row]){
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(row!=null&&uid!=null&&uid==_uid){
      unawaited(_mayaOpenVerifiedPremiere(context,row,uid));
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const _MayaTelegramCinemaCatalog()));
  }
  @override void dispose(){_generation++;_motion?.cancel();_refresh?.cancel();unawaited(_auth?.cancel());_scroll.dispose();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override Widget build(BuildContext context){
    if(_uid!=FirebaseAuth.instance.currentUser?.uid)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(14,8,14,12),child:Material(
      color:AppThemes.kCardBg,borderRadius:BorderRadius.circular(16),
      clipBehavior:Clip.antiAlias,
      child:SizedBox(height:_items.isEmpty?82:178,child:Column(children:[
        SizedBox(height:35,child:InkWell(onTap:()=>_open(),child:Padding(
          padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
            const Icon(Icons.auto_awesome_rounded,color:AppThemes.kGreen,size:15),
            const SizedBox(width:7),
            const Expanded(child:Text('MayaJaal Premiere',maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(fontSize:14,fontWeight:FontWeight.w800,letterSpacing:-.2))),
            const Text('View all',style:TextStyle(fontSize:11,color:AppThemes.kDimGreen)),
            const SizedBox(width:4),const Icon(Icons.chevron_right_rounded,size:16,color:AppThemes.kDimGreen),
          ]),
        ))),
        if(_items.isEmpty) Expanded(child:InkWell(onTap:()=>_open(),child:const Center(
          child:Text('No verified releases available yet',style:TextStyle(fontSize:12,color:Colors.white60))))),
        if(_items.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(12,0,12,4),child:Align(alignment:Alignment.centerLeft,child:Text('TOP 12 · LATEST VERIFIED RELEASES',style:const TextStyle(color:AppThemes.kDimGreen,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:.6)))),
        if(_items.isNotEmpty) Expanded(child:LayoutBuilder(builder:(context,box){
          final repeat=_items.length<2?1:(box.maxWidth/(_items.length*112)).ceil()+4;
          return Listener(
            onPointerDown:(_)=>_touching=true,onPointerUp:(_)=>_touching=false,onPointerCancel:(_)=>_touching=false,
            child:ListView.builder(controller:_scroll,scrollDirection:Axis.horizontal,
              padding:const EdgeInsets.only(left:10,right:10,bottom:7),itemExtent:112,
              itemCount:_items.length*repeat,itemBuilder:(context,index){
                final row=_items[index%_items.length];final id=row['id'] as String;final version=row['thumbnailVersion']?.toString()??'0';
                return AnimatedBuilder(animation:_scroll,builder:(context,child){
                  final offset=_scroll.hasClients?_scroll.offset:0.0;
                  final x=index*112.0-offset;
                  final wave=math.sin(x/85.0);
                  final transform=Matrix4.identity()..setEntry(3,2,.0015)..translate(0.0,wave*5.0)..rotateY(wave*.20)..scale(0.94+wave*.035);
                  return Transform(transform:transform,alignment:Alignment.center,child:child);
                },child:Padding(padding:const EdgeInsets.only(right:8),child:Tooltip(message:row['title'] as String,child:InkWell(
                  onTap:()=>_open(row),borderRadius:BorderRadius.circular(8),
                  child:ClipRRect(borderRadius:BorderRadius.circular(8),child:Stack(fit:StackFit.expand,children:[
                    const ColoredBox(color:AppThemes.kBg),
                    if(row['thumbnailAvailable']==true&&_uid!=null)
                      _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_uid,id,version,index])),uid:_uid!,id:id,version:version,ownerPreview:row['draft']==true,width:104,height:116,fit:BoxFit.contain)
                    else const Center(child:Icon(Icons.movie_outlined,color:Colors.white38,size:20)),
                    const Positioned(bottom:3,right:3,child:Icon(Icons.play_circle_fill,color:Colors.white,size:15,shadows:[Shadow(color:Colors.black,blurRadius:5)])),
                  ])),
                ))));
              }),
          );
        })),
      ])),
    ));
  }
}

class _MayaOwnerCatalogThumb extends StatefulWidget {
  const _MayaOwnerCatalogThumb({super.key, required this.uid,
    required this.id, required this.version, required this.ownerPreview,this.width=86,this.height=56,this.fit=BoxFit.contain});
  final String uid, id, version;
  final bool ownerPreview;
  final double width,height;
  final BoxFit fit;
  @override
  State<_MayaOwnerCatalogThumb> createState() => _MayaOwnerCatalogThumbState();
}

class _MayaOwnerCatalogThumbState extends State<_MayaOwnerCatalogThumb> {
  late final Future<Uint8List?> _image = _fetch();
  final _client = http.Client();
  Future<Uint8List?> _fetch() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.uid != widget.uid) return null;
      final token = await user.getIdToken();
      if (token == null || !mounted ||
          FirebaseAuth.instance.currentUser?.uid != widget.uid) return null;
      final request = http.Request('GET', Uri.https('www.mayajaal.online',
          '/api/telegram-cinema/catalog', {
        if (widget.ownerPreview) 'view': 'owner',
        'thumbnail': widget.id, 'v': widget.version,
      }))..followRedirects = false;
      request.headers['Authorization'] = 'Bearer $token';
      final result = await _client.send(request).timeout(const Duration(seconds: 20));
      if (result.statusCode != 200 ||
          !(result.headers['content-type'] ?? '').startsWith('image/') ||
          (result.contentLength ?? 0) > 1024 * 1024) return null;
      final bytes = <int>[];
      await for (final chunk in result.stream.timeout(const Duration(seconds: 10))) {
        if (bytes.length + chunk.length > 1024 * 1024) return null;
        bytes.addAll(chunk);
      }
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != widget.uid) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    } finally {
      _client.close();
    }
  }
  @override
  void dispose() {
    _client.close();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width, height: widget.height,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<Uint8List?>(
        future: _image,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null || FirebaseAuth.instance.currentUser?.uid != widget.uid) {
            return const Icon(Icons.movie_outlined);
          }
          return Image.memory(data, fit: widget.fit,
            errorBuilder: (_, __, ___) => const Icon(Icons.movie_outlined));
        },
      ),
    ),
  );
}
