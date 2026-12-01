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
          if (_items.isEmpty && _error.isEmpty && !_loading) SliverToBoxAdapter(
            child: Center(child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text(_next == null ? 'No matching titles. Try another name.'
                : 'No matching titles on this page. Load more to continue.',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60)),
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

class MayaCatalogDetailScreen extends StatefulWidget {
  final Uri source;
  final MayaCatalogTitle? initialTitle;
  final MayaCatalogRepository? repository;
  const MayaCatalogDetailScreen({
    super.key, required this.source, this.initialTitle, this.repository,
  });
  @override
  State<MayaCatalogDetailScreen> createState() => _MayaCatalogDetailScreenState();
}

class _MayaCatalogDetailScreenState extends State<MayaCatalogDetailScreen> with MayaCinemaLocaleState<MayaCatalogDetailScreen> {
  MayaCatalogRepository get _repo => widget.repository ?? MayaCatalogRepository.shared;
  MayaCatalogDetail? _detail;
  bool _loading = true, _opening = false, _saved = false, _saving = false;
  int _generation = 0;
  late int _season = int.tryParse(widget.source.queryParameters['season'] ?? '') ??
      (widget.source.pathSegments.length == 6
          ? (int.tryParse(widget.source.pathSegments[3]) ?? 1) : 1);
  String _error = '';
  String _audioLanguage = '';
  bool _audioChanged = false;
  final Map<String, int> _episodePositions = {};
  MayaCatalogEpisode? _resumeEpisode;
  bool _movieResume = false;
  Set<String> get _availableAudio => {
    ..._title.languages.map(MayaContentLanguage.code).where((code) => code.isNotEmpty),
    ...MayaContentLanguage.detect(_detail?.language ?? ''),
  };
  MayaCatalogTitle get _title => _detail?.title ?? widget.initialTitle ??
      MayaCatalogTitle(uri: widget.source, title: 'Cinema');
  @override
  void initState() {
    super.initState();
    _load();
    _readSaved();
    unawaited(_readAudioLanguage());
    unawaited(_readProgress());
  }
  Future<void> _readAudioLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    final selected = MayaContentLanguage.code(prefs.getString('maya_preferred_audio') ?? '');
    if (mounted && !_audioChanged) setState(() => _audioLanguage = selected);
  }
  Future<void> _readProgress() async {
    final generation = _generation;
    final prefs = await SharedPreferences.getInstance();
    final positions = <String, int>{};
    MayaCatalogEpisode? resume;
    var latest = 0;
    for (final episode in _detail?.episodes ?? <MayaCatalogEpisode>[]) {
      final key = _mayaCinemaProgressKey(episode.uri);
      final pos = prefs.getInt(key) ?? 0;
      positions[episode.uri.toString()] = pos;
      final updated = prefs.getInt(key + '_updated') ?? 0;
      if (pos > 0 && updated >= latest) { latest = updated; resume = episode; }
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _episodePositions..clear()..addAll(positions);
      _resumeEpisode = resume;
      _movieResume = (prefs.getInt(_mayaCinemaProgressKey(widget.source)) ?? 0) > 0;
    });
  }
  String _resumeLabel(int ms) {
    final d = Duration(milliseconds: ms);
    final minutes = d.inMinutes;
    return '$minutes:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  }
  Future<void> _readSaved() async {
    final uid = MayaJaalAccount.cachedUid ?? 'guest';
    final prefs = await SharedPreferences.getInstance();
    final record = _cinemaRecord(_title);
    final records = WatchHistory.localRecords(prefs, 'saved_videos_v1_$uid');
    if (mounted) setState(() => _saved = records.any((e) => e['id'] == record['id']));
  }
  Future<void> _load({bool force = false, bool changingSeason = false}) async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = '';
      if (changingSeason) {
        _resumeEpisode = null;
        _episodePositions.clear();
      }
    });
    try {
      final uri = changingSeason && _title.kind == MayaCatalogKind.series
          ? MayaCatalogSource.seasonUri(widget.source, _season) : widget.source;
      final detail = await _repo.detail(uri, force: force);
      if (!mounted || generation != _generation) return;
      setState(() { _detail = detail; _season = detail.selectedSeason; });
      unawaited(_readProgress());
    } catch (e) {
      if (mounted && generation == _generation) setState(() =>
        _error = e is MayaCatalogException ? e.message : 'Could not load this title. Please retry.');
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }
  Future<void> _bookmark() async {
    if (_saving) return;
    setState(() => _saving = true);
    final uid = MayaJaalAccount.cachedUid ?? 'guest';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || (MayaJaalAccount.cachedUid ?? 'guest') != uid) return;
      final record = _cinemaRecord(_title);
      final key = 'saved_videos_v1_$uid';
      final records = WatchHistory.localRecords(prefs, key)
          .where((e) => e['id'] != record['id']).toList();
      final saving = !_saved;
      if (saving) records.insert(0, record);
      await prefs.setString(key, jsonEncode(records));
      await prefs.setBool('saved_' + uid + '_' + record['id'].toString(), saving);
      if (!mounted || (MayaJaalAccount.cachedUid ?? 'guest') != uid) return;
      setState(() => _saved = saving);
      await WatchHistory.syncSavedRecordCloud(record, saving);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
  Future<void> _play([MayaCatalogEpisode? episode]) async {
    if (_opening || _loading) return;
    setState(() => _opening = true);
    final detail = _detail;
    final selected = episode ?? _resumeEpisode;
    final target = selected?.uri ?? MayaCinemaEpisodes.start(
      _title.kind == MayaCatalogKind.series && _season != 1 && !MayaCinemaEpisodes.isEpisode(widget.source)
          ? MayaCatalogSource.seasonUri(widget.source, _season) : widget.source, detail);
    final name = selected == null ? _title.title :
        _title.title + ' · S' + selected.season.toString() +
        ' E' + selected.number.toString() + ' · ' + selected.title;
    try {
      final prefs = await SharedPreferences.getInstance();
      final selectedLanguage = _availableAudio.isEmpty || _availableAudio.contains(_audioLanguage) ? _audioLanguage : '';
      await prefs.setString('maya_preferred_audio', selectedLanguage);
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => StreamPreviewScreen(
          targetUrl: target.toString(), initialTitle: name, initialThumbnail: _title.poster,
        ),
      ));
      if (mounted) {
        unawaited(_readProgress());
        unawaited(MayaAds.afterVideo(context));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }
  @override
  void dispose() { _generation++; super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final data = _detail;
    final title = _title;
    final poster = widget.initialTitle?.poster.isNotEmpty == true
        ? widget.initialTitle!.poster : title.poster;
    return Scaffold(
      backgroundColor: AppThemes.kBg,
      appBar: AppBar(
        title: Text(title.title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -.3)),
        actions: [
          IconButton(
            tooltip: 'Share title',
            onPressed: () => _mayaCatalogShareSheet(context, widget.source, title.title),
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(child: FilledButton.icon(
              onPressed: _opening || _loading ? null : () => _play(),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 54),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              icon: _opening ? const SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.play_arrow_rounded),
              label: Text(_opening ? 'Opening…' : (_resumeEpisode != null || _movieResume) ? 'Continue watching' : cinemaText('play')),
            )),
            const SizedBox(width: 10),
            IconButton.filledTonal(
              tooltip: _saved ? 'Remove from saved' : 'Save title',
              onPressed: _saving ? null : _bookmark,
              icon: Icon(_saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
            ),
          ]),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(force: true, changingSeason: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            SizedBox(height: 310, child: Stack(fit: StackFit.expand, children: [
              _CinemaImage(url: data?.backdrop.isNotEmpty == true ? data!.backdrop : poster),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Color(0x22000000), AppThemes.kBg],
              ))),
              Positioned(left: 20, right: 20, bottom: 4, child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title.kind == MayaCatalogKind.series ? 'WEB SERIES' : 'MOVIE',
                    style: TextStyle(color: _cinemaAccent(context),
                      fontSize: 11, letterSpacing: 2.2, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(title.title, style: const TextStyle(
                    fontSize: 29, fontWeight: FontWeight.w800, height: 1.1)),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    title.year, data?.quality ?? '', data?.runtime ?? '',
                    if (title.rating.isNotEmpty) '★ ' + title.rating,
                    data?.language ?? '',
                  ].where((e) => e.isNotEmpty).map((label) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppThemes.kCardBg, borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: AppThemes.kBorder),
                    ),
                    child: Text(label, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                  )).toList()),
                ],
              )),
            ])),
            if (_loading) const Padding(
              padding: EdgeInsets.all(20), child: LinearProgressIndicator(minHeight: 2)),
            if (_error.isNotEmpty) _CinemaMessage(
              message: _error, onRetry: () => _load(force: true, changingSeason: true)),
            if (data != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(color: AppThemes.kCardBg,
                    border: Border.all(color: AppThemes.kBorder),
                    borderRadius: BorderRadius.circular(14)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(cinemaText('audio'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    DropdownButtonHideUnderline(child: DropdownButton<String>(
                      isExpanded: true, dropdownColor: AppThemes.kCardBg,
                      value: _availableAudio.contains(_audioLanguage) || (_availableAudio.isEmpty && MayaContentLanguage.names.containsKey(_audioLanguage)) ? _audioLanguage : '',
                      items: [
                        DropdownMenuItem(value: '', child: Text(cinemaText('original'))),
                        for (final code in (_availableAudio.isEmpty ? MayaContentLanguage.names.keys : _availableAudio))
                          DropdownMenuItem(value: code, child: Text(MayaContentLanguage.names[code] ?? code)),
                      ],
                      onChanged: _opening ? null : (value) {
                        if (value != null) setState(() {
                          _audioChanged = true;
                          _audioLanguage = value;
                        });
                      },
                    )),
                    const Text('Audio selection is applied when the chosen track is available.',
                      style: TextStyle(fontSize: 11, color: Colors.white54)),
                  ]),
                ),
              ),
              if (data.genres.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Text(data.genres, style: TextStyle(color: _cinemaAccent(context), fontSize: 12)),
              ),
              if (data.overview.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Text(data.overview, style: const TextStyle(
                  color: Colors.white70, fontSize: 14, height: 1.6)),
              ),
              if (title.kind == MayaCatalogKind.series || data.episodes.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Row(children: [
                    const Expanded(child: Text('Episodes',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
                    if (data.seasons.isNotEmpty) DropdownButton<int>(
                      value: data.seasons.contains(_season) ? _season : data.seasons.first,
                      dropdownColor: AppThemes.kCardBg,
                      items: data.seasons.map((s) => DropdownMenuItem(
                        value: s, child: Text('Season $s'),
                      )).toList(),
                      onChanged: _loading ? null : (season) {
                        if (season != null && season != _season) {
                          _season = season;
                          _load(changingSeason: true);
                        }
                      },
                    ),
                  ]),
                ),
                if (data.episodes.isEmpty && !_loading) _CinemaMessage(
                  message: 'No episode information was returned. Refresh to try again.',
                  onRetry: () => _load(force: true, changingSeason: true),
                ),
                ...MayaCinemaEpisodes.ordered(data.episodes).map((episode) => ListTile(
                  enabled: !_opening && !_loading,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                  leading: SizedBox(width: 92, height: 56, child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _CinemaImage(url: episode.poster),
                  )),
                  title: Text(episode.number.toString() + '. ' + episode.title,
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: Text((_episodePositions[episode.uri.toString()] ?? 0) > 0
                      ? 'Resume at ' + _resumeLabel(_episodePositions[episode.uri.toString()]!)
                      : episode.runtime.isEmpty ? 'Season ' + episode.season.toString() : episode.runtime,
                    style: const TextStyle(fontSize: 11, color: Colors.white38)),
                  trailing: Icon(Icons.play_circle_rounded, color: _cinemaAccent(context)),
                  onTap: () => _play(episode),
                )),
              ],
              const MayaAdSlot(),
            ],
          ],
        ),
      ),
    );
  }
}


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
            final relevant = channel.$3
              ? RegExp(r'\b(full\s+episode\s*\d*|episode\s*\d+|ep\.?\s*\d+|e\d{2,3})\b', caseSensitive:false).hasMatch(title)
              : RegExp(r'\b(full\s+(?:hindi\s+)?(?:movie|film)|hindi\s+dubbed\s+movie)\b', caseSensitive:false).hasMatch(title);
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
      const Text('Browse publisher catalogs', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('Full-film and episode websites open in the in-app browser. Catalogs and playback remain controlled by their publishers.', style: TextStyle(color: Colors.white70)),
      for (final source in _sources)
        ListTile(leading: const Icon(Icons.language), title: Text(source.$1), subtitle: Text(source.$2),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => _mayaOpenOfficialCatalog(context, Uri.parse(source.$3))),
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


Future<void> _mayaConvertCopiedCatalogLink(BuildContext context) async {
  final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
  if (!context.mounted) return;
  final uri = Uri.tryParse(clipboard?.text?.trim() ?? '');
  if (uri == null || uri.scheme != 'https' ||
      !const {'www.mayajaal.online', 'mayajaal.online'}.contains(uri.host) ||
      uri.hasQuery || uri.hasFragment ||
      !RegExp(r'^/cinema-share/[a-f0-9]{36}$').hasMatch(uri.path)) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Copy a MayaJaal catalog referral link first.')));
    return;
  }
  await _mayaCatalogShareSheet(context, uri, 'MayaJaal Cinema', allowOriginal: false);
}

