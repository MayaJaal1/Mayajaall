// Development integration: TDLib authorizes and retrieves media on this device.
// Never forward Telegram phone numbers, OTPs, passwords or session keys to MayaJaal.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:handy_tdlib_next/handy_tdlib_next.dart' show TdPlugin;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:firebase_auth/firebase_auth.dart';

void _tdWorker(SendPort parent) async {
  try {
    await TdPlugin.initialize();
    final td = TdPlugin.instance;
    td.tdExecute('{"@type":"setLogVerbosityLevel","new_verbosity_level":0}');
    final id = td.tdCreateClientId();
    final inbox = ReceivePort();
    parent.send(inbox.sendPort);
    Timer.periodic(const Duration(milliseconds: 25), (_) {
      for (var i = 0; i < 32; i++) {
        final raw = td.tdReceive(0.0);
        if (raw == null || raw.isEmpty) break;
        parent.send(raw);
      }
    });
    inbox.listen((dynamic value) {
      if (value is String) td.tdSend(id, value);
    });
  } catch (_) {
    parent.send(false);
  }
}

class _TdSession {
  final _inbox = ReceivePort();
  final _commands = Completer<SendPort>();
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  final authUpdates = StreamController<String>.broadcast();
  final closed = Completer<void>();
  Isolate? _worker;
  int _serial = 0;
  bool _disposed = false;
  String auth = '';
  Future<void> start() async {
    _inbox.listen((dynamic raw) {
      if (raw is SendPort) {
        if (!_commands.isCompleted) _commands.complete(raw);
      } else if (raw == false) {
        if (!_commands.isCompleted) {
          _commands.completeError(StateError('Telegram native library unavailable'));
        }
      } else if (raw is String) {
        try {
          final result = jsonDecode(raw);
          if (result is! Map<String, dynamic>) return;
          final key = result['@extra'];
          if (key is int) _pending.remove(key)?.complete(result);
          if (result['@type'] == 'updateAuthorizationState') {
            final state = result['authorization_state'];
            if (state is Map) _auth(state['@type']?.toString() ?? '');
          }
        } catch (_) {}
      }
    });
    _worker = await Isolate.spawn(_tdWorker, _inbox.sendPort);
    await _commands.future.timeout(const Duration(seconds: 15));
    final state = await request('getAuthorizationState');
    _auth(state['@type']?.toString() ?? '');
  }

  void _auth(String value) {
    auth = value;
    if (!authUpdates.isClosed) authUpdates.add(value);
    if (value == 'authorizationStateClosed' && !closed.isCompleted) closed.complete();
  }

  Future<Map<String, dynamic>> request(String type, [
    Map<String, dynamic> fields = const {},
    Duration timeout = const Duration(seconds: 35),
  ]) async {
    if (_disposed) throw StateError('Telegram session closed');
    final out = await _commands.future.timeout(const Duration(seconds:15));
    final key = ++_serial;
    final pending = Completer<Map<String, dynamic>>();
    _pending[key] = pending;
    out.send(jsonEncode({'@type': type, ...fields, '@extra': key}));
    try {
      final result = await pending.future.timeout(timeout);
      if (result['@type'] == 'error') throw StateError('Telegram request failed');
      return result;
    } finally {
      _pending.remove(key);
    }
  }

  Future<void> close() async {
    if (_disposed) return;
    try {
      await request('close', const {}, const Duration(seconds: 5));
      await closed.future.timeout(const Duration(seconds: 15));
    } catch (_) {}
    _disposed = true;
    for (final p in _pending.values) {
      if (!p.isCompleted) p.completeError(StateError('Telegram session closed'));
    }
    _pending.clear();
    _worker?.kill(priority: Isolate.immediate);
    _inbox.close();
    await authUpdates.close();
  }
}

class _TelegramRangeStream {
  final _TdSession td;
  final int fileId, size;
  final String mime;
  final String _nonce = List.generate(24, (_) => Random.secure().nextInt(256)
      .toRadixString(16).padLeft(2, '0')).join();
  HttpServer? _server;
  int _generation = 0;
  bool _closed = false;
  _TelegramRangeStream(this.td, this.fileId, this.size, this.mime);

