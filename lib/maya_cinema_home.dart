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
      catalogHosts: MayaCatalogRepository.shared.discoveryHosts,
      limit: 16,
      verifiedOnly: false,
      startIndex: widget.startIndex,
      preference: _preferenceOwner == MayaJaalAccount.cachedUid ? _preference : null);
    if (widget.title == 'New on MayaJaal') {
      bool isDoomsday(MayaCatalogTitle item) =>
          item.kind == MayaCatalogKind.movies &&
          (item.uri.path.startsWith('/movie/1003596/') ||
           RegExp(r'^avengers[\s:\-]+doomsday(?:\s*\(?2026\)?)?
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
    Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:_mayaDoomSplitRow([
      Expanded(child:Text(widget.title??cinemaText('latest'),style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))),
      TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaCatalogScreen())),child:const Text('View all')),
    ],70))),
    if(_visibleItems.isNotEmpty)
      SizedBox(height:214,child:ListView.separated(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),
        itemCount:_visibleItems.length,separatorBuilder:(_,__)=>const SizedBox(width:12),itemBuilder:(context,index) {
          final title = _visibleItems[index];
          return _MayaDoomPageMotion(index:80+index,child:SizedBox(key:ValueKey(title.uri),width:118,child:InkWell(borderRadius:BorderRadius.circular(13),
            onTap:()=>_mayaOpenCatalogTitle(context, title),
            onLongPress:()=>_mayaCatalogShareSheet(context,title.uri,title.title),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:118,height:161,child:_MayaPoster(
                thumb:title.poster,title:title.title,isSmall:false,sourceUrl:title.uri.toString(),
              ))),
              const SizedBox(height:7),Text(title.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
            ]))));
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
      catalogHosts: (widget.repository ?? MayaCatalogRepository.shared).discoveryHosts,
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
            onLongPress: () => _mayaCatalogShareSheet(context,item.uri,item.title),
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



 // The effect loads a separately hosted, approved cinematic character layer.
 // Never fall back to a cartoon. Missing artwork means the normal Home stays.
class _MayaDoomRift extends StatefulWidget {
  const _MayaDoomRift({required this.active});
  final bool active;
  @override State<_MayaDoomRift> createState()=>_MayaDoomRiftState();
}
class _MayaDoomRiftState extends State<_MayaDoomRift> with WidgetsBindingObserver {
  static final _start=DateTime.utc(2026,12,12);
  static final _end=DateTime.utc(2027,1,12);
  static const _art=NetworkImage('https://www.mayajaal.online/assets/doom-rift-character.webp');
  static const _fullBodyArt=NetworkImage('https://www.mayajaal.online/assets/doom-fullbody-reference.webp');
  static bool _played=false;
  bool _loading=false;
  int _attempts=0;
  Timer? _retry;
  OverlayEntry? _entry;
  bool get _eligible {
    final now=DateTime.now().toUtc();
    return mounted && widget.active && !_played &&
      !now.isBefore(_start) && now.isBefore(_end) &&
      !MediaQuery.of(context).disableAnimations &&
      (ModalRoute.of(context)?.isCurrent??false) &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  }
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
  @override void didChangeDependencies(){super.didChangeDependencies();_schedule();}
  @override void didUpdateWidget(covariant _MayaDoomRift oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!widget.active)_remove();else if(!oldWidget.active)_schedule();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed){_retry?.cancel();_remove();}else{_attempts=0;_schedule();}
  }
  void _schedule(){
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)unawaited(_show());});
  }
  Future<void> _show() async {
    if(!_eligible||_loading||_entry!=null||_attempts>=3)return;
    _loading=true;
    try {
      final overlay=Overlay.maybeOf(context,rootOverlay:true);
      if(overlay==null||!_eligible)return;
      _attempts++;
      _entry=OverlayEntry(builder:(_)=>Positioned.fill(child:_MayaDoomVideoStage(
        onStarted:(){_played=true;},
        onDone:(){_remove();if(mounted&&!_played&&_attempts<3){_retry?.cancel();_retry=Timer(const Duration(seconds:2),_schedule);}},
      )));
      overlay.insert(_entry!);
    }finally{_loading=false;}
  }
  void _remove(){
    final entry=_entry;_entry=null;
    if(entry!=null){entry.remove();entry.dispose();}
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_retry?.cancel();_remove();super.dispose();}
  @override Widget build(BuildContext context)=>const SizedBox.shrink();
}

// Actual user-supplied cinematic footage; no still-image fallback.
class _MayaDoomVideoStage extends StatefulWidget {
  const _MayaDoomVideoStage({required this.onDone,required this.onStarted});
  final VoidCallback onDone,onStarted;
  @override State<_MayaDoomVideoStage> createState()=>_MayaDoomVideoStageState();
}
class _MayaDoomVideoStageState extends State<_MayaDoomVideoStage> {
  final _video=VideoPlayerController.networkUrl(Uri.parse(
    'https://www.mayajaal.online/assets/doom-cinematic-v1.mp4'));
  bool _ready=false,_finished=false,_started=false;
  Timer? _watchdog;
  List<List<double>> _motion=const [];
  @override void initState(){
    super.initState();
    unawaited(_prepare());
  }
  Future<void> _prepare() async {
    try{
      final motionFuture=_mayaLoadDoomMotion();
      await _video.initialize().timeout(const Duration(seconds:15));
      _motion=await motionFuture;
      if(!mounted||_finished)return;
      await _video.setVolume(0);
      if(!mounted||_finished)return;
      _video.addListener(_tick);
      setState(()=>_ready=true);
      _watchdog=Timer(const Duration(seconds:25),_finish);
      await _video.play();
    }catch(_){if(mounted)_finish();}
  }
  void _tick(){
    if(!mounted||_finished)return;
    final value=_video.value;
    if(value.hasError||value.isCompleted){_finish();return;}
    if(!_started&&value.position.inMilliseconds>100){_started=true;widget.onStarted();}
    final duration=value.duration.inMilliseconds;
    if(duration<=0)return;
    final t=(value.position.inMilliseconds/duration).clamp(0.0,1.0).toDouble();
    _mayaDoomVideoMotion=_motion;
    _mayaDoomPageTime.value=t;
    setState((){});
  }
  void _finish(){
    if(!mounted||_finished)return;
    _finished=true;
    _watchdog?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)widget.onDone();});
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  @override void dispose(){
    _finished=true;
    _watchdog?.cancel();
    _video.removeListener(_tick);
    unawaited(_video.dispose());
    WidgetsBinding.instance.addPostFrameCallback((_){_mayaDoomVideoMotion=null;_mayaDoomPageTime.value=-1;});
    super.dispose();
  }
  @override Widget build(BuildContext context){
    if(!_ready||_finished)return const SizedBox.shrink();
    final t=_video.value.position.inMilliseconds/1000.0;
    final duration=_video.value.duration.inMilliseconds/1000.0;
    final fade=math.min(t/.45,(duration-t)/.65).clamp(0.0,1.0).toDouble();
    return IgnorePointer(child:ExcludeSemantics(child:LayoutBuilder(builder:(_,box){
      final width=math.min(box.maxWidth,box.maxHeight*.87*16/9);
      final height=width*9/16;
      final q=(t/math.max(duration,.001)).clamp(0.0,1.0).toDouble();
      return Center(child:Opacity(opacity:fade,child:RepaintBoundary(child:
        SizedBox(width:width,height:height,child:Stack(fit:StackFit.expand,children:[
          ClipPath(clipper:_MayaCinematicTearClip(q),child:VideoPlayer(_video)),
          CustomPaint(painter:_MayaCinematicTearEdge(q)),
        ])))));
    })));
  }
}

