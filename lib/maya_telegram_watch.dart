// Telegram watch route: no server-side login, no public media proxy,
// and no playback of unreviewed private drafts.
import 'dart:async';
import 'package:better_player/better_player.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_media_tracks.dart';
import 'maya_ads.dart';
import 'maya_telegram_cinema_auth.dart';
import 'maya_telegram_session.dart';
import 'maya_telegram_playback.dart';

const mayaTelegramNativeEnabled=bool.fromEnvironment('MAYA_TELEGRAM_NATIVE_ENABLED');

class MayaTelegramWatchScreen extends StatefulWidget {
  final String uid,id,title,details;
  final Widget? thumbnail;
  final Future<void> Function(String)? onPlaybackStarted;
  const MayaTelegramWatchScreen({super.key,required this.uid,required this.id,
    required this.title,required this.details,this.thumbnail,this.onPlaybackStarted});
  @override
  State<MayaTelegramWatchScreen> createState()=>_MayaTelegramWatchScreenState();
}

class _MayaTelegramWatchScreenState extends State<MayaTelegramWatchScreen> with WidgetsBindingObserver {
  final _field=TextEditingController();
  MayaTelegramSession? _session;
  MayaTelegramLocalStream? _stream;
  BetterPlayerController? _player;
  MayaTelegramPlaybackDescriptor? _descriptor;
  StreamSubscription<Map<String,dynamic>>? _updates;
  StreamSubscription<User?>? _account;
  Timer? _timer,_saveTimer,_adTicker;
  final _adSchedule=MayaVideoAdSchedule();
  final _watchClock=Stopwatch()..start();
  int _lastWatchTick=0;
  int? _lastWatchPosition;
  bool _adRunning=false;
  int _watchMs=0;
  Future<String?>? _firstAd;
  bool _firstAdRequested=false;
  bool _recorded=false,_playRequested=false;
  bool _busy=false,_stopped=false,_foreground=true,_ready=false;
  Future<void>? _cleanupFuture;
  int _seconds=10;
  String _status='Checking approved video…',_error='';
  bool get _valid=>mounted&&!_stopped&&FirebaseAuth.instance.currentUser?.uid==widget.uid;
  TelegramCinemaStep get _step=>_session?.auth.step??TelegramCinemaStep.unavailable;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _account=FirebaseAuth.instance.authStateChanges().listen((user){
      if(user?.uid!=widget.uid&&!_stopped){
        _stopped=true;
        unawaited(_cleanup());
        if(mounted)Navigator.of(context).maybePop();
      }
    });
    _timer=Timer.periodic(const Duration(seconds:1),(_){
      if(!_valid||!_foreground||_descriptor==null||_seconds<=0)return;
      setState(()=>_seconds--);
      // The countdown unlocks the visible Play button; it never starts content.
    });
    _adTicker=Timer.periodic(const Duration(milliseconds:350),(_)=>_watchAdTick());
    unawaited(_loadApproval());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground=state==AppLifecycleState.resumed;
    if(_foreground&&_seconds==0&&_ready&&_playRequested&&_adRunning==false)unawaited(_startPlaying());
    if(!_foreground) {
      unawaited(_savePosition());
      if(_player!=null)unawaited(_player!.pause());
    }
  }

  Future<void> _loadApproval() async {
    if(!_valid||_busy)return;
    setState((){_busy=true;_error='';});
    try {
      final descriptor=await MayaTelegramPlaybackDescriptor.fetch(widget.id,widget.uid);
      if(!_valid)return;
      setState((){_descriptor=descriptor;_status='Connect Telegram to watch this approved video';});
    } catch (_) {
      if(_valid)setState(()=>_error='This video is not currently approved for playback.');
    } finally {if(_valid)setState(()=>_busy=false);}
  }

  Future<void> _connect() async {
    if(!_valid||_busy||_descriptor==null||_session!=null)return;
    setState((){_busy=true;_error='';_status='Connecting to Telegram on this device…';});
    try {
      final session=await MayaTelegramSession.openForAccount(widget.uid);
      if(!_valid){await session.close();return;}
      _session=session;
      _updates=session.client.updates.listen((update){
        if(!_valid||update['@type']!='updateAuthorizationState')return;
        _field.clear();
        setState(()=>_status='Telegram connection');
        if(_step==TelegramCinemaStep.ready&&!_busy&&!_ready)unawaited(_prepare());
      });
      if(_valid)setState(()=>_status=_step==TelegramCinemaStep.ready?'Telegram connected':'Sign in to Telegram');
    } catch (_) {
      if(_valid)setState(()=>_error='Telegram could not connect securely. Check the app build and connection.');
    } finally {
      if(_valid) {
        setState(()=>_busy=false);
        if(_step==TelegramCinemaStep.ready&&!_ready)unawaited(_prepare());
      }
    }
  }

  Future<void> _submit() async {
    if(!_valid||_busy||_session==null)return;
    final value=_field.text;
    final auth=_session!.auth;
    final step=_step;
    if(value.trim().isEmpty)return;
    _field.clear();
    setState((){_busy=true;_error='';});
    try {
      switch(step) {
        case TelegramCinemaStep.phone: await auth.phone(value.trim());break;
        case TelegramCinemaStep.code: await auth.code(value);break;
        case TelegramCinemaStep.password: await auth.password(value);break;
        case TelegramCinemaStep.email: await auth.email(value);break;
        case TelegramCinemaStep.emailCode: await auth.emailCode(value);break;
        default: break;
      }
      if(_valid) {
        final state=await _session!.client.request({'@type':'getAuthorizationState'});
        auth.onAuthorizationState(state);
      }
    } catch (_) {
      if(_valid)setState(()=>_error='Telegram sign-in was unsuccessful. Check your details and try again.');
    } finally {
      if(_valid){
        setState(()=>_busy=false);
        if(_step==TelegramCinemaStep.ready&&!_ready)unawaited(_prepare());
      }
    }
  }

  Future<void> _join() async {
    if(!_valid||_busy||_step!=TelegramCinemaStep.ready||_session==null)return;
    final agreed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Join the video channel?'),
      content:const Text('You are asking Telegram to join the channel using your Telegram account. This changes your Telegram memberships. Only continue if you agree.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Agree and check membership')),
      ]));
    if(agreed!=true||!_valid)return;
    setState((){_busy=true;_error='';});
    final auth=_session!.auth;
    try {
      final descriptor=await MayaTelegramPlaybackDescriptor.fetch(widget.id,widget.uid,joinConsent:true);
      auth.setJoinConsent(true);
      await auth.ensureMembership(expectedSupergroupId:descriptor.groupId,expectedChatId:descriptor.chatId,invite:descriptor.invite);
    } catch (_) {
      if(_valid)setState(()=>_error='Membership could not be verified. Join the correct channel through the channel owner’s official invitation and retry.');
      return;
    } finally {
      auth.setJoinConsent(false);
      if(_valid)setState(()=>_busy=false);
    }
    if(_valid)await _prepare();
  }

  Future<void> _prepare() async {
    if(!_valid||_busy||_ready||_session==null||_step!=TelegramCinemaStep.ready)return;
    setState((){_busy=true;_error='';_status='Verifying channel membership and exact video…';});
    MayaTelegramLocalStream? stream;
    BetterPlayerController? player;
    try {
      final descriptor=await MayaTelegramPlaybackDescriptor.fetch(widget.id,widget.uid);
      if(!_valid)return;
      stream=await MayaTelegramLocalStream.open(_session!,descriptor,widget.uid);
      if(!_valid){await stream.close();return;}
      _stream=stream;
      _descriptor=descriptor;
      setState(()=>_status='Buffering video on your device…');
      player=BetterPlayerController(const BetterPlayerConfiguration(
        autoPlay:false,autoDispose:false,handleLifecycle:true,
        fit:BoxFit.contain,allowedScreenSleep:false,
        controlsConfiguration:BetterPlayerControlsConfiguration(showControls:true),
      ));
      _player=player;
      final initialized=Completer<void>();
      player.addEventsListener((event){
        if(event.betterPlayerEventType==BetterPlayerEventType.initialized&&!initialized.isCompleted)initialized.complete();
        if(event.betterPlayerEventType==BetterPlayerEventType.exception){
          if(!initialized.isCompleted)initialized.completeError(StateError('Native decoder unavailable'));
          if(_valid)setState(()=>_error='The video could not be buffered or decoded.');
        }
      });
      unawaited(initialized.future.catchError((Object _){}));
      await player.setupDataSource(BetterPlayerDataSource(BetterPlayerDataSourceType.network,stream.url.toString()))
        .timeout(const Duration(seconds:50));
      await initialized.future.timeout(const Duration(seconds:50));
      if(!_valid)return;
      final prefs=await SharedPreferences.getInstance();
      final ms=prefs.getInt(_positionKey)??0;
      final duration=player.videoPlayerController?.value.duration;
      if(ms>3000&&duration!=null&&ms<duration.inMilliseconds-3000) {
        await player.seekTo(Duration(milliseconds:ms));
      }
      if(!_valid)return;
      setState((){_ready=true;_status='Ready to watch';});
      _saveTimer=Timer.periodic(const Duration(seconds:10),(_)=>unawaited(_savePosition()));
      // Playback remains a deliberate user action.
    } catch (_) {
      if(identical(_player,player)&&player!=null){_player=null;player.dispose(forceDispose:true);}
      if(identical(_stream,stream))_stream=null;
      try{await stream?.close();}catch(_){}
      if(_valid)setState(()=>_error='This video is unavailable, membership is missing, or Telegram did not permit playback.');
    } finally {
      if(_valid)setState(()=>_busy=false);
    }
  }

  String get _positionKey=>'maya_telegram_resume_'+widget.uid+'_'+widget.id+'_'+(_descriptor?.revision??'');
  Future<void> _savePosition() async {
    try {
      final value=_player?.videoPlayerController?.value;
      final duration=value?.duration;
      if(value==null||duration==null||_descriptor==null)return;
      final position=value.position;
      final prefs=await SharedPreferences.getInstance();
      await prefs.setInt(_positionKey,position>=duration-const Duration(seconds:3)?0:position.inMilliseconds);
    } catch (_) {}
  }

  Future<void> _startPlaying() async {
    if(!_valid||!_ready||_seconds!=0||!_foreground)return;
    if(!_playRequested)setState(()=>_playRequested=true);
    try{await _player?.play();}catch(_){if(_valid)setState(()=>_error='Playback could not start.');}
  }

  void _watchAdTick() {
    final tick=_watchClock.elapsedMilliseconds,elapsed=tick-_lastWatchTick;
    _lastWatchTick=tick;
    final value=_player?.videoPlayerController?.value;
    final position=value?.position.inMilliseconds,previous=_lastWatchPosition;
    _lastWatchPosition=position;
    if(!_valid||!_foreground||_adRunning||!_ready||_seconds>0||value?.isPlaying!=true||
        value?.isBuffering==true||position==null||previous==null||
        !(ModalRoute.of(context)?.isCurrent??false)||elapsed<=0||elapsed>1200||
        position-previous<=0||position-previous>elapsed*3+350)return;
    _watchMs+=elapsed;
    if(!_recorded&&_watchMs>=1000){_recorded=true;final record=widget.onPlaybackStarted;if(record!=null)unawaited(record(_descriptor?.title??widget.title).catchError((Object _){}));}
    if(_watchMs>=2000&&_watchMs<10000&&!_firstAdRequested&&MayaAds.canShow){
      _firstAdRequested=true;_firstAd=MayaAds.preloadFirstVideo(context);
    }
    final due=_adSchedule.add(elapsed);
    if(due!=null&&MayaAds.canShow)unawaited(_showWatchAd(due));
  }

  Future<void> _showWatchAd(int due) async {
    if(_adRunning||!_valid)return;
    _adRunning=true;
    final player=_player;
    var paused=false;
    try{
      await MayaAds.videoTransition(context,placement:'channel playback '+due.toString()+'s',
        prepared:due==10?_firstAd:null,
        mayDisplay:()=>_valid&&_foreground&&identical(player,_player)&&player?.videoPlayerController?.value.isPlaying==true,
        beforeDisplay:() async{
          if(player!=null&&identical(player,_player)){await player.pause();paused=true;}
        });
    }finally{
      _adRunning=false;
      if(paused&&_valid&&_foreground&&identical(player,_player)){
        try{await player?.play();}catch(_){}
      }
    }
  }

  Future<void> _audio() async {
    if(!_valid||_player==null)return;
    final texture=_player!.videoPlayerController?.textureId;
    final tracks=await MayaNativeMediaTracks.audio(texture);
    if(!_valid)return;
    if(tracks.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('No selectable audio tracks available.')));return;}
    final selected=await showModalBottomSheet<MayaNativeAudioTrack>(context:context,builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,children:[
      for(final track in tracks)ListTile(title:Text(track.label.isEmpty?track.language:track.label),
        trailing:track.selected?const Icon(Icons.check):null,onTap:()=>Navigator.pop(ctx,track)),
    ])));
    if(selected!=null&&_valid) {
      try{await MayaNativeMediaTracks.select(texture,selected);}catch(_){}
    }
  }

  Future<void> _cleanup()=>_cleanupFuture??=_releaseResources();

  Future<void> _releaseResources() async {
    _timer?.cancel();_saveTimer?.cancel();_adTicker?.cancel();
    try{await _savePosition();}catch(_){}
    final player=_player;_player=null;
    player?.dispose(forceDispose:true);
    final stream=_stream;_stream=null;
    try{await stream?.close();}catch(_){}
    await _updates?.cancel();
    final session=_session;_session=null;
    try{await session?.close();}catch(_){}
  }

  @override
  void dispose() {
    _stopped=true;
    WidgetsBinding.instance.removeObserver(this);
    _field.clear();
    _field.dispose();
    unawaited(_account?.cancel());
    unawaited(_cleanup());
    super.dispose();
  }

  String get _fieldLabel=>switch(_step){
    TelegramCinemaStep.phone=>'Telegram phone number (+country code)',
    TelegramCinemaStep.code=>'Telegram login code',
    TelegramCinemaStep.password=>'Telegram two-step password',
    TelegramCinemaStep.email=>'Telegram verification email',
    TelegramCinemaStep.emailCode=>'Telegram email code',
    _=>'Telegram authentication',
  };

  @override
  Widget build(BuildContext context) {
    final step=_step;
    final connected=_session!=null;
    final entering=connected&&const {TelegramCinemaStep.phone,TelegramCinemaStep.code,
      TelegramCinemaStep.password,TelegramCinemaStep.email,TelegramCinemaStep.emailCode}.contains(step);
    final showPlayer=_ready&&_seconds==0&&_player!=null&&_playRequested;
    return Scaffold(
      appBar:AppBar(title:const Text('MayaJaal Premiere'),actions:[
        if(showPlayer)IconButton(icon:const Icon(Icons.audiotrack),tooltip:'Audio language',onPressed:_audio),
      ]),
      body:SafeArea(child:ListView(padding:const EdgeInsets.all(18),children:[
        AspectRatio(aspectRatio:16/9,child:ClipRRect(borderRadius:BorderRadius.circular(15),child:Stack(fit:StackFit.expand,children:[
          const ColoredBox(color:Color(0xff101614)),
          if(showPlayer)BetterPlayer(controller:_player!)
          else ...[
            if(widget.thumbnail!=null)Center(child:widget.thumbnail)
            else const Center(child:Icon(Icons.movie_outlined,size:70)),
            const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.black26,Colors.black54]))),
            if(_descriptor!=null&&_seconds>0)Center(child:SizedBox(width:90,height:90,child:Stack(fit:StackFit.expand,children:[
              CircularProgressIndicator(value:(10-_seconds)/10,color:Colors.redAccent,backgroundColor:Colors.white24,strokeWidth:3),
              Center(child:Text('$_seconds',style:const TextStyle(color:Colors.white,fontSize:32,fontWeight:FontWeight.w800))),
            ]))),
            if(_ready&&_seconds==0)Center(child:SizedBox(width:210,child:_PremierePlayButton(onPressed:_startPlaying))),
          ],
        ]))),
        const MayaAdSlot(key:ValueKey('premiere_watch_banner')),
        const SizedBox(height:16),
        Text(_descriptor?.title??widget.title,style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:6),Text(widget.details),
        if(!showPlayer)...[
          const SizedBox(height:20),
          if(_seconds>0)Text('Preview · '+_seconds.toString()+' seconds',style:Theme.of(context).textTheme.titleMedium),
          if(_seconds>0)LinearProgressIndicator(value:(10-_seconds)/10),
          const SizedBox(height:12),Text(_status),
          if(_busy)const LinearProgressIndicator(),
          if(_descriptor==null&&!_busy)FilledButton(onPressed:_loadApproval,child:const Text('Retry approval')),
          if(_descriptor!=null&&!connected&&!_busy)...[
            const SizedBox(height:12),
            const Text('Use your Telegram account. Your phone number, login code and password are sent only by the on-device Telegram client, not to MayaJaal servers.'),
            const SizedBox(height:12),
            FilledButton(onPressed:_connect,child:const Text('Connect Telegram & Watch')),
          ],
          if(entering)...[
            const SizedBox(height:12),
            TextField(controller:_field,enabled:!_busy,autocorrect:false,enableSuggestions:false,
              obscureText:step==TelegramCinemaStep.password||step==TelegramCinemaStep.code||step==TelegramCinemaStep.emailCode,
              keyboardType:step==TelegramCinemaStep.phone?TextInputType.phone:
                step==TelegramCinemaStep.email?TextInputType.emailAddress:TextInputType.text,
              decoration:InputDecoration(labelText:_fieldLabel),onSubmitted:(_)=>unawaited(_submit())),
            FilledButton(onPressed:_busy?null:_submit,child:const Text('Continue with Telegram')),
          ],
          if(connected&&step==TelegramCinemaStep.ready&&!_busy&&!_ready)...[
            FilledButton(onPressed:_prepare,child:const Text('Retry video')),
            TextButton(onPressed:_join,child:const Text('Check or join channel')),
          ],
        ],
        if(_error.isNotEmpty)Padding(padding:const EdgeInsets.only(top:12),
          child:Text(_error,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ])),
    );
  }
}