Future<void> _mayaCatalogShareSheet(BuildContext context, Uri source, String title, {bool allowOriginal = true}) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const ListTile(title: Text('Share title'), subtitle: Text('Referral links are unique. Earnings are not enabled yet.')),
      ListTile(leading: const Icon(Icons.copy), title: const Text('Copy MayaJaal referral link'),
        onTap: () => Navigator.pop(sheet, 'copy')),
      ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Share MayaJaal referral link'),
        onTap: () => Navigator.pop(sheet, 'share')),
      if (allowOriginal) ListTile(leading: const Icon(Icons.link), title: const Text('Share original link (no earnings)'),
        onTap: () => Navigator.pop(sheet, 'original')),
    ])),
  );
  if (action == null || !context.mounted) return;
  if (action == 'original') {
    await Share.share('$title\n$source');
    return;
  }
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
    if (link == null || link.scheme != 'https' || link.host != 'www.mayajaal.online' ||
        !RegExp(r'^/cinema-share/[a-f0-9]{36}$').hasMatch(link.path)) {
      throw Exception('Invalid referral link');
    }
    if (!context.mounted) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text:link.toString()));
      if (context.mounted) messenger.showSnackBar(const SnackBar(content:Text('Referral link copied. Earnings are not enabled.')));
    } else {
      await Share.share('$title\n$link');
    }
  } catch (error) {
    if (context.mounted) messenger.showSnackBar(SnackBar(content: Text(
      error.toString().replaceFirst('Exception: ', '').startsWith('This title')
        ? 'This title is not approved for referral sharing.'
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
