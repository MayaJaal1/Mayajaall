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
  // Home loads catalog metadata and posters, never entire video streams.
  void _applyShelf(MayaCatalogPage page) {
    if (!mounted || page.items.isEmpty) return;
    _page = page;
    _rebuildShelf();
    unawaited(_loadPreferences(page));
  }

  void _rebuildShelf() {
    final page = _page;
    if (!mounted || page == null) return;
    final items = MayaCatalogDisplay.home(page,
      catalogHosts: MayaCatalogRepository.shared.playbackHosts,
      limit: 16,
      verifiedOnly: false,
      startIndex: widget.startIndex,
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
      SizedBox(height:214,child:ListView.separated(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),
        itemCount:_visibleItems.length,separatorBuilder:(_,__)=>const SizedBox(width:12),itemBuilder:(context,index) {
          final title = _visibleItems[index];
          return SizedBox(key:ValueKey(title.uri),width:118,child:InkWell(borderRadius:BorderRadius.circular(13),
            onTap:()=>_mayaOpenCatalogTitle(context, title),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:118,height:161,child:_MayaPoster(
                thumb:title.poster,title:title.title,isSmall:false,sourceUrl:title.uri.toString(),
              ))),
              const SizedBox(height:7),Text(title.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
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
    final items = MayaCatalogDisplay.home(page,
      catalogHosts: (widget.repository ?? MayaCatalogRepository.shared).playbackHosts,
      limit: 10,
      requirePoster: true,
      verifiedOnly: false);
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
    Positioned.fill(child:_MayaDoomRift(active:active)),
  ]));
}


// Temporary, purely decorative Home event; no permissions or account data.
class _MayaDoomRift extends StatefulWidget {
  const _MayaDoomRift({required this.active});
  final bool active;
  @override State<_MayaDoomRift> createState()=>_MayaDoomRiftState();
}
class _MayaDoomRiftState extends State<_MayaDoomRift> with SingleTickerProviderStateMixin {
  static final _start=DateTime.utc(2026,12,12);
  static final _end=DateTime.utc(2027,1,12);
  static bool _played=false;
  late final AnimationController _motion=AnimationController(vsync:this,duration:const Duration(milliseconds:4800));
  bool _visible=false;
  @override void didChangeDependencies(){
    super.didChangeDependencies();
    _maybePlay();
  }
  @override void didUpdateWidget(covariant _MayaDoomRift oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!widget.active && _visible){_motion.stop();_visible=false;}
    if(widget.active && !oldWidget.active)_maybePlay();
  }
  void _maybePlay(){
    final now=DateTime.now().toUtc();
    if(_played || !widget.active || !TickerMode.of(context) ||
       MediaQuery.of(context).disableAnimations || now.isBefore(_start) || !now.isBefore(_end))return;
    _played=true;
    _visible=true;
    _motion.forward(from:0).whenCompleteOrCancel((){
      if(mounted)setState(()=>_visible=false);
    });
  }
  @override void dispose(){_motion.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    if(!_visible)return const SizedBox.shrink();
    return IgnorePointer(child:ExcludeSemantics(child:RepaintBoundary(
      child:CustomPaint(painter:_MayaDoomPainter(_motion),size:Size.infinite),
    )));
  }
}