  Future<Uri> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((request) => unawaited(_serve(request)));
    return Uri.parse('http://127.0.0.1:'+server.port.toString()+'/'+_nonce);
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      if (_closed || request.uri.path != '/'+_nonce ||
          !const ['GET','HEAD'].contains(request.method)) {
        response.statusCode = 404;
        return;
      }
      response.headers.set('Accept-Ranges', 'bytes');
      response.headers.set('Content-Type', mime);
      response.headers.set('Cache-Control', 'no-store');
      var first = 0, last = size-1;
      final range = request.headers.value('range');
      if (range != null) {
        final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range);
        if (match == null || (match[1]!.isEmpty && match[2]!.isEmpty)) {
          response.statusCode=416;
          response.headers.set('Content-Range','bytes */'+size.toString());
          return;
        }
        if (match[1]!.isEmpty) {
          first = max(0,size-(int.tryParse(match[2]!)??0));
        } else {
          first = int.tryParse(match[1]!)??size;
          if (match[2]!.isNotEmpty) last=min(last,int.tryParse(match[2]!)??-1);
        }
        if (first>=size || first>last) {
          response.statusCode=416;
          response.headers.set('Content-Range','bytes */'+size.toString());
          return;
        }
        response.statusCode=206;
        response.headers.set('Content-Range','bytes '+first.toString()+'-'+last.toString()+'/'+size.toString());
      }
      response.contentLength=last-first+1;
      if (request.method=='HEAD') return;
      final generation=++_generation;
      var offset=first;
      while (!_closed && generation==_generation && offset<=last) {
        final count=min(1024*1024,last-offset+1);
        await td.request('downloadFile', {
          'file_id':fileId,'priority':32,'offset':offset,'limit':count,'synchronous':true,
        }, const Duration(seconds:60));
        if (_closed || generation!=_generation) return;
        final data=await td.request('readFilePart', {'file_id':fileId,'offset':offset,'count':count});
        final encoded=data['data'];
        if (encoded is! String) throw StateError('Video range unavailable');
        final bytes=base64Decode(encoded);
        if (bytes.isEmpty || bytes.length>count) throw StateError('Invalid video range');
        if (_closed || generation!=_generation) return;
        response.add(bytes);
        await response.flush();
        offset+=bytes.length;
      }
    } catch (_) {
      // Avoid logging private paths, media URLs, or session identifiers.
    } finally {
      try { await response.close(); } catch (_) {}
    }
  }

  Future<void> close() async {
    _closed=true;
    _generation++;
    await _server?.close(force:true);
    try { await td.request('cancelDownloadFile',{'file_id':fileId,'only_if_pending':false}); } catch (_) {}
    try { await td.request('deleteFile',{'file_id':fileId}); } catch (_) {}
  }
}

class MayaTelegramNativeScreen extends StatefulWidget {
  final String messageUrl, title, uid;
  const MayaTelegramNativeScreen({super.key, required this.messageUrl,
    required this.title, required this.uid});
  @override State<MayaTelegramNativeScreen> createState()=>_MayaTelegramNativeScreenState();
}

class _MayaTelegramNativeScreenState extends State<MayaTelegramNativeScreen> {
  static bool _sessionBusy=false;
  static const _apiId=int.fromEnvironment('MAYA_TELEGRAM_API_ID');
  static const _apiHash=String.fromEnvironment('MAYA_TELEGRAM_API_HASH');
  static const _storage=FlutterSecureStorage();
  final _td=_TdSession();
  final _input=TextEditingController();
  StreamSubscription<String>? _authSub;
  StreamSubscription<User?>? _userSub;
  _TelegramRangeStream? _range;
  VideoPlayerController? _player;
  String _state='',_status='Connecting to Telegram…';
  bool _busy=false,_ownsSession=false,_opening=false,_stopped=false;
  int _seconds=10;
  Timer? _clock;
  bool get _valid=>mounted&&!_stopped&&FirebaseAuth.instance.currentUser?.uid==widget.uid;
  @override void initState(){
    super.initState();
    _userSub=FirebaseAuth.instance.authStateChanges().listen((user){
      if(user?.uid!=widget.uid){
        _stopped=true;
        unawaited(_player?.pause());
        unawaited(_range?.close());
        if(mounted)setState(()=>_status='MayaJaal account changed. Close this screen.');
      }
    });
    unawaited(_start());
  }

