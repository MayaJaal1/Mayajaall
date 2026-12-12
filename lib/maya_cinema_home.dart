part of 'main.dart';

class MayaCinemaHomeShelf extends StatefulWidget {
  final bool active;
  final String? title;
  final int startIndex;
  const MayaCinemaHomeShelf({super.key,this.active=true,this.title,this.startIndex=0});
  @override State<MayaCinemaHomeShelf> createState()=>_MayaCinemaHomeShelfState();
}
class _MayaCinemaHomeShelfState extends State<MayaCinemaHomeShelf> with MayaCinemaLocaleState<MayaCinemaHomeShelf> {
  StreamSubscription<MayaCatalogPage>? _feed;
  Timer? _refresh;
  StreamSubscription<MayaCatalogPage>? _shelfUpdates;
  StreamSubscription<void>? _sourceRanking;
  MayaCatalogPage? _page;
  List<MayaCatalogTitle> _visibleItems=[];
  String? _preferenceOwner;
  int Function(MayaCatalogTitle)? _preference;
  int _rankingGeneration=0;
  Timer? _advanceTimer;
  MayaCinemaSession? _advanceSession;
  bool _advanceBusy=false;
  final _recentAdvance=<String, DateTime>{};

  bool get _canAdvance => mounted && widget.active &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed &&
      (ModalRoute.of(context)?.isCurrent??false);

  void _scheduleAdvance() {
    if (_advanceTimer?.isActive??false) return;
    _advanceTimer=Timer(const Duration(seconds:4), () => unawaited(_advanceLatest()));
  }

  Future<void> _advanceLatest() async {
    final page = _page;
    final owner=MayaJaalAccount.cachedUid;
    if (!_canAdvance || _advanceBusy || page == null || owner == null) return;
    final now = DateTime.now();
    _recentAdvance.removeWhere((_, at) => now.difference(at) >= const Duration(minutes: 10));
    final candidates = MayaCatalogDisplay.home(
      page,
      catalogHosts: MayaCatalogRepository.shared.playbackHosts,
      limit: 20,
    ).where((title) {
      final key = MayaCatalogDisplay.playbackKey(title.uri);
      return !MayaPlaybackSources.isPlayable(key) && !_recentAdvance.containsKey(key);
    });
    if (candidates.isEmpty) return;
    final title=candidates.first;
    _advanceBusy = true;
    _recentAdvance[MayaCatalogDisplay.playbackKey(title.uri)] = now;
    try {
      final detail=await MayaCatalogRepository.shared.libraryDetail(title.uri);
      if(!_canAdvance || MayaJaalAccount.cachedUid!=owner)return;
      final target = MayaCinemaEpisodes.start(detail.title.uri, detail);
      if(!MayaCatalogSource.isWatchUri(target))return;
      final previous=_advanceSession;
      if(previous!=null && !previous.isClaimed && previous.source!=target)previous.dispose();
      final session=MayaCinemaSession.prepare(target);
      _advanceSession=session;
      try { await session.media.timeout(const Duration(seconds:45)); }
      catch (_) { if(identical(_advanceSession,session) && _canAdvance && !session.isClaimed) {session.dispose();_advanceSession=null;} }
    } catch (_) {
      // The next published title can be checked independently.
    } finally {
      _advanceBusy = false;
      if (_canAdvance) _scheduleAdvance();
    }
  }
  void _applyShelf(MayaCatalogPage page) {
    if (!mounted || page.items.isEmpty) return;
    _page = page;
    _rebuildShelf();
    unawaited(_loadPreferences(page));
    _scheduleAdvance();
  }

  void _rebuildShelf() {
    final page = _page;
    if (!mounted || page == null) return;
    final verified = MayaCatalogDisplay.home(page,
      catalogHosts: MayaCatalogRepository.shared.playbackHosts,
      limit: 16, verifiedOnly: true, startIndex: widget.startIndex,
      preference: _preferenceOwner == MayaJaalAccount.cachedUid ? _preference : null);
    final items = verified.isNotEmpty ? verified : MayaCatalogDisplay.home(page,
      catalogHosts: MayaCatalogRepository.shared.playbackHosts,
      limit: 16, startIndex: widget.startIndex,
      preference: _preferenceOwner == MayaJaalAccount.cachedUid ? _preference : null);
    setState(() => _visibleItems = items);
  }

