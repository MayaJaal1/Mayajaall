part of 'main.dart';

Color _cinemaAccent(BuildContext context) => Theme.of(context).colorScheme.primary;

class MayaCatalogScreen extends StatefulWidget {
  final MayaCatalogKind initialKind;
  final String initialQuery, initialProvider;
  final MayaCatalogRepository? repository;
  final bool focusSearch;
  const MayaCatalogScreen({
    super.key, this.initialKind = MayaCatalogKind.all,
    this.initialQuery = '', this.initialProvider = '', this.repository,this.focusSearch=false,
  });
  @override
  State<MayaCatalogScreen> createState() => _MayaCatalogScreenState();
}

class _MayaCatalogScreenState extends State<MayaCatalogScreen> with MayaCinemaLocaleState<MayaCatalogScreen>, MayaResumeRoute<MayaCatalogScreen> {
  @override Map<String,dynamic> get resumePlace=>{'type':'catalog','kind':_kind.name,'query':_query,'provider':_provider,'tab':mayaResumeObserver.tab};
  late final TextEditingController _search = TextEditingController(text: widget.initialQuery);
  late MayaCatalogKind _kind = widget.initialKind;
  late String _query = widget.initialQuery.trim();
  late String _provider = MayaCatalogSource.networks.containsKey(widget.initialProvider)
      ? widget.initialProvider : '';
  final _providerRepositories = <String, MayaCatalogRepository>{};
  MayaCatalogRepository get _repository => widget.repository == null
      ? MayaCatalogRepository.forProvider(_provider)
      : _providerRepositories.putIfAbsent(_provider,
          () => widget.repository!.withProvider(_provider));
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
            const PopupMenuItem(value: 'sources', child: Text('Playback sources')),
            if (MayaAds.startEnabled) const PopupMenuItem(value: 'offers', child: Text('Sponsored offers')),
            if (MayaAds.startEnabled || MayaAds.inmobiEnabled) const PopupMenuItem(value: 'reward', child: Text('Watch a video · 2 minute ad break')),
          ],
          onSelected: (option) async {
            if (option == 'downloads') { await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const MayaDownloadsScreen())); return; }
            if (option == 'sources') { await _showMayaPlaybackSources(context); return; }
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
      _CinemaFilters(value: _kind, onChanged: (kind) => setState(() => _kind = kind)),
      _CinemaNetworks(value: _provider, onChanged: (value) {
        setState(() => _provider = value); rememberPlace();
      }),
      MayaCinemaLanguageFilter(value: _contentLanguage, onChanged: (value) => setState(() => _contentLanguage = value)),
      const MayaAdSlot(key: ValueKey('cinema_search_banner')),
      Expanded(child: MayaCatalogGrid(
        kind: _kind, query: _query, language: _contentLanguage, repository: _repository,
        detailsUseRepository: widget.repository != null,
      )),
    ]),
  );
}

class _CinemaNetworks extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _CinemaNetworks({required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 44,
    child: ListView.separated(
      key: const ValueKey('cinema_provider_filters'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: MayaCatalogSource.networks.length + 1,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final provider = index == 0 ? '' : MayaCatalogSource.networks.keys.elementAt(index - 1);
        return ChoiceChip(
          key: ValueKey('cinema_provider_$provider'),
          label: Text(provider.isEmpty ? 'All providers' : MayaCatalogSource.networks[provider]!),
          selected: value == provider, showCheckmark: false,
          onSelected: (_) => onChanged(provider),
        );
      },
    ),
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
  final bool includePremiere;
  final bool detailsUseRepository;
  const MayaCatalogGrid({
    super.key, this.kind = MayaCatalogKind.all, this.query = '', this.language = '', this.repository,this.includePremiere=false,
    this.detailsUseRepository = true,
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
    if (_loading && _items.isEmpty && (!widget.includePremiere||widget.query.trim().isEmpty)) {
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
          if(widget.includePremiere&&widget.query.trim().isNotEmpty) SliverToBoxAdapter(child:_MayaPremiereSearchResults(key:ValueKey(widget.query.trim()),query:widget.query.trim())),
          if(_loading&&_items.isEmpty) const SliverToBoxAdapter(child:LinearProgressIndicator()),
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
                    (context, i) => _CinemaPoster(key: ValueKey(_items[base+i].uri), item: _items[base+i],
                        repository: widget.detailsUseRepository ? widget.repository : null),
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

void _mayaOpenCatalogTitle(BuildContext context, MayaCatalogTitle item, {MayaCatalogRepository? repository}) {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  Navigator.of(context).push<void>(MaterialPageRoute(
    builder: (_) => MayaCatalogDetailScreen(
      source: item.uri, initialTitle: item, repository: repository,
    ),
  ));
}

class _CinemaPoster extends StatelessWidget {
  final MayaCatalogTitle item;
  final MayaCatalogRepository? repository;
  const _CinemaPoster({super.key, required this.item, this.repository});
  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: () => _mayaOpenCatalogTitle(context, item, repository: repository),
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
        query: _query, language: _contentLanguage, repository: widget.repository,includePremiere:true,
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
      Card(child: ListTile(
        leading: const Icon(Icons.play_circle_outline),
        title: const Text('Play authorized video URL'),
        subtitle: const Text('Direct MP4, WebM, MKV and HLS links'),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const _MayaDirectMediaScreen())),
      )),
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
  return hosted || (!hostedOnly && (_isMayaCatalogAlias(uri) ||
      (!uri.hasQuery && RegExp(r'^/cinema-share/[a-f0-9]{36}$').hasMatch(uri.path))));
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
  await _mayaCatalogShareSheet(context, uri, 'MayaJaal Cinema');
}

Future<http.Response> _mayaCatalogRequest(
  User user, Future<http.Response> Function(String token) send,
) async {
  void checkAccount() {
    if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
      throw const FormatException('Your MayaJaal account changed. Reopen this page.');
    }
  }
  Future<http.Response> request(bool refresh) async {
    checkAccount();
    final token = await user.getIdToken(refresh);
    checkAccount();
    if (token == null || token.isEmpty) {
      throw const FormatException('Sign in to MayaJaal to create a share link.');
    }
    final response = await send(token);
    checkAccount();
    return response;
  }
  final response = await request(false);
  return response.statusCode == 401 ? await request(true) : response;
}

Future<({Uri url, bool eligible})> mayaCreateCatalogReferral(Uri source) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) throw const FormatException('Sign in to MayaJaal to create a share link.');
  final response = await _mayaCatalogRequest(user, (token) =>
    http.post(Uri.parse('$kBackendBaseUrl/api/catalog-share'),
      headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json',
        'X-Maya-Catalog-Rewards': '1'},
      body: jsonEncode({'source': source.toString()})).timeout(const Duration(seconds: 15)));
  String errorCode = '';
  try {
    final body = jsonDecode(response.body);
    if (body is Map) errorCode = body['code']?.toString() ?? '';
  } catch (_) {}
  if (errorCode == 'VIDEO_NOT_APPROVED') {
    throw const FormatException('Sharing is not approved for this video. Contact the content owner or MayaJaal support.');
  }
  if (errorCode == 'ACCOUNT_UNAVAILABLE') {
    throw const FormatException('Your MayaJaal account cannot create share links right now.');
  }
  if (errorCode == 'SHORT_LINK_UNAVAILABLE') {
    throw const FormatException('MayaJaal short-link service is temporarily unavailable. Please retry.');
  }
  switch (response.statusCode) {
    case 401:
      throw const FormatException('MayaJaal could not verify your login. Sign in again and retry.');
    case 400:
      throw const FormatException('The share service does not recognize this source.');
    case 403:
    case 404:
      throw const FormatException('A MayaJaal share link is unavailable for this post.');
    case 429:
      throw const FormatException('Too many links created. Try again in a minute.');
  }
  if (response.statusCode != 200) throw const HttpException('Referral service unavailable.');
  final data = jsonDecode(response.body);
  if (data is! Map || data['success'] != true) throw const HttpException('Referral service unavailable.');
  final link = Uri.tryParse(data['url']?.toString() ?? '');
  if (link == null || link.host != 'www.mayajaal.online' || !_mayaCatalogReferralLink(link)) {
    throw const HttpException('Invalid referral link.');
  }
  final signed = _isMayaCatalogAlias(link) || _mayaCatalogReferralLink(link, hostedOnly: true);
  if (TeraBoxResolver.isTeraBoxLink(source.toString()) && !_isMayaCatalogAlias(link)) {
    throw const FormatException('MayaJaal short-link service is temporarily unavailable. Please retry.');
  }
  return (url: link, eligible: signed && data['earningsEnabled'] == true);
}

Future<void> _mayaCatalogShareSheet(BuildContext context, Uri source, String title) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis)),
      ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Copy MayaJaal link'),
        onTap: () => Navigator.pop(sheet, 'copy')),
      ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Share MayaJaal link'),
        onTap: () => Navigator.pop(sheet, 'share')),
    ])),
  );
  if (action == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final referral = await mayaCreateCatalogReferral(source);
    if (!context.mounted) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: referral.url.toString()));
      if (context.mounted) messenger.showSnackBar(SnackBar(content: Text(referral.eligible
        ? 'MayaJaal link copied. Verified views may earn.'
        : 'MayaJaal link copied.')));
    } else {
      await Share.share('$title\n${referral.url}');
    }
  } catch (error) {
    if (!context.mounted) return;
    messenger.showSnackBar(SnackBar(
      content: Text(error is FormatException && error.source == null ? error.message :
        'MayaJaal could not create a share link right now.'),
    ));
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
  final bool allowDownload;
  const _MayaOpenFilm(this.title,this.credit,this.license,this.licenseUrl,this.page,this.poster,this.media,this.height,{this.allowDownload=true});
}