  Future<void> _start() async {
    if (_apiId<=0 || _apiHash.isEmpty) {
      if(mounted)setState(()=>_status='Telegram application credentials are not configured in this build.');
      return;
    }
    if (_sessionBusy) {
      if(mounted)setState(()=>_status='Another Telegram session is closing. Reopen this video.');
      return;
    }
    _sessionBusy=true;
    _ownsSession=true;
    try {
      _authSub=_td.authUpdates.stream.listen((state)=>unawaited(_auth(state)));
      await _td.start();
    } catch (_) {
      if(_valid)setState(()=>_status='Telegram native connection failed. Close and retry.');
    }
  }

  Future<void> _auth(String state) async {
    if(!_valid)return;
    if(state==_state)return;
    _input.clear();
    setState(()=>_state=state);
    try {
      if(state=='authorizationStateWaitTdlibParameters'){
        final root=await getApplicationSupportDirectory();
        final safeUid=base64Url.encode(utf8.encode(widget.uid));
        final dir=Directory(root.path+'/telegram/'+safeUid);
        await dir.create(recursive:true);
        final keyName='maya_tdlib_key_'+safeUid;
        var key=await _storage.read(key:keyName);
        if(key==null){
          key=base64Encode(List.generate(32,(_)=>Random.secure().nextInt(256)));
          await _storage.write(key:keyName,value:key);
        }
        if(!_valid)return;
        await _td.request('setTdlibParameters',{
          'database_directory':dir.path+'/database',
          'files_directory':dir.path+'/files',
          'database_encryption_key':key,'api_id':_apiId,'api_hash':_apiHash,
          'use_file_database':true,'use_chat_info_database':true,'use_message_database':true,
          'use_secret_chats':false,'system_language_code':'en','device_model':'Android',
          'system_version':'','application_version':'MayaJaal',
        });
      }else if(state=='authorizationStateReady'){
        await _openVideo();
      }else{
        if(_valid)setState(()=>_status='Sign in directly to Telegram on this device.');
      }
    }catch(_){
      if(_valid)setState(()=>_status='Telegram authorization failed. Close and retry.');
    }
  }

  Future<void> _submit() async {
    if(!_valid||_busy)return;
    final value=_input.text.trim();
    if(value.isEmpty)return;
    final String type;
    final Map<String,dynamic> fields;
    switch(_state){
      case 'authorizationStateWaitPhoneNumber':
        type='setAuthenticationPhoneNumber'; fields={'phone_number':value,'settings':null};break;
      case 'authorizationStateWaitCode':
        type='checkAuthenticationCode'; fields={'code':value};break;
      case 'authorizationStateWaitPassword':
        type='checkAuthenticationPassword'; fields={'password':_input.text};break;
      case 'authorizationStateWaitEmailAddress':
        type='setAuthenticationEmailAddress'; fields={'email_address':value};break;
      case 'authorizationStateWaitEmailCode':
        type='checkAuthenticationEmailCode'; fields={'code':{'@type':'emailAddressAuthenticationCode','code':value}};break;
      default:return;
    }
    _input.clear();
    setState(()=>_busy=true);
    try{await _td.request(type,fields);}
    catch(_){if(_valid)setState(()=>_status='Telegram did not accept the input. Try again.');}
    finally{if(_valid)setState(()=>_busy=false);}
  }

