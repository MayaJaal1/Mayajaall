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

class _MayaCatalogScreenState extends State<MayaCatalogScreen> with MayaCinemaLocaleState<MayaCatalogScreen> {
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
              if (mounted) setState(() => _query = value.trim());
            });
          },
          onSubmitted: (value) {
            _debounce?.cancel();
            setState(() => _query = value.trim());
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
    final generation = ++_generation;
    if(_feedDone?.isCompleted==false)_feedDone!.complete();
    await _feed?.cancel();
    if (!mounted || generation!=_generation) return;
    setState(() {
      if (!quiet) { _loading=true;_items.clear();_next=null; }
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
      if(mounted && generation==_generation)setState(()=>_loading=false);
      if(!done.isCompleted)done.complete();
    });
    await done.future;
  }
  Future<void> _loadMore() async {
    final next = _next;
    if (next == null || _more) return;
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
        _next = result.nextPage;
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
              if (_total != null) Text('$_total titles',
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
            ]),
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
          if (_items.isEmpty && _error.isEmpty) const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Padding(
              padding: EdgeInsets.all(28),
              child: Text('No matching titles. Try another name.',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
            )),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverLayoutBuilder(builder: (context, constraints) {
              final count = (constraints.crossAxisExtent / 145).floor().clamp(2, 6).toInt();
              return SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: count, crossAxisSpacing: 12, mainAxisSpacing: 18,
                  childAspectRatio: .56,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, i) => _CinemaPoster(item: _items[i], repository: widget.repository),
                  childCount: _items.length,
                ),
              );
            }),
          ),
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Center(child: _more
                ? CircularProgressIndicator(color: _cinemaAccent(context))
                : _next != null ? TextButton.icon(
                    onPressed: _loadMore,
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

class MayaCatalogShelf extends StatefulWidget {
  const MayaCatalogShelf({super.key});
  @override
  State<MayaCatalogShelf> createState() => _MayaCatalogShelfState();
}

class _MayaCatalogShelfState extends State<MayaCatalogShelf> with WidgetsBindingObserver {
  late Future<MayaCatalogPage> _page = MayaCatalogRepository.shared.page();
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false) &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _reload();
    });
  }
  void _reload() {
    setState(() => _page = MayaCatalogRepository.shared.page(force: true));
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted &&
        (ModalRoute.of(context)?.isCurrent ?? false)) _reload();
  }
  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 10, 8),
      child: Row(children: [
        Icon(Icons.auto_awesome_rounded, color: _cinemaAccent(context), size: 20),
        const SizedBox(width: 8),
        const Expanded(child: Text('New on MayaJaal',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
        TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => const MayaCatalogScreen(),
          )),
          child: const Text('View all'),
        ),
      ]),
    ),
    FutureBuilder<MayaCatalogPage>(
      future: _page,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _CinemaMessage(
          message: 'Movie library could not refresh.', onRetry: _reload,
        );
        final titles = snapshot.data?.items;
        if (titles == null) return const SizedBox(height: 130,
          child: Center(child: CircularProgressIndicator()));
        if (titles.isEmpty) return const SizedBox.shrink();
        return SizedBox(
          height: 250,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: titles.length.clamp(0, 18).toInt(),
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => SizedBox(width: 130, child: _CinemaPoster(item: titles[i])),
          ),
        );
      },
    ),
    const SizedBox(height: 14),
  ]);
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