// User-supplied authorized media, not a crawler or a website link extractor.
// This route does not publish the source to the shared Premiere catalog.
class _MayaDirectMediaScreen extends StatefulWidget {
  const _MayaDirectMediaScreen();
  @override State<_MayaDirectMediaScreen> createState()=>_MayaDirectMediaScreenState();
}
class _MayaDirectMediaScreenState extends State<_MayaDirectMediaScreen> {
  final _url=TextEditingController();
  final _title=TextEditingController();
  bool _authorized=false,_allowDownload=false;
  String? _error;
  @override void dispose(){_url.dispose();_title.dispose();super.dispose();}
  void _open(){
    final raw=_url.text.trim();
    final uri=Uri.tryParse(raw);
    if(!_authorized||uri==null||!MayaCinemaMedia.publicHttps(uri)||uri.hasFragment||
        raw.length>8192||raw.contains(RegExp(r'[\r\n\x00]'))){
      setState(()=>_error='Enter a valid HTTPS video URL and confirm playback permission.');
      return;
    }
    setState(()=>_error=null);
    final film=_MayaOpenFilm(_title.text.trim().isEmpty?'Direct video':_title.text.trim(),
      'User-provided source','Playback permission confirmed by user','','','',uri,0,allowDownload:_allowDownload);
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_MayaOpenFilmPlayer(film:film)));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Play video URL')),
    body:ListView(padding:const EdgeInsets.all(20),children:[
      const Text('Paste a direct HTTPS video or HLS playlist URL that you are authorized to play. Website pages and protected streams are not supported. Resolution and codecs depend on the original video and device.'),
      const SizedBox(height:16),
      TextField(controller:_url,keyboardType:TextInputType.url,autocorrect:false,
        decoration:InputDecoration(labelText:'Direct video URL',errorText:_error)),
      const SizedBox(height:12),
      TextField(controller:_title,maxLength:120,decoration:const InputDecoration(labelText:'Video title (optional)')),
      CheckboxListTile(value:_authorized,title:const Text('I have permission to play this video'),
        onChanged:(v)=>setState((){_authorized=v??false;if(!_authorized)_allowDownload=false;})),
      CheckboxListTile(value:_allowDownload,title:const Text('I also have permission to download this video'),
        onChanged:_authorized?(v)=>setState(()=>_allowDownload=v??false):null),
      const SizedBox(height:12),
      FilledButton.icon(onPressed:_authorized?_open:null,icon:const Icon(Icons.play_arrow),label:const Text('Play video')),
    ]),
  );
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
  bool _openingWebPlayer=false,_autoRecoveryUsed=false;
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
        final controller=VideoPlayerController.networkUrl(verified.url,httpHeaders:verified.headers,
          formatHint:verified.format=='hls'?VideoFormat.hls:null);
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
    catch(_){if(mounted&&identical(_controller,controller))_handlePlaybackError();}
  }
  // Recover once from an interrupted verified source, retaining the last
  // playback position and re-running source verification before reconnecting.
  void _handlePlaybackError(){
    if(!mounted||_failed)return;
    final id=_generation;
    final recover=!_autoRecoveryUsed&&_foreground&&(ModalRoute.of(context)?.isCurrent??true);
    setState((){
      _failed=true;
      _status=recover?'Playback interrupted. Reconnecting…':'Playback interrupted. Retry to resume.';
      if(recover)_autoRecoveryUsed=true;
    });
    if(recover)unawaited(Future<void>.delayed(const Duration(seconds:1),() async {
      if(!_current(id)||!_failed)return;
      if(!_foreground||!(ModalRoute.of(context)?.isCurrent??true)){
        setState(()=>_status='Playback interrupted. Retry to resume.');
        return;
      }
      await _prepare();
    }));
  }
  void _playerChanged(){
    final value=_controller?.value;
    if(!mounted||value==null)return;
    if(value.position>Duration.zero)_resume=value.position;
    if(value.hasError)_handlePlaybackError();
  }
  bool get _canOpenWebPlayer {
    final uri=_verified?.url;
    return !widget.downloadOnly&&_remaining==0&&uri!=null&&
      uri.scheme=='https'&&uri.host=='upload.wikimedia.org'&&
      uri.userInfo.isEmpty&&uri.port==443&&uri.path.toLowerCase().endsWith('.mp4');
  }
  Future<void> _openWebPlayer() async {
    if(!mounted||_openingWebPlayer||!_canOpenWebPlayer)return;
    final uri=_verified!.url;
    _openingWebPlayer=true;
    try {
      await _controller?.pause();
      if(!mounted||!_canOpenWebPlayer||_verified?.url!=uri)return;
      _autoStarted=true;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder:(_)=>UniversalPlayer(embedUrl:uri.toString(),movieTitle:widget.film.title)));
    } finally {
      _openingWebPlayer=false;
    }
  }
  Future<void> _download() async {
    final media=_verified,user=FirebaseAuth.instance.currentUser;
    if(!mounted||_downloadStarted||!widget.film.allowDownload||media==null||!media.downloadable||user==null)return;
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
            if(_failed)TextButton.icon(onPressed:(){_autoRecoveryUsed=false;unawaited(_prepare());},icon:const Icon(Icons.refresh),label:const Text('Retry')),
            if(!_failed)TextButton(onPressed:()=>Navigator.of(context).pop(),child:const Text('Cancel')),
          ])))),
        if(playable&&c!=null)ValueListenableBuilder<VideoPlayerValue>(valueListenable:c,builder:(_,value,__)=>
          Column(children:[if(value.isBuffering)const LinearProgressIndicator(),VideoProgressIndicator(c,allowScrubbing:true),
            IconButton(icon:Icon(value.isPlaying?Icons.pause:Icons.play_arrow),onPressed:()=>value.isPlaying?c.pause():c.play())])),
        if(_canOpenWebPlayer)
          TextButton.icon(onPressed:()=>unawaited(_openWebPlayer()),icon:const Icon(Icons.ondemand_video),label:const Text('Web Player')),
        if(widget.film.allowDownload&&_verified?.downloadable==true&&FirebaseAuth.instance.currentUser!=null)
          TextButton.icon(onPressed:_downloadStarted?null:()=>unawaited(_download()),icon:const Icon(Icons.download),label:const Text('Download')),
        Text(widget.film.credit+' · '+widget.film.license,textAlign:TextAlign.center),
        Wrap(children:[
          if(widget.film.page.isNotEmpty)TextButton(onPressed:()=>_mayaOpenOfficialLink(context,Uri.parse(widget.film.page)),child:const Text('Source & credits')),
          if(widget.film.licenseUrl.isNotEmpty)TextButton(onPressed:()=>_mayaOpenOfficialLink(context,Uri.parse(widget.film.licenseUrl)),child:const Text('License')),
        ]),
      ])),
    );
  }
}


// Keep only a few recently requested groups in memory. Account and deletion
// checks remain mandatory; the playback endpoint still verifies every source.
final _premiereEpisodeLoads=<String,_PremiereEpisodeLoad>{};
String? _premiereEpisodeLoadUid;

class _PremiereEpisodeLoad extends ChangeNotifier {
  final String uid,group;
  final List<Map<String,dynamic>> rows=[];
  bool complete=false,failed=false;
  DateTime? finishedAt;
  _PremiereEpisodeLoad(this.uid,this.group);
  bool get reusable=>!failed&&(!complete||DateTime.now().difference(finishedAt!)<const Duration(seconds:25));
  Future<void> fetch(User user) async {
    final seen=<String>{};
    final client=http.Client();
    try{
      var page=1;
      while(true){
        if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed');
        final endpoint=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'editionGroup':group,'page':'$page'});
        final response=await _mayaCatalogRequest(user,(token)=>client.get(endpoint,headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:18)));
        if(response.statusCode!=200||response.bodyBytes.length>512*1024)throw StateError('Editions unavailable');
        final data=jsonDecode(response.body);
        if(data is! Map||data['success']!=true||data['items'] is! List)throw StateError('Invalid editions');
        rows.addAll((data['items'] as List).whereType<Map>().where((x)=>x['premiereGroup']==group&&x['playbackAvailable']==true&&x['id'] is String&&!_premiereRowDeleted(uid,x)&&seen.add(x['id'] as String)).map((x)=>Map<String,dynamic>.from(x)));
        final next=data['nextPage'];
        if(next is! int||next<=page)break;
        notifyListeners();
        if(next>1000)throw StateError('Too many catalog pages');
        page=next;
      }
      complete=true;
      finishedAt=DateTime.now();
    }catch(_){
      failed=true;
    }finally{
      client.close();
      notifyListeners();
    }
  }
}

_PremiereEpisodeLoad _premiereEpisodeLoad(User user,String group){
  if(_premiereEpisodeLoadUid!=user.uid){
    _premiereEpisodeLoads.clear();
    _premiereEpisodeLoadUid=user.uid;
  }
  final old=_premiereEpisodeLoads.remove(group);
  if(old!=null&&old.reusable){
    _premiereEpisodeLoads[group]=old;
    return old;
  }
  final load=_PremiereEpisodeLoad(user.uid,group);
  while(_premiereEpisodeLoads.length>=6){_premiereEpisodeLoads.remove(_premiereEpisodeLoads.keys.first);}
  _premiereEpisodeLoads[group]=load;
  unawaited(load.fetch(user));
  return load;
}

void _warmPremiereEpisodeLists(Iterable<Map<String,dynamic>> rows,String? uid){
  final user=FirebaseAuth.instance.currentUser;
  if(user==null||user.uid!=uid)return;
  for(final row in rows.where((r)=>r['draft']!=true&&const {'series','anime'}.contains(r['category'])&&r['premiereGroup'] is String&&r['_localEditions'] is! List).take(2)){
    final group=row['premiereGroup'] as String;
    // Do not start another background request if a recent one is in flight.
    if(_premiereEpisodeLoads.values.where((v)=>!v.complete&&!v.failed).length>=2)break;
    _premiereEpisodeLoad(user,group);
  }
}

List<List<Map<String,dynamic>>> _premiereEpisodeGroups(Iterable<Map<String,dynamic>> rows,String uid){
  final unique=<String>{};
  final editions=rows.where((r)=>r['id'] is String&&!_premiereRowDeleted(uid,r)&&unique.add(r['id'] as String)).toList();
  int number(Map<String,dynamic> r,String key)=>r[key] is num?(r[key] as num).toInt():0x7fffffff;
  editions.sort((a,b){
    for(final key in const ['season','episodeStart','episodeEnd','episodePart']){
      final order=number(a,key).compareTo(number(b,key));
      if(order!=0)return order;
    }
    return 0;
  });
  final episodes=<String,List<Map<String,dynamic>>>{};
  for(final item in editions){episodes.putIfAbsent(item['editionEpisode']?.toString()??item['id'].toString(),()=>[]).add(item);}
  return episodes.values.toList();
}

Future<void> _mayaOpenPremiereGroup(BuildContext context, Map<String,dynamic> row,String uid) async {
  try {
    final user=FirebaseAuth.instance.currentUser;
    if(user==null||user.uid!=uid)return;
    final local=row['_localEditions'];
    final _PremiereEpisodeLoad load;
    if(local is List){
      load=_PremiereEpisodeLoad(uid,'');
      load.rows.addAll(local.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)));
      load.complete=true;
    }else{
      final group=row['premiereGroup'];
      if(group is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(group))throw StateError('Invalid group');
      load=_premiereEpisodeLoad(user,group);
    }
    // Keep this route beneath the player instead of popping the episode picker.
    // The route owns its scroll controller for its entire lifetime.
    await Navigator.of(context).push<void>(MaterialPageRoute(
      maintainState:true,builder:(_)=>_MayaPremiereEpisodesPage(row:row,uid:uid,load:load)));
  }catch(_){
    if(context.mounted&&FirebaseAuth.instance.currentUser?.uid==uid)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Available editions could not be loaded. Refresh and retry.')));
  }
}

class _MayaPremiereEpisodesPage extends StatefulWidget {
  final Map<String,dynamic> row;
  final String uid;
  final _PremiereEpisodeLoad load;
  const _MayaPremiereEpisodesPage({required this.row,required this.uid,required this.load});
  @override State<_MayaPremiereEpisodesPage> createState()=>_MayaPremiereEpisodesPageState();
}
class _MayaPremiereEpisodesPageState extends State<_MayaPremiereEpisodesPage>{
  final _scroll=ScrollController();
  late _PremiereEpisodeLoad _load=widget.load;
  StreamSubscription<User?>? _auth;
  bool _opening=false;
  String? _lastEpisode;
  @override void initState(){
    super.initState();
    _auth=FirebaseAuth.instance.authStateChanges().listen((_){if(mounted)setState((){});});
    _premiereDeletions.addListener(_changed);
  }
  void _changed(){if(mounted)setState((){});}
  @override void dispose(){
    _premiereDeletions.removeListener(_changed);
    unawaited(_auth?.cancel());
    _scroll.dispose();
    super.dispose();
  }
  Future<void> _open(List<Map<String,dynamic>> group)async{
    if(_opening||!_load.complete||_load.failed||FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
    final available=group.where((r)=>!_premiereRowDeleted(widget.uid,r)).toList();
    if(available.isEmpty)return;
    setState((){_opening=true;_lastEpisode=available.first['editionEpisode']?.toString()??available.first['id'].toString();});
    try{
      await _mayaOpenVerifiedPremiere(context,{...available.first,'_editionSelected':true,'editions':available},widget.uid);
    }finally{if(mounted)setState(()=>_opening=false);}
  }
  void _retry(){
    final user=FirebaseAuth.instance.currentUser,group=widget.row['premiereGroup'];
    if(user==null||user.uid!=widget.uid||group is! String)return;
    setState(()=>_load=_premiereEpisodeLoad(user,group));
  }
  @override Widget build(BuildContext context)=>Scaffold(
    backgroundColor:AppThemes.kBg,
    appBar:AppBar(title:Text(widget.row['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis)),
    body:ListenableBuilder(listenable:_load,builder:(ctx,_){
      final sameAccount=FirebaseAuth.instance.currentUser?.uid==widget.uid;
      final groups=sameAccount?_premiereEpisodeGroups(_load.rows,widget.uid):<List<Map<String,dynamic>>>[];
      return Column(children:[
        ListTile(title:Text(widget.row['title'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
          subtitle:Text(!sameAccount?'Account changed':_load.failed?'Could not load all episodes':_load.complete?'${groups.length} available ${groups.length==1?'episode':'episodes'}':'${groups.length} episodes loaded · preparing qualities')),
        if(sameAccount&&(!_load.complete&&!_load.failed||_opening))const LinearProgressIndicator(),
        if(!sameAccount)TextButton(onPressed:()=>Navigator.maybePop(context),child:const Text('Back')),
        if(sameAccount&&_load.failed)TextButton(onPressed:_retry,child:const Text('Retry')),
        if(_load.complete&&groups.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('No available episodes')),
        Expanded(child:ListView.builder(controller:_scroll,itemCount:groups.length,itemBuilder:(ctx,index){
          final group=groups[index],first=group.first;
          final episodeKey=first['editionEpisode']?.toString()??first['id'].toString();
          final label=first['episodeStart'] is int
              ? 'Season ${first['season']??'—'} · Episode ${first['episodeStart']}${first['combined']==true?'–${first['episodeEnd']}':''}${first['episodePart'] is int?' · Part ${first['episodePart']}':''}'
              : (const {'series','anime'}.contains(widget.row['category'])?'Episode number unavailable':first['title'].toString());
          final id=first['id'].toString();
          final version=first['thumbnailVersion']?.toString()??'0';
          final qualities=group.map((r)=>r['quality']?.toString()??'').where((q)=>q.isNotEmpty).toSet().join(' / ');
          final duration=first['duration'] is num?(first['duration'] as num).toInt():0;
          final description=[if(duration>0)'${duration~/60} min',if(qualities.isNotEmpty)qualities,'${group.length} ${group.length==1?'edition':'editions'}'].join(' · ');
          return Card(
            key:ValueKey(episodeKey),
            margin:const EdgeInsets.fromLTRB(12,5,12,5),
            clipBehavior:Clip.antiAlias,
            color:AppThemes.kCardBg,
            child:InkWell(
              onTap:sameAccount&&_load.complete&&!_load.failed&&!_opening?()=>unawaited(_open(group)):null,
              child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[
                ClipRRect(borderRadius:BorderRadius.circular(10),child:SizedBox(width:108,height:72,child:Stack(fit:StackFit.expand,children:[
                  _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([widget.uid,id,version])),uid:widget.uid,id:id,version:version,ownerPreview:false,row:first,width:108,height:72,fit:BoxFit.cover),
                  const Center(child:Icon(Icons.play_circle_fill,color:Colors.white,size:30,shadows:[Shadow(color:Colors.black,blurRadius:8)])),
                ]))),
                const SizedBox(width:12),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:15,fontWeight:FontWeight.w700)),
                  const SizedBox(height:5),
                  Text(description,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,color:Colors.white60)),
                  if(_lastEpisode==episodeKey)const Text('Last selected',style:TextStyle(fontSize:11,color:AppThemes.kGreen)),
                ])),
                const Icon(Icons.chevron_right,color:Colors.white54),
              ])),
            ),
          );
        })),
      ]);
    }),
  );
}