class _MayaDoomPainter extends CustomPainter {
  _MayaDoomPainter(this.motion):super(repaint:motion);
  final Animation<double> motion;
  Path _poly(List<Offset> points)=>Path()..addPolygon(points,true);
  void _facet(Canvas c,List<Offset> points,Color a,Color b){
    final p=_poly(points);
    c.drawPath(p,Paint()..shader=LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[a,b]).createShader(p.getBounds()));
  }
  @override void paint(Canvas canvas,Size size){
    if(size.isEmpty)return;
    final t=motion.value;
    final open=Curves.easeOutCubic.transform((t/.23).clamp(0.0,1.0).toDouble());
    final close=1-Curves.easeInCubic.transform(((t-.72)/.28).clamp(0.0,1.0).toDouble());
    final reveal=open*close;
    if(reveal<.005)return;
    canvas.save();
    canvas.clipRect(Offset.zero&size);
    canvas.translate(size.width*.53,size.height*.51);
    final scale=math.min(size.width/300,size.height/210);
    canvas.scale(scale);
    final green=const Color(0xff65ff29);
    final seam=Path()..moveTo(52,-128)..lineTo(21,-89)..lineTo(29,-64)..lineTo(-7,-29)..lineTo(-1,-7)..lineTo(-36,32)..lineTo(-27,49)..lineTo(-64,98)..lineTo(-54,132);
    final rift=_poly([const Offset(52,-128),Offset(21-65*reveal,-89),Offset(29-83*reveal,-64),Offset(-7-96*reveal,-29),Offset(-1-100*reveal,-7),Offset(-36-65*reveal,32),Offset(-27-45*reveal,49),const Offset(-54,132),Offset(-64+53*reveal,98),Offset(-27+76*reveal,49),Offset(-36+95*reveal,32),Offset(-1+106*reveal,-7),Offset(-7+101*reveal,-29),Offset(29+84*reveal,-64),Offset(21+61*reveal,-89)]);
    canvas.drawPath(rift,Paint()..color=green.withOpacity(.48)..maskFilter=const MaskFilter.blur(BlurStyle.normal,13));
    canvas.save();
    canvas.clipPath(rift);
    canvas.drawRect(const Rect.fromLTRB(-190,-150,190,150),Paint()..shader=const RadialGradient(colors:[Color(0xff285419),Color(0xff040c09)],radius:.8).createShader(const Rect.fromLTRB(-150,-120,150,120)));
    canvas.save();
    canvas.translate(0,12-12*reveal);
    canvas.scale(.76+.24*open);
    final hood=Path()..moveTo(-107,110)..quadraticBezierTo(-117,-30,-69,-78)..quadraticBezierTo(-30,-112,12,-114)..quadraticBezierTo(90,-93,102,-26)..lineTo(115,110)..close();
    canvas.drawPath(hood,Paint()..shader=const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xff3d7852),Color(0xff071c15),Color(0xff020807)]).createShader(hood.getBounds()));
    final voidPath=Path()..moveTo(-62,-53)..quadraticBezierTo(0,-107,65,-53)..lineTo(53,78)..lineTo(0,105)..lineTo(-54,77)..close();
    canvas.drawPath(voidPath,Paint()..color=const Color(0xff020806));
    _facet(canvas,[const Offset(-49,-48),const Offset(-19,-67),const Offset(26,-67),const Offset(49,-48),const Offset(38,-17),const Offset(0,-9),const Offset(-40,-17)],const Color(0xffc1d0bb),const Color(0xff34483e));
    _facet(canvas,[const Offset(-49,-48),const Offset(-40,-17),const Offset(-11,-8),const Offset(-17,7),const Offset(-38,11),const Offset(-47,55),const Offset(-59,25)],const Color(0xff7c9589),const Color(0xff17271f));
    _facet(canvas,[const Offset(49,-48),const Offset(38,-17),const Offset(11,-8),const Offset(17,7),const Offset(38,11),const Offset(47,55),const Offset(59,25)],const Color(0xffc1d5a8),const Color(0xff30432b));
    _facet(canvas,[const Offset(-40,-17),const Offset(-9,-10),const Offset(-15,3),const Offset(-37,-3)],const Color(0xff010806),const Color(0xff101610));
    _facet(canvas,[const Offset(40,-17),const Offset(9,-10),const Offset(15,3),const Offset(37,-3)],const Color(0xff010806),const Color(0xff101610));
    for(final x in [-24.0,24.0]){
      canvas.drawOval(Rect.fromCenter(center:Offset(x,-6),width:9,height:2.5),Paint()..color=green..maskFilter=const MaskFilter.blur(BlurStyle.normal,2));
    }
    _facet(canvas,[const Offset(0,-13),const Offset(-13,30),const Offset(0,23),const Offset(13,30)],const Color(0xffd0d8c7),const Color(0xff3e5143));
    _facet(canvas,[const Offset(-38,11),const Offset(-13,30),const Offset(-23,45),const Offset(-47,55)],const Color(0xff647c6b),const Color(0xff16241a));
    _facet(canvas,[const Offset(38,11),const Offset(13,30),const Offset(23,45),const Offset(47,55)],const Color(0xffa6c28b),const Color(0xff273c20));
    _facet(canvas,[const Offset(-47,55),const Offset(-23,45),const Offset(23,45),const Offset(47,55),const Offset(33,82),const Offset(-33,82)],const Color(0xff6b8174),const Color(0xff18251d));
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-24,48,24,67),const Radius.circular(3)),Paint()..color=const Color(0xff050b07));
    for(var i=-18;i<=18;i+=6){canvas.drawLine(Offset(i.toDouble(),50),Offset(i.toDouble(),65),Paint()..color=const Color(0xff819784)..strokeWidth=2);}
    canvas.restore();
    canvas.restore();
    canvas.drawPath(rift,Paint()..style=PaintingStyle.stroke..strokeWidth=2.8..color=green);
    canvas.drawPath(rift,Paint()..style=PaintingStyle.stroke..strokeWidth=.8..color=const Color(0xffd7ffac));
    if(open<.97)canvas.drawPath(seam,Paint()..style=PaintingStyle.stroke..strokeWidth=1.3..color=green);
    for(var i=0;i<16;i++){
      final angle=i*2.399+t*.6;
      final radius=(35+i*5)*reveal;
      final point=Offset(math.cos(angle)*radius,math.sin(angle)*radius*1.3);
      canvas.drawCircle(point,1+(i%3)*.35,Paint()..color=green.withOpacity(.35*reveal));
    }
    canvas.restore();
  }
  @override bool shouldRepaint(covariant _MayaDoomPainter oldDelegate)=>oldDelegate.motion!=motion;
}