// Shared animated aperture geometry: original footage remains unchanged.
const _mayaCinematicRows=<List<double>>[
 [.025,.49,.51],[.09,.36,.63],[.16,.29,.73],[.23,.19,.81],
 [.32,.11,.91],[.42,.045,.965],[.52,.025,.98],[.63,.05,.95],
 [.74,.12,.91],[.84,.17,.82],[.92,.28,.72],[.975,.46,.55],
];
double _mayaCinematicOpen(double q){
 double smooth(double n){final x=n.clamp(0.0,1.0).toDouble();return x*x*(3-2*x);}
 return smooth((q-.035)/.28)*(1-smooth((q-.83)/.17));
}
List<Offset> _mayaCinematicPoints(Size size,double q){
 final a=_mayaCinematicOpen(q);
 final pulse=(math.exp(-math.pow((q-.47)/.055,2))+.5*math.exp(-math.pow((q-.72)/.08,2)))*.05;
 final left=<Offset>[],right=<Offset>[];
 for(var i=0;i<_mayaCinematicRows.length;i++){
  final row=_mayaCinematicRows[i],seam=.5+.018*math.sin(i*2.3);
  left.add(Offset(size.width*(seam+(row[1]-seam)*a-pulse*a),size.height*row[0]));
  right.add(Offset(size.width*(seam+(row[2]-seam)*a+pulse*a),size.height*row[0]));
 }
 return [...left,...right.reversed];
}
class _MayaCinematicTearClip extends CustomClipper<Path>{
 const _MayaCinematicTearClip(this.q);
 final double q;
 @override Path getClip(Size size)=>Path()..addPolygon(_mayaCinematicPoints(size,q),true);
 @override bool shouldReclip(covariant _MayaCinematicTearClip old)=>old.q!=q;
}
class _MayaCinematicTearEdge extends CustomPainter{
 const _MayaCinematicTearEdge(this.q);
 final double q;
 @override void paint(Canvas canvas,Size size){
  final a=_mayaCinematicOpen(q),points=_mayaCinematicPoints(size,q);
  final inner=Path()..addPolygon(points,true);
  final center=Offset(size.width/2,size.height/2);
  final outer=Path()..addPolygon(points.map((p)=>center+Offset((p.dx-center.dx)*(1+.065*a),(p.dy-center.dy)*1.035)).toList(),true);
  canvas.drawPath(inner,Paint()..style=PaintingStyle.stroke..strokeWidth=12..color=const Color(0x99000000)..maskFilter=const MaskFilter.blur(BlurStyle.normal,5));
  canvas.drawPath(Path.combine(PathOperation.difference,outer,inner),Paint()..color=const Color(0xff263c35));
  canvas.drawPath(inner,Paint()..style=PaintingStyle.stroke..strokeWidth=.85..color=const Color(0xff8be8b6));
  final cracks=Path();
  for(final i in [3,5,7,9,14,16,18,20]){
   final p=points[i],side=p.dx<center.dx?-1.0:1.0;
   cracks.moveTo(p.dx,p.dy);cracks.relativeLineTo(side*size.width*.04*a,-size.height*.026*a);
   cracks.relativeLineTo(side*size.width*.022*a,size.height*.021*a);
   cracks.relativeLineTo(side*size.width*.034*a,-size.height*.037*a);
  }
  canvas.drawPath(cracks,Paint()..style=PaintingStyle.stroke..strokeWidth=1..color=const Color(0xff589681));
 }
 @override bool shouldRepaint(covariant _MayaCinematicTearEdge old)=>old.q!=q;
}

class _MayaRiftStage extends StatefulWidget {
  const _MayaRiftStage({required this.image,required this.onDone,required this.fullBody});
  final bool fullBody;
  final ImageProvider image;
  final VoidCallback onDone;
  @override State<_MayaRiftStage> createState()=>_MayaRiftStageState();
}
class _MayaRiftStageState extends State<_MayaRiftStage> with SingleTickerProviderStateMixin {
  late final AnimationController _time=AnimationController(vsync:this,duration:const Duration(milliseconds:7600));
  ImageStream? _stream;
  ImageInfo? _texture;
  late final ImageStreamListener _listener=ImageStreamListener((info,sync){
    if(!mounted){info.dispose();return;}
    final previous=_texture;
    setState(()=>_texture=info);
    previous?.dispose();
  });
  @override void didChangeDependencies(){
    super.didChangeDependencies();
    final stream=widget.image.resolve(createLocalImageConfiguration(context));
    if(_stream?.key==stream.key)return;
    _stream?.removeListener(_listener);
    _stream=stream;stream.addListener(_listener);
  }
  void _drivePage(){_mayaDoomPageTime.value=_time.value;}
  @override void initState(){
    super.initState();
    _time.addListener(_drivePage);
    _time.forward().then((_){if(mounted)widget.onDone();});
  }
  @override void dispose(){
    _stream?.removeListener(_listener);_texture?.dispose();
    _time.removeListener(_drivePage);_time.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_){_mayaDoomPageTime.value=-1;});
    super.dispose();
  }
  @override Widget build(BuildContext context)=>IgnorePointer(child:ExcludeSemantics(child:RepaintBoundary(
    child:AnimatedBuilder(animation:_time,builder:(_,__){
      final t=_time.value;
      final push=_mayaDoomPush(t);
      final amount=math.min(1.18,Curves.easeOutCubic.transform(((t-.025)/.24).clamp(0.0,1.0).toDouble())*(.83+push))*
        (1-Curves.easeInCubic.transform(((t-.80)/.20).clamp(0.0,1.0).toDouble()));
      return LayoutBuilder(builder:(_,box){
        final size=Size(box.maxWidth,box.maxHeight);
        final ratio=widget.fullBody?1308/736:1050/697;
        final width=math.min(size.width*(widget.fullBody?1.06:1.03),size.height*(widget.fullBody?1.05/ratio:.68));
        final height=width*ratio;
        final rect=Rect.fromCenter(center:Offset(size.width*(widget.fullBody ? .50 : .55),size.height*(widget.fullBody ? .51 : .43)),width:width,height:height);
        return Stack(fit:StackFit.expand,children:[
          CustomPaint(painter:_MayaRiftEdges(rect,amount,t,false,fullBody:widget.fullBody)),
          ClipPath(clipper:_MayaRiftClip(rect,amount,fullBody:widget.fullBody),child:Stack(fit:StackFit.expand,children:[
            const ColoredBox(color:Color(0xff031006)),
            Positioned.fromRect(rect:rect,child:_texture==null
              ? Image(image:widget.image,fit:BoxFit.fill,filterQuality:FilterQuality.high,errorBuilder:(_,__,___)=>const SizedBox.shrink())
              : CustomPaint(painter:_MayaDoomMeshPainter(_texture!.image,t,push))),
          ])),
          CustomPaint(painter:_MayaRiftEdges(rect,amount,t,true,fullBody:widget.fullBody)),
        ]);
      });
    }),
  )));
}



 // Textured relief: preserve the original metal texture, but project the
 // mask and hood from a shallow depth surface rather than scaling a flat card.
