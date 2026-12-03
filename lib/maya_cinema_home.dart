part of 'main.dart';

class MayaCinemaHomeShelf extends StatefulWidget {
  final bool active;
  final bool readyOnly;
  final String? title;
  final int startIndex;
  const MayaCinemaHomeShelf({super.key,this.active=true,this.title,this.startIndex=0,this.readyOnly=false});
  @override State<MayaCinemaHomeShelf> createState()=>_MayaCinemaHomeShelfState();
}
class _MayaCinemaHomeShelfState extends State<MayaCinemaHomeShelf> with WidgetsBindingObserver, MayaCinemaLocaleState<MayaCinemaHomeShelf> {
  StreamSubscription<MayaCatalogPage>? _feed;
  Timer? _refresh;
  StreamSubscription<MayaCatalogPage>? _shelfUpdates;
  List<MayaCatalogTitle> _items=[];
  List<MayaCatalogTitle> _sourceItems=[];
  List<MayaCatalogTitle> _visibleItems=[];
  int _rankingGeneration=0;
  Timer? _advanceTimer;
  MayaCinemaSession? _advanceSession;
  DateTime? _lastAdvance;
  bool _advanceBusy=false;
  final _recentAdvance=<Uri>{};

  bool get _canAdvance => mounted && widget.active &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed &&
      (ModalRoute.of(context)?.isCurrent??false);

  void _scheduleAdvance() {
    if (widget.readyOnly) return;
    if (_advanceTimer?.isActive??false) return;
    _advanceTimer=Timer(const Duration(seconds:4), () => unawaited(_advanceLatest()));
  }

