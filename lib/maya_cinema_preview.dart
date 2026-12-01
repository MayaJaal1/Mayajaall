part of 'main.dart';

class MayaSnakePlayButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final String label;
  final bool loading;
  const MayaSnakePlayButton({super.key,required this.onPressed,this.label='Play video',this.loading=false});
  @override State<MayaSnakePlayButton> createState()=>_MayaSnakePlayButtonState();
}
class _MayaSnakePlayButtonState extends State<MayaSnakePlayButton> with SingleTickerProviderStateMixin {
  late final AnimationController _light=AnimationController(vsync:this,duration:const Duration(seconds:3))..repeat();
  @override void dispose(){_light.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>Semantics(button:true,label:widget.label,child:Material(color:Colors.black,
    borderRadius:BorderRadius.circular(10),child:InkWell(onTap:widget.loading?null:widget.onPressed,borderRadius:BorderRadius.circular(10),
      child:SizedBox(height:58,width:double.infinity,child:AnimatedBuilder(animation:_light,builder:(_,child)=>CustomPaint(
        painter:SnakeBorderPainter(progress:MediaQuery.disableAnimationsOf(context)?0:_light.value,color:AppThemes.kRed),child:child),
        child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          if(widget.loading)const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2,color:AppThemes.kRed))
          else const Icon(Icons.play_arrow_rounded,color:Colors.white,size:26),
          const SizedBox(width:9),Text(widget.label,style:const TextStyle(color:Colors.white,fontSize:15,fontWeight:FontWeight.w800,letterSpacing:.8)),
        ])),
      )),
    ));
}

/// A poster always remains underneath. A real resolved stream is previewed
/// silently for five seconds; ownership transfers intact to the full player.
class MayaCinemaLoopPreview extends StatefulWidget {
  final Uri source;
  final String title,poster,audioLanguage;
  final bool autoStart;
  final BoxFit fit;
  const MayaCinemaLoopPreview({super.key,required this.source,required this.title,this.poster='',this.audioLanguage='',this.autoStart=false,this.fit=BoxFit.cover});
  @override State<MayaCinemaLoopPreview> createState()=>_MayaCinemaLoopPreviewState();
}
class _MayaCinemaLoopPreviewState extends State<MayaCinemaLoopPreview> with WidgetsBindingObserver {
  static _MayaCinemaLoopPreviewState? _active;
  MayaCinemaSession? _session;
  BetterPlayerController? _controller;
  Timer? _timer;
  bool _engaged=false,_visible=false,_foreground=true,_ready=false,_starting=false,_failed=false,_rewinding=false;
  int _generation=0;
  static void stopActive(){_active?._engaged=false;_active?._stop();}
  @override void initState(){
    super.initState();_engaged=widget.autoStart;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_check());
    _timer=Timer.periodic(const Duration(milliseconds:400),(_)=>_check());
  }
  @override void didUpdateWidget(covariant MayaCinemaLoopPreview old){
    super.didUpdateWidget(old);
    if(old.source!=widget.source){_stop(disposeSession:true);_failed=false;_engaged=widget.autoStart;}
  }
  bool get _owns=>_controller!=null&&identical(_session?.previewController,_controller);
  void _check(){
    if(!mounted)return;
    final box=context.findRenderObject();var visible=false;
    if(_foreground&&TickerMode.of(context)&&(ModalRoute.of(context)?.isCurrent??true)&&box is RenderBox&&box.attached&&box.hasSize){
      var clip=Offset.zero&MediaQuery.sizeOf(context);
      context.visitAncestorElements((element){final render=element.renderObject;if(render is RenderAbstractViewport&&render is RenderBox){final viewport=render as RenderBox;if(viewport.hasSize)clip=clip.intersect(viewport.localToGlobal(Offset.zero)&viewport.size);}return true;});
      final rect=box.localToGlobal(Offset.zero)&box.size,overlap=rect.intersect(clip);
      visible=overlap.width>0&&overlap.height>0&&overlap.width*overlap.height>=rect.width*rect.height*.5;
    }
    _visible=visible;
    if(!visible){if(_starting||_controller!=null)_stop();return;}
    if(_controller!=null&&!_owns){_stop();return;}
    if(_engaged&&!_failed&&!_starting&&_controller==null)unawaited(_start());
  }
  Future<void> _start() async {
    _starting=true;final generation=++_generation;
    if(_active!=this){_active?._engaged=false;_active?._stop();}_active=this;
    for(final other in _VideoLoopThumbnailState._active.toList()){other._stop();if(other.mounted)other.setState((){});}
    try{
      final session=MayaCinemaSession.prepare(widget.source,audioLanguage:widget.audioLanguage);_session=session;
      await session.media;
      if(!mounted||generation!=_generation||!_visible)return;
      final controller=session.previewController;
      if(controller==null)return;
      _controller=controller;
      final size=controller.videoPlayerController?.value.size;
      if(size!=null&&size.width>0&&size.height>0)controller.setOverriddenAspectRatio(size.width/size.height);
      await controller.setVolume(0);if(!_owns)return;await controller.seekTo(Duration.zero);if(!_owns)return;
      controller.videoPlayerController?.addListener(_onFrame);
      if(_owns&&_visible)await controller.play();
      if(mounted&&generation==_generation)_onFrame();
    }catch(_){if(mounted&&generation==_generation)setState(()=>_failed=true);}
    finally{if(generation==_generation)_starting=false;}
  }
  void _onFrame(){
    if(!_owns||_rewinding||!_visible)return;
    final position=_controller?.videoPlayerController?.value.position??Duration.zero;
    if(!_ready&&position>=const Duration(milliseconds:250)&&mounted)setState(()=>_ready=true);
    if(position>=const Duration(seconds:5)){
      _rewinding=true;final controller=_controller!;
      unawaited(controller.seekTo(Duration.zero).then((_) async{if(_owns&&_visible)await controller.play();}).catchError((Object _){}).whenComplete(()=>_rewinding=false));
    }
  }
  void _stop({bool disposeSession=false,bool notify=true}){
    _generation++;_starting=false;_rewinding=false;
    final controller=_controller;
    controller?.videoPlayerController?.removeListener(_onFrame);
    if(_owns)unawaited(controller!.pause());
    _controller=null;
    if(disposeSession&&_session?.isClaimed!=true)_session?.dispose();
    _session=null;if(_active==this)_active=null;
    if(_ready){_ready=false;if(mounted&&notify)setState((){});}
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){_foreground=state==AppLifecycleState.resumed;_check();}
  @override void dispose(){_timer?.cancel();WidgetsBinding.instance.removeObserver(this);_stop(disposeSession:true,notify:false);super.dispose();}
  @override Widget build(BuildContext context)=>Listener(onPointerDown:(_){_engaged=true;_failed=false;_check();},child:Stack(fit:StackFit.expand,children:[
    _MayaPoster(thumb:widget.poster,title:widget.title,isSmall:false,sourceUrl:widget.source.toString(),fit:widget.fit),
    if(_ready&&_controller!=null)BetterPlayer(controller:_controller!),
  ]));
}