class _MayaDoomMeshPainter extends CustomPainter {
  _MayaDoomMeshPainter(this.image,this.t,this.push);
  final ui.Image image;
  final double t,push;
  static const _cols=32,_rows=44;
  static final _indices=<int>[
    for(var j=0;j<_rows;j++)
      for(var i=0;i<_cols;i++)...[
        j*(_cols+1)+i,j*(_cols+1)+i+1,(j+1)*(_cols+1)+i,
        j*(_cols+1)+i+1,(j+1)*(_cols+1)+i+1,(j+1)*(_cols+1)+i,
      ],
  ];
  static double _g(double u,double v,double a,double b,double sx,double sy){
    final x=(u-a)/sx,y=(v-b)/sy;
    return math.exp(-x*x-y*y);
  }
  static double _depth(double u,double v)=>.13*_g(u,v,.48,.44,.32,.38)
    +.24*_g(u,v,.36,.59,.13,.16)+.09*_g(u,v,.55,.67,.18,.20)
    +.04*_g(u,v,.45,.82,.27,.14);
  static double _bodyDepth(double u,double v)=>.18*_g(u,v,.50,.22,.15,.13)+.13*_g(u,v,.51,.44,.24,.24)+.22*_g(u,v,.25,.38,.15,.12)+.22*_g(u,v,.87,.29,.12,.13);
  static final _bodySurface=<({double u,double v,double z,double dx,double dy})>[
    for(var j=0;j<=_rows;j++)for(var i=0;i<=_cols;i++)(
      u:i/_cols,v:j/_rows,z:_bodyDepth(i/_cols,j/_rows),
      dx:_bodyDepth(i/_cols+.008,j/_rows)-_bodyDepth(i/_cols-.008,j/_rows),
      dy:_bodyDepth(i/_cols,j/_rows+.008)-_bodyDepth(i/_cols,j/_rows-.008),
    ),
  ];
  static final _surface=<({double u,double v,double z,double dx,double dy})>[
    for(var j=0;j<=_rows;j++)
      for(var i=0;i<=_cols;i++)(
        u:i/_cols,v:j/_rows,z:_depth(i/_cols,j/_rows),
        dx:_depth(i/_cols+.008,j/_rows)-_depth(i/_cols-.008,j/_rows),
        dy:_depth(i/_cols,j/_rows+.008)-_depth(i/_cols,j/_rows-.008)
      ),
  ];
  double _pulse(double center,double span)=>math.max(0.0,1-(t-center).abs()/span);
  double _smooth(double x){final k=x.clamp(0.0,1.0).toDouble();return k*k*(3-2*k);}
  @override void paint(Canvas canvas,Size size){
    if(size.isEmpty)return;
    final thrust=_pulse(.19,.10)*.5+_pulse(.43,.10)+_pulse(.71,.10)*.72;
    final retreat=_pulse(.32,.08)*.55+_pulse(.59,.09)*.65;
    final yaw=.18*math.sin(t*15)-.21*_pulse(.32,.13)+.20*_pulse(.57,.12);
    final pitch=-.16*thrust+.11*retreat+.025*math.sin(t*21);
    final lean=thrust-retreat*.7+push*.35,roll=.045*math.sin(t*13)+.06*thrust;
    final cy=math.cos(yaw),sy=math.sin(yaw),cp=math.cos(pitch),sp=math.sin(pitch),cr=math.cos(roll),sr=math.sin(roll);
    final light=t*12;
    final lx=math.sin(light)*.65,ly=.35,lz=.80,ln=math.sqrt(lx*lx+ly*ly+lz*lz);
    final points=<Offset>[],uv=<Offset>[],colors=<Color>[];
    final body=image.height/image.width>1.7;
    for(final vertex in body?_bodySurface:_surface){
      final u=vertex.u,v=vertex.v,hood=1-_smooth((v-.25)/.23);
      var z=vertex.z;
      var x=(u-.44)*1.33+hood*.022*math.sin(light*1.7+v*9);
      var y=(.55-v)*2+hood*.012*math.cos(light+u*5);
      if(body){
        final l=_g(u,v,.26,.40,.15,.19),r=_g(u,v,.87,.31,.14,.20);
        final lp=_g(u,v,.26,.39,.09,.075),rp=_g(u,v,.86,.30,.08,.09);
        final lf=_g(u,v,.27,.354,.07,.047),rf=_g(u,v,.86,.264,.07,.055);
        final left=_pulse(.16,.115)*.85+_pulse(.43,.105)+_pulse(.69,.10)*.70;
        final right=_pulse(.235,.115)*.75+_pulse(.455,.115)+_pulse(.735,.10)*.90;
        final gripL=_pulse(.30,.11)*.65+_pulse(.48,.13),gripR=_pulse(.34,.11)*.6+_pulse(.50,.12);
        x+=-.19*l*left+.19*r*right-(u-.26)*lf*gripL*.8-(u-.86)*rf*gripR*.8;
        y+=.11*l*left+.13*r*right-.07*(lf*gripL+rf*gripR);
        z+=.24*(lp*left+rp*right)+.08*(l*left+r*right);
      }
      final qx=cy*x+sy*z,qz=-sy*x+cy*z;
      final py=cp*y-sp*qz,pz=sp*y+cp*qz;
      final perspective=1/math.max(.72,1-(pz-z)*.68-lean*.18);
      final rx=(qx*cr-py*sr)*perspective+lean*.085;
      final ry=(qx*sr+py*cr)*perspective-lean*.065;
      points.add(Offset((rx/.665-.12+1)*size.width*.5,(1-(ry-.10))*size.height*.5));
      uv.add(Offset(u*image.width,v*image.height));
      final nx=-vertex.dx*48,ny=vertex.dy*48;
      final normal=math.sqrt(nx*nx+ny*ny+1);
      final shade=((nx*lx+ny*ly+lz)/(normal*ln)).clamp(0.0,1.0).toDouble();
      final lit=(.72+.28*shade+lean*.08).clamp(.48,1.0).toDouble();
      final green=(lit+.10*_g(u,v,.47+math.sin(light)*.12,.63,.16,.30)).clamp(0.0,1.0).toDouble();
      colors.add(Color.fromARGB(255,(lit*255).round(),(green*255).round(),(lit*255).round()));
    }
    final vertices=ui.Vertices(ui.VertexMode.triangles,points,textureCoordinates:uv,colors:colors,indices:_indices);
    final shader=ui.ImageShader(image,ui.TileMode.clamp,ui.TileMode.clamp,Matrix4.identity().storage);
    canvas.drawVertices(vertices,BlendMode.modulate,Paint()..shader=shader..filterQuality=FilterQuality.medium);
  }
  @override bool shouldRepaint(covariant _MayaDoomMeshPainter old)=>old.image!=image||old.t!=t||old.push!=push;
}

const _mayaRiftRows=<List<double>>[
 [0,.46,.47],[.033,.445,.524],[.067,.42,.598],[.1,.4,.659],[.133,.38,.713],[.167,.36,.763],[.2,.341,.803],[.233,.326,.842],[.267,.311,.871],[.3,.298,.897],[.333,.286,.923],[.367,.274,.948],[.4,.261,.967],[.433,.248,.986],[.467,.241,.984],[.5,.234,.947],[.533,.228,.905],[.567,.22,.872],[.6,.211,.841],[.633,.202,.808],[.667,.188,.775],[.7,.171,.743],[.733,.155,.713],[.767,.141,.664],[.8,.126,.604],[.833,.113,.56],[.867,.102,.524],[.9,.075,.471],[.933,.04,.275],[.967,.024,.155],[1,.01,.07],
];
const _mayaDoomBodyRows=<List<double>>[
 [.055,.47,.53],[.10,.38,.62],[.17,.28,.73],[.23,.19,.84],[.29,.08,.98],[.35,.035,.99],[.42,.025,.965],[.50,.065,.94],[.57,.12,.86],[.65,.18,.80],[.74,.22,.78],[.84,.26,.75],[.93,.32,.69],[.99,.47,.54],
];
List<Offset> _mayaRiftSide(Rect rect,double a,bool right,{bool outer=false,bool fullBody=false}){
  final rows=fullBody?_mayaDoomBodyRows:_mayaRiftRows;
  return List.generate(rows.length,(i){
    final row=rows[i],middle=(row[1]+row[2])/2;
    final side=right?1.0:-1.0;
    final jag=math.sin(i*2.71)*.008;
    final x=rect.left+rect.width*(middle+(row[right?2:1]-middle)*a-side*jag*a);
    final y=rect.top+row[0]*rect.height;
    return Offset(x+(outer?side*(5+8*math.sin(math.pi*row[0]))*a:0),
      y+(outer?math.sin(i*1.8)*3*a:0));
  });
}
Path _mayaRiftShape(Rect rect,double a,{bool fullBody=false})=>Path()..addPolygon([
  ..._mayaRiftSide(rect,a,false,fullBody:fullBody),..._mayaRiftSide(rect,a,true,fullBody:fullBody).reversed
],true);
class _MayaRiftClip extends CustomClipper<Path>{
  _MayaRiftClip(this.rect,this.amount,{this.fullBody=false});
  final Rect rect;final double amount;final bool fullBody;
  @override Path getClip(Size size)=>_mayaRiftShape(rect,amount,fullBody:fullBody);
  @override bool shouldReclip(covariant _MayaRiftClip oldClipper)=>oldClipper.amount!=amount||oldClipper.rect!=rect||oldClipper.fullBody!=fullBody;
}
class _MayaRiftEdges extends CustomPainter{
  _MayaRiftEdges(this.rect,this.amount,this.t,this.front,{this.fullBody=false});
  final Rect rect;final double amount,t;final bool front,fullBody;
  @override void paint(Canvas canvas,Size size){
    if(amount<.01)return;
    final p=_mayaRiftShape(rect,amount,fullBody:fullBody);
    if(!front){
      canvas.drawPath(p.shift(const Offset(0,5)),Paint()..color=Colors.black.withOpacity(.88)..maskFilter=const MaskFilter.blur(BlurStyle.normal,14));
      canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=20..color=const Color(0xff64ff2f).withOpacity(.34*amount)..maskFilter=const MaskFilter.blur(BlurStyle.normal,14));
      for(final right in [false,true]){
        final fold=Path()..addPolygon([..._mayaRiftSide(rect,amount,right,fullBody:fullBody),..._mayaRiftSide(rect,amount,right,outer:true,fullBody:fullBody).reversed],true);
        final bounds=fold.getBounds();
        if(!bounds.isEmpty)canvas.drawPath(fold,Paint()..shader=LinearGradient(
          begin:right?Alignment.centerLeft:Alignment.centerRight,
          end:right?Alignment.centerRight:Alignment.centerLeft,
          colors:const [Color(0xff030504),Color(0xff32433a),Color(0xff102319),Color(0xff020402)],
        ).createShader(bounds));
      }
      return;
    }
    canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=8..color=const Color(0xff112817));
    canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=3.2..color=const Color(0xff43a92a));
    canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=.8..color=const Color(0xffb7ff73));
    final left=_mayaRiftSide(rect,amount,false,fullBody:fullBody),right=_mayaRiftSide(rect,amount,true,fullBody:fullBody);
    for(var i=0;i<30;i++){
      final progress=(t*1.25+i*.137)%1.0,side=i.isEven?1.0:-1.0;
      final edge=(i.isEven?right:left)[(i*7)%left.length];
      final v=edge+Offset(side*progress*rect.width*.18,-progress*40);
      final alpha=(1-progress)*amount*.65;
      canvas.drawLine(v,v+Offset(side*(2+progress*7),-3-progress*4),Paint()..color=const Color(0xff8bff5b).withOpacity(alpha)..strokeWidth=(i%4==0?1.8:.8)..strokeCap=StrokeCap.round);
    }
    if(fullBody){
      double pulse(double center,double span)=>math.max(0.0,1-(t-center).abs()/span);
      final leftForce=pulse(.16,.115)*.85+pulse(.43,.105)+pulse(.69,.10)*.70;
      final rightForce=pulse(.235,.115)*.75+pulse(.455,.115)+pulse(.735,.10)*.90;
      for(var i=0;i<6;i++){
        final rightHand=i>=3,force=rightHand?rightForce:leftForce,side=rightHand?1.0:-1.0;
        final center=Offset(rect.left+rect.width*((rightHand ? .86 : .26)+side*.09*force),
          rect.top+rect.height*((rightHand ? .30 : .39)-.045*force));
        final radius=rect.width*(.045+.055*force),phase=t*12+(i%3)*2.094;
        final arc=Path();
        for(var j=0;j<8;j++){
          final theta=phase+j*.41,r=radius*(1+.20*math.sin(j*9.7+i*2+t*19));
          final p=center+Offset(math.cos(theta)*r,math.sin(theta)*r*.82);
          if(j==0){arc.moveTo(p.dx,p.dy);}else{arc.lineTo(p.dx,p.dy);}
        }
        final alpha=(amount*math.min(.9,.22+force*.58)).clamp(0.0,1.0).toDouble();
        canvas.drawPath(arc,Paint()..style=PaintingStyle.stroke..strokeWidth=5..color=const Color(0xff30ff8a).withOpacity(alpha)..maskFilter=const MaskFilter.blur(BlurStyle.normal,4));
        canvas.drawPath(arc,Paint()..style=PaintingStyle.stroke..strokeWidth=1..color=const Color(0xffcbffdc).withOpacity(alpha));
      }
    }
    for(var i=0;i<14;i++){
      final progress=((t-.08-i*.007)/.24).clamp(0.0,1.0).toDouble(),side=i.isEven?1.0:-1.0;
      final edge=(i.isEven?right:left)[2+(i*7)%(left.length-4)];
      final v=edge+Offset(side*progress*rect.width*.20,progress*progress*size.height*.12);
      final alpha=math.sin(math.pi*progress)*amount;
      final s=(2+i%4)*amount;
      final chip=Path()..addPolygon([v,v+Offset(side*s*2,-s),v+Offset(s,s*2)],true);
      canvas.drawPath(chip,Paint()..color=const Color(0xff283a27).withOpacity(alpha));
      canvas.drawPath(chip,Paint()..style=PaintingStyle.stroke..strokeWidth=.5..color=const Color(0xff57813e).withOpacity(alpha));
    }
  }
  @override bool shouldRepaint(covariant _MayaRiftEdges old)=>old.amount!=amount||old.t!=t||old.rect!=rect||old.front!=front||old.fullBody!=fullBody;
}