// Standalone movies keep their quality choices without opening an episode list.
Future<List<Map<String,dynamic>>> _premiereMovieEditions(User user,Map<String,dynamic> row) async {
  final group=row['premiereGroup'];
  if(group is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(group))return [row];
  try{
    final endpoint=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'editionGroup':group,'page':'1'});
    final response=await _mayaCatalogRequest(user,(token)=>http.get(endpoint,headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:4))).timeout(const Duration(seconds:5));
    if(response.statusCode!=200||response.bodyBytes.length>512*1024)return [row];
    final data=jsonDecode(response.body);
    if(data is! Map||data['success']!=true||data['items'] is! List)return [row];
    final seen=<String>{};
    final editions=(data['items'] as List).whereType<Map>().where((e)=>e['premiereGroup']==group&&e['category']=='movies'&&e['draft']!=true&&e['playbackAvailable']==true&&e['id'] is String&&!_premiereRowDeleted(user.uid,e)&&seen.add(e['id'] as String)).map((e)=>Map<String,dynamic>.from(e)).toList();
    if(!seen.contains(row['id']))editions.insert(0,row);
    return editions;
  }catch(_){return [row];}
}

Future<void> _mayaOpenVerifiedPremiere(BuildContext context, Map<String,dynamic> row, String uid) async {
  if(!_mayaAuthorized(uid)){
    if(context.mounted)Navigator.of(context).popUntil((route)=>route.isFirst);
    return;
  }
  if(_premiereRowDeleted(uid,row))return;
  final episodic=const {'series','anime'}.contains(row['category']);
  if(episodic&&(row['premiereGroup'] is String||row['_localEditions'] is List)&&row['_editionSelected']!=true&&row['draft']!=true){
    await _mayaOpenPremiereGroup(context,row,uid);return;
  }
  // A standalone film/video uses the existing verified playback route directly.
  // An episode-picker route is only needed for episodic titles.
  if(!episodic&&row['draft']!=true&&row['_editionSelected']!=true){
    final local=row['_localEditions'];
    if(local is List){
      final editions=local.whereType<Map>().where((e)=>e['playbackAvailable']==true&&e['draft']!=true&&e['id'] is String&&!_premiereRowDeleted(uid,e)).map((e)=>Map<String,dynamic>.from(e)).toList();
      if(editions.isNotEmpty)row={...row,'editions':editions};
    }
  }
  if(row['draft']==true){
    final link=Uri.tryParse(row['messageUrl']?.toString()??'');
    final allowed=link!=null&&link.scheme=='https'&&link.host=='t.me'&&!link.hasPort&&link.userInfo.isEmpty&&!link.hasQuery&&!link.hasFragment&&RegExp(r'^/c/[1-9][0-9]{4,15}/[1-9][0-9]{0,15}$').hasMatch(link.path);
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(uid:uid,
      messageUrl:allowed?link.toString():'',title:row['title']?.toString()??'Telegram',videosOnly:true,
      premierePoster: () => _premiereMatchingPoster(row),
      premiereQuality: row['quality']?.toString() ?? '')));
    return;
  }
  if(row['playbackAvailable']!=true)return;
  try {
    final user=FirebaseAuth.instance.currentUser;
    if(user==null||user.uid!=uid)return;
    if(row['playbackMode']=='telegram'){
      final selected=Map<String,dynamic>.from(row);
      final id=selected['id'] as String;
      // Open the preview before any source request; prepare only its selected
      // approved record while the visible ten-second clock runs.
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(
        uid:uid,title:selected['title']?.toString()??'Telegram',videosOnly:true,premiereAds:true,
        premierePreviewRow:selected,premiereInitialId:id,
        premiereQuality:selected['quality']?.toString()??'',
        premierePoster:()=>_premiereMatchingPoster(selected),
        preparePremiere:()async{
          if(FirebaseAuth.instance.currentUser?.uid!=uid||_premiereRowDeleted(uid,selected))throw StateError('Source unavailable');
          final endpoint=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'playback':id});
          final movieEditions=selected['category']=='movies'&&selected['editions'] is! List
            ?_premiereMovieEditions(user,selected):null;
          final response=await _mayaCatalogRequest(user,(token)=>http.get(endpoint,
            headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:18)));
          if(response.statusCode!=200||response.bodyBytes.length>16384||
              FirebaseAuth.instance.currentUser?.uid!=uid||_premiereRowDeleted(uid,selected))throw StateError('Source unavailable');
          final data=jsonDecode(response.body);
          final message=data is Map&&data['success']==true&&data['playbackMode']=='telegram'?mayaPremierePlaybackMessageUrl(data):null;
          if(message==null)throw StateError('Invalid Telegram source');
          final editions=movieEditions!=null?await movieEditions:
            (selected['editions'] as List? ?? const []).whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList();
          if(FirebaseAuth.instance.currentUser?.uid!=uid||_premiereRowDeleted(uid,selected))throw StateError('Source unavailable');
          return (message.toString(),editions);
        },
        shareVideo:(page)=>_mayaCatalogShareSheet(page,Uri.https('www.mayajaal.online','/premiere/$id'),
          selected['title']?.toString()??'MayaJaal Premiere'),
      )));
      return;
    }
    final endpoint=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'playback':row['id'] as String});
    final movieEditions=row['category']=='movies'&&row['editions'] is! List
      ?_premiereMovieEditions(user,row):null;
    final response=await _mayaCatalogRequest(user, (token) =>
      http.get(endpoint,headers:{'Authorization':'Bearer $token','Accept':'application/json'})
        .timeout(const Duration(seconds:18)));
    if(!context.mounted||FirebaseAuth.instance.currentUser?.uid!=uid)return;
    if(response.statusCode!=200||response.bodyBytes.length>16384)throw StateError('Source unavailable');
    final data=jsonDecode(response.body);
    if(data is Map&&data['success']==true&&data['playbackMode']=='telegram'){
      final message=mayaPremierePlaybackMessageUrl(data);
      if(message==null)throw StateError('Invalid Telegram source');
      if(movieEditions!=null){
        final editions=await movieEditions;
        if(!context.mounted||FirebaseAuth.instance.currentUser?.uid!=uid||_premiereRowDeleted(uid,row))return;
        row={...row,'editions':editions};
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaTelegramNativeScreen(uid:uid,messageUrl:message.toString(),
        title:row['title']?.toString()??'Telegram',videosOnly:true,premiereAds:true,
        premierePreviewRow:row,
        premierePoster: () => _premiereMatchingPoster(row),
        premiereQuality: row['quality']?.toString() ?? '',
        premiereInitialId:row['id'] as String,
        premiereEditions:(row['editions'] as List? ?? const []).whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList(),
        shareVideo:(context) => _mayaCatalogShareSheet(context,
          Uri.https('www.mayajaal.online', '/premiere/${row['id']}'), row['title']?.toString() ?? 'MayaJaal Premiere'))));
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

final _premiereDeletions = ValueNotifier<int>(0);
final _premiereDeletedIds = <String, Set<String>>{};
final _premiereDeletionLoads = <String, Future<void>>{};

Future<void> _loadPremiereDeletions(String uid) =>
    _premiereDeletionLoads.putIfAbsent(uid, () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final saved = prefs.getStringList('maya.premiere.deleted.$uid') ?? const <String>[];
        if (saved.isEmpty) return;
        final recent = _premiereDeletedIds[uid] ?? <String>{};
        _premiereDeletedIds[uid] = {...saved, ...recent};
        _premiereDeletions.value++;
      } catch (_) {}
    });

void mayaTelegramPostsDeleted(String uid, int chatId, Set<int> ids) {
  if (ids.isEmpty) return;
  final removed = _premiereDeletedIds.putIfAbsent(uid, () => <String>{});
  final before = removed.length;
  for (final id in ids) {
    final premiere = MayaTelegramUi.premierePostId(chatId, id);
    if (premiere != null) removed.add(premiere);
  }
  if (removed.length != before) {
    _premiereDeletions.value++;
    unawaited(() async {
      await _loadPremiereDeletions(uid);
      final recent = _premiereDeletedIds[uid]!;
      while (recent.length > 20000) { recent.remove(recent.first); }
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setStringList('maya.premiere.deleted.$uid', recent.toList());
      } catch (_) {}
    }());
  }
}

bool _premiereWasDeleted(String? uid, Object? id) =>
    _premiereDeletedIds[uid]?.contains(id) ?? false;

bool _premiereRowDeleted(String? uid, Map row) {
  // A title group can have other surviving files even if its poster source is deleted.
  if(row['editionCount'] is int && (row['editionCount'] as int)>1)return false;
  if (_premiereWasDeleted(uid,row['id'])) return true;
  final link=Uri.tryParse(row['messageUrl']?.toString()??'');
  if (link==null||link.scheme!='https'||link.host!='t.me'||link.pathSegments.length!=3||link.pathSegments.first!='c')return false;
  final chat=int.tryParse('-100'+link.pathSegments[1]);
  final message=int.tryParse(link.pathSegments[2]);
  if(chat==null||message==null)return false;
  return _premiereWasDeleted(uid,MayaTelegramUi.premierePostId(chat,message << 20));
}

class _MayaTelegramCinemaCatalog extends StatefulWidget {
  final String initialQuery, initialCategory;
  const _MayaTelegramCinemaCatalog({this.initialQuery='',this.initialCategory='all'});
  @override
  State<_MayaTelegramCinemaCatalog> createState() => _MayaTelegramCinemaCatalogState();
}

