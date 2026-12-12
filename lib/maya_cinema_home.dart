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
  static bool _played=false;
  bool _loading=false;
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
    if(state!=AppLifecycleState.resumed)_remove();else _schedule();
  }
  void _schedule(){
    WidgetsBinding.instance.addPostFrameCallback((_){if(mounted)unawaited(_show());});
  }
  Future<void> _show() async {
    if(!_eligible||_loading)return;
    _loading=true;
    var failed=false;
    try {
      await precacheImage(_art,context,onError:(Object _,StackTrace? __){failed=true;})
        .timeout(const Duration(seconds:5));
      if(failed||!_eligible)return;
      final overlay=Overlay.maybeOf(context,rootOverlay:true);
      if(overlay==null)return;
      _played=true;
      _entry=OverlayEntry(builder:(_)=>Positioned.fill(child:_MayaRiftStage(image:_art,onDone:_remove)));
      overlay.insert(_entry!);
    }catch(_){}finally{_loading=false;}
  }
  void _remove(){
    final entry=_entry;_entry=null;
    if(entry!=null){entry.remove();entry.dispose();}
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_remove();super.dispose();}
  @override Widget build(BuildContext context)=>const SizedBox.shrink();
}

class _MayaRiftStage extends StatefulWidget {
  const _MayaRiftStage({required this.image,required this.onDone});
  final ImageProvider image;
  final VoidCallback onDone;
  @override State<_MayaRiftStage> createState()=>_MayaRiftStageState();
}
class _MayaRiftStageState extends State<_MayaRiftStage> with SingleTickerProviderStateMixin {
  late final AnimationController _time=AnimationController(vsync:this,duration:const Duration(milliseconds:7600));
  void _drivePage(){_mayaDoomPageTime.value=_time.value;}
  @override void initState(){
    super.initState();
    _time.addListener(_drivePage);
    _time.forward().then((_){if(mounted)widget.onDone();});
  }
  @override void dispose(){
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
        final width=math.min(size.width*1.03,size.height*.68);
        final height=width*1050/697;
        final rect=Rect.fromCenter(center:Offset(size.width*.55,size.height*.43),width:width,height:height);
        return Stack(fit:StackFit.expand,children:[
          CustomPaint(painter:_MayaRiftEdges(rect,amount,t,false)),
          ClipPath(clipper:_MayaRiftClip(rect,amount),child:Stack(fit:StackFit.expand,children:[
            const ColoredBox(color:Color(0xff031006)),
            Positioned.fromRect(rect:rect,child:Transform.scale(
              scale:.91+.10*Curves.easeOut.transform(((t-.05)/.3).clamp(0.0,1.0).toDouble())+push*.32,
              alignment:Alignment.center,child:Image(image:widget.image,fit:BoxFit.fill,filterQuality:FilterQuality.high,errorBuilder:(_,__,___)=>const SizedBox.shrink()))),
          ])),
          CustomPaint(painter:_MayaRiftEdges(rect,amount,t,true)),
        ]);
      });
    }),
  )));
}