// Motion is paint-only: live Home content keeps its state, keys and data.
// DOOM_REAL_MOTION_V4: same measured timeline as the website.
List<List<double>>? _mayaDoomVideoMotion;
Future<List<List<double>>> _mayaLoadDoomMotion() async {
  try {
    final response=await http.get(Uri.parse(
      '$kBackendBaseUrl/assets/doom-motion-v4.json'
    )).timeout(const Duration(seconds:4));
    if(response.statusCode!=200||response.bodyBytes.length>65536)return const [];
    final data=jsonDecode(response.body);
    if(data is! Map||data['version']!=4||data['fps']!=24)return const [];
    final frames=data['frames'];
    if(frames is! List||frames.length!=169)return const [];
    final result=<List<double>>[];
    for(final frame in frames){
      if(frame is! List||frame.length!=3)return const [];
      final row=<double>[];
      for(var i=0;i<3;i++){
        final v=frame[i];
        if(v is! num||!v.isFinite||v<(i==2?0:-1)||v>1)return const [];
        row.add(v.toDouble());
      }
      result.add(row);
    }
    return result;
  }catch(_){return const [];}
}
final _mayaDoomPageTime=ValueNotifier<double>(-1);
double _mayaDoomBump(double t,double center,double span)=>
    math.max(0.0,1-(t-center).abs()/span);
double _mayaDoomPush(double t)=>
    _mayaDoomBump(t,.19,.13)*.15+
    _mayaDoomBump(t,.43,.085)*.25+
    _mayaDoomBump(t,.71,.09)*.16;

class _MayaDoomPageMotion extends StatelessWidget {
  const _MayaDoomPageMotion({required this.index,required this.child});
  final int index;
  final Widget child;
  @override Widget build(BuildContext context)=>ValueListenableBuilder<double>(
    valueListenable:_mayaDoomPageTime,child:child,
    builder:(_,t,content){
      if(t<0||t>=1)return Transform(transform:Matrix4.identity(),alignment:Alignment.center,child:content);
      final motion=_mayaDoomVideoMotion;
      if(motion!=null){
        if(motion.isEmpty)return content!;
        final q=(t-(index%5)*.012*.20).clamp(0.0,1.0).toDouble();
        final f=q*(motion.length-1), j=f.floor(), u=f-j;
        final a=motion[j], b=motion[math.min(j+1,motion.length-1)];
        double sample(int i)=>a[i]+(b[i]-a[i])*u;
        final dx=sample(0),dy=sample(1),power=sample(2);
        final side=index.isEven?1.0:-1.0;
        final k=math.min(72.0,MediaQuery.sizeOf(context).width*.105)*(.52+(index%5)*.10);
        final vertical=(index.isEven?-1.0:1.0)*(8+(index%5)*4);
        final angle=side*(2.3+(index%4)*1.1);
        final fade=math.min(1.0,math.min(t/.05,(1-t)/.08));
        return Transform(alignment:Alignment.center,
          transform:Matrix4.identity()
            ..translate((dx*k*.65+side*k*power*.65)*fade,(dy*18+vertical*power*.7)*fade)
            ..rotateZ((dx*3+angle*power*.75)*fade*math.pi/180),
          child:content);
      }
      if(t>=.94)return content!;
      final q=t-(index%5)*.012;
      final pressure=.55*_mayaDoomBump(q,.34,.22)+1.05*_mayaDoomBump(q,.46,.12)+.78*_mayaDoomBump(q,.72,.12);
      final envelope=((q-.08)/.27).clamp(0.0,1.0).toDouble()*((.94-q)/.20).clamp(0.0,1.0).toDouble();
      final impact=.65*_mayaDoomBump(q,.43,.08)+.65*_mayaDoomBump(q,.73,.09);
      final side=index.isEven?1.0:-1.0;
      final jitter=math.sin(q*155+index*1.9)*impact;
      final dx=side*(15+(index%5)*4)*(envelope*.36+pressure*.72)+jitter*4;
      final dy=(index.isEven?-1.0:1.0)*(5+(index%4)*2)*(envelope*.38+pressure*.75)+jitter*2;
      return Transform(
        alignment:Alignment.center,
        transform:Matrix4.identity()..translate(dx,dy)..rotateZ(side*(.026+(index%4)*.012)*(pressure*.7+envelope*.25)+jitter*.012),
        child:content,
      );
    },
  );
}