class _MayaTelegramCinemaCatalogState extends State<_MayaTelegramCinemaCatalog> with WidgetsBindingObserver {
  final _catalogScroll = ScrollController();
  Timer? _retryCatalog;
  int _retryCount = 0;
  int _emptyPages = 0;
  // Keep one server-authoritative page cursor for the selected category.
  String? _loadedCatalogScope;
  bool get _catalogVisible => mounted && (ModalRoute.of(context)?.isCurrent ?? false) && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  void _nearCatalogEnd() {
    if (!_catalogVisible || _loading || _nextPage == null || _error.isNotEmpty || !_catalogScroll.hasClients) return;
    if (_catalogScroll.position.extentAfter < 600 && _emptyPages < 4) unawaited(_load(more: true));
  }
  void _retryIfNeeded() {
    _retryCatalog?.cancel();
    if (_error.isEmpty || _retryCount >= 3) return;
    _retryCatalog = Timer(Duration(seconds: [3, 8, 20][_retryCount]), () {
      if (!_catalogVisible || _loading || _error.isEmpty) return;
      _retryCount++;
      unawaited(_load(quiet: true));
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _catalogVisible && !_loading && _search.text.trim().isEmpty && (!_catalogScroll.hasClients || _catalogScroll.offset<=24 || _rows.isEmpty || _error.isNotEmpty)) {
      _retryCount = 0;
      unawaited(_load(quiet: true));
    }
  }
  late final _search = TextEditingController(text:widget.initialQuery);
  final _rows = <Map<String, dynamic>>[];
  late String _category = widget.initialCategory;
  String _error = '';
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
    WidgetsBinding.instance.addObserver(this);
    _catalogScroll.addListener(_nearCatalogEnd);
    _premiereDeletions.addListener(_removeDeleted);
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
      if (!_catalogVisible || _loading) return;
      // Retry transient failures on later refresh ticks instead of permanently stopping.
      if (_error.isNotEmpty && _retryCount >= 3) _retryCount=0;
      // Refresh the populated first page too; avoid disturbing users reading
      // further down the paginated catalog or typing a search.
      final atTop=!_catalogScroll.hasClients||_catalogScroll.offset<=24;
      if (_rows.isEmpty || (!_ownerPreview && atTop)) {
        unawaited(_load(quiet: true));
      }
    });
  }

  void _removeDeleted() {
    if (_rows.any((row) => _premiereRowDeleted(_catalogUid,row))) {
      setState(() => _rows.removeWhere((row) => _premiereRowDeleted(_catalogUid,row)));
    }
    if(mounted&&!_loading&&_rows.any((row)=>row['editionCount'] is int&&_premiereWasDeleted(_catalogUid,row['id'])))unawaited(_load(quiet:true));
  }

  @override
  void dispose() {
    _premiereDeletions.removeListener(_removeDeleted);
    WidgetsBinding.instance.removeObserver(this);
    _catalogScroll.dispose();
    _retryCatalog?.cancel();
    _generation++;
    _debounce?.cancel();
    _autoRefresh?.cancel();
    unawaited(_catalogAuth?.cancel());
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false, bool quiet = false}) async {
    if (more && (_loading || _nextPage == null)) return;
    if (!quiet && !more) { _retryCount = 0; _emptyPages = 0; }
    _retryCatalog?.cancel();
    final page = more ? _nextPage! : 1;
    final category = _category;
    final query = _search.text.trim();
    final ownerPreview = _ownerPreview;
    final scope=jsonEncode([_catalogUid,category,query,ownerPreview]);
    final sameScope=_loadedCatalogScope==scope;
    if(more&&!sameScope)return;
    final preserveRows=sameScope&&_rows.isNotEmpty;
    final previousCount = _rows.length;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = '';
      _catalogStatus = '';
      if (!more && !preserveRows) {
        _rows.clear();
        _nextPage = null;
      }
    });
    try {
      final user = FirebaseAuth.instance.currentUser;
      if(user==null)throw StateError('Sign in required');
      await _loadPremiereDeletions(user.uid);
      Future<http.Response> request(String kind)=>_mayaCatalogRequest(user,(token)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{
        'category':kind,'q':query,'page':'$page',
        if(ownerPreview)'view':'owner' else 'ready':'1',if(!ownerPreview)'sort':'latest',if(!ownerPreview)'grouped':'1',
      }),headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:20)));
      // One combined request for All; avoid a four-request fan-out where
      // a single slow category can invalidate the entire list.
      final response=await request(category);
      if (response.statusCode != 200 || response.bodyBytes.length > 512 * 1024) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _loading = false;
          if (!preserveRows || response.statusCode == 401 || response.statusCode == 403) {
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
        if (response.statusCode >= 500 || response.statusCode == 429) _retryIfNeeded();
        return;
      }
      final decoded=jsonDecode(response.body);
      if(decoded is! Map||decoded['success']!=true||decoded['items'] is! List||(!ownerPreview&&decoded['ownerPreview']==true))throw StateError('Catalog unavailable');
      final data=Map<String,dynamic>.from(decoded);
      if (!mounted || generation != _generation) return;
      if (FirebaseAuth.instance.currentUser?.uid != user?.uid) {
        throw StateError('Account changed');
      }
      if (_ownerPreview && data['ownerPreview']!=true) throw StateError('Owner preview not authorized');
      final rows = (data['items'] as List).whereType<Map>().where((row) =>
        !_premiereRowDeleted(_catalogUid,row) &&
        (_ownerPreview ? row['draft']==true : row['draft']!=true&&row['playbackAvailable']==true) && row['id'] is String && row['title'] is String)
        .map(_premiereDisplayRow).where((row) => _category=='all'||row['category']==_category).toList();
      setState(() {
        _ownerAvailable = data['ownerPreviewAvailable'] == true;
        _loadedCatalogScope=scope;
        if (!more) _rows.clear();
        final combined=mayaPremiereGroupRows([..._rows,...rows]);
        if(!_ownerPreview){
          int stamp(Map row)=>row['publishedAt'] is num?(row['publishedAt'] as num).toInt():0;
          combined.sort((a,b){final order=stamp(b).compareTo(stamp(a));return order!=0?order:a['id'].toString().compareTo(b['id'].toString());});
        }
        _rows..clear()..addAll(combined);
        final next = data['nextPage'];
        _nextPage = next is int && next > page ? next : null;
        _loading = false;
        _retryCount = 0;
        _emptyPages = _rows.length <= (more ? previousCount : 0) ? _emptyPages + 1 : 0;
        _catalogStatus = _ownerPreview
            ? 'Private preview connected · ' + (data['total'] ?? _rows.length).toString() + ' imported records'
            : 'Published catalog · ' + _rows.length.toString() + ' loaded';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && generation == _generation) _nearCatalogEnd(); });
      // Refresh cached episode lists when a group gains a new upload.
      for(final row in rows){
        final group=row['premiereGroup'];
        final cached=group is String?_premiereEpisodeLoads[group]:null;
        if(cached!=null&&cached.complete&&row['editionCount'] is int&&row['editionCount']!=cached.rows.length){
          _premiereEpisodeLoads.remove(group);
        }
      }
      if(!more&&!quiet&&!_ownerPreview) _warmPremiereEpisodeLists(_rows,_catalogUid);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if (!preserveRows || FirebaseAuth.instance.currentUser?.uid != _catalogUid) {
          _rows.clear();
          _nextPage = null;
        }
        _error = FirebaseAuth.instance.currentUser==null?'Sign in to MayaJaal to view Premiere.':'Premiere could not load. Retry to reconnect to the catalog.';
        _loading = false;
      });
      _retryIfNeeded();
    }
  }

  String _duration(dynamic seconds) {
    final n = seconds is num ? seconds.toInt().clamp(0, 86400).toInt() : 0;
    return (n ~/ 3600).toString() + 'h ' + ((n % 3600) ~/ 60).toString() + 'm';
  }

  String? _seriesKey(Map<String, dynamic> row) {
    if(row['draft']!=true)return null;
    final name = row['seriesTitle'];
    if (name is! String || name.trim().isEmpty ||
        !const {'series', 'anime'}.contains(row['category'])) return null;
    return jsonEncode([row['category'], name.trim().toLowerCase(), row['year'] ?? 0]);
  }

  String _episodeLabel(Map<String, dynamic> row) {
    final first = row['episodeStart'];
    final last = row['episodeEnd'];
    if (first is! int) return row['title'] as String;
    final part=row['episodePart'];
    final suffix=part is int?' · Part $part':'';
    if (last is int && last > first) return 'Episodes $first–$last (combined)$suffix';
    return 'Episode $first$suffix';
  }

  String _details(Map<String, dynamic> row) {
    if(row['premiereGroup'] is String||row['_localEditions'] is List){
      final qualities=(row['qualities'] as List? ?? const []).join(' / ');
      final languages=(row['languages'] as List? ?? const []).join(' / ');
      return [if(const {'series','anime'}.contains(row['category']))'${row['episodeCount']??1} episodes',if(qualities.isNotEmpty)qualities,if(languages.isNotEmpty)languages].join(' · ');
    }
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
    final available = MediaQuery.sizeOf(context).width - 24;
    final grid=_category!='all';
    final width = grid ? ((available-16)/3).clamp(1.0, double.infinity).toDouble() : (available * .36).clamp(108.0, 170.0).toDouble();
    double heightFor(String? category)=>category=='video'?width*9/16:width*1.5;
    String? previousCategory;
    void flush() {
      if (cards.isEmpty) return;
      final shelf = List<Widget>.of(cards);
      if(grid){
        widgets.add(Wrap(spacing:8,runSpacing:16,children:shelf));
        cards.clear();
        return;
      }
      widgets.add(SizedBox(
        height: heightFor(previousCategory) + MediaQuery.textScalerOf(context).scale(125),
        child: NotificationListener<ScrollNotification>(
          onNotification: (notice) {
            if (notice.metrics.axis == Axis.horizontal && notice.metrics.extentAfter < 240 &&
                _catalogVisible && !_loading && _nextPage != null && _error.isEmpty && _emptyPages < 4) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _catalogVisible && !_loading && _nextPage != null && _error.isEmpty && _emptyPages < 4) unawaited(_load(more: true));
              });
            }
            return false;
          },
          child: ListView.separated(
            key: PageStorageKey<String>('premiere-shelf-'+(shelf.first.key?.toString()??'items')),
            scrollDirection: Axis.horizontal,
            itemCount: shelf.length,
            itemBuilder: (_, index) => shelf[index],
            separatorBuilder: (_, __) => const SizedBox(width: 10),
          ),
        ),
      ));
      cards.clear();
    }
    final ordered=[for(final kind in const ['movies','series','anime','video']) ..._rows.where((row)=>row['category']==kind)];
    for(final row in ordered){
      final category=row['category'] as String;
      final height=heightFor(category);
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
            if(_catalogUid!=null)
              _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_catalogUid,id,row['draft'],version])),
                uid:_catalogUid!,id:id,version:version,row:row,ownerPreview:row['draft']==true,width:width,height:height,fit:BoxFit.contain)
            else const Center(child:Icon(Icons.movie_outlined,color:Colors.white38,size:32)),
            const Positioned(right:8,bottom:8,child:Icon(Icons.play_circle_fill,color:Colors.white,size:27,shadows:[Shadow(color:Colors.black,blurRadius:8)])),
          ]))),
          const SizedBox(height:7),
          Text(group==null?(row['seriesTitle']?.toString().trim().isNotEmpty==true?row['seriesTitle'] as String:row['title'] as String):_episodeLabel(row),maxLines:4,overflow:TextOverflow.ellipsis,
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
      if (_ownerAvailable) PopupMenuButton<bool>(
        tooltip:'Catalog administration',
        onSelected:(preview){
          if(_loading||preview==_ownerPreview)return;
          setState(()=>_ownerPreview=preview);
          unawaited(_load());
        },
        itemBuilder:(_)=>const [
          PopupMenuItem(value:false,child:Text('Public Premiere')),
          PopupMenuItem(value:true,child:Text('Private catalog preview')),
        ]),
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
                  if(_category==item.$1)return;
                  if(_catalogScroll.hasClients)_catalogScroll.jumpTo(0);
                  setState(() => _category = item.$1);
                  unawaited(_load());
                })),
        ]),
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_ownerPreview && _catalogStatus.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Text(_catalogStatus, style: const TextStyle(fontSize: 12, color: Colors.white60))),
      if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Column(children:[Text(_error,textAlign:TextAlign.center),if(!_loading)TextButton.icon(onPressed:()=>unawaited(_load()),icon:const Icon(Icons.refresh),label:const Text('Retry catalog'))])),
      Expanded(child: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(controller: _catalogScroll, physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12), children: [
          if (_rows.isEmpty && !_loading && _error.isEmpty)
            Padding(padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Icon(Icons.movie_outlined,size:40,color:Colors.white54),
                const SizedBox(height:12),
                Text(_ownerPreview?'No imported videos found.':_search.text.trim().isNotEmpty||_category!='all'?'No matching titles.':'No published videos available yet.',textAlign:TextAlign.center),
                if(_ownerAvailable&&!_ownerPreview&&_search.text.trim().isEmpty&&_category=='all')
                  const Padding(padding:EdgeInsets.only(top:8),child:Text('Check channel import and publication on the server.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white60))),
                TextButton.icon(icon:const Icon(Icons.refresh),label:const Text('Refresh'),onPressed:()=>unawaited(_load())),
              ])),
          if(!_ownerPreview) const MayaAdSlot(key:ValueKey('premiere_catalog_banner')),
          ..._catalogCards(context),
          if (_nextPage != null)
            TextButton(onPressed: _loading ? null : () { _emptyPages = 0; unawaited(_load(more: true)); },
              child: Text(_loading ? 'Loading more titles…' : 'Load more titles')),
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
  bool _motionForward=true;
  int _generation=0;
  @override void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _uid=FirebaseAuth.instance.currentUser?.uid;
    _premiereDeletions.addListener(_removeDeleted);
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
      // Bounce the single set of unique titles rather than cloning cards.
      if(p.pixels<=1.0)_motionForward=true;
      if(p.pixels>=p.maxScrollExtent-1.0)_motionForward=false;
      final x=p.pixels+(_motionForward?1.0:-1.0);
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
      await _loadPremiereDeletions(uid!);
      Future<http.Response> getPage(Map<String,String> query)=>http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',query),
        headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
      // Use the public feed for every account, including the owner. An empty
      // verification batch does not mean there are no playable later entries.
      final seen=<String>{};
      final rows=<Map<String,dynamic>>[];
      final coldStart=_items.isEmpty;
      int? page=1;
      for(var attempt=0;attempt<12&&page!=null&&mayaPremiereGroupRows(rows).length<12;attempt++){
        final current=page;
        final response=await getPage({'category':'all','page':'$current','ready':'1','sort':'release','grouped':'1','featured':'1'});
        if(!mounted||generation!=_generation||FirebaseAuth.instance.currentUser?.uid!=uid)return;
        if(response.statusCode==401||response.statusCode==403){setState(()=>_items=[]);return;}
        if(response.statusCode!=200||response.bodyBytes.length>512*1024)return;
        final data=jsonDecode(response.body);
        if(data is! Map||data['success']!=true||data['items'] is! List||data['ownerPreview']==true)return;
        rows.addAll((data['items'] as List).whereType<Map>().where((row)=>!_premiereRowDeleted(uid,row)&&row['draft']!=true&&row['playbackAvailable']==true&&row['id'] is String&&row['title'] is String&&seen.add(row['id'] as String)).map(_premiereDisplayRow));
        // Show the first verified titles immediately; do not wait for all pages.
        if(coldStart&&rows.isNotEmpty){
          final visible=mayaPremiereGroupRows(rows.where((row)=>!_premiereRowDeleted(uid,row))).take(12).toList();
          if(visible.isNotEmpty)setState(()=>_items=visible);
        }
        final next=data['nextPage'];
        page=next is int&&next>current?next:null;
      }
      if(!mounted||generation!=_generation||FirebaseAuth.instance.currentUser?.uid!=uid)return;
      setState(()=>_items=mayaPremiereGroupRows(rows.where((row)=>!_premiereRowDeleted(uid,row))).take(12).toList());
      if(coldStart) _warmPremiereEpisodeLists(_items,uid);
      // Prepare the next cards before they scroll into view; bound concurrency.
      final warm=List<Map<String,dynamic>>.of(_items);
      unawaited(()async{
        for(var i=0;i<warm.length;i+=3){
          if(!mounted||generation!=_generation||FirebaseAuth.instance.currentUser?.uid!=uid)return;
          await Future.wait(warm.skip(i).take(3).map((row)async{
            final url=await _premiereMatchingPoster(row);
            if(url!=null&&mounted&&generation==_generation&&FirebaseAuth.instance.currentUser?.uid==uid)await _PremierePublicArtworkCache.image(url);
          }));
        }
      }());
    }catch(_){}finally{if(generation==_generation)_busy=false;}
  }
  void _open([Map<String,dynamic>? row]){
    final uid=FirebaseAuth.instance.currentUser?.uid;
    if(uid==null||!_mayaAuthorized(uid)){
      Navigator.of(context).popUntil((route)=>route.isFirst);
      return;
    }
    if(row!=null&&uid==_uid){
      unawaited(_mayaOpenVerifiedPremiere(context,row,uid));
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const _MayaTelegramCinemaCatalog()));
  }
  void _removeDeleted() {
    if (_items.any((row) => _premiereRowDeleted(_uid,row))) {
      setState(() => _items.removeWhere((row) => _premiereRowDeleted(_uid,row)));
    }
  }
  @override void dispose(){_premiereDeletions.removeListener(_removeDeleted);_generation++;_motion?.cancel();_refresh?.cancel();unawaited(_auth?.cancel());_scroll.dispose();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override Widget build(BuildContext context){
    if(_uid!=FirebaseAuth.instance.currentUser?.uid)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(14,8,14,12),child:Material(
      color:AppThemes.kCardBg,borderRadius:BorderRadius.circular(16),
      clipBehavior:Clip.antiAlias,
      child:SizedBox(height:_items.isEmpty?96:191,child:Column(children:[
        SizedBox(height:48,child:InkWell(onTap:()=>_open(),child:Padding(
          padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
            const Icon(Icons.auto_awesome_rounded,color:AppThemes.kGreen,size:15),
            const SizedBox(width:7),
            const Expanded(child:_MayaPremiereWordmark(fontSize:14)),
            const Text('View all',style:TextStyle(fontSize:11,color:AppThemes.kDimGreen)),
            const SizedBox(width:4),const Icon(Icons.chevron_right_rounded,size:16,color:AppThemes.kDimGreen),
          ]),
        ))),
        if(_items.isEmpty) Expanded(child:InkWell(onTap:()=>_open(),child:const Center(
          child:Text('No verified releases available yet',style:TextStyle(fontSize:12,color:Colors.white60))))),
        if(_items.isNotEmpty) Padding(padding:const EdgeInsets.fromLTRB(12,0,12,4),child:Align(alignment:Alignment.centerLeft,child:Text('TOP 12 · LATEST VERIFIED RELEASES',style:const TextStyle(color:AppThemes.kDimGreen,fontSize:10,fontWeight:FontWeight.w700,letterSpacing:.6)))),
        if(_items.isNotEmpty) Expanded(child:LayoutBuilder(builder:(context,box){
          return Listener(
            onPointerDown:(_)=>_touching=true,onPointerUp:(_)=>_touching=false,onPointerCancel:(_)=>_touching=false,
            child:ListView.builder(controller:_scroll,scrollDirection:Axis.horizontal,
              padding:const EdgeInsets.only(left:10,right:10,bottom:7),itemExtent:112,
              itemCount:_items.length,itemBuilder:(context,index){
                final row=_items[index];final id=row['id'] as String;final version=row['thumbnailVersion']?.toString()??'0';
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
                    if(_uid!=null)
                      _MayaOwnerCatalogThumb(key:ValueKey(jsonEncode([_uid,id,version])),uid:_uid!,id:id,version:version,row:row,ownerPreview:row['draft']==true,width:104,height:116,fit:BoxFit.contain)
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
    required this.id, required this.version, required this.ownerPreview, required this.row,this.width=86,this.height=56,this.fit=BoxFit.contain});
  final String uid, id, version;
  final Map<String,dynamic> row;
  final bool ownerPreview;
  final double width,height;
  final BoxFit fit;
  @override
  State<_MayaOwnerCatalogThumb> createState() => _MayaOwnerCatalogThumbState();
}

final _mayaPremiereThumbnails = MayaPremiereThumbnailLoader();

final _premierePosterLookups = <String, (DateTime, Future<String?>)>{};

// Persist only public artwork, never authenticated Telegram media or tokens.
class _PremierePublicArtworkCache {
  static const _limit=40*1024*1024;
  static const _maxImage=2*1024*1024;
  static final _pending=<String,Future<Uint8List?>>{};
  // Public editorial artwork only: small bounded in-memory cache above disk.
  static final _memory=<String,Uint8List>{};
  static int _memoryBytes=0;
  static const _memoryLimit=8*1024*1024;
  static Future<Directory>? _directory;
  static Future<void> _writes=Future<void>.value();
  static Future<Directory> _dir()=>_directory??=() async {
    final root=await getTemporaryDirectory();
    return Directory(root.path+'/maya_public_artwork_v1').create(recursive:true);
  }();
  static bool allowed(Uri? u)=>u!=null&&u.scheme=='https'&&u.port==443&&u.userInfo.isEmpty&&!u.hasQuery&&!u.hasFragment&&
    ((const {'m.media-amazon.com','images-na.ssl-images-amazon.com'}.contains(u.host)&&RegExp(r'^/images/M/[A-Za-z0-9_@.,%+-]+\.(?:jpg|jpeg|png|webp)&&RegExp(r'^/t/p/(?:w\d+|original)/[A-Za-z0-9_-]+\.(?:jpg|jpeg|png|webp)$',caseSensitive:false).hasMatch(u.path))||
    (u.host=='static.tvmaze.com'&&RegExp(r'^/uploads/images/[A-Za-z0-9_]+/\d+/\d+\.(?:jpg|jpeg|png|webp)$',caseSensitive:false).hasMatch(u.path)));
  static String _name(String key)=>crypto.sha256.convert(utf8.encode(key)).toString();
  static Future<File> _file(String key,String ext)async=>File((await _dir()).path+'/'+_name(key)+'.'+ext);
  static Future<Uint8List?> _read(String key,String ext,Duration age,int max)async{
    try{
      final file=await _file(key,ext),st=await file.stat();
      if(st.type!=FileSystemEntityType.file||st.size<=0||st.size>max||DateTime.now().difference(st.modified)>age)return null;
      return await file.readAsBytes();
    }catch(_){return null;}
  }
  static Future<void> _write(String key,String ext,Uint8List bytes) {
    final next=_writes.then((_)async{
      try{
        final file=await _file(key,ext);
        final tmp=File(file.path+'.tmp');
        await tmp.writeAsBytes(bytes,flush:true);
        await tmp.rename(file.path);
        final files=<({File file,FileStat stat})>[];
        var total=0;
        await for(final entry in (await _dir()).list(followLinks:false)){
          if(entry is! File||!(entry.path.endsWith('.img')||entry.path.endsWith('.url')))continue;
          final st=await entry.stat();
          total+=st.size;files.add((file:entry,stat:st));
        }
        files.sort((a,b)=>a.stat.modified.compareTo(b.stat.modified));
        var count=files.length;
        for(final entry in files){
          if(total<=_limit&&count<=400)break;
          if(entry.file.path==file.path)continue;
          await entry.file.delete();total-=entry.stat.size;count--;
        }
      }catch(_){}
    });
    _writes=next;return next;
  }
  static Future<String?> lookup(String key)async{
    final bytes=await _read(key,'url',const Duration(hours:24),2048);
    if(bytes==null)return null;
    try{final url=utf8.decode(bytes);return allowed(Uri.tryParse(url))?url:null;}catch(_){return null;}
  }
  static Future<void> remember(String key,String url)async{
    if(allowed(Uri.tryParse(url)))await _write(key,'url',Uint8List.fromList(utf8.encode(url)));
  }
  static Uri? _imageUri(String url){
    final original=Uri.tryParse(url);
    if(original==null||!allowed(original))return null;
    return original.host=='image.tmdb.org'?original.replace(path:original.path.replaceFirst(RegExp(r'/t/p/[^/]+/'),'/t/p/w500/')):original;
  }
  static Uint8List? peekImage(String url){
    final uri=_imageUri(url);
    return uri==null?null:_memory[uri.toString()];
  }
  static void _rememberImage(String key,Uint8List data){
    final prior=_memory.remove(key);
    if(prior!=null)_memoryBytes-=prior.length;
    while(_memory.isNotEmpty&&(_memory.length>=40||_memoryBytes+data.length>_memoryLimit)){
      _memoryBytes-=_memory.remove(_memory.keys.first)!.length;
    }
    if(data.length<=_memoryLimit){_memory[key]=data;_memoryBytes+=data.length;}
  }
  static Future<Uint8List?> image(String url){
    final uri=_imageUri(url);
    if(uri==null)return Future.value(null);
    final key=uri.toString();
    final cached=_memory[key];
    if(cached!=null){_rememberImage(key,cached);return Future.value(cached);}
    return _pending.putIfAbsent(key,()=>_load(uri,key).then((data){
      if(data!=null)_rememberImage(key,data);
      return data;
    }).whenComplete((){_pending.remove(key);}));
  }
  static Future<Uint8List?> _load(Uri uri,String key)async{
    final saved=await _read(key,'img',const Duration(days:14),_maxImage);
    if(saved!=null&&MayaPremiereThumbnailLoader.isImage(saved))return saved;
    final client=http.Client();
    try{
      final request=http.Request('GET',uri)..followRedirects=false;
      final response=await client.send(request).timeout(const Duration(seconds:8));
      if(response.statusCode!=200||(response.contentLength??0)>_maxImage)return null;
      final bytes=<int>[];
      await for(final chunk in response.stream.timeout(const Duration(seconds:8))){
        if(bytes.length+chunk.length>_maxImage)return null;
        bytes.addAll(chunk);
      }
      final data=Uint8List.fromList(bytes);
      if(!MayaPremiereThumbnailLoader.isImage(data))return null;
      unawaited(_write(key,'img',data));
      return data;
    }catch(_){return null;}finally{client.close();}
  }
}


Map<String,dynamic> _premiereDisplayRow(Map row) {
  // The server is the authority for category, including explicit hashtags.
  // Never promote an unclassified video to a series/movie from its filename.
  return Map<String,dynamic>.from(row);
}

Future<String?> _premiereOfficialArtwork(Map<String,dynamic> row) async {
  final user=FirebaseAuth.instance.currentUser;
  final id=row['id'];
  if(user==null||row['draft']==true||id is! String||!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id))return null;
  try {
    final uri=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'artwork':id});
    final response=await _mayaCatalogRequest(user,(token)=>http.get(uri,headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:18))).timeout(const Duration(seconds:20));
    if(FirebaseAuth.instance.currentUser?.uid!=user.uid||response.statusCode!=200||response.bodyBytes.length>4096)return null;
    final data=jsonDecode(response.body);
    final poster=data is Map&&data['success']==true&&data['poster'] is String?Uri.tryParse(data['poster'] as String):null;
    return _PremierePublicArtworkCache.allowed(poster)?poster.toString():null;
  }catch(_){return null;}
}

Future<String?> _premiereMatchingPoster(Map<String,dynamic> row) async {
  final editorial=Uri.tryParse(row['editorialPoster']?.toString()??'');
  if(_PremierePublicArtworkCache.allowed(editorial))return editorial.toString();
  final query = mayaPremiereArtworkQuery(row);
  final normalized = mayaPremiereArtworkKey(query.title);
  if (normalized.length < 2) return null;
  final key = 'v4|${row['category']}|$normalized|${query.year}|${row['premiereGroup']??row['id']}';
  final now = DateTime.now();
  final cached = _premierePosterLookups[key];
  if (cached != null && now.difference(cached.$1) < const Duration(minutes: 20)) return cached.$2;
  if (_premierePosterLookups.length >= 150) _premierePosterLookups.remove(_premierePosterLookups.keys.first);
  final kind = switch (row['category']) {
    'movies' => MayaCatalogKind.movies, 'series' || 'anime' => MayaCatalogKind.series, _ => MayaCatalogKind.all,
  };
  var diskHit=false;
  final task = () async {
    try {
      if(row['draft']!=true){
        final saved=await _PremierePublicArtworkCache.lookup(key);
        if(saved!=null&&await _PremierePublicArtworkCache.image(saved)!=null){diskHit=true;return saved;}
      }
      final results=await Future.wait([mayaPremiereTvmazePoster(row),_premiereOfficialArtwork(row)]);
      for(final url in results){
        if(url!=null&&(row['draft']==true||await _PremierePublicArtworkCache.image(url)!=null))return url;
      }
      final candidates = <Map<String,dynamic>>[];
      final rejected=<String>{};
      Future<String?> verifiedMatch() async {
        if(query.year.isEmpty&&mayaPremierePosterUrl(candidates,row)==null)return null;
        final match=mayaPremierePosterUrl(candidates.where((candidate)=>!rejected.contains(candidate['poster'])),row);
        if(match==null||row['draft']==true)return match;
        if(await _PremierePublicArtworkCache.image(match)!=null)return match;
        // Compare normalized TMDB paths, independent of size variants.
        final parts=Uri.tryParse(match)?.pathSegments??const <String>[];
        final path=parts.isEmpty?null:parts.last;
        for(final candidate in candidates){
          final url=candidate['poster']?.toString();
          final segments=Uri.tryParse(url??'')?.pathSegments??const <String>[];
          if(url!=null&&path!=null&&segments.isNotEmpty&&segments.last==path)rejected.add(url);
        }
        return null;
      }
      void collect(MayaCatalogPage page) {
        candidates.addAll(page.items.where((item)=>kind==MayaCatalogKind.all||item.kind==kind)
          .map((item)=> <String,dynamic>{'title':item.title,'year':item.year,'poster':item.poster}));
      }
      Future<String?> search(String term,MayaCatalogKind scope) async {
        try {
          await for(final page in MayaCatalogRepository.shared.watchPage(query:term,kind:scope)
              .timeout(const Duration(seconds:15))) {
            collect(page);
            // A known year can be matched immediately, without waiting for
            // unrelated slow providers. Unknown years need the complete set.
            if(query.year.isNotEmpty){
              final match=await verifiedMatch();
              if(match!=null)return match;
            }
          }
        } catch (_) {}
        return await verifiedMatch();
      }
      final words=query.title.split(RegExp(r'\s+')).where((s)=>s.isNotEmpty).toList();
      final terms=<String>{query.title,if(query.year.isNotEmpty) '${query.title} ${query.year}',
        if(words.length>2) words.take(2).join(' ')};
      for(final term in terms){
        final match=await search(term,kind);
        if(match!=null)return match;
      }
      if(kind!=MayaCatalogKind.all)return await search(query.title,MayaCatalogKind.all);
    } catch (_) {}
    return null;
  }();
  _premierePosterLookups[key] = (now, task);
  unawaited(task.then((url) {
    if(url==null && identical(_premierePosterLookups[key]?.$2,task)) _premierePosterLookups.remove(key);
    if(url!=null&&!diskHit&&row['draft']!=true)unawaited(_PremierePublicArtworkCache.remember(key,url));
  }));
  return task;
}


class _MayaOwnerCatalogThumbState extends State<_MayaOwnerCatalogThumb> {
  late Future<Uint8List?> _image;
  late Future<String?> _poster;
  late Future<Uint8List?> _artwork;
  Timer? _retry;
  int _attempt=0;
  int _requestGeneration=0;
  void _reload({bool reset=false}) {
    _retry?.cancel();
    if(reset)_attempt=0;
    final generation=++_requestGeneration;
    _image=_fetch();
    _poster=_premiereMatchingPoster(widget.row);
    _artwork=widget.ownerPreview?Future<Uint8List?>.value(null):_poster.then<Uint8List?>((url)=>url==null?Future<Uint8List?>.value(null):_PremierePublicArtworkCache.image(url));
    final image=_image,poster=_poster,artwork=_artwork;
    unawaited(() async {
      final data=await image;
      if(!mounted||generation!=_requestGeneration||data!=null)return;
      // A resolved poster URL does not prove that the image was downloaded.
      // Retry transient image failures even when metadata lookup succeeded.
      final available=widget.ownerPreview?(await poster)!=null:(await artwork)!=null;
      if(!mounted||generation!=_requestGeneration||available||_attempt>=2)return;
      _retry=Timer(Duration(seconds: _attempt==0?8:30),(){
        if(!mounted||generation!=_requestGeneration||FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
        setState((){_attempt++;_reload();});
      });
    }());
  }
  @override
  void dispose(){_retry?.cancel();_requestGeneration++;super.dispose();}
  @override
  void initState() {
    super.initState();
    _reload(reset:true);
  }
  @override
  void didUpdateWidget(covariant _MayaOwnerCatalogThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.id != widget.id ||
        oldWidget.version != widget.version || oldWidget.ownerPreview != widget.ownerPreview || oldWidget.row['category'] != widget.row['category'] ||
        oldWidget.row['thumbnailAvailable'] != widget.row['thumbnailAvailable'] ||
        oldWidget.row['editorialPoster'] != widget.row['editorialPoster'] ||
        mayaPremiereArtworkQuery(oldWidget.row) != mayaPremiereArtworkQuery(widget.row)) {
      _reload(reset:true);
    }
  }
  Future<Uint8List?> _fetch() {
    // Try authenticated thumbnail even when catalog metadata is stale.
    final uid=widget.uid;
    return _mayaPremiereThumbnails.load(
      uid:uid,id:widget.id,version:widget.version,ownerPreview:widget.ownerPreview,
      currentUid:()=>FirebaseAuth.instance.currentUser?.uid,
      token:(refresh) async {
        final user=FirebaseAuth.instance.currentUser;
        return user?.uid==uid ? await user!.getIdToken(refresh) : null;
      });
  }
  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width, height: widget.height,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<String?>(key:ValueKey(jsonEncode([widget.uid,widget.id,widget.version,widget.ownerPreview,widget.row['editorialPoster'],mayaPremiereArtworkQuery(widget.row).toString()])),future: _poster, builder: (context, poster) {
        if(FirebaseAuth.instance.currentUser?.uid != widget.uid) {
          return const Center(child: Icon(Icons.movie_outlined));
        }
        Widget placeholder()=>ColoredBox(
          color:AppThemes.kCardBg,
          child:Center(child:Padding(padding:const EdgeInsets.all(6),child:Column(
            mainAxisSize:MainAxisSize.min,
            children:[
              Icon(Icons.movie_outlined,color:AppThemes.kGreen,size:widget.height<90?18:28),
              const SizedBox(height:4),
              Text(widget.row['title']?.toString()??'Video',textAlign:TextAlign.center,
                maxLines:widget.height<90?1:3,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:Colors.white70,fontSize:widget.height<90?9:12,fontWeight:FontWeight.w600)),
            ],
          ))),
        );
        Widget fallback() => FutureBuilder<Uint8List?>(future:_image,initialData:_mayaPremiereThumbnails.peek(uid:widget.uid,id:widget.id,version:widget.version,ownerPreview:widget.ownerPreview),builder:(context,snapshot){
          if(FirebaseAuth.instance.currentUser?.uid != widget.uid)return const SizedBox.shrink();
          final data=snapshot.data;
          if(data==null)return placeholder();
          return Image.memory(data,fit:widget.fit,cacheWidth:500,gaplessPlayback:true,
            errorBuilder:(_,__,___)=>placeholder());
        });
        final online=poster.data;
        // Internet artwork wins even when Telegram supplies valid thumbnail bytes.
        if(online!=null){
          final image=widget.ownerPreview?Image.network(online,fit:widget.fit,gaplessPlayback:false,
            errorBuilder:(_,__,___){
              final smaller=online.replaceFirst('/t/p/w780/','/t/p/w500/');
              if(smaller==online)return fallback();
              return Image.network(smaller,fit:widget.fit,gaplessPlayback:false,
                errorBuilder:(_,__,___)=>fallback());
            }):FutureBuilder<Uint8List?>(key:ValueKey(_artwork),future:_artwork,initialData:_PremierePublicArtworkCache.peekImage(online),builder:(context,art){
              if(FirebaseAuth.instance.currentUser?.uid!=widget.uid)return const SizedBox.shrink();
              final bytes=art.data;
              if(bytes==null)return fallback();
              return Image.memory(bytes,fit:widget.fit,cacheWidth:500,gaplessPlayback:true,
                frameBuilder:(_,child,frame,synchronous)=>frame==null&&!synchronous?fallback():child,
                errorBuilder:(_,__,___)=>fallback());
            });
          if(Uri.tryParse(online)?.host=='static.tvmaze.com'){
            return Stack(fit:StackFit.expand,children:[image,Positioned(left:4,bottom:4,child:InkWell(
              onTap:()=>launchUrl(Uri.https('www.tvmaze.com',mayaPremiereTvmazeId(widget.row)==null?'/':'/shows/${mayaPremiereTvmazeId(widget.row)}'),mode:LaunchMode.externalApplication),
              child:const ColoredBox(color:Colors.black87,child:Padding(padding:EdgeInsets.all(3),child:Text('TVmaze',style:TextStyle(fontSize:8,color:Colors.white70))))))]);
          }
          return image;
        }
        return fallback();
      }),
    ),
  );
}

class _MayaPremiereSearchResults extends StatefulWidget{
  final String query;
  const _MayaPremiereSearchResults({super.key,required this.query});
  @override State<_MayaPremiereSearchResults> createState()=>_MayaPremiereSearchResultsState();
}
class _MayaPremiereSearchResultsState extends State<_MayaPremiereSearchResults>{
  final FirebaseAuth? _auth = Firebase.apps.isEmpty ? null : FirebaseAuth.instance;
  late final String? _uid = _auth?.currentUser?.uid;
  late Future<List<Map<String,dynamic>>> _results=_fetch();
  Timer? _refresh;
  @override void initState(){
    super.initState();
    _premiereDeletions.addListener(_changed);
    _refresh=Timer.periodic(const Duration(seconds:30),(_){if(mounted)setState(()=>_results=_fetch());});
  }
  void _changed(){if(mounted)setState((){});}
  @override void dispose(){_refresh?.cancel();_premiereDeletions.removeListener(_changed);super.dispose();}
  Future<List<Map<String,dynamic>>> _fetch()async{
    final user=_auth?.currentUser;
    final token=await user?.getIdToken();
    if(token==null||user?.uid!=_uid)return [];
    await _loadPremiereDeletions(user!.uid);
    final uri=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'q':widget.query,'category':'all','page':'1','ready':'1','sort':'release','grouped':'1'});
    final response=await http.get(uri,headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
    if(_auth?.currentUser?.uid!=_uid||response.statusCode!=200||response.bodyBytes.length>512*1024)return [];
    final data=jsonDecode(response.body);
    if(data is! Map||data['success']!=true||data['ownerPreview']==true||data['items'] is! List)return [];
    final ids=<String>{};
    return mayaPremiereGroupRows((data['items'] as List).whereType<Map>().where((r)=>!_premiereRowDeleted(_uid,r)&&r['draft']!=true&&r['playbackAvailable']==true&&r['id'] is String&&r['title'] is String&&ids.add(r['id'] as String)).map(_premiereDisplayRow));
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:_results,builder:(ctx,snapshot){
    if(_uid==null||_auth?.currentUser?.uid!=_uid)return const SizedBox.shrink();
    final rows=(snapshot.data??[]).where((row)=>!_premiereRowDeleted(_uid,row)).toList();
    if(rows.isEmpty)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(12,8,12,12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Expanded(child:_MayaPremiereWordmark(fontSize:16)),TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_MayaTelegramCinemaCatalog(initialQuery:widget.query))),child:const Text('View all'))]),
      for(final category in const [('movies','Movies'),('series','Web Series'),('anime','Anime'),('video','Videos')])
        if(rows.any((r)=>r['category']==category.$1))...[
          Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text(category.$2,style:const TextStyle(color:Colors.white70,fontWeight:FontWeight.w600))),
          SizedBox(height:category.$1=='video'?145:260,child:ListView(scrollDirection:Axis.horizontal,children:[
            for(final row in rows.where((r)=>r['category']==category.$1))
              Padding(padding:const EdgeInsets.only(right:10),child:SizedBox(width:125,child:InkWell(onTap:()=>_mayaOpenVerifiedPremiere(context,row,_uid!),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                ClipRRect(borderRadius:BorderRadius.circular(8),child:Stack(children:[
                  _MayaOwnerCatalogThumb(uid:_uid!,id:row['id'] as String,row:row,version:row['thumbnailVersion']?.toString()??'0',ownerPreview:false,width:125,height:category.$1=='video'?72:187.5,fit:BoxFit.contain),
                  const Positioned(right:5,bottom:5,child:Icon(Icons.play_circle_fill,color:Colors.white,size:22)),
                ])),
                const SizedBox(height:5),
                Text(row['title'] as String,maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600)),
              ])))),
          ])),
        ],
      const MayaAdSlot(key:ValueKey('premiere_search_banner')),
    ]));
  });
}


