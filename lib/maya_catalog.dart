part of 'main.dart';

Color _cinemaAccent(BuildContext context) => Theme.of(context).colorScheme.primary;

class MayaCatalogScreen extends StatefulWidget {
  final MayaCatalogKind initialKind;
  final String initialQuery;
  final MayaCatalogRepository? repository;
  const MayaCatalogScreen({
    super.key, this.initialKind = MayaCatalogKind.all,
    this.initialQuery = '', this.repository,
  });
  @override
  State<MayaCatalogScreen> createState() => _MayaCatalogScreenState();
}

class _MayaCatalogScreenState extends State<MayaCatalogScreen> {
  late final TextEditingController _search = TextEditingController(text: widget.initialQuery);
  late MayaCatalogKind _kind = widget.initialKind;
  late String _query = widget.initialQuery.trim();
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
          controller: _search,
          textInputAction: TextInputAction.search,
          maxLength: 200,
          onChanged: (value) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 400), () {
              if (mounted) setState(() => _query = value.trim());
            });
          },
          onSubmitted: (value) {
            _debounce?.cancel();
            setState(() => _query = value.trim());
          },
          decoration: InputDecoration(
            counterText: '', hintText: 'Search movies and web series',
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
      Expanded(child: MayaCatalogGrid(
        kind: _kind, query: _query, repository: widget.repository,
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
          label: Center(child: Text(kind.label, maxLines: 1)),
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
  final MayaCatalogRepository? repository;
  const MayaCatalogGrid({
    super.key, this.kind = MayaCatalogKind.all, this.query = '', this.repository,
  });
  @override
  State<MayaCatalogGrid> createState() => _MayaCatalogGridState();
}

class _MayaCatalogGridState extends State<MayaCatalogGrid> with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _items = <MayaCatalogTitle>[];
  MayaCatalogRepository get _repo => widget.repository ?? MayaCatalogRepository.shared;
  int _generation = 0;
  int? _next, _total;
  bool _loading = true, _more = false, _stale = false;
  String _error = '';
  Timer? _refresh;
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
    if (oldWidget.kind != widget.kind || oldWidget.query != widget.query ||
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
    setState(() {
      if (!quiet) { _loading = true; _items.clear(); _next = null; }
      _error = '';
      _more = false;
    });
    try {
      final result = await _repo.page(kind: widget.kind, query: widget.query, force: force);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items..clear()..addAll(result.items);
        _next = result.nextPage;
        _total = result.total;
        _stale = result.stale;
        _checked = DateTime.now();
      });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _error = e is MayaCatalogException
            ? e.message : 'Could not load the library. Check your connection and retry.');
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }
  Future<void> _loadMore() async {
    final next = _next;
    if (next == null || _more) return;
    final generation = _generation;
    setState(() { _more = true; _error = ''; });
    try {
      final result = await _repo.page(
        kind: widget.kind, query: widget.query, page: next,
      );
      if (!mounted || generation != _generation) return;
      final existing = _items.map((e) => e.uri.path).toSet();
      setState(() {
        _items.addAll(result.items.where((e) => existing.add(e.uri.path)));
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

class _MayaCatalogSearchPanelState extends State<MayaCatalogSearchPanel> {
  int _tab = 0;
  late String _query = widget.query;
  Timer? _debounce;
  @override
  void didUpdateWidget(covariant MayaCatalogSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), () {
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
      Expanded(child: _tab == 2 ? widget.peopleBuilder() : MayaCatalogGrid(
        kind: _tab == 0 ? MayaCatalogKind.movies : MayaCatalogKind.series,
        query: _query, repository: widget.repository,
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
  final identity = crypto.sha256.convert(utf8.encode(uri.origin + uri.path)).toString();
  return {
    'id': 'cinema_' + identity.substring(0, 32),
    'url': uri.toString(), 'title': name ?? item.title,
    'thumbnail': item.poster, 'streamUrl': '',
    'uploader': 'Cinema', 'time': DateTime.now().toIso8601String(),
    'savedAt': DateTime.now().millisecondsSinceEpoch,
  };
}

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

class _MayaCatalogDetailScreenState extends State<MayaCatalogDetailScreen> {
  MayaCatalogRepository get _repo => widget.repository ?? MayaCatalogRepository.shared;
  MayaCatalogDetail? _detail;
  bool _loading = true, _opening = false, _saved = false, _saving = false;
  int _generation = 0;
  late int _season = int.tryParse(widget.source.queryParameters['season'] ?? '') ??
      (widget.source.pathSegments.length == 6
          ? int.parse(widget.source.pathSegments[3]) : 1);
  String _error = '';
  MayaCatalogTitle get _title => _detail?.title ?? widget.initialTitle ??
      MayaCatalogTitle(uri: widget.source, title: 'Cinema');
  @override
  void initState() {
    super.initState();
    _load();
    _readSaved();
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
    setState(() { _loading = true; _error = ''; });
    try {
      final uri = changingSeason && widget.source.pathSegments.first == 'series'
          ? MayaCatalogSource.seasonUri(widget.source, _season) : widget.source;
      final detail = await _repo.detail(uri, force: force);
      if (!mounted || generation != _generation) return;
      setState(() { _detail = detail; _season = detail.selectedSeason; });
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
    if (_opening) return;
    setState(() => _opening = true);
    final detail = _detail;
    final target = episode?.uri ??
        (widget.source.pathSegments.length == 6 ? widget.source :
          detail?.episodes.isNotEmpty == true ? detail!.episodes.first.uri : widget.source);
    final name = episode == null ? _title.title :
        _title.title + ' · S' + episode.season.toString() +
        ' E' + episode.number.toString() + ' · ' + episode.title;
    try {
      await WatchHistory.recordPlayback(_cinemaRecord(_title, source: target, name: name));
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => MayaCinemaPlayer(
          source: target, title: name,
          servers: episode == null && widget.source.pathSegments.length != 6
              ? detail?.servers ?? const [] : const [],
        ),
      ));
      if (mounted) unawaited(MayaAds.afterVideo(context));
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
        title: Text(title.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Share title',
            onPressed: () => Share.share(title.title + '\n' + widget.source.toString()),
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
              onPressed: _opening ? null : () => _play(),
              icon: _opening ? const SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.play_arrow_rounded),
              label: Text(_opening ? 'Opening…' : 'Play'),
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
              if (data.genres.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Text(data.genres, style: TextStyle(color: _cinemaAccent(context), fontSize: 12)),
              ),
              if (data.overview.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Text(data.overview, style: const TextStyle(
                  color: Colors.white70, fontSize: 14, height: 1.6)),
              ),
              if (title.kind == MayaCatalogKind.series) ...[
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
                if (data.episodes.isEmpty) const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Episodes are not listed for this season yet.',
                    style: TextStyle(color: Colors.white54)),
                ),
                ...data.episodes.map((episode) => ListTile(
                  enabled: !_opening && !_loading,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                  leading: SizedBox(width: 92, height: 56, child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _CinemaImage(url: episode.poster),
                  )),
                  title: Text(episode.number.toString() + '. ' + episode.title,
                    maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: Text(episode.runtime.isEmpty
                      ? 'Season ' + episode.season.toString() : episode.runtime,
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

class MayaCinemaPlayer extends StatefulWidget {
  final Uri source;
  final String title;
  final List<MayaCatalogServer> servers;
  const MayaCinemaPlayer({
    super.key, required this.source, required this.title, this.servers = const [],
  });
  @override
  State<MayaCinemaPlayer> createState() => _MayaCinemaPlayerState();
}

class _MayaCinemaPlayerState extends State<MayaCinemaPlayer> {
  late final WebViewController _controller;
  final Map<int, String> _servers = {};
  int? _selected;
  bool _loading = true, _wide = false;
  String _error = '';
  Widget? _customView;
  VoidCallback? _hideCustom;
  Timer? _timeout;
  @override
  void initState() {
    super.initState();
    for (final server in widget.servers) { _servers[server.index] = server.name; }
    for (final server in widget.servers) {
      if (server.name.toLowerCase() == 'vidrift') _selected = server.index;
    }
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri == null) return NavigationDecision.prevent;
          if (!request.isMainFrame) {
            return const {'https', 'about', 'blob'}.contains(uri.scheme)
                ? NavigationDecision.navigate : NavigationDecision.prevent;
          }
          if (MayaCatalogSource.sameOrigin(uri, widget.source) &&
              MayaCatalogSource.isWatchUri(uri, widget.source)) return NavigationDecision.navigate;
          if (uri.scheme == 'https' && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: const Text('External link'),
              action: SnackBarAction(label: 'Open', onPressed: () {
                launchUrl(uri, mode: LaunchMode.externalApplication);
              }),
            ));
          }
          return NavigationDecision.prevent;
        },
        onPageStarted: (_) {
          if (mounted) setState(() { _loading = true; _error = ''; });
        },
        onPageFinished: (url) async {
          final uri = Uri.tryParse(url);
          if (uri != null && MayaCatalogSource.sameOrigin(uri, widget.source)) {
            await _preparePlayer();
          }
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) {
            _timeout?.cancel();
            setState(() {
              _loading = false;
              _error = 'The player could not connect. Retry or choose another server.';
            });
          }
        },
      ));
    unawaited(_configureAndLoad());
    unawaited(_mayaKeepAwake(true));
  }
  Future<void> _configureAndLoad() async {
    try {
      if (_controller.platform is AndroidWebViewController) {
        final android = _controller.platform as AndroidWebViewController;
        await android.setMediaPlaybackRequiresUserGesture(false);
        await android.setCustomWidgetCallbacks(
          onShowCustomWidget: (view, hide) {
            if (!mounted) { hide(); return; }
            setState(() { _customView = view; _hideCustom = hide; });
            _setWide(true);
          },
          onHideCustomWidget: () {
            _hideCustom = null;
            if (mounted) {
              setState(() => _customView = null);
              _setWide(false);
            }
          },
        );
      }
      if (mounted) await _loadPage();
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _error = 'The player could not start. Please retry.';
      });
    }
  }
  Future<void> _loadPage() async {
    _timeout?.cancel();
    setState(() { _loading = true; _error = ''; });
    _timeout = Timer(const Duration(seconds: 35), () {
      if (mounted && _loading) setState(() {
        _loading = false;
        _error = 'The source is taking too long. Please retry.';
      });
    });
    await _controller.loadRequest(widget.source);
  }
  Future<void> _preparePlayer([int? server]) async {
    try {
      final result = await _controller.runJavaScriptReturningResult(
        mayaCinemaPlayerScript(widget.source, server ?? _selected),
      );
      dynamic data = result;
      for (var pass = 0; pass < 2 && data is String; pass++) {
        data = jsonDecode(data as String);
      }
      if (!mounted) return;
      _timeout?.cancel();
      if (data is! Map || data['ready'] != true) {
        setState(() {
          _loading = false;
          _error = 'Playback is not available for this title yet. Please retry later.';
        });
        return;
      }
      setState(() {
        for (final value in (data['servers'] as List? ?? const [])) {
          if (value is! Map || value['index'] is! num || value['name'] is! String) continue;
          final index = (value['index'] as num).toInt();
          final name = (value['name'] as String).trim();
          if (index >= 0 && index < 100 && name.isNotEmpty && name.length < 80) {
            _servers[index] = name;
          }
        }
        final selected = data['selected'];
        if (selected is num) _selected = selected.toInt();
        _loading = false;
        _error = '';
      });
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _error = 'The player did not load correctly. Please retry.';
      });
    }
  }
  void _setWide(bool wide) {
    if (mounted) setState(() => _wide = wide);
    unawaited(SystemChrome.setPreferredOrientations(wide
        ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
        : [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]));
    unawaited(SystemChrome.setEnabledSystemUIMode(
      wide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    ));
  }
  void _exitWide() {
    final hide = _hideCustom;
    _hideCustom = null;
    hide?.call();
    if (mounted) setState(() => _customView = null);
    _setWide(false);
  }
  @override
  void dispose() {
    _timeout?.cancel();
    _hideCustom?.call();
    unawaited(_mayaKeepAwake(false));
    unawaited(SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp, DeviceOrientation.portraitDown,
    ]));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_wide && _customView == null,
    onPopInvokedWithResult: (didPop, _) { if (!didPop) _exitWide(); },
    child: Scaffold(
      backgroundColor: Colors.black,
      appBar: _wide ? null : AppBar(
        backgroundColor: Colors.black,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14)),
        actions: [
          IconButton(tooltip: 'Reload player', onPressed: _loadPage,
            icon: const Icon(Icons.refresh_rounded)),
          IconButton(tooltip: 'Full screen', onPressed: () => _setWide(true),
            icon: const Icon(Icons.fullscreen_rounded)),
        ],
      ),
      body: SafeArea(
        top: !_wide, bottom: !_wide,
        child: Column(children: [
          if (!_wide && _servers.isNotEmpty) SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: _servers.entries.map((entry) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(entry.value), selected: _selected == entry.key,
                  onSelected: (_) { _selected = entry.key; _preparePlayer(entry.key); },
                  showCheckmark: false,
                ),
              )).toList(),
            ),
          ),
          Expanded(child: Stack(fit: StackFit.expand, children: [
            WebViewWidget(controller: _controller),
            if (_customView != null) _customView!,
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (_error.isNotEmpty) ColoredBox(
              color: Colors.black,
              child: Center(child: _CinemaMessage(message: _error, onRetry: _loadPage)),
            ),
            if (_wide) Positioned(top: 8, right: 12, child: IconButton.filledTonal(
              tooltip: 'Exit full screen', onPressed: _exitWide,
              icon: const Icon(Icons.fullscreen_exit_rounded),
            )),
          ])),
          if (!_wide) const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text('If a video does not start, choose another server above.',
              style: TextStyle(color: Colors.white38, fontSize: 11),
              textAlign: TextAlign.center),
          ),
        ]),
      ),
    ),
  );
}