// Preserve Row parent-data constraints while moving each visible control independently.
List<Widget> _mayaDoomSplitRow(List<Widget> children,int base)=>children.asMap().entries.map<Widget>((entry){
  final w=entry.value,i=base+entry.key;
  if(w is Spacer||w is SizedBox)return w;
  if(w is Expanded)return Expanded(key:w.key,flex:w.flex,child:_MayaDoomPageMotion(index:i,child:w.child));
  if(w is Flexible)return Flexible(key:w.key,flex:w.flex,fit:w.fit,child:_MayaDoomPageMotion(index:i,child:w.child));
  return _MayaDoomPageMotion(index:i,child:w);
}).toList();
, caseSensitive: false)
               .hasMatch(item.title.trim()));
      final candidates = MayaCatalogDisplay.home(page,
          catalogHosts: MayaCatalogRepository.shared.discoveryHosts,
          limit: page.items.length, verifiedOnly: false);
      for (final movie in candidates) {
        if (!isDoomsday(movie) || movie.poster.trim().isEmpty) continue;
        setState(() => _visibleItems = [
          movie, ...items.where((item) => !isDoomsday(item)).take(15),
        ]);
        return;
      }
    }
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
    Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:_mayaDoomSplitRow([
      Expanded(child:Text(widget.title??cinemaText('latest'),style:const TextStyle(fontSize:19,fontWeight:FontWeight.w800))),
      TextButton(onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaCatalogScreen())),child:const Text('View all')),
    ],70))),
    if(_visibleItems.isNotEmpty)
      SizedBox(height:214,child:ListView.separated(scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(horizontal:16),
        itemCount:_visibleItems.length,separatorBuilder:(_,__)=>const SizedBox(width:12),itemBuilder:(context,index) {
          final title = _visibleItems[index];
          return _MayaDoomPageMotion(index:80+index,child:SizedBox(key:ValueKey(title.uri),width:118,child:InkWell(borderRadius:BorderRadius.circular(13),
            onTap:()=>_mayaOpenCatalogTitle(context, title),
            onLongPress:()=>_mayaCatalogShareSheet(context,title.uri,title.title),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              ClipRRect(borderRadius:BorderRadius.circular(13),child:SizedBox(width:118,height:161,child:_MayaPoster(
                thumb:title.poster,title:title.title,isSmall:false,sourceUrl:title.uri.toString(),
              ))),
              const SizedBox(height:7),Text(title.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12,fontWeight:FontWeight.w700)),
            ]))));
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
      catalogHosts: (widget.repository ?? MayaCatalogRepository.shared).discoveryHosts,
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
            onLongPress: () => _mayaCatalogShareSheet(context,item.uri,item.title),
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



 // The effect loads a separately hosted, approved cinematic character layer.
 // Never fall back to a cartoon. Missing artwork means the normal Home stays.
class _MayaDoomRift extends StatefulWidget {
  const _MayaDoomRift({required this.active});
  final bool active;
  @override State<_MayaDoomRift> createState()=>_MayaDoomRiftState();
}
class _MayaDoomRiftState extends State<_MayaDoomRift> with WidgetsBindingObserver {
  static final _start=DateTime.utc(2026,12,12);
  static final _end=DateTime.utc(2027,1,12);
  static const _art=NetworkImage('https://www.mayajaal.online/assets/doom-rift-character.webp');
  static const _fullBodyArt=NetworkImage('https://www.mayajaal.online/assets/doom-fullbody-reference.webp');
  static bool _played=false;
  bool _loading=false;
  int _attempts=0;
  Timer? _retry;
  OverlayEntry? _entry;
  bool get _eligible {
    final now=DateTime.now().toUtc();
    return mounted && widget.active && !_played &&
      !now.isBefore(_start) && now.isBefore(_end) &&
      !MediaQuery.of(context).disableAnimations &&
      (ModalRoute.of(context)?.isCurrent??false) &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  }
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);}
  @override void didChangeDependencies(){super.didChangeDependencies();_schedule();}
  @override void didUpdateWidget(covariant _MayaDoomRift oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!widget.active)_remove();else if(!oldWidget.active)_schedule();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state!=AppLifecycleState.resumed){_retry?.cancel();_remove();}else{_attempts=0;_schedule();}
  }
  void _schedule(){
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)unawaited(_show());});
  }
  Future<void> _show() async {
    if(!_eligible||_loading||_entry!=null||_attempts>=3)return;
    _loading=true;
    try {
      final overlay=Overlay.maybeOf(context,rootOverlay:true);
      if(overlay==null||!_eligible)return;
      _attempts++;
      _entry=OverlayEntry(builder:(_)=>Positioned.fill(child:_MayaDoomVideoStage(
        onStarted:(){_played=true;},
        onDone:(){_remove();if(mounted&&!_played&&_attempts<3){_retry?.cancel();_retry=Timer(const Duration(seconds:2),_schedule);}},
      )));
      overlay.insert(_entry!);
    }finally{_loading=false;}
  }
  void _remove(){
    final entry=_entry;_entry=null;
    if(entry!=null){entry.remove();entry.dispose();}
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_retry?.cancel();_remove();super.dispose();}
  @override Widget build(BuildContext context)=>const SizedBox.shrink();
}

// Actual user-supplied cinematic footage; no still-image fallback.
class _MayaDoomVideoStage extends StatefulWidget {
  const _MayaDoomVideoStage({required this.onDone,required this.onStarted});
  final VoidCallback onDone,onStarted;
  @override State<_MayaDoomVideoStage> createState()=>_MayaDoomVideoStageState();
}
class _MayaDoomVideoStageState extends State<_MayaDoomVideoStage> {
  final _video=VideoPlayerController.networkUrl(Uri.parse(
    'https://www.mayajaal.online/assets/doom-cinematic-v1.mp4'));
  bool _ready=false,_finished=false,_started=false;
  Timer? _watchdog;
  List<List<double>> _motion=const [];
  @override void initState(){
    super.initState();
    unawaited(_prepare());
  }
  Future<void> _prepare() async {
    try{
      final motionFuture=_mayaLoadDoomMotion();
      await _video.initialize().timeout(const Duration(seconds:15));
      _motion=await motionFuture;
      if(!mounted||_finished)return;
      await _video.setVolume(0);
      if(!mounted||_finished)return;
      _video.addListener(_tick);
      setState(()=>_ready=true);
      _watchdog=Timer(const Duration(seconds:25),_finish);
      await _video.play();
    }catch(_){if(mounted)_finish();}
  }
  void _tick(){
    if(!mounted||_finished)return;
    final value=_video.value;
    if(value.hasError||value.isCompleted){_finish();return;}
    if(!_started&&value.position.inMilliseconds>100){_started=true;widget.onStarted();}
    final duration=value.duration.inMilliseconds;
    if(duration<=0)return;
    final t=(value.position.inMilliseconds/duration).clamp(0.0,1.0).toDouble();
    _mayaDoomVideoMotion=_motion;
    _mayaDoomPageTime.value=t;
    setState((){});
  }
  void _finish(){
    if(!mounted||_finished)return;
    _finished=true;
    _watchdog?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)widget.onDone();});
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  @override void dispose(){
    _finished=true;
    _watchdog?.cancel();
    _video.removeListener(_tick);
    unawaited(_video.dispose());
    WidgetsBinding.instance.addPostFrameCallback((_){_mayaDoomVideoMotion=null;_mayaDoomPageTime.value=-1;});
    super.dispose();
  }
  @override Widget build(BuildContext context){
    if(!_ready||_finished)return const SizedBox.shrink();
    final t=_video.value.position.inMilliseconds/1000.0;
    final duration=_video.value.duration.inMilliseconds/1000.0;
    final fade=math.min(t/.45,(duration-t)/.65).clamp(0.0,1.0).toDouble();
    return IgnorePointer(child:ExcludeSemantics(child:LayoutBuilder(builder:(_,box){
      final width=math.min(box.maxWidth,box.maxHeight*.87*16/9);
      final height=width*9/16;
      final q=(t/math.max(duration,.001)).clamp(0.0,1.0).toDouble();
      return Center(child:Opacity(opacity:fade,child:RepaintBoundary(child:
        SizedBox(width:width,height:height,child:Stack(fit:StackFit.expand,children:[
          ClipPath(clipper:_MayaCinematicTearClip(q),child:VideoPlayer(_video)),
          CustomPaint(painter:_MayaCinematicTearEdge(q)),
        ])))));
    })));
  }
}