class _MayaPremiereWordmark extends StatelessWidget {
  const _MayaPremiereWordmark({required this.fontSize});
  final double fontSize;

  @override
  Widget build(BuildContext context) => Text.rich(
    const TextSpan(children: [
      TextSpan(text: 'Maya'),
      TextSpan(text: 'Jaal', style: TextStyle(color: AppThemes.kGreen)),
      TextSpan(text: ' Premiere'),
    ]),
    maxLines: 1, overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800, letterSpacing: -.2),
  );
}
,caseSensitive:false).hasMatch(u.path))||
    (u.host=='image.tmdb.org'&&RegExp(r'^/t/p/(?:w\d+|original)/[A-Za-z0-9_-]+\.(?:jpg|jpeg|png|webp)$',caseSensitive:false).hasMatch(u.path))||
    (u.host=='static.tvmaze.com'&&RegExp(r'^/uploads/images/[A-Za-z0-9_]+/\d+/\d+\.(?:jpg|jpeg|png|webp)$',caseSensitive:false).hasMatch(u.path)));
  static String _name(String key)=>crypto.sha256.convert(utf8.encode(key)).toString();
  static Future<File> _file(String key,String ext)async=>File((await _dir()).path+'/'+_name(key)+'.'+ext);
  static Future<Uint8List?> _read(String key,String ext,Duration age,int max)async{
    try{
      final file=await _file(key,ext),st=await file.stat();
      if(st.type!=FileSystemEntityType.file||st.size<=0||st.size>max||DateTime.now().difference(st.modified)>age)return null;
      return await file.readAsBytes();
    }catch(_){return null;}
  }
  static Future<void> _write(String key,String ext,Uint8List bytes) {
    final next=_writes.then((_)async{
      try{
        final file=await _file(key,ext);
        final tmp=File(file.path+'.tmp');
        await tmp.writeAsBytes(bytes,flush:true);
        await tmp.rename(file.path);
        final files=<({File file,FileStat stat})>[];
        var total=0;
        await for(final entry in (await _dir()).list(followLinks:false)){
          if(entry is! File||!(entry.path.endsWith('.img')||entry.path.endsWith('.url')))continue;
          final st=await entry.stat();
          total+=st.size;files.add((file:entry,stat:st));
        }
        files.sort((a,b)=>a.stat.modified.compareTo(b.stat.modified));
        var count=files.length;
        for(final entry in files){
          if(total<=_limit&&count<=400)break;
          if(entry.file.path==file.path)continue;
          await entry.file.delete();total-=entry.stat.size;count--;
        }
      }catch(_){}
    });
    _writes=next;return next;
  }
  static Future<String?> lookup(String key)async{
    final bytes=await _read(key,'url',const Duration(hours:24),2048);
    if(bytes==null)return null;
    try{final url=utf8.decode(bytes);return allowed(Uri.tryParse(url))?url:null;}catch(_){return null;}
  }
  static Future<void> remember(String key,String url)async{
    if(allowed(Uri.tryParse(url)))await _write(key,'url',Uint8List.fromList(utf8.encode(url)));
  }
  static Uri? _imageUri(String url){
    final original=Uri.tryParse(url);
    if(original==null||!allowed(original))return null;
    return original.host=='image.tmdb.org'?original.replace(path:original.path.replaceFirst(RegExp(r'/t/p/[^/]+/'),'/t/p/w500/')):original;
  }
  static Uint8List? peekImage(String url){
    final uri=_imageUri(url);
    return uri==null?null:_memory[uri.toString()];
  }
  static void _rememberImage(String key,Uint8List data){
    final prior=_memory.remove(key);
    if(prior!=null)_memoryBytes-=prior.length;
    while(_memory.isNotEmpty&&(_memory.length>=40||_memoryBytes+data.length>_memoryLimit)){
      _memoryBytes-=_memory.remove(_memory.keys.first)!.length;
    }
    if(data.length<=_memoryLimit){_memory[key]=data;_memoryBytes+=data.length;}
  }
  static Future<Uint8List?> image(String url){
    final uri=_imageUri(url);
    if(uri==null)return Future.value(null);
    final key=uri.toString();
    final cached=_memory[key];
    if(cached!=null){_rememberImage(key,cached);return Future.value(cached);}
    return _pending.putIfAbsent(key,()=>_load(uri,key).then((data){
      if(data!=null)_rememberImage(key,data);
      return data;
    }).whenComplete((){_pending.remove(key);}));
  }
  static Future<Uint8List?> _load(Uri uri,String key)async{
    final saved=await _read(key,'img',const Duration(days:14),_maxImage);
    if(saved!=null&&MayaPremiereThumbnailLoader.isImage(saved))return saved;
    final client=http.Client();
    try{
      final request=http.Request('GET',uri)..followRedirects=false;
      final response=await client.send(request).timeout(const Duration(seconds:8));
      if(response.statusCode!=200||(response.contentLength??0)>_maxImage)return null;
      final bytes=<int>[];
      await for(final chunk in response.stream.timeout(const Duration(seconds:8))){
        if(bytes.length+chunk.length>_maxImage)return null;
        bytes.addAll(chunk);
      }
      final data=Uint8List.fromList(bytes);
      if(!MayaPremiereThumbnailLoader.isImage(data))return null;
      unawaited(_write(key,'img',data));
      return data;
    }catch(_){return null;}finally{client.close();}
  }
}