const _mayaRiftRows=<List<double>>[
 [0,.46,.47],[.033,.445,.524],[.067,.42,.598],[.1,.4,.659],[.133,.38,.713],[.167,.36,.763],[.2,.341,.803],[.233,.326,.842],[.267,.311,.871],[.3,.298,.897],[.333,.286,.923],[.367,.274,.948],[.4,.261,.967],[.433,.248,.986],[.467,.241,.984],[.5,.234,.947],[.533,.228,.905],[.567,.22,.872],[.6,.211,.841],[.633,.202,.808],[.667,.188,.775],[.7,.171,.743],[.733,.155,.713],[.767,.141,.664],[.8,.126,.604],[.833,.113,.56],[.867,.102,.524],[.9,.075,.471],[.933,.04,.275],[.967,.024,.155],[1,.01,.07],
];
List<Offset> _mayaRiftSide(Rect rect,double a,bool right,{bool outer=false}){
  return List.generate(_mayaRiftRows.length,(i){
    final row=_mayaRiftRows[i],middle=(row[1]+row[2])/2;
    final side=right?1.0:-1.0;
    final jag=math.sin(i*2.71)*.008;
    final x=rect.left+rect.width*(middle+(row[right?2:1]-middle)*a-side*jag*a);
    final y=rect.top+row[0]*rect.height;
    return Offset(x+(outer?side*(5+8*math.sin(math.pi*row[0]))*a:0),
      y+(outer?math.sin(i*1.8)*3*a:0));
  });
}
Path _mayaRiftShape(Rect rect,double a)=>Path()..addPolygon([
  ..._mayaRiftSide(rect,a,false),..._mayaRiftSide(rect,a,true).reversed
],true);
class _MayaRiftClip extends CustomClipper<Path>{
  _MayaRiftClip(this.rect,this.amount);
  final Rect rect;final double amount;
  @override Path getClip(Size size)=>_mayaRiftShape(rect,amount);
  @override bool shouldReclip(covariant _MayaRiftClip oldClipper)=>oldClipper.amount!=amount||oldClipper.rect!=rect;
}
class _MayaRiftEdges extends CustomPainter{
  _MayaRiftEdges(this.rect,this.amount,this.t,this.front);
  final Rect rect;final double amount,t;final bool front;
  @override void paint(Canvas canvas,Size size){
    if(amount<.01)return;
    final p=_mayaRiftShape(rect,amount);
    if(!front){
      canvas.drawPath(p.shift(const Offset(0,5)),Paint()..color=Colors.black.withOpacity(.88)..maskFilter=const MaskFilter.blur(BlurStyle.normal,14));
      canvas.drawPath(p,Paint()..style=PaintingStyle.stroke..strokeWidth=20..color=const Color(0xff64ff2f).withOpacity(.34*amount)..maskFilter=const MaskFilter.blur(BlurStyle.normal,14));
      for(final right in [false,true]){
        final fold=Path()..addPolygon([..._mayaRiftSide(rect,amount,right),..._mayaRiftSide(rect,amount,right,outer:true).reversed],true);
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
    final left=_mayaRiftSide(rect,amount,false),right=_mayaRiftSide(rect,amount,true);
    for(var i=0;i<30;i++){
      final progress=(t*1.25+i*.137)%1.0,side=i.isEven?1.0:-1.0;
      final edge=(i.isEven?right:left)[(i*7)%left.length];
      final v=edge+Offset(side*progress*rect.width*.18,-progress*40);
      final alpha=(1-progress)*amount*.65;
      canvas.drawLine(v,v+Offset(side*(2+progress*7),-3-progress*4),Paint()..color=const Color(0xff8bff5b).withOpacity(alpha)..strokeWidth=(i%4==0?1.8:.8)..strokeCap=StrokeCap.round);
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
  @override bool shouldRepaint(covariant _MayaRiftEdges old)=>old.amount!=amount||old.t!=t||old.rect!=rect||old.front!=front;
}


// Motion is paint-only: live Home content keeps its state, keys and data.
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
      if(t<0||t>=.94)return Transform(transform:Matrix4.identity(),alignment:Alignment.center,child:content);
      final impact=_mayaDoomBump(t,.105,.052)*.65+
        _mayaDoomBump(t,.425,.085)+_mayaDoomBump(t,.72,.065)*.65;
      final pressure=_mayaDoomPush(t);
      final side=index.isEven?1.0:-1.0;
      final jitter=math.sin(t*190+index*.65)*impact;
      final dx=side*pressure*30+jitter*9;
      final dy=math.cos(t*166+index*.41)*impact*5;
      return Transform(
        alignment:Alignment.center,
        transform:Matrix4.identity()..translate(dx,dy)..rotateZ(side*pressure*.045+jitter*.015),
        child:content,
      );
    },
  );
}