// Shared animated aperture geometry: original footage remains unchanged.
const _mayaCinematicRows=<List<double>>[
 [.025,.49,.51],[.09,.36,.63],[.16,.29,.73],[.23,.19,.81],
 [.32,.11,.91],[.42,.045,.965],[.52,.025,.98],[.63,.05,.95],
 [.74,.12,.91],[.84,.17,.82],[.92,.28,.72],[.975,.46,.55],
];
double _mayaCinematicOpen(double q){
 double smooth(double n){final x=n.clamp(0.0,1.0).toDouble();return x*x*(3-2*x);}
 return smooth((q-.035)/.28)*(1-smooth((q-.83)/.17));
}
List<Offset> _mayaCinematicPoints(Size size,double q){
 final a=_mayaCinematicOpen(q);
 final pulse=(math.exp(-math.pow((q-.47)/.055,2))+.5*math.exp(-math.pow((q-.72)/.08,2)))*.05;
 final left=<Offset>[],right=<Offset>[];
 for(var i=0;i<_mayaCinematicRows.length;i++){
  final row=_mayaCinematicRows[i],seam=.5+.018*math.sin(i*2.3);
  left.add(Offset(size.width*(seam+(row[1]-seam)*a-pulse*a),size.height*row[0]));
  right.add(Offset(size.width*(seam+(row[2]-seam)*a+pulse*a),size.height*row[0]));
 }
 return [...left,...right.reversed];
}
class _MayaCinematicTearClip extends CustomClipper<Path>{
 const _MayaCinematicTearClip(this.q);
 final double q;
 @override Path getClip(Size size)=>Path()..addPolygon(_mayaCinematicPoints(size,q),true);
 @override bool shouldReclip(covariant _MayaCinematicTearClip old)=>old.q!=q;
}
class _MayaCinematicTearEdge extends CustomPainter{
 const _MayaCinematicTearEdge(this.q);
 final double q;
 @override void paint(Canvas canvas,Size size){
  final a=_mayaCinematicOpen(q),points=_mayaCinematicPoints(size,q);
  final inner=Path()..addPolygon(points,true);
  final center=Offset(size.width/2,size.height/2);
  final outer=Path()..addPolygon(points.map((p)=>center+Offset((p.dx-center.dx)*(1+.065*a),(p.dy-center.dy)*1.035)).toList(),true);
  canvas.drawPath(inner,Paint()..style=PaintingStyle.stroke..strokeWidth=12..color=const Color(0x99000000)..maskFilter=const MaskFilter.blur(BlurStyle.normal,5));
  canvas.drawPath(Path.combine(PathOperation.difference,outer,inner),Paint()..color=const Color(0xff263c35));
  canvas.drawPath(inner,Paint()..style=PaintingStyle.stroke..strokeWidth=.85..color=const Color(0xff8be8b6));
  final cracks=Path();
  for(final i in [3,5,7,9,14,16,18,20]){
   final p=points[i],side=p.dx<center.dx?-1.0:1.0;
   cracks.moveTo(p.dx,p.dy);cracks.relativeLineTo(side*size.width*.04*a,-size.height*.026*a);
   cracks.relativeLineTo(side*size.width*.022*a,size.height*.021*a);
   cracks.relativeLineTo(side*size.width*.034*a,-size.height*.037*a);
  }
  canvas.drawPath(cracks,Paint()..style=PaintingStyle.stroke..strokeWidth=1..color=const Color(0xff589681));
 }
 @override bool shouldRepaint(covariant _MayaCinematicTearEdge old)=>old.q!=q;
}

class _MayaRiftStage extends StatefulWidget {
  const _MayaRiftStage({required this.image,required this.onDone,required this.fullBody});
  final bool fullBody;
  final ImageProvider image;
  final VoidCallback onDone;
  @override State<_MayaRiftStage> createState()=>_MayaRiftStageState();
}
class _MayaRiftStageState extends State<_MayaRiftStage> with SingleTickerProviderStateMixin {
  late final AnimationController _time=AnimationController(vsync:this,duration:const Duration(milliseconds:7600));
  ImageStream? _stream;
  ImageInfo? _texture;
  late final ImageStreamListener _listener=ImageStreamListener((info,sync){
    if(!mounted){info.dispose();return;}
    final previous=_texture;
    setState(()=>_texture=info);
    previous?.dispose();
  });
  @override void didChangeDependencies(){
    super.didChangeDependencies();
    final stream=widget.image.resolve(createLocalImageConfiguration(context));
    if(_stream?.key==stream.key)return;
    _stream?.removeListener(_listener);
    _stream=stream;stream.addListener(_listener);
  }
  void _drivePage(){_mayaDoomPageTime.value=_time.value;}
  @override void initState(){
    super.initState();
    _time.addListener(_drivePage);
    _time.forward().then((_){if(mounted)widget.onDone();});
  }
  @override void dispose(){
    _stream?.removeListener(_listener);_texture?.dispose();
    _time.removeListener(_drivePage);_time.dispose();
    WidgetsBinding.instance.addPostFrameCallback((_){_mayaDoomPageTime.value=-1;});
    super.dispose();
  }
  @override Widget build(BuildContext context)=>IgnorePointer(child:ExcludeSemantics(child:RepaintBoundary(
    child:AnimatedBuilder(animation:_time,builder:(_,__){
      final t=_time.value;
      final push=_mayaDoomPush(t);
      final amount=math.min(1.18,Curves.easeOutCubic.transform(((t-.025)/.24).clamp(0.0,1.0).toDouble())*(.83+push))*
        (1-Curves.easeInCubic.transform(((t-.80)/.20).clamp(0.0,1.0).toDouble()));
      return LayoutBuilder(builder:(_,box){
        final size=Size(box.maxWidth,box.maxHeight);
        final ratio=widget.fullBody?1308/736:1050/697;
        final width=math.min(size.width*(widget.fullBody?1.06:1.03),size.height*(widget.fullBody?1.05/ratio:.68));
        final height=width*ratio;
        final rect=Rect.fromCenter(center:Offset(size.width*(widget.fullBody ? .50 : .55),size.height*(widget.fullBody ? .51 : .43)),width:width,height:height);
        return Stack(fit:StackFit.expand,children:[
          CustomPaint(painter:_MayaRiftEdges(rect,amount,t,false,fullBody:widget.fullBody)),
          ClipPath(clipper:_MayaRiftClip(rect,amount,fullBody:widget.fullBody),child:Stack(fit:StackFit.expand,children:[
            const ColoredBox(color:Color(0xff031006)),
            Positioned.fromRect(rect:rect,child:_texture==null
              ? Image(image:widget.image,fit:BoxFit.fill,filterQuality:FilterQuality.high,errorBuilder:(_,__,___)=>const SizedBox.shrink())
              : CustomPaint(painter:_MayaDoomMeshPainter(_texture!.image,t,push))),
          ])),
          CustomPaint(painter:_MayaRiftEdges(rect,amount,t,true,fullBody:widget.fullBody)),
        ]);
      });
    }),
  )));
}



 // Textured relief: preserve the original metal texture, but project the
 // mask and hood from a shallow depth surface rather than scaling a flat card.