  Future<void> _advanceLatest() async {
    if (!_canAdvance || _advanceBusy || _items.isEmpty) return;
    final now=DateTime.now();
    if (_lastAdvance!=null && now.difference(_lastAdvance!)<const Duration(minutes:2)) return;
    final owner=MayaJaalAccount.cachedUid;
    if(owner==null || owner.isEmpty)return;
    final candidates=_items.take(3).where((t)=>!_recentAdvance.contains(t.uri)).toList();
    if(candidates.isEmpty){_recentAdvance.clear();return;}
    final title=candidates.first;
    _advanceBusy=true;
    _lastAdvance=now;
    _recentAdvance.add(title.uri);
    if(_recentAdvance.length>12){_recentAdvance.clear();_recentAdvance.add(title.uri);}
    try {
      final detail=await MayaCatalogRepository.shared.libraryDetail(title.uri);
      final root=Uri.parse(MayaWatchProgress.family(detail.title.uri));
      final audio=await MayaWatchProgress.audio(owner,root);
      final progress=await MayaWatchProgress.last(owner,root);
      if(!_canAdvance || MayaJaalAccount.cachedUid!=owner)return;
      final target=progress!=null&&!progress.completed?progress.source:MayaCinemaEpisodes.start(detail.title.uri,detail);
      if(!MayaCatalogSource.isWatchUri(target))return;
      final previous=_advanceSession;
      if(previous!=null && !previous.isClaimed && previous.source!=target)previous.dispose();
      final session=MayaCinemaSession.prepare(target,audioLanguage:audio);
      _advanceSession=session;
      // Only prepare/verify the initial stream. Never start playback or record a view.
      try { await session.media.timeout(const Duration(seconds:45)); }
      catch (_) { if(identical(_advanceSession,session) && _canAdvance && !session.isClaimed) {session.dispose();_advanceSession=null;} }
    }catch(_){}finally{_advanceBusy=false;}
  }
  void _applyShelf(MayaCatalogPage page) {
    if (!mounted || page.items.isEmpty) return;
    _sourceItems=MayaCatalogDisplay.distinct(page.items);
    final items=_sourceItems.where((t)=>!widget.readyOnly||MayaPlaybackHealth.rank(t.uri)==2).toList();
    setState(() { _items=items; _visibleItems=items; });
    unawaited(_rankShelf());
    _scheduleAdvance();
  }
  // Preserve the newest eight titles; personalize only the remaining slots.
  // Watch preferences stay on the device and are scoped to the current account.
  Future<void> _rankShelf() async {
    final generation=++_rankingGeneration;
    final owner=MayaJaalAccount.cachedUid??'guest';
    final items=List<MayaCatalogTitle>.of(_items);
    if(items.length<=8 || owner=='guest')return;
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
      for(final item in items.where((t)=>watched.contains(MayaWatchProgress.family(t.uri)))) {
        kinds.update(item.kind,(n)=>n+1,ifAbsent:()=>1);
        for(final language in item.languages) { languages.update(language,(n)=>n+1,ifAbsent:()=>1); }
      }
      if(kinds.isEmpty)return;
      int score(MayaCatalogTitle t)=> (kinds[t.kind]??0)*2 + t.languages.fold<int>(0,(n,l)=>n+(languages[l]??0));
      final remaining=items.skip(8).toList();
      final ranked=remaining.asMap().entries.toList()..sort((a,b){
        final order=score(b.value).compareTo(score(a.value));
        return order!=0?order:a.key.compareTo(b.key);
      });
      if(mounted && generation==_rankingGeneration && (MayaJaalAccount.cachedUid??'guest')==owner) {
        setState(()=>_visibleItems=[...items.take(8),...ranked.map((e)=>e.value)]);
      }
    }catch(_){}
  }
  @override void initState() {
    super.initState();WidgetsBinding.instance.addObserver(this);MayaPlaybackHealth.changes.addListener(_healthChanged);unawaited(MayaPlaybackHealth.load().then((_)=>_healthChanged()));
    _shelfUpdates=MayaCatalogRepository.shared.updates.stream.listen(_applyShelf);
    _listen();
    _refresh=Timer.periodic(const Duration(seconds:30),(_){
      if(!widget.active||(ModalRoute.of(context)?.isCurrent??false)==false||
          WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed)return;
      if(widget.readyOnly){_healthChanged();return;}
      _listen(force:true);
    });
  }
  void _healthChanged(){if(mounted&&widget.readyOnly&&_sourceItems.isNotEmpty)_applyShelf(MayaCatalogPage(items:_sourceItems,page:1));}
  void _listen({bool force=false}){_feed?.cancel();_feed=MayaCatalogRepository.shared.watchPage(force:force).listen(_applyShelf,onError:(Object _){});}
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_canAdvance) _listen(force:true);
      });
    } else {
      _advanceTimer?.cancel();
    }
  }
  @override void didUpdateWidget(covariant MayaCinemaHomeShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (_canAdvance) _listen(force:true); });
    } else if (!widget.active) {
      _advanceTimer?.cancel();
    }
  }
  @override void dispose() {WidgetsBinding.instance.removeObserver(this);MayaPlaybackHealth.changes.removeListener(_healthChanged);_rankingGeneration++;_advanceTimer?.cancel();_refresh?.cancel();_feed?.cancel();_shelfUpdates?.cancel();super.dispose();}
  @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    if(_items.isNotEmpty) ...[
      Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[
        Expanded(child:Text(widget.title??cinemaText('latest'),style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))),
        TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaCatalogScreen())),child:const Text('View all')),
      ])),
      SizedBox(height:214,child:ListView.separated(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),
        itemCount:math.min(16,_items.length),separatorBuilder:(_,__)=>const SizedBox(width:12),itemBuilder:(context,index) {
          final title=_visibleItems[(index+(_visibleItems.length>widget.startIndex?widget.startIndex:0))%_visibleItems.length];
          return SizedBox(width:118,child:InkWell(borderRadius:BorderRadius.circular(13),
            onTap:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaCatalogDetailScreen(source:title.uri,initialTitle:title))),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:118,height:161,child:MayaCinemaLoopPreview(source:title.uri,title:title.title,poster:title.poster))),
              const SizedBox(height:7),Text(title.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
            ])));
        })),
    ],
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
  Timer? _refresh;
  StreamSubscription<MayaCatalogPage>? _updates;
  StreamSubscription<MayaCatalogPage>? _feed;
  int _generation = 0;
  bool _foreground = true, _reducedMotion = false;
  double _drag = 0;
  @override void initState() {
    super.initState(); WidgetsBinding.instance.addObserver(this);
    _updates = (widget.repository ?? MayaCatalogRepository.shared).updates.stream.listen((page) {
      if (mounted) _apply(page);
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
    if (widget.active && _foreground && !_reducedMotion && _items.isNotEmpty) { if (!_turn.isAnimating) _turn.repeat(); }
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
    final seen = <String>{};
    setState(() => _items = MayaCatalogDisplay.distinct(page.items).where((t) => t.poster.isNotEmpty && seen.add(t.poster)).take(10).toList());
    _sync();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed; _sync();
    if (_foreground && widget.active) unawaited(_load(force: true));
  }
  @override void dispose() {
    _generation++; _refresh?.cancel(); _updates?.cancel(); _feed?.cancel(); WidgetsBinding.instance.removeObserver(this); _turn.dispose(); super.dispose();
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
        cards.add((depth, Center(child: Transform(transform: transform, alignment: Alignment.center,
          child: Opacity(opacity: .30 + (depth + 1) * .22, child: GestureDetector(
            onHorizontalDragUpdate: (details) => setState(() => _drag += details.delta.dx / (box.maxWidth * 2)),
            onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => MayaCatalogDetailScreen(source: item.uri, initialTitle: item))),
            child: Semantics(button: true, label: item.title, child: Container(width: 58, height: 87,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 5))]),
              clipBehavior: Clip.antiAlias, child: _CinemaImage(url: item.poster))),
          ))))));
      }
      cards.sort((a, b) => a.$1.compareTo(b.$1));
      return Stack(clipBehavior: Clip.none, children: cards.map((c) => c.$2).toList());
    }));
}

class MayaCinemaHero extends StatelessWidget {
  final bool active;
  final MayaCatalogRepository? repository;
  const MayaCinemaHero({super.key,this.active=true,this.repository});
  @override Widget build(BuildContext context)=>SizedBox(height:210,width:double.infinity,child:Stack(alignment:Alignment.center,children:[
    Positioned.fill(child:MayaCinemaOrbit(active:active,repository:repository)),
    Center(child:Container(key:const ValueKey('home_orbit_logo'),width:110,height:110,
      decoration:BoxDecoration(shape:BoxShape.circle,color:Colors.black.withOpacity(.55),border:Border.all(color:AppThemes.kGreen.withOpacity(.35))),
      child:Center(child:ClipRRect(borderRadius:BorderRadius.circular(18),child:Image.asset('assets/icon/logo.png',width:80,height:80,fit:BoxFit.cover,
        errorBuilder:(_,__,___)=>const Icon(Icons.movie_filter_rounded,size:55,color:AppThemes.kGreen)))))),
  ]));
}