  Future<void> _loadPreferences(MayaCatalogPage page) async {
    final generation=++_rankingGeneration;
    final owner = MayaJaalAccount.cachedUid;
    if (page.items.length <= 8 || owner == null) return;
    try {
      final prefs=await SharedPreferences.getInstance();
      final raw=jsonDecode(prefs.getString('maya_watch_progress_v1_$owner')??'{}');
      if(raw is! Map)return;
      final recent=raw.entries.where((e)=>e.key.toString().startsWith('series:'))
        .map((e)=>MayaWatchPoint.parse(e.value)).whereType<MayaWatchPoint>()
        .where((p)=>p.position>=const Duration(seconds:30)).toList()
        ..sort((a,b)=>b.updated.compareTo(a.updated));
      final watched=recent.take(20).map((p)=>MayaWatchProgress.family(p.source)).toSet();
      final kinds=<MayaCatalogKind,int>{};
      final languages=<String,int>{};
      final watchedTitles = MayaCatalogDisplay.distinct(page.items.where((t) =>
          watched.contains(MayaWatchProgress.family(t.uri))));
      for(final item in watchedTitles) {
        kinds.update(item.kind,(n)=>n+1,ifAbsent:()=>1);
        for(final language in item.languages) { languages.update(language,(n)=>n+1,ifAbsent:()=>1); }
      }
      int score(MayaCatalogTitle t)=> (kinds[t.kind]??0)*2 + t.languages.fold<int>(0,(n,l)=>n+(languages[l]??0));
      if (mounted && generation == _rankingGeneration && MayaJaalAccount.cachedUid == owner) {
        final hadPreference = _preferenceOwner == owner && _preference != null;
        _preferenceOwner = owner;
        _preference = kinds.isEmpty ? null : score;
        if (hadPreference || _preference != null) _rebuildShelf();
      }
    }catch(_){}
  }
  @override void initState() {
    super.initState();
    _shelfUpdates=MayaCatalogRepository.shared.updates.stream.listen(_applyShelf);
    _sourceRanking = MayaPlaybackSources.changes.listen((_) => _rebuildShelf());
    _listen();
    _refresh=Timer.periodic(const Duration(seconds:30),(_){if(widget.active&&(ModalRoute.of(context)?.isCurrent??false)&&WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed)_listen(force:true);});
  }
  void _listen({bool force = false}) {
    final uid = MayaJaalAccount.cachedUid;
    if (force && uid != null) unawaited(_mayaRefreshPlaybackSources(uid));
    _feed?.cancel();
    _feed = MayaCatalogRepository.shared.watchPage(force: force).listen(_applyShelf, onError: (Object _) {});
  }
  @override
  void dispose() {
    _rankingGeneration++;
    _advanceTimer?.cancel();
    _refresh?.cancel();
    _feed?.cancel();
    _shelfUpdates?.cancel();
    _sourceRanking?.cancel();
    super.dispose();
  }
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[
      Expanded(child:Text(widget.title??cinemaText('latest'),style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))),
      TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaCatalogScreen())),child:const Text('View all')),
    ])),
    if(_visibleItems.isNotEmpty)
      SizedBox(height:230,child:ListView.separated(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),
        itemCount:_visibleItems.length,separatorBuilder:(_,__)=>const SizedBox(width:12),itemBuilder:(context,index) {
          final title = _visibleItems[index];
          return SizedBox(key:ValueKey(title.uri),width:118,child:InkWell(borderRadius:BorderRadius.circular(13),
            onTap:()=>_mayaOpenCatalogTitle(context, title),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:118,height:161,child:_MayaPoster(
                thumb:title.poster,title:title.title,isSmall:false,sourceUrl:title.uri.toString(),
              ))),
              const SizedBox(height:7),Text(title.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
              if (!MayaPlaybackSources.isPlayable(MayaCatalogDisplay.playbackKey(title.uri)))
                const Text('Check availability',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:10,color:Colors.white54)),
            ])));
        })),
  ]);
}