class _MayaDoomMeshPainter extends CustomPainter {
  _MayaDoomMeshPainter(this.image,this.t,this.push);
  final ui.Image image;
  final double t,push;
  static const _cols=32,_rows=44;
  static final _indices=<int>[
    for(var j=0;j<_rows;j++)
      for(var i=0;i<_cols;i++)...[
        j*(_cols+1)+i,j*(_cols+1)+i+1,(j+1)*(_cols+1)+i,
        j*(_cols+1)+i+1,(j+1)*(_cols+1)+i+1,(j+1)*(_cols+1)+i,
      ],
  ];
  static double _g(double u,double v,double a,double b,double sx,double sy){
    final x=(u-a)/sx,y=(v-b)/sy;
    return math.exp(-x*x-y*y);
  }
  static double _depth(double u,double v)=>.13*_g(u,v,.48,.44,.32,.38)
    +.24*_g(u,v,.36,.59,.13,.16)+.09*_g(u,v,.55,.67,.18,.20)
    +.04*_g(u,v,.45,.82,.27,.14);
  static double _bodyDepth(double u,double v)=>.18*_g(u,v,.50,.22,.15,.13)+.13*_g(u,v,.51,.44,.24,.24)+.22*_g(u,v,.25,.38,.15,.12)+.22*_g(u,v,.87,.29,.12,.13);
  static final _bodySurface=<({double u,double v,double z,double dx,double dy})>[
    for(var j=0;j<=_rows;j++)for(var i=0;i<=_cols;i++)(
      u:i/_cols,v:j/_rows,z:_bodyDepth(i/_cols,j/_rows),
      dx:_bodyDepth(i/_cols+.008,j/_rows)-_bodyDepth(i/_cols-.008,j/_rows),
      dy:_bodyDepth(i/_cols,j/_rows+.008)-_bodyDepth(i/_cols,j/_rows-.008),
    ),
  ];
  static final _surface=<({double u,double v,double z,double dx,double dy})>[
    for(var j=0;j<=_rows;j++)
      for(var i=0;i<=_cols;i++)(
        u:i/_cols,v:j/_rows,z:_depth(i/_cols,j/_rows),
        dx:_depth(i/_cols+.008,j/_rows)-_depth(i/_cols-.008,j/_rows),
        dy:_depth(i/_cols,j/_rows+.008)-_depth(i/_cols,j/_rows-.008)
      ),
  ];
  double _pulse(double center,double span)=>math.max(0.0,1-(t-center).abs()/span);
  double _smooth(double x){final k=x.clamp(0.0,1.0).toDouble();return k*k*(3-2*k);}
  @override void paint(Canvas canvas,Size size){
    if(size.isEmpty)return;
    final thrust=_pulse(.19,.10)*.5+_pulse(.43,.10)+_pulse(.71,.10)*.72;
    final retreat=_pulse(.32,.08)*.55+_pulse(.59,.09)*.65;
    final yaw=.18*math.sin(t*15)-.21*_pulse(.32,.13)+.20*_pulse(.57,.12);
    final pitch=-.16*thrust+.11*retreat+.025*math.sin(t*21);
    final lean=thrust-retreat*.7+push*.35,roll=.045*math.sin(t*13)+.06*thrust;
    final cy=math.cos(yaw),sy=math.sin(yaw),cp=math.cos(pitch),sp=math.sin(pitch),cr=math.cos(roll),sr=math.sin(roll);
    final light=t*12;
    final lx=math.sin(light)*.65,ly=.35,lz=.80,ln=math.sqrt(lx*lx+ly*ly+lz*lz);
    final points=<Offset>[],uv=<Offset>[],colors=<Color>[];
    final body=image.height/image.width>1.7;
    for(final vertex in body?_bodySurface:_surface){
      final u=vertex.u,v=vertex.v,hood=1-_smooth((v-.25)/.23);
      var z=vertex.z;
      var x=(u-.44)*1.33+hood*.022*math.sin(light*1.7+v*9);
      var y=(.55-v)*2+hood*.012*math.cos(light+u*5);
      if(body){
        final l=_g(u,v,.26,.40,.15,.19),r=_g(u,v,.87,.31,.14,.20);
        final lp=_g(u,v,.26,.39,.09,.075),rp=_g(u,v,.86,.30,.08,.09);
        final lf=_g(u,v,.27,.354,.07,.047),rf=_g(u,v,.86,.264,.07,.055);
        final left=_pulse(.16,.115)*.85+_pulse(.43,.105)+_pulse(.69,.10)*.70;
        final right=_pulse(.235,.115)*.75+_pulse(.455,.115)+_pulse(.735,.10)*.90;
        final gripL=_pulse(.30,.11)*.65+_pulse(.48,.13),gripR=_pulse(.34,.11)*.6+_pulse(.50,.12);
        x+=-.19*l*left+.19*r*right-(u-.26)*lf*gripL*.8-(u-.86)*rf*gripR*.8;
        y+=.11*l*left+.13*r*right-.07*(lf*gripL+rf*gripR);
        z+=.24*(lp*left+rp*right)+.08*(l*left+r*right);
      }
      final qx=cy*x+sy*z,qz=-sy*x+cy*z;
      final py=cp*y-sp*qz,pz=sp*y+cp*qz;
      final perspective=1/math.max(.72,1-(pz-z)*.68-lean*.18);
      final rx=(qx*cr-py*sr)*perspective+lean*.085;
      final ry=(qx*sr+py*cr)*perspective-lean*.065;
      points.add(Offset((rx/.665-.12+1)*size.width*.5,(1-(ry-.10))*size.height*.5));
      uv.add(Offset(u*image.width,v*image.height));
      final nx=-vertex.dx*48,ny=vertex.dy*48;
      final normal=math.sqrt(nx*nx+ny*ny+1);
      final shade=((nx*lx+ny*ly+lz)/(normal*ln)).clamp(0.0,1.0).toDouble();
      final lit=(.72+.28*shade+lean*.08).clamp(.48,1.0).toDouble();
      final green=(lit+.10*_g(u,v,.47+math.sin(light)*.12,.63,.16,.30)).clamp(0.0,1.0).toDouble();
      colors.add(Color.fromARGB(255,(lit*255).round(),(green*255).round(),(lit*255).round()));
    }
    final vertices=ui.Vertices(ui.VertexMode.triangles,points,textureCoordinates:uv,colors:colors,indices:_indices);
    final shader=ui.ImageShader(image,ui.TileMode.clamp,ui.TileMode.clamp,Matrix4.identity().storage);
    canvas.drawVertices(vertices,BlendMode.modulate,Paint()..shader=shader..filterQuality=FilterQuality.medium);
  }
  @override bool shouldRepaint(covariant _MayaDoomMeshPainter old)=>old.image!=image||old.t!=t||old.push!=push;
}

const _mayaRiftRows=<List<double>>[
 [0,.46,.47],[.033,.445,.524],[.067,.42,.598],[.1,.4,.659],[.133,.38,.713],[.167,.36,.763],[.2,.341,.803],[.233,.326,.842],[.267,.311,.871],[.3,.298,.897],[.333,.286,.923],[.367,.274,.948],[.4,.261,.967],[.433,.248,.986],[.467,.241,.984],[.5,.234,.947],[.533,.228,.905],[.567,.22,.872],[.6,.211,.841],[.633,.202,.808],[.667,.188,.775],[.7,.171,.743],[.733,.155,.713],[.767,.141,.664],[.8,.126,.604],[.833,.113,.56],[.867,.102,.524],[.9,.075,.471],[.933,.04,.275],[.967,.024,.155],[1,.01,.07],
];
const _mayaDoomBodyRows=<List<double>>[
 [.055,.47,.53],[.10,.38,.62],[.17,.28,.73],[.23,.19,.84],[.29,.08,.98],[.35,.035,.99],[.42,.025,.965],[.50,.065,.94],[.57,.12,.86],[.65,.18,.80],[.74,.22,.78],[.84,.26,.75],[.93,.32,.69],[.99,.47,.54],
];
List<Offset> _mayaRiftSide(Rect rect,double a,bool right,{bool outer=false,bool fullBody=false}){
  final rows=fullBody?_mayaDoomBodyRows:_mayaRiftRows;
  return List.generate(rows.length,(i){
    final row=rows[i],middle=(row[1]+row[2])/2;
    final side=right?1.0:-1.0;
    final jag=math.sin(i*2.71)*.008;
    final x=rect.left+rect.width*(middle+(row[right?2:1]-middle)*a-side*jag*a);
    final y=rect.top+row[0]*rect.height;
    return Offset(x+(outer?side*(5+8*math.sin(math.pi*row[0]))*a:0),
      y+(outer?math.sin(i*1.8)*3*a:0));
  });
}
Path _mayaRiftShape(Rect rect,double a,{bool fullBody=false})=>Path()..addPolygon([
  ..._mayaRiftSide(rect,a,false,fullBody:fullBody),..._mayaRiftSide(rect,a,true,fullBody:fullBody).reversed
],true);
class _MayaRiftClip extends CustomClipper<Path>{
  _MayaRiftClip(this.rect,this.amount,{this.fullBody=false});
  final Rect rect;final double amount;final bool fullBody;
  @override Path getClip(Size size)=>_mayaRiftShape(rect,amount,fullBody:fullBody);
  @override bool shouldReclip(covariant _MayaRiftClip oldClipper)=>oldClipper.amount!=amount||oldClipper.rect!=rect||oldClipper.fullBody!=fullBody;
}
class _MayaRiftEdges extends CustomPainter{
  _MayaRiftEdges(this.rect,this.amount,this.t,this.front,{this.fullBody=false});
  final Rect rect;final double amount,t;final bool front,fullBody;
  @override void paint(Canvas canvas,Size size){
    if(amount<.01)return;
    final p=_mayaRiftShape(rect,amount,fullBody:fullBody);
    if(!front){
      canvas.drawPath(p.shift(const Offset(0,5)),Paint()..color=Colors.black.withOpacity(.88)..maskFilter=const MaskFilter.blur(BlurStyle.normal,14));
      canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=20..color=const Color(0xff64ff2f).withOpacity(.34*amount)..maskFilter=const MaskFilter.blur(BlurStyle.normal,14));
      for(final right in [false,true]){
        final fold=Path()..addPolygon([..._mayaRiftSide(rect,amount,right,fullBody:fullBody),..._mayaRiftSide(rect,amount,right,outer:true,fullBody:fullBody).reversed],true);
        final bounds=fold.getBounds();
        if(!bounds.isEmpty)canvas.drawPath(fold,Paint()..shader=LinearGradient(
          begin:right?Alignment.centerLeft:Alignment.centerRight,
          end:right?Alignment.centerRight:Alignment.centerLeft,
          colors:const [Color(0xff030504),Color(0xff32433a),Color(0xff102319),Color(0xff020402)],
        ).createShader(bounds));
      }
      return;
    }
    canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=8..color=const Color(0xff112817));
    canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=3.2..color=const Color(0xff43a92a));
    canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=.8..color=const Color(0xffb7ff73));
    final left=_mayaRiftSide(rect,amount,false,fullBody:fullBody),right=_mayaRiftSide(rect,amount,true,fullBody:fullBody);
    for(var i=0;i<30;i++){
      final progress=(t*1.25+i*.137)%1.0,side=i.isEven?1.0:-1.0;
      final edge=(i.isEven?right:left)[(i*7)%left.length];
      final v=edge+Offset(side*progress*rect.width*.18,-progress*40);
      final alpha=(1-progress)*amount*.65;
      canvas.drawLine(v,v+Offset(side*(2+progress*7),-3-progress*4),Paint()..color=const Color(0xff8bff5b).withOpacity(alpha)..strokeWidth=(i%4==0?1.8:.8)..strokeCap=StrokeCap.round);
    }
    if(fullBody){
      double pulse(double center,double span)=>math.max(0.0,1-(t-center).abs()/span);
      final leftForce=pulse(.16,.115)*.85+pulse(.43,.105)+pulse(.69,.10)*.70;
      final rightForce=pulse(.235,.115)*.75+pulse(.455,.115)+pulse(.735,.10)*.90;
      for(var i=0;i<6;i++){
        final rightHand=i>=3,force=rightHand?rightForce:leftForce,side=rightHand?1.0:-1.0;
        final center=Offset(rect.left+rect.width*((rightHand ? .86 : .26)+side*.09*force),
          rect.top+rect.height*((rightHand ? .30 : .39)-.045*force));
        final radius=rect.width*(.045+.055*force),phase=t*12+(i%3)*2.094;
        final arc=Path();
        for(var j=0;j<8;j++){
          final theta=phase+j*.41,r=radius*(1+.20*math.sin(j*9.7+i*2+t*19));
          final p=center+Offset(math.cos(theta)*r,math.sin(theta)*r*.82);
          if(j==0){arc.moveTo(p.dx,p.dy);}else{arc.lineTo(p.dx,p.dy);}
        }
        final alpha=(amount*math.min(.9,.22+force*.58)).clamp(0.0,1.0).toDouble();
        canvas.drawPath(arc,Paint()..style=PaintingStyle.stroke..strokeWidth=5..color=const Color(0xff30ff8a).withOpacity(alpha)..maskFilter=const MaskFilter.blur(BlurStyle.normal,4));
        canvas.drawPath(arc,Paint()..style=PaintingStyle.stroke..strokeWidth=1..color=const Color(0xffcbffdc).withOpacity(alpha));
      }
    }
    for(var i=0;i<14;i++){
      final progress=((t-.08-i*.007)/.24).clamp(0.0,1.0).toDouble(),side=i.isEven?1.0:-1.0;
      final edge=(i.isEven?right:left)[2+(i*7)%(left.length-4)];
      final v=edge+Offset(side*progress*rect.width*.20,progress*progress*size.height*.12);
      final alpha=math.sin(math.pi*progress)*amount;
      final s=(2+i%4)*amount;
      final chip=Path()..addPolygon([v,v+Offset(side*s*2,-s),v+Offset(s,s*2)],true);
      canvas.drawPath(chip,Paint()..color=const Color(0xff283a27).withOpacity(alpha));
      canvas.drawPath(chip,Paint()..style=PaintingStyle.stroke..strokeWidth=.5..color=const Color(0xff57813e).withOpacity(alpha));
    }
  }
  @override bool shouldRepaint(covariant _MayaRiftEdges old)=>old.amount!=amount||old.t!=t||old.rect!=rect||old.front!=front||old.fullBody!=fullBody;
}