Map<String,dynamic> _premiereDisplayRow(Map row) {
  // The server is the authority for category, including explicit hashtags.
  // Never promote an unclassified video to a series/movie from its filename.
  return Map<String,dynamic>.from(row);
}

Future<String?> _premiereOfficialArtwork(Map<String,dynamic> row) async {
  final user=FirebaseAuth.instance.currentUser;
  final id=row['id'];
  if(user==null||row['draft']==true||id is! String||!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id))return null;
  try {
    final uri=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'artwork':id});
    final response=await _mayaCatalogRequest(user,(token)=>http.get(uri,headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:8))).timeout(const Duration(seconds:10));
    if(FirebaseAuth.instance.currentUser?.uid!=user.uid||response.statusCode!=200||response.bodyBytes.length>4096)return null;
    final data=jsonDecode(response.body);
    final poster=data is Map&&data['success']==true&&data['poster'] is String?Uri.tryParse(data['poster'] as String):null;
    return _PremierePublicArtworkCache.allowed(poster)?poster.toString():null;
  }catch(_){return null;}
}

Future<String?> _premiereMatchingPoster(Map<String,dynamic> row) async {
  final editorial=Uri.tryParse(row['editorialPoster']?.toString()??'');
  if(editorial!=null&&editorial.scheme=='https'&&editorial.port==443&&editorial.userInfo.isEmpty&&!editorial.hasQuery&&!editorial.hasFragment&&
     ((editorial.host=='image.tmdb.org'&&RegExp(r'^/t/p/(?:w\d+|original)/[A-Za-z0-9_-]+\.(?:jpg|jpeg|png|webp)$',caseSensitive:false).hasMatch(editorial.path))||
      (editorial.host=='static.tvmaze.com'&&RegExp(r'^/uploads/images/[A-Za-z0-9_]+/\d+/\d+\.(?:jpg|jpeg|png|webp)$',caseSensitive:false).hasMatch(editorial.path))))return editorial.toString();
  final query = mayaPremiereArtworkQuery(row);
  final normalized = mayaPremiereArtworkKey(query.title);
  if (normalized.length < 2) return null;
  final key = 'v4|${row['category']}|$normalized|${query.year}|${row['premiereGroup']??row['id']}';
  final now = DateTime.now();
  final cached = _premierePosterLookups[key];
  if (cached != null && now.difference(cached.$1) < const Duration(minutes: 20)) return cached.$2;
  if (_premierePosterLookups.length >= 150) _premierePosterLookups.remove(_premierePosterLookups.keys.first);
  final kind = switch (row['category']) {
    'movies' => MayaCatalogKind.movies, 'series' || 'anime' => MayaCatalogKind.series, _ => MayaCatalogKind.all,
  };
  var diskHit=false;
  final task = () async {
    try {
      if(row['draft']!=true){
        final saved=await _PremierePublicArtworkCache.lookup(key);
        if(saved!=null&&await _PremierePublicArtworkCache.image(saved)!=null){diskHit=true;return saved;}
      }
      final results=await Future.wait([mayaPremiereTvmazePoster(row),_premiereOfficialArtwork(row)]);
      for(final url in results){
        if(url!=null&&(row['draft']==true||await _PremierePublicArtworkCache.image(url)!=null))return url;
      }
      final candidates = <Map<String,dynamic>>[];
      final rejected=<String>{};
      Future<String?> verifiedMatch() async {
        if(query.year.isEmpty&&mayaPremierePosterUrl(candidates,row)==null)return null;
        final match=mayaPremierePosterUrl(candidates.where((candidate)=>!rejected.contains(candidate['poster'])),row);
        if(match==null||row['draft']==true)return match;
        if(await _PremierePublicArtworkCache.image(match)!=null)return match;
        // Compare normalized TMDB paths, independent of size variants.
        final parts=Uri.tryParse(match)?.pathSegments??const <String>[];
        final path=parts.isEmpty?null:parts.last;
        for(final candidate in candidates){
          final url=candidate['poster']?.toString();
          final segments=Uri.tryParse(url??'')?.pathSegments??const <String>[];
          if(url!=null&&path!=null&&segments.isNotEmpty&&segments.last==path)rejected.add(url);
        }
        return null;
      }
      void collect(MayaCatalogPage page) {
        candidates.addAll(page.items.where((item)=>kind==MayaCatalogKind.all||item.kind==kind)
          .map((item)=> <String,dynamic>{'title':item.title,'year':item.year,'poster':item.poster}));
      }
      Future<String?> search(String term,MayaCatalogKind scope) async {
        try {
          await for(final page in MayaCatalogRepository.shared.watchPage(query:term,kind:scope)
              .timeout(const Duration(seconds:15))) {
            collect(page);
            // A known year can be matched immediately, without waiting for
            // unrelated slow providers. Unknown years need the complete set.
            if(query.year.isNotEmpty){
              final match=await verifiedMatch();
              if(match!=null)return match;
            }
          }
        } catch (_) {}
        return await verifiedMatch();
      }
      final words=query.title.split(RegExp(r'\s+')).where((s)=>s.isNotEmpty).toList();
      final terms=<String>{query.title,if(query.year.isNotEmpty) '${query.title} ${query.year}',
        if(words.length>2) words.take(2).join(' ')};
      for(final term in terms){
        final match=await search(term,kind);
        if(match!=null)return match;
      }
      if(kind!=MayaCatalogKind.all)return await search(query.title,MayaCatalogKind.all);
    } catch (_) {}
    return null;
  }();
  _premierePosterLookups[key] = (now, task);
  unawaited(task.then((url) {
    if(url==null && identical(_premierePosterLookups[key]?.$2,task)) _premierePosterLookups.remove(key);
    if(url!=null&&!diskHit&&row['draft']!=true)unawaited(_PremierePublicArtworkCache.remember(key,url));
  }));
  return task;
}