/// New catalog posters orbit behind the existing MayaJaal logo.
class MayaCinemaOrbit extends StatefulWidget {
  final bool active;
  final MayaCatalogRepository? repository;
  const MayaCinemaOrbit({super.key, this.active = true, this.repository});
  @override State<MayaCinemaOrbit> createState() => _MayaCinemaOrbitState();
}
class _MayaCinemaOrbitState extends State<MayaCinemaOrbit>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _turn = AnimationController(vsync: this, duration: const Duration(seconds: 24));
  List<MayaCatalogTitle> _items = const [];
  MayaCatalogPage? _page;
  Timer? _refresh;
  StreamSubscription<MayaCatalogPage>? _updates;
  StreamSubscription<MayaCatalogPage>? _feed;
  StreamSubscription<void>? _sourceRanking;
  int _generation = 0;
  bool _foreground = true, _reducedMotion = false;
  double _drag = 0;
  final _touches = <int>{};
  @override void initState() {
    super.initState(); WidgetsBinding.instance.addObserver(this);
    _updates = (widget.repository ?? MayaCatalogRepository.shared).updates.stream.listen((page) {
      if (mounted) _apply(page);
    });
    _sourceRanking = MayaPlaybackSources.changes.listen((_) {
      final page = _page;
      if (mounted && page != null) _apply(page);
    });
    unawaited(_load());
    _refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      if (widget.active && _foreground && (ModalRoute.of(context)?.isCurrent ?? false)) unawaited(_load(force: true));
    });
  }
  @override void didChangeDependencies() { super.didChangeDependencies(); _reducedMotion = MediaQuery.of(context).disableAnimations; _sync(); }
  @override void didUpdateWidget(covariant MayaCinemaOrbit oldWidget) {
    super.didUpdateWidget(oldWidget); _sync();
    if (widget.active && !oldWidget.active) unawaited(_load());
  }
  void _sync() {
    if (widget.active && _foreground && !_reducedMotion && _items.isNotEmpty && _touches.isEmpty) { if (!_turn.isAnimating) _turn.repeat(); }
    else { _turn.stop(); }
  }
  Future<void> _load({bool force = false}) async {
    final generation = ++_generation;
    await _feed?.cancel();
    if (!mounted || generation!=_generation) return;
    _feed=(widget.repository ?? MayaCatalogRepository.shared).watchPage(force:force).listen((page) {
      if(mounted && generation==_generation)_apply(page);
    },onError:(Object _) {});
  }

  void _apply(MayaCatalogPage page) {
    _page = page;
    if (_touches.isNotEmpty) return;
    final hosts = (widget.repository ?? MayaCatalogRepository.shared).playbackHosts;
    final verified = MayaCatalogDisplay.home(page,
      catalogHosts: hosts, limit: 10, requirePoster: true, verifiedOnly: true);
    final items = verified.isNotEmpty ? verified : MayaCatalogDisplay.home(page,
      catalogHosts: hosts, limit: 10, requirePoster: true);
    setState(() => _items = items);
    _sync();
  }
  void _finishTouch(PointerEvent event) {
    _touches.remove(event.pointer);
    final page = _page;
    if (_touches.isEmpty && page != null) _apply(page);
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed; _sync();
    if (_foreground && widget.active) unawaited(_load(force: true));
  }
  @override void dispose() {
    _generation++; _refresh?.cancel(); _updates?.cancel(); _feed?.cancel();
    _sourceRanking?.cancel();
    WidgetsBinding.instance.removeObserver(this); _turn.dispose(); super.dispose();
  }
  @override Widget build(BuildContext context) => _items.isEmpty ? const SizedBox.expand() :
    LayoutBuilder(builder: (context, box) => AnimatedBuilder(animation: _turn, builder: (_, __) {
      final cards = <(double, Widget)>[];
      final radius = math.min(155.0, math.max(70.0, box.maxWidth * .35));
      for (var i = 0; i < _items.length; i++) {
        final angle = (i / _items.length + _turn.value + _drag) * math.pi * 2;
        final depth = math.cos(angle), scale = .76 + (depth + 1) * .13;
        final item = _items[i];
        final transform = Matrix4.identity()..setEntry(3, 2, .0012)
          ..translate(math.sin(angle) * radius, math.cos(angle) * 38, depth * 22)
          ..rotateY(-math.sin(angle) * .34)..scale(scale);
        cards.add((depth, Center(key: ValueKey(item.uri), child: Transform(transform: transform, alignment: Alignment.center,
          child: Opacity(opacity: .30 + (depth + 1) * .22, child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (details) => setState(() => _drag += details.delta.dx / (box.maxWidth * 2)),
            onTap: () => _mayaOpenCatalogTitle(context, item),
            child: Semantics(button: true, label: item.title, child: Container(width: 58, height: 87,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 5))]),
              clipBehavior: Clip.antiAlias, child: _CinemaImage(url: item.poster))),
          ))))));
      }
      cards.sort((a, b) => a.$1.compareTo(b.$1));
      return Listener(
        onPointerDown: (event) { _touches.add(event.pointer); _sync(); },
        onPointerUp: _finishTouch,
        onPointerCancel: _finishTouch,
        child: Stack(clipBehavior: Clip.hardEdge, children: cards.map((c) => c.$2).toList()),
      );
    }));
}

class MayaCinemaHero extends StatelessWidget {
  final bool active;
  final MayaCatalogRepository? repository;
  const MayaCinemaHero({super.key,this.active=true,this.repository});
  @override Widget build(BuildContext context)=>SizedBox(height:210,width:double.infinity,child:Stack(alignment:Alignment.center,children:[
    Positioned.fill(child:MayaCinemaOrbit(active:active,repository:repository)),
    Center(child:AbsorbPointer(child:Container(key:const ValueKey('home_orbit_logo'),width:110,height:110,
      decoration:BoxDecoration(shape:BoxShape.circle,color:Colors.black.withOpacity(.55),border:Border.all(color:AppThemes.kGreen.withOpacity(.35))),
      child:Center(child:ClipRRect(borderRadius:BorderRadius.circular(18),child:Image.asset('assets/icon/logo.png',width:80,height:80,fit:BoxFit.cover,
        errorBuilder:(_,__,___)=>const Icon(Icons.movie_filter_rounded,size:55,color:AppThemes.kGreen))))))),
  ]));
}