// Motion is paint-only: live Home content keeps its state, keys and data.
// DOOM_REAL_MOTION_V4: same measured timeline as the website.
List<List<double>>? _mayaDoomVideoMotion;
Future<List<List<double>>> _mayaLoadDoomMotion() async {
  try {
    final response=await http.get(Uri.parse(
      '$kBackendBaseUrl/assets/doom-motion-v4.json'
    )).timeout(const Duration(seconds:4));
    if(response.statusCode!=200||response.bodyBytes.length>65536)return const [];
    final data=jsonDecode(response.body);
    if(data is! Map||data['version']!=4||data['fps']!=24)return const [];
    final frames=data['frames'];
    if(frames is! List||frames.length!=169)return const [];
    final result=<List<double>>[];
    for(final frame in frames){
      if(frame is! List||frame.length!=3)return const [];
      final row=<double>[];
      for(var i=0;i<3;i++){
        final v=frame[i];
        if(v is! num||!v.isFinite||v<(i==2?0:-1)||v>1)return const [];
        row.add(v.toDouble());
      }
      result.add(row);
    }
    return result;
  }catch(_){return const [];}
}
final _mayaDoomPageTime=ValueNotifier<double>(-1);
double _mayaDoomBump(double t,double center,double span)=>
    math.max(0.0,1-(t-center).abs()/span);
double _mayaDoomPush(double t)=>
    _mayaDoomBump(t,.19,.13)*.15+
    _mayaDoomBump(t,.43,.085)*.25+
    _mayaDoomBump(t,.71,.09)*.16;

class _MayaDoomPageMotion extends StatelessWidget {
  const _MayaDoomPageMotion({required this.index,required this.child});
  final int index;
  final Widget child;
  @override Widget build(BuildContext context)=>ValueListenableBuilder<double>(
    valueListenable:_mayaDoomPageTime,child:child,
    builder:(_,t,content){
      if(t<0||t>=1)return Transform(transform:Matrix4.identity(),alignment:Alignment.center,child:content);
      final motion=_mayaDoomVideoMotion;
      if(motion!=null){
        if(motion.isEmpty)return content!;
        final q=(t-(index%5)*.012*.20).clamp(0.0,1.0).toDouble();
        final f=q*(motion.length-1), j=f.floor(), u=f-j;
        final a=motion[j], b=motion[math.min(j+1,motion.length-1)];
        double sample(int i)=>a[i]+(b[i]-a[i])*u;
        final dx=sample(0),dy=sample(1),power=sample(2);
        final side=index.isEven?1.0:-1.0;
        final k=math.min(72.0,MediaQuery.sizeOf(context).width*.105)*(.52+(index%5)*.10);
        final vertical=(index.isEven?-1.0:1.0)*(8+(index%5)*4);
        final angle=side*(2.3+(index%4)*1.1);
        final fade=math.min(1.0,math.min(t/.05,(1-t)/.08));
        return Transform(alignment:Alignment.center,
          transform:Matrix4.identity()
            ..translate((dx*k*.65+side*k*power*.65)*fade,(dy*18+vertical*power*.7)*fade)
            ..rotateZ((dx*3+angle*power*.75)*fade*math.pi/180),
          child:content);
      }
      if(t>=.94)return content!;
      final q=t-(index%5)*.012;
      final pressure=.55*_mayaDoomBump(q,.34,.22)+1.05*_mayaDoomBump(q,.46,.12)+.78*_mayaDoomBump(q,.72,.12);
      final envelope=((q-.08)/.27).clamp(0.0,1.0).toDouble()*((.94-q)/.20).clamp(0.0,1.0).toDouble();
      final impact=.65*_mayaDoomBump(q,.43,.08)+.65*_mayaDoomBump(q,.73,.09);
      final side=index.isEven?1.0:-1.0;
      final jitter=math.sin(q*155+index*1.9)*impact;
      final dx=side*(15+(index%5)*4)*(envelope*.36+pressure*.72)+jitter*4;
      final dy=(index.isEven?-1.0:1.0)*(5+(index%4)*2)*(envelope*.38+pressure*.75)+jitter*2;
      return Transform(
        alignment:Alignment.center,
        transform:Matrix4.identity()..translate(dx,dy)..rotateZ(side*(.026+(index%4)*.012)*(pressure*.7+envelope*.25)+jitter*.012),
        child:content,
      );
    },
  );
}

// Preserve Row parent-data constraints while moving each visible control independently.
List<Widget> _mayaDoomSplitRow(List<Widget> children,int base)=>children.asMap().entries.map<Widget>((entry){
  final w=entry.value,i=base+entry.key;
  if(w is Spacer||w is SizedBox)return w;
  if(w is Expanded)return Expanded(key:w.key,flex:w.flex,child:_MayaDoomPageMotion(index:i,child:w.child));
  if(w is Flexible)return Flexible(key:w.key,flex:w.flex,fit:w.fit,child:_MayaDoomPageMotion(index:i,child:w.child));
  return _MayaDoomPageMotion(index:i,child:w);
}).toList();