class _MayaOwnerCatalogThumbState extends State<_MayaOwnerCatalogThumb> {
  late Future<Uint8List?> _image;
  late Future<String?> _poster;
  late Future<Uint8List?> _artwork;
  Timer? _retry;
  int _attempt=0;
  int _requestGeneration=0;
  void _reload({bool reset=false}) {
    _retry?.cancel();
    if(reset)_attempt=0;
    final generation=++_requestGeneration;
    _image=_fetch();
    _poster=_premiereMatchingPoster(widget.row);
    _artwork=widget.ownerPreview?Future<Uint8List?>.value(null):_poster.then<Uint8List?>((url)=>url==null?Future<Uint8List?>.value(null):_PremierePublicArtworkCache.image(url));
    final image=_image,poster=_poster,artwork=_artwork;
    unawaited(() async {
      final data=await image;
      if(!mounted||generation!=_requestGeneration||data!=null)return;
      // A resolved poster URL does not prove that the image was downloaded.
      // Retry transient image failures even when metadata lookup succeeded.
      final available=widget.ownerPreview?(await poster)!=null:(await artwork)!=null;
      if(!mounted||generation!=_requestGeneration||available||_attempt>=2)return;
      _retry=Timer(Duration(seconds: _attempt==0?8:30),(){
        if(!mounted||generation!=_requestGeneration||FirebaseAuth.instance.currentUser?.uid!=widget.uid)return;
        setState((){_attempt++;_reload();});
      });
    }());
  }
  @override
  void dispose(){_retry?.cancel();_requestGeneration++;super.dispose();}
  @override
  void initState() {
    super.initState();
    _reload(reset:true);
  }
  @override
  void didUpdateWidget(covariant _MayaOwnerCatalogThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.id != widget.id ||
        oldWidget.version != widget.version || oldWidget.ownerPreview != widget.ownerPreview || oldWidget.row['category'] != widget.row['category'] ||
        oldWidget.row['thumbnailAvailable'] != widget.row['thumbnailAvailable'] ||
        oldWidget.row['editorialPoster'] != widget.row['editorialPoster'] ||
        mayaPremiereArtworkQuery(oldWidget.row) != mayaPremiereArtworkQuery(widget.row)) {
      _reload(reset:true);
    }
  }
  Future<Uint8List?> _fetch() {
    // Try authenticated thumbnail even when catalog metadata is stale.
    final uid=widget.uid;
    return _mayaPremiereThumbnails.load(
      uid:uid,id:widget.id,version:widget.version,ownerPreview:widget.ownerPreview,
      currentUid:()=>FirebaseAuth.instance.currentUser?.uid,
      token:(refresh) async {
        final user=FirebaseAuth.instance.currentUser;
        return user?.uid==uid ? await user!.getIdToken(refresh) : null;
      });
  }
  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width, height: widget.height,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: FutureBuilder<String?>(key:ValueKey(jsonEncode([widget.uid,widget.id,widget.version,widget.ownerPreview,widget.row['editorialPoster'],mayaPremiereArtworkQuery(widget.row).toString()])),future: _poster, builder: (context, poster) {
        if(FirebaseAuth.instance.currentUser?.uid != widget.uid) {
          return const Center(child: Icon(Icons.movie_outlined));
        }
        Widget placeholder()=>ColoredBox(
          color:AppThemes.kCardBg,
          child:Center(child:Padding(padding:const EdgeInsets.all(6),child:Column(
            mainAxisSize:MainAxisSize.min,
            children:[
              Icon(Icons.movie_outlined,color:AppThemes.kGreen,size:widget.height<90?18:28),
              const SizedBox(height:4),
              Text(widget.row['title']?.toString()??'Video',textAlign:TextAlign.center,
                maxLines:widget.height<90?1:3,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:Colors.white70,fontSize:widget.height<90?9:12,fontWeight:FontWeight.w600)),
            ],
          ))),
        );
        Widget fallback() => FutureBuilder<Uint8List?>(future:_image,initialData:_mayaPremiereThumbnails.peek(uid:widget.uid,id:widget.id,version:widget.version,ownerPreview:widget.ownerPreview),builder:(context,snapshot){
          if(FirebaseAuth.instance.currentUser?.uid != widget.uid)return const SizedBox.shrink();
          final data=snapshot.data;
          if(data==null)return placeholder();
          return Image.memory(data,fit:widget.fit,cacheWidth:500,gaplessPlayback:true,
            errorBuilder:(_,__,___)=>placeholder());
        });
        final online=poster.data;
        // Internet artwork wins even when Telegram supplies valid thumbnail bytes.
        if(online!=null){
          final image=widget.ownerPreview?Image.network(online,fit:widget.fit,gaplessPlayback:false,
            errorBuilder:(_,__,___){
              final smaller=online.replaceFirst('/t/p/w780/','/t/p/w500/');
              if(smaller==online)return fallback();
              return Image.network(smaller,fit:widget.fit,gaplessPlayback:false,
                errorBuilder:(_,__,___)=>fallback());
            }):FutureBuilder<Uint8List?>(key:ValueKey(_artwork),future:_artwork,initialData:_PremierePublicArtworkCache.peekImage(online),builder:(context,art){
              if(FirebaseAuth.instance.currentUser?.uid!=widget.uid)return const SizedBox.shrink();
              final bytes=art.data;
              if(bytes==null)return fallback();
              return Image.memory(bytes,fit:widget.fit,cacheWidth:500,gaplessPlayback:true,
                frameBuilder:(_,child,frame,synchronous)=>frame==null&&!synchronous?fallback():child,
                errorBuilder:(_,__,___)=>fallback());
            });
          if(Uri.tryParse(online)?.host=='static.tvmaze.com'){
            return Stack(fit:StackFit.expand,children:[image,Positioned(left:4,bottom:4,child:InkWell(
              onTap:()=>launchUrl(Uri.https('www.tvmaze.com',mayaPremiereTvmazeId(widget.row)==null?'/':'/shows/${mayaPremiereTvmazeId(widget.row)}'),mode:LaunchMode.externalApplication),
              child:const ColoredBox(color:Colors.black87,child:Padding(padding:EdgeInsets.all(3),child:Text('TVmaze',style:TextStyle(fontSize:8,color:Colors.white70))))))]);
          }
          return image;
        }
        return fallback();
      }),
    ),
  );
}