class _PremierePlayButton extends StatefulWidget {
  final VoidCallback onPressed;
  const _PremierePlayButton({required this.onPressed});
  @override State<_PremierePlayButton> createState()=>_PremierePlayButtonState();
}
class _PremierePlayButtonState extends State<_PremierePlayButton> with SingleTickerProviderStateMixin {
  late final _turn=AnimationController(vsync:this,duration:const Duration(seconds:3))..repeat();
  @override void dispose(){_turn.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AnimatedBuilder(animation:_turn,builder:(_,child)=>DecoratedBox(
    decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),gradient:SweepGradient(
      transform:GradientRotation(MediaQuery.disableAnimationsOf(context)?0:_turn.value*6.283185307),
      colors:const [Color(0xff31090c),Colors.redAccent,Colors.white,Color(0xff31090c)],
      stops:const [0,.72,.78,1])),
    child:Padding(padding:const EdgeInsets.all(2.5),child:child)),
    child:FilledButton.icon(style:FilledButton.styleFrom(backgroundColor:Colors.black,foregroundColor:Colors.white,
      minimumSize:const Size(200,54),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15))),
      onPressed:widget.onPressed,icon:const Icon(Icons.play_arrow_rounded),label:const Text('PLAY VIDEO',style:TextStyle(fontWeight:FontWeight.w800,letterSpacing:1))));
}