  Future<void> _openVideo() async {
    if(_opening||!_valid)return;
    _opening=true;
    try{
      setState(()=>_status='Checking your channel access…');
      final info=await _td.request('getMessageLinkInfo',{'url':widget.messageUrl});
      if(!_valid)return;
      final message=info['message'];
      if(message is! Map)throw StateError('Message unavailable');
      // Do not export protected or paid media through a custom HTTP bridge.
      if(message['can_be_saved']!=true)throw StateError('Protected media');
      final content=message['content'];
      if(content is! Map)throw StateError('Not a video');
      final media=content['@type']=='messageVideo'?content['video']:
          content['@type']=='messageDocument'?content['document']:null;
      if(media is! Map||media['mime_type'] is! String||
          !(media['mime_type'] as String).startsWith('video/'))throw StateError('Unsupported media');
      final file=media[content['@type']=='messageVideo'?'video':'document'];
      if(file is! Map||file['id'] is! int||file['size'] is! int||(file['size'] as int)<=0)throw StateError('No media file');
      final range=_TelegramRangeStream(_td,file['id'] as int,file['size'] as int,media['mime_type'] as String);
      _range=range;
      final url=await range.start();
      if(!_valid)return;
      setState(()=>_status='Preparing Telegram video…');
      final controller=VideoPlayerController.networkUrl(url);
      _player=controller;
      final preview=Future<void>.delayed(const Duration(seconds:10));
      _clock=Timer.periodic(const Duration(seconds:1),(_){
        if(_valid&&_seconds>0)setState(()=>_seconds--);
      });
      await controller.initialize().timeout(const Duration(seconds:90));
      await preview;
      if(!_valid)return;
      _clock?.cancel();
      controller.addListener(_redraw);
      setState(()=>_status='');
      await controller.play();
    }catch(_){
      _clock?.cancel();
      if(_valid)setState(()=>_status='Video unavailable. Check Telegram channel membership, content permissions and device codec support.');
    }
  }
  void _redraw(){if(_valid)setState((){});}
  @override void dispose(){
    _stopped=true;
    _clock?.cancel();_input.dispose();
    unawaited(_userSub?.cancel());unawaited(_authSub?.cancel());
    final player=_player;player?.removeListener(_redraw);
    unawaited(()async{
      try{await player?.dispose();await _range?.close();}
      finally{if(_ownsSession){await _td.close();_sessionBusy=false;}}
    }());
    super.dispose();
  }
  @override Widget build(BuildContext context){
    final player=_player;
    final ready=_valid&&_status.isEmpty&&player!=null&&player.value.isInitialized;
    final phone=_state=='authorizationStateWaitPhoneNumber';
    final password=_state=='authorizationStateWaitPassword';
    final email=_state=='authorizationStateWaitEmailAddress';
    final input=phone||password||email||const ['authorizationStateWaitCode','authorizationStateWaitEmailCode'].contains(_state);
    return Scaffold(
      appBar:AppBar(title:Text(widget.title)),
      body:SafeArea(child:ready?Column(children:[
        Expanded(child:Center(child:AspectRatio(aspectRatio:player.value.aspectRatio,child:VideoPlayer(player)))),
        VideoProgressIndicator(player,allowScrubbing:true,padding:const EdgeInsets.all(12)),
        IconButton(icon:Icon(player.value.isPlaying?Icons.pause_circle:Icons.play_circle),iconSize:48,
          onPressed:()=>player.value.isPlaying?player.pause():player.play()),
      ]):Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.lock_outline,size:40),
          const SizedBox(height:16),Text(_status,textAlign:TextAlign.center),
          if(_opening&&_seconds>0)Text('Starting in '+_seconds.toString()+' seconds'),
          if(input)...[
            const SizedBox(height:16),
            TextField(controller:_input,obscureText:password||(!phone&&!email),
              autocorrect:false,enableSuggestions:false,
              keyboardType:phone?TextInputType.phone:email?TextInputType.emailAddress:TextInputType.text,
              decoration:InputDecoration(labelText:phone?'Telegram phone number (+ country code)':password?'Telegram two-step password':email?'Telegram email address':'Telegram verification code')),
            const SizedBox(height:12),FilledButton(onPressed:_busy?null:_submit,child:const Text('Continue securely')),
          ],
          const SizedBox(height:12),
          const Text('Telegram authentication stays on your device. Channel access is checked by Telegram.',textAlign:TextAlign.center),
        ],
      )))),
    );
  }
}