class _MayaPremiereSearchResults extends StatefulWidget{
  final String query;
  const _MayaPremiereSearchResults({super.key,required this.query});
  @override State<_MayaPremiereSearchResults> createState()=>_MayaPremiereSearchResultsState();
}
class _MayaPremiereSearchResultsState extends State<_MayaPremiereSearchResults>{
  final FirebaseAuth? _auth = Firebase.apps.isEmpty ? null : FirebaseAuth.instance;
  late final String? _uid = _auth?.currentUser?.uid;
  late Future<List<Map<String,dynamic>>> _results=_fetch();
  Timer? _refresh;
  @override void initState(){
    super.initState();
    _premiereDeletions.addListener(_changed);
    _refresh=Timer.periodic(const Duration(seconds:30),(_){if(mounted)setState(()=>_results=_fetch());});
  }
  void _changed(){if(mounted)setState((){});}
  @override void dispose(){_refresh?.cancel();_premiereDeletions.removeListener(_changed);super.dispose();}
  Future<List<Map<String,dynamic>>> _fetch()async{
    final user=_auth?.currentUser;
    final token=await user?.getIdToken();
    if(token==null||user?.uid!=_uid)return [];
    await _loadPremiereDeletions(user!.uid);
    final uri=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'q':widget.query,'category':'all','page':'1','ready':'1','sort':'release','grouped':'1'});
    final response=await http.get(uri,headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:15));
    if(_auth?.currentUser?.uid!=_uid||response.statusCode!=200||response.bodyBytes.length>512*1024)return [];
    final data=jsonDecode(response.body);
    if(data is! Map||data['success']!=true||data['ownerPreview']==true||data['items'] is! List)return [];
    final ids=<String>{};
    return mayaPremiereGroupRows((data['items'] as List).whereType<Map>().where((r)=>!_premiereRowDeleted(_uid,r)&&r['draft']!=true&&r['playbackAvailable']==true&&r['id'] is String&&r['title'] is String&&ids.add(r['id'] as String)).map(_premiereDisplayRow));
  }
  @override Widget build(BuildContext context)=>FutureBuilder<List<Map<String,dynamic>>>(future:_results,builder:(ctx,snapshot){
    if(_uid==null||_auth?.currentUser?.uid!=_uid)return const SizedBox.shrink();
    final rows=(snapshot.data??[]).where((row)=>!_premiereRowDeleted(_uid,row)).toList();
    if(rows.isEmpty)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.fromLTRB(12,8,12,12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[const Expanded(child:_MayaPremiereWordmark(fontSize:16)),TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>_MayaTelegramCinemaCatalog(initialQuery:widget.query))),child:const Text('View all'))]),
      for(final category in const [('movies','Movies'),('series','Web Series'),('anime','Anime'),('video','Videos')])
        if(rows.any((r)=>r['category']==category.$1))...[
          Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text(category.$2,style:const TextStyle(color:Colors.white70,fontWeight:FontWeight.w600))),
          SizedBox(height:category.$1=='video'?145:260,child:ListView(scrollDirection:Axis.horizontal,children:[
            for(final row in rows.where((r)=>r['category']==category.$1))
              Padding(padding:const EdgeInsets.only(right:10),child:SizedBox(width:125,child:InkWell(onTap:()=>_mayaOpenVerifiedPremiere(context,row,_uid!),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                ClipRRect(borderRadius:BorderRadius.circular(8),child:Stack(children:[
                  _MayaOwnerCatalogThumb(uid:_uid!,id:row['id'] as String,row:row,version:row['thumbnailVersion']?.toString()??'0',ownerPreview:false,width:125,height:category.$1=='video'?72:187.5,fit:BoxFit.contain),
                  const Positioned(right:5,bottom:5,child:Icon(Icons.play_circle_fill,color:Colors.white,size:22)),
                ])),
                const SizedBox(height:5),
                Text(row['title'] as String,maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600)),
              ])))),
          ])),
        ],
      const MayaAdSlot(key:ValueKey('premiere_search_banner')),
    ]));
  });
}


class _MayaPremiereWordmark extends StatelessWidget {
  const _MayaPremiereWordmark({required this.fontSize});
  final double fontSize;

  @override
  Widget build(BuildContext context) => Text.rich(
    const TextSpan(children: [
      TextSpan(text: 'Maya'),
      TextSpan(text: 'Jaal', style: TextStyle(color: AppThemes.kGreen)),
      TextSpan(text: ' Premiere'),
    ]),
    maxLines: 1, overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800, letterSpacing: -.2),
  );
}
