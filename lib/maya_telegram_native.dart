// Development integration: TDLib authorizes and retrieves media on this device.
// Never forward Telegram phone numbers, OTPs, passwords or session keys to MayaJaal.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:handy_tdlib_next/handy_tdlib_next.dart' show TdPlugin;
import 'package:path_provider/path_provider.dart';
import 'main.dart' show NativeVideoPlayerScreen, StreamPreviewScreen, AppThemes, MayaDownloads, MayaDownload, MayaDownloadsScreen, MayaPublicDownloads, mayaTelegramLinkScreen, mayaTelegramCanOpenLink, mayaTelegramPostsDeleted, mayaCreateCatalogReferral, mayaShowGramNotice, mayaClearGramNotice;
import 'maya_ads.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'maya_telegram_ui_helpers.dart';
part 'maya_telegram_communities.dart';
part 'maya_telegram_settings.dart';
part 'maya_telegram_actions.dart';

const _mayaInlineProbeEnabled = bool.fromEnvironment('MAYA_INLINE_PROBE');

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
        try{
          final decoded=jsonDecode(raw);
          if(decoded is Map&&decoded['@client_id'] is int&&decoded['@client_id']!=id)continue;
        }catch(_){}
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
  late final _inbox = ReceivePort();
  final _commands = Completer<SendPort>();
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  final _playingFiles = <int, int>{};
  final syncedContactNames = <int, String>{};
  // Session-scoped tombstones prevent a late history response resurrecting a deleted post.
  final _deletedByChat = <int, Set<int>>{};
  Set<int> deletedIn(int chat) => _deletedByChat[chat] ?? const <int>{};
  final authUpdates = StreamController<String>.broadcast();
  final messageUpdates = StreamController<Map<String,dynamic>>.broadcast();
  final _noticeIds=<String>{};
  final closed = Completer<void>();
  Isolate? _worker;
  Future<void>? _closing;
  int _serial = 0;
  bool _disposed = false;
  String auth = '';
  String deliveryHint = '';
  bool smsCodeExpected = false;
  bool telegramCodeExpected = false;
  bool nextCodeIsSms = false;
  static const _smsCodeTypes = ['authenticationCodeTypeSms', 'authenticationCodeTypeSmsWord', 'authenticationCodeTypeSmsPhrase'];
  DateTime? resendAfter;
  bool resendAvailable = false;
  Map? registrationTerms;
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
          if (result['@type']=='updateDeleteMessages' && result['is_permanent']==true && result['chat_id'] is int && result['message_ids'] is List) {
            final chat=result['chat_id'] as int;
            final ids=_deletedByChat.putIfAbsent(chat,()=> <int>{});
            ids.addAll((result['message_ids'] as List).whereType<int>());
            while(ids.length>2000) {ids.remove(ids.first);}
            while(_deletedByChat.length>100) {_deletedByChat.remove(_deletedByChat.keys.first);}
          }
          if (const ['updateNewMessage','updateMessageSendSucceeded','updateMessageSendFailed','updateMessageContent','updateDeleteMessages','updateMessageInteractionInfo','updateMessageEdited','updateChatPhoto','updateChatTitle','updateChatLastMessage','updateChatReadInbox','updatePoll','updateNotificationGroup'].contains(result['@type']) && !messageUpdates.isClosed) messageUpdates.add(result);
          if (result['@type'] == 'updateAuthorizationState') {
            final state = result['authorization_state'];
            if (state is Map) _auth(state['@type']?.toString() ?? '', state);
          }
        } catch (_) {}
      }
    });
    _worker = await Isolate.spawn(_tdWorker, _inbox.sendPort);
    if (_disposed) {
      _worker?.kill(priority: Isolate.immediate);
      throw StateError('Telegram session closed');
    }
    await _commands.future.timeout(const Duration(seconds: 15));
    final state = await request('getAuthorizationState');
    _auth(state['@type']?.toString() ?? '', state);
  }

  void _auth(String value, [Map? details]) {
    auth = value;
    if (value != 'authorizationStateWaitCode') {
      smsCodeExpected = false;
      telegramCodeExpected = false;
      nextCodeIsSms = false;
    }
    if (value != 'authorizationStateReady') {syncedContactNames.clear();_deletedByChat.clear();_noticeIds.clear();}
    if (details != null) {
      deliveryHint = MayaTelegramUi.otpHint(details);
      final info = details['code_info'];
      final codeType = info is Map ? info['type'] : null;
      final nextCodeType = info is Map ? info['next_type'] : null;
      smsCodeExpected = value == 'authorizationStateWaitCode' && codeType is Map && _smsCodeTypes.contains(codeType['@type']);
      telegramCodeExpected = value == 'authorizationStateWaitCode' && codeType is Map && codeType['@type'] == 'authenticationCodeTypeTelegramMessage';
      nextCodeIsSms = value == 'authorizationStateWaitCode' && nextCodeType is Map && _smsCodeTypes.contains(nextCodeType['@type']);
      resendAvailable = value == 'authorizationStateWaitEmailCode' ||
          (value == 'authorizationStateWaitCode' && info is Map && info['next_type'] is Map);
      final seconds = info is Map && info['timeout'] is int ? info['timeout'] as int : 0;
      resendAfter = resendAvailable ? DateTime.now().add(Duration(seconds: max(value == 'authorizationStateWaitEmailCode' ? 30 : 0, seconds))) : null;
      final terms = details['terms_of_service'];
      registrationTerms = terms is Map ? terms : null;
    }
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
      if (result['@type'] == 'error') {
        final code=result['code'];
        final message = result['message']?.toString() ?? '';
        if (type == 'setAuthenticationPhoneNumber' || type == 'checkAuthenticationCode' || type == 'registerUser') {
          final guidance = MayaTelegramUi.registrationError(message);
          if (guidance != null) throw StateError(guidance);
        }
        if(type=='createNewSupergroupChat'){
          throw StateError(MayaTelegramUi.communityCreationError(code is int?code:null,message));
        }
        throw StateError(code is int ? 'Telegram request failed (code $code)' : 'Telegram request failed');
      }
      return result;
    } finally {
      _pending.remove(key);
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    if (_disposed) return;
    if (_worker != null && _commands.isCompleted && !closed.isCompleted) {
      try {
        await request('close', const {}, const Duration(seconds: 5));
      } catch (_) {}
      try { await closed.future.timeout(const Duration(seconds: 20)); } catch (_) {}
    }
    _disposed = true;
    for (final p in _pending.values) {
      if (!p.isCompleted) p.completeError(StateError('Telegram session closed'));
    }
    _pending.clear();
    _worker?.kill(priority: Isolate.immediate);
    _inbox.close();
    await authUpdates.close();
    await messageUpdates.close();
  }
}

class _TelegramRangeStream {
  final _TdSession td;
  final int fileId, size;
  final String mime;
  final String _nonce = List.generate(24, (_) => Random.secure().nextInt(256)
      .toRadixString(16).padLeft(2, '0')).join();
  HttpServer? _server;
  Future<void> _readQueue = Future<void>.value();
  bool _closed = false;
  _TelegramRangeStream(this.td, this.fileId, this.size, this.mime) {
    td._playingFiles.update(fileId, (count) => count + 1, ifAbsent: () => 1);
  }

  Future<Uri> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed) {
      await server.close(force: true);
      throw StateError('Video closed');
    }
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
      var offset=first;
      while (!_closed && offset<=last) {
        final count=min(1024*1024,last-offset+1);
        final previous=_readQueue;
        final gate=Completer<void>();
        _readQueue=gate.future;
        late Uint8List bytes;
        try {
          await previous;
          if(_closed)return;
          await td.request('downloadFile',{
            'file_id':fileId,'priority':32,'offset':offset,'limit':count,'synchronous':true,
          },const Duration(seconds:90));
          if(_closed)return;
          final data=await td.request('readFilePart',{'file_id':fileId,'offset':offset,'count':count});
          final encoded=data['data'];
          if(encoded is! String)throw StateError('Video range unavailable');
          bytes=base64Decode(encoded);
          if(bytes.isEmpty||bytes.length>count)throw StateError('Invalid video range');
        }finally{gate.complete();}
        if(_closed)return;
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
    if (_closed) return;
    _closed=true;
    await _server?.close(force:true);
    final remaining = (td._playingFiles[fileId] ?? 1) - 1;
    if (remaining > 0) {
      td._playingFiles[fileId] = remaining;
      return;
    }
    td._playingFiles.remove(fileId);
    try { await td.request('cancelDownloadFile',{'file_id':fileId,'only_if_pending':false}); } catch (_) {}
    if (!td._playingFiles.containsKey(fileId)) {
      try { await td.request('deleteFile',{'file_id':fileId}); } catch (_) {}
    }
  }
}

// The backend may supply a verified public channel link alongside the
// existing private-format reference. Telegram still checks access on-device.
Uri? mayaPremierePlaybackMessageUrl(Map data) {
  Uri? parse(Object? value){
    final uri=Uri.tryParse(value?.toString()??'');
    if(uri==null||uri.scheme!='https'||uri.host!='t.me'||uri.hasPort||uri.userInfo.isNotEmpty||uri.hasQuery||uri.hasFragment)return null;
    return uri;
  }
  final original=parse(data['messageUrl']);
  if(original==null||!RegExp(r'^/c/[1-9][0-9]{4,15}/[1-9][0-9]{0,15}$').hasMatch(original.path))return null;
  final publicLink=parse(data['publicMessageUrl']);
  if(publicLink!=null&&RegExp(r'^/[A-Za-z][A-Za-z0-9_]{4,31}/[1-9][0-9]{0,15}$').hasMatch(publicLink.path)&&
      publicLink.pathSegments.last==original.pathSegments.last&&
      !const {'joinchat','addlist','proxy','socks','share','login'}.contains(publicLink.pathSegments.first.toLowerCase()))return publicLink;
  return original;
}

class MayaTelegramNativeScreen extends StatefulWidget {
  final String messageUrl, title, uid;
  final int? initialChatId;
  final bool videosOnly, groupsOnly, premiereAds;
  final String? catalogReferral;
  final Future<String?> Function()? premierePoster;
  final String premiereQuality, premiereInitialId;
  final Map<String,dynamic> premierePreviewRow;
  final Future<(String,List<Map<String,dynamic>>)> Function()? preparePremiere;
  final List<Map<String,dynamic>> premiereEditions;
  final Future<void> Function(BuildContext)? shareVideo;
  final VoidCallback? onExit;
  final ValueChanged<bool>? onChatVisibilityChanged;
  const MayaTelegramNativeScreen({super.key, this.messageUrl='',
    this.title='Telegram', required this.uid,this.initialChatId,this.videosOnly=false,this.groupsOnly=false,this.premiereAds=false,this.catalogReferral,this.premierePoster,this.premiereQuality = '',this.premiereInitialId='',this.premiereEditions=const [],this.premierePreviewRow=const {},this.preparePremiere,this.shareVideo,this.onExit,this.onChatVisibilityChanged});
  @override State<MayaTelegramNativeScreen> createState()=>_MayaTelegramNativeScreenState();
}

// Restore only thumbnails belonging to the signed-in local Telegram account.
// No private Telegram message IDs or thumbnails are sent to a web resolver.
Future<String?> mayaTelegramHistoryThumbnail(String source) =>
    _MayaTelegramNativeScreenState.historyThumbnail(source);

class _MayaTelegramNativeScreenState extends State<MayaTelegramNativeScreen> {
  static String _miniPoster(Map<String,dynamic> message) {
    final content=message['content'];
    if(content is! Map)return '';
    final media=content['video']??content['document']??content['photo'];
    final mini=media is Map?media['minithumbnail']:null;
    final data=mini is Map?mini['data']:null;
    if(data is! String||data.isEmpty||data.length>16384)return '';
    try{if(base64Decode(data).isNotEmpty)return data;}catch(_){}
    return '';
  }
  static Future<String?> historyThumbnail(String source) async {
    final ref=MayaTelegramUi.parseHistoryReference(Uri.tryParse(source));
    final uid=FirebaseAuth.instance.currentUser?.uid;
    final session=_sharedSession;
    if(ref==null||uid==null||session==null||_sharedUid!=uid)return null;
    bool valid()=>identical(session,_sharedSession)&&_sharedUid==uid&&
      FirebaseAuth.instance.currentUser?.uid==uid&&session.auth=='authorizationStateReady';
    if(!valid())return null;
    try{
      final me=await session.request('getMe',const {},const Duration(seconds:5));
      if(!valid()||me['id']!=ref.account)return null;
      final post=await session.request('getMessage',{'chat_id':ref.chat,'message_id':ref.message},const Duration(seconds:8));
      if(!valid()||post['id']!=ref.message||post['chat_id']!=ref.chat||post['can_be_saved']!=true)return null;
      final fallback=_miniPoster(post);
      final thumb=_posterFile(post);
      if(thumb==null||thumb['id'] is! int||(thumb['size'] as num? ?? 0)>600000)return fallback;
      final result=await session.request('downloadFile',{'file_id':thumb['id'],'priority':8,'offset':0,'limit':0,'synchronous':true},const Duration(seconds:12));
      if(!valid())return null;
      final local=result['local'];
      if(local is! Map||local['is_downloading_completed']!=true||local['path'] is! String)return fallback;
      final file=File(local['path'] as String);
      if(!await file.exists()||await file.length()>600000||!valid())return fallback;
      final bytes=await file.readAsBytes();
      if(!valid())return null;
      return bytes.isNotEmpty&&bytes.length<=600000?base64Encode(bytes):fallback;
    }catch(_){return null;}
  }
  static _TdSession? _sharedSession;
  static String? _sharedUid;
  static int _sessionUsers = 0;
  static Future<void>? _retiringSession;
  static StreamSubscription<User?>? _sharedAuth;
  static StreamSubscription<Map<String, dynamic>>? _sharedDeletions;
  static StreamSubscription<String>? _sharedNoticeAuth;
  static const _apiId=int.fromEnvironment('MAYA_TELEGRAM_API_ID');
  static const _apiHash=String.fromEnvironment('MAYA_TELEGRAM_API_HASH');
  static const _storage=FlutterSecureStorage();
  _TdSession _td=_TdSession();
  final _input=TextEditingController();
  final _compose=TextEditingController();
  bool _sending=false,_picking=false;
  int? _botUserId;
  List<Map> _botCommands = const [];
  Uri? _botMenuUrl;
  String _botMenuTitle = 'Menu';
  String _chatFilter = 'All';
  final Set<int> _botChats = {};
  final Set<int> _ownedBotChats = {};
  final Set<int> _selectedPosts = {};
  bool _forwarding = false;
  int? _editingPost;
  bool _editingCaption = false;
  void _clearPostEditor() {
    _editingPost = null;
    _editingCaption = false;
    _compose.clear();
  }
  void _toggleSelectedPost(int id) {
    setState(() {
      if (!_selectedPosts.remove(id) && _selectedPosts.length < 100) _selectedPosts.add(id);
    });
  }
  final Map<int, bool> _ownedChannels = {};
  bool? _loadedOwnedOnly;
  final _callbackBusy=<String>{};
  Map<String,dynamic>? _replyTo;
  StreamSubscription<String>? _authSub;
  StreamSubscription<Map<String,dynamic>>? _messageSub;
  StreamSubscription<User?>? _userSub;
  _TelegramRangeStream? _range;
  final _editionRanges=<String,_TelegramRangeStream>{};
  final _editionUrls=<String,Uri>{};
  String _state='',_status='Connecting to Telegram…';
  bool _editingLoginPhone=false;
  bool get _canChangeLoginPhone => const {
    'authorizationStateWaitCode','authorizationStateWaitEmailCode',
    'authorizationStateWaitEmailAddress','authorizationStateWaitPassword',
    'authorizationStateWaitRegistration',
  }.contains(_state);
  bool get _phoneEntry => _state=='authorizationStateWaitPhoneNumber' ||
      (_editingLoginPhone && _canChangeLoginPhone);

  void _changeLoginPhone() {
    if(!_valid||_busy||!_canChangeLoginPhone||_editingLoginPhone)return;
    FocusScope.of(context).unfocus();
    setState((){
      _editingLoginPhone=true;
      _input.clear();
      _lastName.clear();
      _acceptedTelegramTerms=false;
      _pendingAutoJoinChoice=null;
      _status='';
    });
    unawaited(_loadCountries());
  }
  final _search=TextEditingController();
  List<Map<String,dynamic>> _chats=[],_messages=[];
  int? _chatId;
  bool _isChannelChat=false,_isGroupChat=false;
  bool _canJoinChat=false,_canLeaveChat=false;
  bool _chatAdsEligible=false;
  bool get _communityAds=>_isGroupChat&&_botUserId==null&&_chatAdsEligible&&!widget.videosOnly;
  bool _manageBusy=false;
  bool _canWriteChat=true;
  String _chatTitle='',_videoTitle='';
  Map<String, dynamic> _activeChat = {};
  int _chatMemberCount = 0;
  bool _browseBusy=false;
  bool _loadingOlder=false;
  bool _hasOlderMessages=false;
  bool _downloading=false;
  final _imageCache=<int,Future<String?>>{};
  List<Map<String,dynamic>> _searchResults=[];
  Timer? _searchDebounce;
  int _searchGeneration=0;
  bool _searching=false,_searchPage=false;
  final _searchListScroll=ScrollController();
  double _searchListOffset=0;
  final _searchFocus=FocusNode();
  String _searchFilter='All';
  List<MayaTelegramCountry> _countries=MayaTelegramCountry.defaults;
  MayaTelegramCountry _country=MayaTelegramCountry.defaults.first;
  static const _officialBots=['MayaJaalBulkConverterbot','Mayajaalfilebot'];

  Future<String?> _loadImage(Map file) async {
    if(!_valid||file['id'] is! int)return null;
    final size=file['size'];
    if(size is num&&size>2*1024*1024)return null;
    try{
      final cached=file['local'];
      if(cached is Map&&cached['is_downloading_completed']==true&&cached['path'] is String){
        final p=cached['path'] as String;
        if(p.isNotEmpty&&await File(p).exists()&&await File(p).length()<=2*1024*1024)return p;
      }
      final result=await _td.request('downloadFile',{'file_id':file['id'],'priority':16,'offset':0,'limit':0,'synchronous':true},const Duration(seconds:15));
      if(!_valid)return null;
      final local=result['local'];
      if(local is! Map||local['is_downloading_completed']!=true||local['path'] is! String)return null;
      final path=local['path'] as String;
      final image=File(path);
      if(path.isEmpty||!await image.exists()||await image.length()>2*1024*1024)return null;
      return path;
    }catch(_){return null;}
  }
  Widget _image(Map? file,Widget fallback,{double width=56,double height=56}){
    if(file==null||file['id'] is! int)return fallback;
    final id=file['id'] as int;
    if(_imageCache.length>=160&&!_imageCache.containsKey(id))_imageCache.remove(_imageCache.keys.first);
    return FutureBuilder<String?>(future:_cachedImage(file),builder:(context,snapshot){
      final path=snapshot.data;
      if(path==null||!_valid)return fallback;
      return ClipRRect(borderRadius:BorderRadius.circular(10),child:Image.file(File(path),width:width,height:height,fit:BoxFit.contain,cacheWidth:(width*MediaQuery.devicePixelRatioOf(context)).round().clamp(64,1200).toInt(),errorBuilder:(_,__,___)=>fallback));
    });
  }
  Future<String?> _cachedImage(Map file){
    final id=file['id'] as int;
    return _imageCache.putIfAbsent(id,()async{
      final p=await _loadImage(file);
      if(p==null)_imageCache.remove(id);
      return p;
    });
  }
  Future<void> _viewImage(Map file)async{
    final p=await _cachedImage(file);
    if(!_valid)return;
    if(p==null){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Image unavailable. Tap to retry.')));return;}
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>Scaffold(
      backgroundColor:Colors.black,appBar:AppBar(title:const Text('Telegram photo')),
      body:Center(child:InteractiveViewer(minScale:0.8,maxScale:4,child:Image.file(File(p),fit:BoxFit.contain,
        errorBuilder:(_,__,___)=>const Icon(Icons.broken_image_outlined,color:Colors.white)))))));
  }
  Widget _inlineThumbnail(Map<String,dynamic> message, Widget fallback) {
    final content = message['content'];
    if (content is! Map) return fallback;
    final media = content['video'] ?? content['document'] ?? content['photo'];
    final mini = media is Map ? media['minithumbnail'] : null;
    final data = mini is Map ? mini['data'] : null;
    if (data is! String || data.length > 16384) return fallback;
    try {
      return Image.memory(base64Decode(data), width: double.infinity, height: 112,
          fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallback);
    } on FormatException {
      return fallback;
    }
  }

  double _postMediaHeight(Map<String, dynamic> post, double width, double fallback) {
    final content = post['content'];
    final cover = content is Map ? content['cover'] ?? content['photo'] : null;
    final sizes = cover is Map ? cover['sizes'] : null;
    if (sizes is List) {
      for (final size in sizes.reversed.whereType<Map>()) {
        final w = size['width'], h = size['height'];
        if (w is num && h is num && w > 0 && h > 0) {
          return (width * h / w).clamp(110, 560).toDouble();
        }
      }
    }
    return fallback;
  }

  Map? _messageImage(Map<String,dynamic> message)=>_posterFile(message);
  static Map? _posterFile(Map<String,dynamic> message){
    final content=message['content'];
    if(content is! Map)return null;
    if(content['@type']=='messagePhoto'){
      final photo=content['photo'];
      final sizes=photo is Map?photo['sizes']:null;
      if(sizes is List){
        Map? best;num bestSize=-1;Map? compact;num compactWidth=0;
        for(final size in sizes){
          if(size is Map&&size['photo'] is Map){
            final f=size['photo'] as Map;final bytes=f['size'];
            if(bytes is num&&bytes>=0&&bytes<=2*1024*1024){if(bytes>=bestSize){best=f;bestSize=bytes;} final w=size['width'];if(w is num&&w>=320&&w<=800&&w>compactWidth){compact=f;compactWidth=w;}}
          }
        }
        if(compact!=null)return compact;
        if(best!=null)return best;
      }
    }
    final cover = content['cover'];
    final coverSizes = cover is Map ? cover['sizes'] : null;
    if (coverSizes is List) {
      final suitable = coverSizes.whereType<Map>().where((size) => size['photo'] is Map &&
        (size['photo']['size'] as num? ?? 0) <= 2 * 1024 * 1024).toList();
      if (suitable.isNotEmpty) return suitable.last['photo'] as Map;
    }
    final media=content['@type']=='messageVideo'?content['video']:content['document'];
    final thumb=media is Map?media['thumbnail']:null;
    return thumb is Map&&thumb['file'] is Map?thumb['file'] as Map:null;
  }
  Map? _videoMedia(Map<String,dynamic> message){
    final content=message['content'];
    if(content is! Map)return null;
    final media=content['@type']=='messageVideo'?content['video']:
        content['@type']=='messageDocument'?content['document']:null;
    if(media is! Map)return null;
    if (content['@type'] == 'messageVideo') return media;
    final mime=media['mime_type']?.toString().toLowerCase()??'';
    final name=media['file_name']?.toString().toLowerCase()??'';
    if(!mime.startsWith('video/')&&!((mime.isEmpty||mime=='application/octet-stream'||mime=='binary/octet-stream')&&RegExp(r'\.(mp4|mkv|webm|mov|m4v|avi|ts|mpeg|mpg|3gp)$').hasMatch(name)))return null;
    return media;
  }
  Map? _videoFile(Map<String,dynamic> message){
    final media=_videoMedia(message);
    final file=media?['video']??media?['document'];
    return file is Map?file:null;
  }
  String _videoSize(Map<String,dynamic> message){
    final size=_videoFile(message)?['size'];
    if(size is! num||size<=0)return 'Size unavailable';
    return (size/1048576).toStringAsFixed(1)+' MiB';
  }
  Future<void> _downloadVideo(Map<String,dynamic> message) async {
    if(!_valid||_opening||_downloading||message['can_be_saved']!=true)return;
    final media=_videoMedia(message),file=_videoFile(message);
    if(media==null||file==null||file['id'] is! int)return;
    final name=media['file_name']?.toString()??'Telegram video';
    final mime=media['mime_type']?.toString()??'';
    final ext=RegExp(r'\.(mp4|mkv|webm|mov|m4v)$',caseSensitive:false).firstMatch(name)?.group(0)?.toLowerCase()??
      (mime=='video/x-matroska'?'.mkv':mime=='video/webm'?'.webm':mime=='video/quicktime'?'.mov':mime=='video/mp4'?'.mp4':null);
    if(ext==null){setState(()=>_status='Unsupported download format.');return;}
    final clean=name.replaceAll(RegExp(r'[\x00-\x1f\x7f/\\:*?"<>|]'),'_').trim();
    final title=String.fromCharCodes(clean.runes.take(100));
    final base=title.isEmpty?'Telegram video':title;
    final filename=base.toLowerCase().endsWith(ext)?base:base+ext;
    final effectiveMime=ext=='.mkv'?'video/x-matroska':ext=='.webm'?'video/webm':ext=='.mov'?'video/quicktime':'video/mp4';
    setState(()=>_downloading=true);
    // A tap on Download is the user's action. Request an eligible ad before the
    // transfer; a missing/declined ad never prevents the requested download.
    try{
      if(_communityAds||widget.premiereAds)await MayaAds.videoTransition(context,placement:'before Telegram download');
      if(!_valid||ModalRoute.of(context)?.isCurrent!=true){if(_valid)setState(()=>_downloading=false);return;}
      final job=MayaDownload(widget.uid,DateTime.now().microsecondsSinceEpoch.toString(),filename,'');
      final fileId = file['id'] as int;
      job.onCancel = () {
        unawaited(_td.request('cancelDownloadFile', {
          'file_id': fileId,
          'only_if_pending': false,
        }).then<void>((_) {}, onError: (Object _) {}));
      };
      MayaDownloads.jobs.value=[...MayaDownloads.jobs.value,job];
      unawaited(_performTelegramDownload(file['id'] as int,filename,effectiveMime,job));
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaDownloadsScreen()));
    }catch(_){if(_valid)setState(()=>_downloading=false);}
  }
  Future<void> _performTelegramDownload(int fileId,String filename,String mime,MayaDownload job)async{
    File? partial;
    Timer? poll;
    bool polling=false;
    try{
      poll=Timer.periodic(const Duration(seconds:1),(_)async{
        if(polling||!_valid)return;
        polling=true;
        try{
          final current=await _td.request('getFile',{'file_id':fileId},const Duration(seconds:4));
          final local=current['local'],size=current['size'];
          if(local is Map&&size is num&&size>0&&local['downloaded_size'] is num)
            job.update(((local['downloaded_size'] as num)/size).clamp(0.0,1.0).toDouble());
        }catch(_){}finally{polling=false;}
      });
      final result=await _td.request('downloadFile',{'file_id':fileId,'priority':16,'offset':0,'limit':0,'synchronous':true},const Duration(minutes:60));
      poll.cancel();poll=null;
      if(!_valid || job.cancelled)throw StateError('Download interrupted');
      final local=result['local'];
      if(local is! Map||local['is_downloading_completed']!=true||local['path'] is! String)throw StateError('Incomplete file');
      final source=File(local['path'] as String),length=await File(local['path'] as String).length();
      if(length<=0||(result['size'] is int&&(result['size'] as int)>0&&length!=result['size']))throw StateError('Incomplete file');
      final folder=await MayaDownloads.directory(widget.uid);
      final target=folder.path+'/'+job.id+'_'+filename;
      partial=File(target+'.part');
      await source.copy(partial.path);
      if(await partial.length()!=length || !_valid || job.cancelled)throw StateError('Download interrupted');
      job.finishTransfer();
      final completed=await partial.rename(target);partial=null;
      job.update(1);
      if(_valid&&Platform.isAndroid){
        try{await MayaPublicDownloads.save(completed,filename,mime:mime,gallery:true);
          if(_valid)setState(()=>_status='Saved to Gallery and MayaJaal Downloads.');
        }catch(_){if(_valid)setState(()=>_status='Saved in MayaJaal. Use Save to phone in Completed to retry gallery export.');}
      }
      MayaDownloads.dismiss(job);
    }catch(_){
      if (job.cancelled) {
        MayaDownloads.dismiss(job);
        if (_valid) setState(() => _status = 'Download cancelled.');
      } else {
        job.update(null, failed: true);
        if (_valid) setState(() => _status = 'Download did not complete. Check storage and retry.');
      }
    }finally{
      poll?.cancel();
      try{if(partial!=null&&await partial.exists())await partial.delete();}catch(_){}
      if(_valid)setState(()=>_downloading=false);
    }
  }
  bool get _browse=>widget.messageUrl.isEmpty&&widget.preparePremiere==null;
  String? _preparedMessageUrl;
  List<Map<String,dynamic>>? _preparedEditions;
  String get _messageUrl=>_preparedMessageUrl??widget.messageUrl;
  List<Map<String,dynamic>> get _premiereEditions=>_preparedEditions??widget.premiereEditions;
  NativeVideoPlayerScreen? _premierePreparedPlayer;
  Widget? _premierePreparedPoster;
  String _premierePreparedSize='',_premierePreparedQuality='',_premierePreparedDuration='',_premierePreparationError='';
  Future<String?>? _premierePreviewPosterFuture;
  bool get _inlinePremiere=>widget.premiereAds&&!_browse;
  bool _busy=false,_ownsSession=false,_opening=false,_stopped=false,_waitingSession=false;
  bool _openedNoticeChat=false;
  bool _logoutRequested=false,_stateBeforeCloseWasLogout=false;

  bool get _valid=>mounted&&!_stopped&&FirebaseAuth.instance.currentUser?.uid==widget.uid;
  @override void initState(){
    super.initState();
    _userSub=FirebaseAuth.instance.authStateChanges().listen((user){
      if(user?.uid!=widget.uid){
        _stopped=true;
        unawaited(_range?.close());
        unawaited(_closeEditionRanges());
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
    if (!_valid || _ownsSession || _waitingSession) return;
    setState(() => _waitingSession = true);
    try {
      final existing = _sharedSession;
      if (existing != null && (_sharedUid != widget.uid || existing.closed.isCompleted)) {
        await _retireSession(existing);
      } else {
        final retiring = _retiringSession;
        if (retiring != null) await retiring;
      }
      if (!_valid) return;
      final session = _sharedSession;
      if (session != null &&
          (_sharedUid != widget.uid || session.auth != 'authorizationStateReady')) {
        setState(() => _status = 'Complete Telegram sign-in in MayaGram, then retry here.');
        return;
      }
      if (session == null) {
        _td = _TdSession();
        _sharedSession = _td;
        _sharedUid = widget.uid;
        final uid = widget.uid;
        final connected = _td;
        _sharedAuth = FirebaseAuth.instance.authStateChanges().listen((user) {
          if (user?.uid != uid && identical(_sharedSession, connected)) {
            unawaited(_retireSession(connected));
          }
        });
        _sharedNoticeAuth=connected.authUpdates.stream.listen((state){if(state!='authorizationStateReady')mayaClearGramNotice();});
        _sharedDeletions = connected.messageUpdates.stream.listen((update) {
          if(update['@type']=='updateNotificationGroup')unawaited(_showLocalNotice(connected,uid,update));
          final chat = update['chat_id'];
          final ids = update['message_ids'];
          if (FirebaseAuth.instance.currentUser?.uid == uid &&
              update['@type'] == 'updateDeleteMessages' && update['is_permanent'] == true &&
              chat is int && ids is List) {
            mayaTelegramPostsDeleted(uid, chat, ids.whereType<int>().toSet());
          }
        });
      } else {
        _td = session;
      }
      _sessionUsers++;
      _ownsSession = true;
      _authSub = _td.authUpdates.stream.listen((state) => unawaited(_auth(state)));
      _messageSub = _td.messageUpdates.stream.listen(_onMessageUpdate);
      if (session != null) {
        await _auth(_td.auth);
      } else {
        await _td.start();
      }
    } catch (_) {
      await _authSub?.cancel();
      await _messageSub?.cancel();
      _releaseSession();
      if (_valid) {
        setState(() {
          _state = '';
          _status = 'Telegram connection failed. Retry connection.';
        });
      }
    } finally {
      if (_valid) setState(() => _waitingSession = false);
    }
  }

  static Future<void> _retireSession(_TdSession session) async {
    if (!identical(_sharedSession, session)) return;
    _sharedSession = null;
    _sharedUid = null;
    _sessionUsers = 0;
    unawaited(_sharedAuth?.cancel());
    unawaited(_sharedDeletions?.cancel());
    _sharedAuth = null;
    _sharedDeletions = null;
    unawaited(_sharedNoticeAuth?.cancel()); _sharedNoticeAuth=null;
    mayaClearGramNotice();
    final pending = session.close();
    _retiringSession = pending;
    try {
      await pending;
    } finally {
      if (identical(_retiringSession, pending)) _retiringSession = null;
    }
  }

  // TDLib decides which notifications are eligible, including mute settings.
  // Private chat information stays on this device; no OneSignal broadcast.
  static Future<void> _showLocalNotice(_TdSession session,String uid,Map<String,dynamic> update) async {
    bool valid()=>identical(_sharedSession,session)&&_sharedUid==uid&&
      FirebaseAuth.instance.currentUser?.uid==uid&&session.auth=='authorizationStateReady'&&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
    if(!valid())return;
    final chatId=update['chat_id'], groupId=update['notification_group_id'], added=update['added_notifications'];
    if(chatId is! int||chatId==0||groupId is! int||added is! List)return;
    final fresh=<Map>[];
    final now=DateTime.now().millisecondsSinceEpoch~/1000;
    for(final n in added.whereType<Map>()){
      final type=n['type'],date=n['date'],id=n['id'];
      if(type is! Map||type['@type']!='notificationTypeNewMessage'||id is! int||
          date is! int||date<now-120||date>now+60)continue;
      final msg=type['message'];
      if(msg is! Map||msg['is_outgoing']==true)continue;
      final key=groupId.toString()+':'+id.toString();
      if(session._noticeIds.add(key))fresh.add(n);
    }
    while(session._noticeIds.length>1024){session._noticeIds.remove(session._noticeIds.first);}
    if(fresh.isEmpty)return;
    try{
      final chat=await session.request('getChat',{'chat_id':chatId},const Duration(seconds:5));
      if(!valid()||chat['id']!=chatId)return;
      final type=chat['type'], settings=chat['notification_settings'];
      // Respect explicit mute, and use TDLib scope rules if the chat inherits them.
      if(settings is Map&&settings['use_default_mute_for']!=true&&(settings['mute_for'] as num? ?? 0)>0)return;
      if(settings is Map&&settings['use_default_mute_for']==true){
        final scope=type is Map&&type['@type']=='chatTypeSupergroup'&&type['is_channel']==true
          ?'notificationSettingsScopeChannelChats':type is Map&&const {'chatTypeBasicGroup','chatTypeSupergroup'}.contains(type['@type'])
          ?'notificationSettingsScopeGroupChats':'notificationSettingsScopePrivateChats';
        final defaults=await session.request('getScopeNotificationSettings',{'scope':{'@type':scope}},const Duration(seconds:5));
        if((defaults['mute_for'] as num? ?? 0)>0||!valid())return;
      }
      final title=chat['title']?.toString().trim()??'';
      final channel=type is Map&&type['@type']=='chatTypeSupergroup'&&type['is_channel']==true;
      String? photoPath;
      final photo=chat['photo'];
      final small=photo is Map?photo['small']:null;
      final local=small is Map?small['local']:null;
      if(local is Map&&local['is_downloading_completed']==true&&local['path'] is String)photoPath=local['path'] as String;
      if(!valid())return;
      mayaShowGramNotice(uid,title.isEmpty?'MayaGram':title,
        channel?'New channel post':'New message',photoPath:photoPath,
        count:fresh.length,chatId:chatId,valid:valid);
    }catch(_){}
  }

  void _releaseSession() {
    if (!_ownsSession) return;
    _ownsSession = false;
    if (!identical(_sharedSession, _td)) return;
    _sessionUsers--;
    if (_sessionUsers == 0 &&
        (_td.auth != 'authorizationStateReady' || FirebaseAuth.instance.currentUser?.uid != widget.uid)) {
      unawaited(_retireSession(_td));
    }
  }

  Timer? _resendTicker;

  void _refreshResendTicker() {
    _resendTicker?.cancel();
    if (!_td.resendAvailable || !const ['authorizationStateWaitCode', 'authorizationStateWaitEmailCode'].contains(_td.auth)) return;
    _resendTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_valid) { timer.cancel(); return; }
      setState(() {});
      if (_resendSeconds == 0) timer.cancel();
    });
  }

  int get _resendSeconds {
    final deadline = _td.resendAfter;
    return deadline == null ? 0 : max(0, (deadline.difference(DateTime.now()).inMilliseconds / 1000).ceil());
  }

  Future<void> _resendCode() async {
    if (!_valid || _busy || !_td.resendAvailable || _resendSeconds > 0 ||
        !const ['authorizationStateWaitCode', 'authorizationStateWaitEmailCode'].contains(_state)) return;
    final state = _state;
    setState(() { _busy = true; _status = ''; });
    try {
      await _td.request('resendAuthenticationCode', {'reason': null});
      if (!_valid || _state != state) return;
      if (_resendSeconds == 0) _td.resendAfter = DateTime.now().add(const Duration(seconds: 30));
      _refreshResendTicker();
      setState(() { _input.clear(); _status = 'Verification code requested again. Check the delivery instructions.'; });
    } catch (_) {
      if (_valid && _state == state) {
        _td.resendAfter = DateTime.now().add(const Duration(seconds: 30));
        _refreshResendTicker();
        setState(() => _status = 'A new code could not be requested. Check your connection or try again later.');
      }
    } finally { if (_valid) setState(() => _busy = false); }
  }

  Future<void> _auth(String state) async {
    if(!_valid)return;
    _refreshResendTicker();
    if(state==_state){if(_valid)setState((){});return;}
    _input.clear();
    if(state!='authorizationStateReady'){
      _explicitPremiereJoinSession=null;
      _premiereNeedsJoin=false;
      _searchDebounce?.cancel();_searchGeneration++;
      _telegramAccountId=null;_recentSearchRevision++;_recentSearches.clear();_search.clear();_searchResults=[];_searchPage=false;_searching=false;_searchFocus.unfocus();
      widget.onChatVisibilityChanged?.call(false);
      _chatListOffset=0;
    }
    if(state=='authorizationStateLoggingOut')_stateBeforeCloseWasLogout=true;
    setState((){_state=state;_editingLoginPhone=false;});
    try {
      if (state == 'authorizationStateClosed') {
        final previous = _td;
        final reopenLogin=_logoutRequested||_stateBeforeCloseWasLogout;
        _logoutRequested=false;
        _stateBeforeCloseWasLogout=false;
        await _authSub?.cancel();_authSub=null;
        await _messageSub?.cancel();_messageSub=null;
        await _retireSession(previous);
        _releaseSession();
        final retiring=_retiringSession;
        if(retiring!=null)await retiring;
        if(!_valid)return;
        if(reopenLogin){
          await _closeVideo();
          if(!_valid)return;
          _saveReadTimer?.cancel();
          setState((){
            _chats=[];_messages=[];_searchResults=[];_activeChat={};_chatId=null;
            _chatTitle='';_videoTitle='';_chatMemberCount=0;_loadedOwnedOnly=null;
            _ownedChannels.clear();_ownedBotChats.clear();_botChats.clear();_selectedPosts.clear();
            _chatPatches.clear();_historyPatches.clear();_imageCache.clear();_callbackBusy.clear();
            _clearPostEditor();_replyTo=null;_botUserId=null;_botCommands=const [];
            _botMenuUrl=null;_botMenuTitle='Menu';_isChannelChat=false;_isGroupChat=false;
            _canJoinChat=false;_canLeaveChat=false;_canWriteChat=false;_chatAdsEligible=false;
            _browseBusy=false;_loadingOlder=false;_hasOlderMessages=false;_busy=false;
            _openedNoticeChat=false;_input.clear();_lastName.clear();
            _autoJoinAtLogin=false;_pendingAutoJoinChoice=null;_premierePreparationError='';
            _state='';_status='Connecting to Telegram…';
          });
          await _start();
        }else{
          setState(()=>_status='Telegram disconnected. Retry connection.');
        }
      } else if(state=='authorizationStateWaitTdlibParameters'){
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
      }else if(state=='authorizationStateWaitPhoneNumber'){
        _autoJoinAtLogin=false;_pendingAutoJoinChoice=null;
        unawaited(_loadCountries());
        _prefillTelegramPhone();
        if(_valid)setState(()=>_status='Choose your country and enter your mobile number.');
      }else if(state=='authorizationStateWaitRegistration'){
        _lastName.clear();
        if (_valid) setState(() {
          _acceptedTelegramTerms = false;
          _status = '';
        });
      }else if(state=='authorizationStateReady'){
        await _storePremiereLoginChoice();
        if(!_inlinePremiere)await _offerExistingPremierePreference();
        if(!_valid||_td.auth!='authorizationStateReady')return;
        if(_browse) {
          await _restoreSearchPreferences();
          if(_valid)await _loadChats();
          final chatId=widget.initialChatId;
          if(_valid&&chatId!=null&&!_openedNoticeChat){
            _openedNoticeChat=true;
            try{
              final chat=await _td.request('getChat',{'chat_id':chatId},const Duration(seconds:8));
              if(_valid&&chat['id']==chatId)await _loadMessages(chat);
            }catch(_){if(_valid)setState(()=>_status='Chat unavailable. Choose it from your chat list.');}
          }
        } else {
          setState(()=>_status='Telegram connected. Checking your video…');
          await _openVideo();
        }
      }else{
        if(_valid)setState(()=>_status='Sign in directly to Telegram on this device.');
      }
    }catch(_){
      if(_valid)setState(()=>_status='Telegram authorization failed. Close and retry.');
    }
  }

  Future<void> _loadCountries()async{
    try{
      final result=await _td.request('getCountries',{},const Duration(seconds:12));
      final countries=MayaTelegramCountry.parse(result);
      if(_valid&&countries.isNotEmpty)setState(()=>_countries=countries);
    }catch(_){}
  }
  Future<void> _pickCountry()async{
    if(!_valid)return;
    String query='';
    final picked=await showModalBottomSheet<MayaTelegramCountry>(context:context,isScrollControlled:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
      final list=_countries.where((c)=>c.matches(query)).toList();
      return SafeArea(child:Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.60,child:Column(children:[
          const ListTile(title:Text('Select country'),subtitle:Text('Country name or dialing code')),
          Padding(padding:const EdgeInsets.symmetric(horizontal:14),child:TextField(
            decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search country or +91'),
            onChanged:(v)=>update(()=>query=v))),
          Expanded(child:ListView.builder(itemCount:list.length,itemBuilder:(ctx,i){
            final c=list[i];return ListTile(leading:Text(c.flag,style:const TextStyle(fontSize:27)),
              title:Text(c.name),trailing:Text(c.dial),onTap:()=>Navigator.pop(ctx,c));
          })),
        ]))));
    }));
    if(_valid&&picked!=null)setState(()=>_country=picked);
  }
  final _lastName = TextEditingController();
  bool _acceptedTelegramTerms = false;
  bool _autoJoinAtLogin=false;
  bool? _pendingAutoJoinChoice;
  String _premiereAutoJoinKey(int account)=>'maya.telegram.premiere.autojoin.v2.'+widget.uid+'.'+account.toString();

  Future<String?> _currentPremiereAutoJoinKey() async {
    final session=_td;
    if(!_valid||session.auth!='authorizationStateReady')return null;
    final me=await session.request('getMe',const {},const Duration(seconds:8));
    if(!_valid||!identical(session,_td)||session.auth!='authorizationStateReady'||me['id'] is! int)return null;
    return _premiereAutoJoinKey(me['id'] as int);
  }
  bool _premiereNeedsJoin=false;
  _TdSession? _explicitPremiereJoinSession;

  void _joinCurrentPremiere() {
    if(!_valid||_opening||!_premiereNeedsJoin||!widget.premiereAds||widget.premiereInitialId.isEmpty||_td.auth!='authorizationStateReady'||ModalRoute.of(context)?.isCurrent!=true)return;
    _explicitPremiereJoinSession=_td;
    unawaited(_openVideo());
  }

  Future<bool> _premiereAutoJoinEnabled() async {
    // Explicit consent applies only to this Premiere route, never future videos.
    if(_valid&&widget.premiereAds&&widget.premiereInitialId.isNotEmpty&&identical(_explicitPremiereJoinSession,_td)&&_td.auth=='authorizationStateReady')return true;
    try{
      final key=await _currentPremiereAutoJoinKey();
      if(key==null)return false;
      final prefs=await SharedPreferences.getInstance();
      await prefs.reload();
      return _valid&&_td.auth=='authorizationStateReady'&&prefs.getBool(key)==true;
    }catch(_){return false;}
  }
  Future<void> _storePremiereLoginChoice() async {
    final choice=_pendingAutoJoinChoice;
    _pendingAutoJoinChoice=null;
    if(choice==null)return;
    try{
      final key=await _currentPremiereAutoJoinKey();
      if(key==null)return;
      final prefs=await SharedPreferences.getInstance();
      if(_valid&&_td.auth=='authorizationStateReady')await prefs.setBool(key,choice);
    }catch(_){}
  }

  // Ask existing accounts once, without overriding a stored opt-out.
  Future<void> _offerExistingPremierePreference() async {
    try {
      final session=_td;
      final key=await _currentPremiereAutoJoinKey();
      if(key==null||!_valid||!identical(session,_td))return;
      final prefs=await SharedPreferences.getInstance();
      await prefs.reload();
      if(prefs.containsKey(key)||!_valid||!identical(session,_td)||!context.mounted||
          ModalRoute.of(context)?.isCurrent!=true)return;
      final choice=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>AlertDialog(
        title:const Text('MayaGram account setup'),
        content:const Text('Allow MayaGram to automatically join a Premiere video’s public or invited private Telegram channel when you tap its poster and membership is required? This adds channels to your Telegram account and may give access to their other posts. You can turn it off in Settings.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Not now')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Allow')),
        ],
      ));
      if(choice==null||!_valid||!identical(session,_td)||session.auth!='authorizationStateReady')return;
      final current=await _currentPremiereAutoJoinKey();
      if(current==key&&_valid&&identical(session,_td))await prefs.setBool(key,choice);
    }catch(_){}
  }

  void _prefillTelegramPhone() {
    final verified = FirebaseAuth.instance.currentUser?.phoneNumber;
    if (verified != null && verified.startsWith('+') && _input.text.isEmpty) {
      _input.text = verified;
    }
  }

  Future<void> _chooseTelegramPhone() async {
    if (!_valid || _busy) return;
    setState(() => _busy = true);
    try {
      final number = await const MethodChannel('mayajaal/telegram_device')
          .invokeMethod<String>('phoneHint');
      if (!_valid || !_phoneEntry || number == null) return;
      final normalized = MayaTelegramUi.phone(number, _country.dial);
      if (normalized != null) _input.text = normalized;
    } catch (_) {
      if (_valid) _communityNotice('Enter your phone number to continue.');
    } finally {
      if (_valid) setState(() => _busy = false);
    }
  }

  bool _syncingContacts = false;

  Future<List<int>> _telegramContactIds(String query, {required int limit}) async {
    final session = _td;
    final found = <int>{};
    try {
      final result = await session.request('searchContacts', {'query': query, 'limit': limit},
        const Duration(seconds: 5));
      final ids = result['user_ids'];
      if (ids is List) found.addAll(ids.whereType<int>().where((id) => id > 0));
    } catch (_) {}
    if (!_valid || !identical(session, _td) || session.auth != 'authorizationStateReady') return [];
    if (query.isEmpty) {
      try {
        final contacts = await session.request('getContacts', const {}, const Duration(seconds:5));
        if (contacts['user_ids'] is List) found.addAll((contacts['user_ids'] as List).whereType<int>().where((id)=>id>0));
      } catch (_) {}
    }
    if (!_valid || !identical(session, _td)) return [];
    final term = query.toLowerCase();
    for (final contact in session.syncedContactNames.entries) {
      if (contact.value.toLowerCase().contains(term)) found.add(contact.key);
    }
    return found.take(limit).toList();
  }

  Future<bool> _syncTelegramContacts() async {
    if (!_valid || _syncingContacts) return false;
    if (!await _communityConfirm('Sync contacts?',
        'Send your saved names and phone numbers to Telegram to find contacts.') ||
        !_valid || _syncingContacts || _state != 'authorizationStateReady') return false;
    setState(() => _syncingContacts = true);
    final session = _td;
    try {
      final permission = await Permission.contacts.request();
      if (!_valid) return false;
      if (!permission.isGranted) {
        _communityNotice('Allow contact access to sync with Telegram.');
        return false;
      }
      final rows = await const MethodChannel('mayajaal/telegram_device')
          .invokeListMethod<Map>('contacts') ?? [];
      if (!_valid || !identical(session, _td) || session.auth != 'authorizationStateReady') return false;
      final me = await session.request('getMe', const {}, const Duration(seconds: 4));
      final ownNumber = '+${(me['phone_number'] ?? '').toString().replaceAll(RegExp(r'\D'), '')}';
      final codes = _countries.where((country) => ownNumber.startsWith(country.dial)).toList()
        ..sort((a, b) => b.dial.length.compareTo(a.dial.length));
      final dial = codes.firstOrNull?.dial ?? _country.dial;
      final contactsByNumber = <String, Map<String, dynamic>>{};
      for (final row in rows) {
        final number = MayaTelegramUi.contactPhone(row['number']?.toString() ?? '', dial);
        if (number == null || number == ownNumber) continue;
        final name = String.fromCharCodes((row['name']?.toString().trim() ?? '').runes.take(64));
        contactsByNumber.putIfAbsent(number, () => {
          '@type': 'importedContact',
          'phone_number': number,
          'first_name': name.isEmpty ? 'Phone contact' : name,
          'last_name': '',
        });
      }
      final contacts = contactsByNumber.values.toList();
      final matched = <int, String>{};
      for (var i = 0; i < contacts.length; i += 500) {
        if (!_valid || !identical(session, _td) || session.auth != 'authorizationStateReady') return false;
        final batch = contacts.sublist(i, min(i + 500, contacts.length));
        final result = await session.request('importContacts', {'contacts': batch});
        matched.addAll(MayaTelegramUi.importedContactNames(batch, result['user_ids']));
      }
      if (!_valid || !identical(session, _td) || session.auth != 'authorizationStateReady') return false;
      session.syncedContactNames
        ..clear()
        ..addAll(matched);
      _communityNotice(contacts.isEmpty ? 'No phone contacts with valid numbers.' :
        matched.isEmpty ? 'Telegram found no matching contacts.' :
        'Telegram found ${matched.length} matching contacts.');
      return true;
    } catch (_) {
      if (_valid) _communityNotice('Contact sync could not finish. Try again.');
      return false;
    } finally {
      if (_valid) setState(() => _syncingContacts = false);
    }
  }

  Future<void> _showContacts() async {
    if (!_valid || _chatId != null) return;
    Future<List<Map<String,dynamic>>> people(String term) async {
      final ids=await _telegramContactIds(term,limit:60);
      final result=<Map<String,dynamic>>[];
      for(var i=0;i<ids.length;i+=10){
        if(!_valid||_chatId!=null)break;
        result.addAll(await Future.wait(ids.skip(i).take(10).map((id)async{
          try{return await _td.request('getUser',{'user_id':id},const Duration(seconds:4));}
          catch(_){return <String,dynamic>{};}
        })));
      }
      return result.where((row)=>row['id'] is int).toList();
    }
    var future=people('');
    final selected=await showModalBottomSheet<int>(
      context:context,isScrollControlled:true,showDragHandle:true,
      builder:(sheet)=>StatefulBuilder(builder:(sheet,update)=>SafeArea(
        child:Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(sheet).bottom),
          child:SizedBox(height:MediaQuery.sizeOf(sheet).height*.53,child:Column(children:[
            ListTile(title:const Text('Telegram contacts'),trailing:TextButton(onPressed:()=>Navigator.pop(sheet,-1),child:const Text('Sync contacts'))),
            Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:TextField(
              decoration:const InputDecoration(hintText:'Search contacts',prefixIcon:Icon(Icons.search)),
              onChanged:(value)=>update(()=>future=people(value.trim())),
            )),
            Expanded(child:FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(_,snapshot){
              final rows=snapshot.data??[];
              if(rows.isEmpty)return Center(child:Text(snapshot.connectionState==ConnectionState.waiting?'Finding contacts…':'No matching Telegram contacts'));
              return ListView(children:[for(final person in rows) ListTile(
                leading:const CircleAvatar(child:Icon(Icons.person_outline)),
                title:Text('${person['first_name']??''} ${person['last_name']??''}'.trim()),
                onTap:()=>Navigator.pop(sheet,person['id'] as int),
              )]);
            })),
          ])),
        ),
      )),
    );
    if(!_valid||_chatId!=null||selected==null)return;
    if(selected==-1){if(await _syncTelegramContacts()&&_valid)await _showContacts();return;}
    try{final chat=await _td.request('createPrivateChat',{'user_id':selected,'force':false});if(_valid)await _loadMessages(chat);}catch(_){_communityNotice('Telegram could not open this contact.');}
  }

  Future<Map<String, dynamic>?> _savedMessagesChat() async {
    try {
      final me = await _td.request('getMe', const {}, const Duration(seconds: 4));
      if (!_valid || me['id'] is! int) return null;
      final chat = await _td.request('createPrivateChat', {'user_id': me['id'], 'force': true},
        const Duration(seconds: 4));
      if (!_valid || chat['id'] is! int) return null;
      return {...chat, 'title': 'Saved Messages', 'maya_saved_messages': true};
    } catch (_) {
      return null;
    }
  }

  Future<void> _submit() async {
    if(!_valid||_busy)return;
    final value=_input.text.trim();
    if(value.isEmpty){setState(()=>_status=_state=='authorizationStateWaitRegistration'?'Enter your first name.':'Complete the required field to continue.');return;}
    final String type;
    final Map<String,dynamic> fields;
    final changingPhone=_editingLoginPhone && _canChangeLoginPhone;
    switch(_phoneEntry?'authorizationStateWaitPhoneNumber':_state){
      case 'authorizationStateWaitPhoneNumber':
        final number=MayaTelegramUi.phone(value,_country.dial);
        if(number==null){setState(()=>_status='Enter a valid international mobile number.');return;}
        _pendingAutoJoinChoice=_autoJoinAtLogin;
        type='setAuthenticationPhoneNumber'; fields={'phone_number':number,'settings':null};break;
      case 'authorizationStateWaitRegistration':
        if (!_acceptedTelegramTerms) return;
        final profile = MayaTelegramUi.registrationFields(value, _lastName.text);
        if (profile == null) { setState(() => _status = 'Enter a valid first and last name (up to 64 characters each).'); return; }
        type = 'registerUser';
        fields = profile;
        break;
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
    final submittingState = _state;
    setState(() { _busy = true; _status = ''; });
    try{
      await _td.request(type,fields);
      if(changingPhone && _valid && _editingLoginPhone){
        setState((){_input.clear();_editingLoginPhone=false;_status='';});
        _refreshResendTicker();
      }
    }
    catch(e){if(_valid && _state == submittingState)setState(()=>_status=e is StateError?e.message.toString():'Check your connection and try again.');}
    finally{if(_valid)setState(()=>_busy=false);}
  }

  final _chatListScroll=ScrollController();
  double _chatListOffset=0;
  int? _telegramAccountId;
  final _recentSearches=<Map<String,dynamic>>[];
  int _recentSearchRevision=0;
  String? get _searchPreferenceKey => _telegramAccountId==null?null:
      'maya.telegram.search.'+widget.uid+'.'+_telegramAccountId.toString()+'.'+(widget.groupsOnly?'owned':'all');
  Future<void> _restoreSearchPreferences() async {
    final session=_td,scope=widget.groupsOnly;
    try {
      final me=await session.request('getMe',const {},const Duration(seconds:5));
      if(!_valid||!identical(session,_td)||session.auth!='authorizationStateReady'||widget.groupsOnly!=scope||me['id'] is! int)return;
      _telegramAccountId=me['id'] as int;
      final key=_searchPreferenceKey!;
      final prefs=await SharedPreferences.getInstance();
      if(!_valid||!identical(session,_td)||key!=_searchPreferenceKey)return;
      final revision=_recentSearchRevision;
      final stored=prefs.getStringList(key+'.opened.v2')??const <String>[];
      final rows=<Map<String,dynamic>>[];
      final seen=<int>{};
      for(final raw in stored.take(30)){
        try{
          final item=jsonDecode(raw);
          if(item is Map<String,dynamic> && item['id'] is int && seen.add(item['id'] as int))rows.add(item);
        }catch(_){}
      }
      if(!_valid||key!=_searchPreferenceKey||revision!=_recentSearchRevision)return;
      setState(()=>_recentSearches..clear()..addAll(rows));
      // Legacy query strings were never opened chats; do not import them.
      await prefs.remove(key+'.recent');await prefs.remove(key+'.last');
      // TDLib's local account database provides current names and profile pictures.
      unawaited(Future.wait(rows.map((row)async{
        try{
          final fresh=await session.request('getChat',{'chat_id':row['id']},const Duration(seconds:5));
          if(!_valid||!identical(session,_td)||key!=_searchPreferenceKey||revision!=_recentSearchRevision||fresh['id']!=row['id'])return;
          final index=_recentSearches.indexWhere((item)=>item['id']==row['id']);
          if(index>=0)setState(()=>_recentSearches[index]={...row,...fresh});
        }catch(_){}
      })).then<void>((_){}));
    }catch(_){}
  }
  String _recentKind(Map<String,dynamic> chat){
    final type=chat['type'];
    if(chat['maya_recent_kind']=='Bot'||chat['maya_official_bot']!=null||_botChats.contains(chat['id']))return 'Bot';
    if(type is Map && type['is_channel']==true)return 'Channel';
    if(MayaTelegramUi.isGroupChat(chat))return 'Group';
    return 'Contact';
  }
  Future<void> _persistOpenedSearches(String key,int revision) async {
    // Store identifiers and minimal display metadata only, never messages or photo paths.
    final stored=_recentSearches.take(30).map((row)=>jsonEncode({
      'id':row['id'],'title':row['title'],'type':row['type'],
      'maya_recent_kind':_recentKind(row),
    })).toList();
    final prefs=await SharedPreferences.getInstance();
    if(!_valid||key!=_searchPreferenceKey||revision!=_recentSearchRevision||_state!='authorizationStateReady')return;
    await prefs.setStringList(key+'.opened.v2',stored);
  }
  Future<void> _rememberOpenedSearch(Map<String,dynamic> chat) async {
    final key=_searchPreferenceKey,id=chat['id'];
    if(!_valid||key==null||id is! int||_state!='authorizationStateReady')return;
    final revision=++_recentSearchRevision;
    final prior=_recentSearches.where((row)=>row['id']==id).firstOrNull;
    final row=<String,dynamic>{...?prior,...chat};
    row['maya_recent_kind']=_recentKind(row);
    setState((){
      _recentSearches.removeWhere((item)=>item['id']==id);
      _recentSearches.insert(0,row);
      if(_recentSearches.length>30)_recentSearches.removeLast();
    });
    await _persistOpenedSearches(key,revision);
  }
  Future<void> _clearSearchHistory() async {
    final key=_searchPreferenceKey;
    if(!_valid)return;
    final revision=++_recentSearchRevision;
    setState(()=>_recentSearches.clear());
    if(key!=null)await _persistOpenedSearches(key,revision);
  }
  Widget _recentSearchTile(Map<String,dynamic> chat){
    final title=chat['title']?.toString()??'Chat',kind=_recentKind(chat);
    final photo=chat['photo'];
    final fallback=CircleAvatar(radius:25,backgroundColor:AppThemes.kGreen.withValues(alpha:.14),
      child:Text(title.trim().isEmpty?'?':title.trim().characters.first.toUpperCase(),
        style:const TextStyle(color:AppThemes.kGreen,fontSize:20,fontWeight:FontWeight.w700)));
    return ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:5),
      leading:ClipOval(child:_image(photo is Map&&photo['small'] is Map?photo['small'] as Map:null,fallback,width:50,height:50)),
      title:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700)),
      subtitle:Text(kind,style:const TextStyle(color:Colors.white54,fontSize:13)),
      trailing:const Icon(Icons.chevron_right,color:Colors.white38),
      onTap:_browseBusy?null:()=>unawaited(_loadMessages(chat)));
  }
  void _restoreChatListScroll(){
    WidgetsBinding.instance.addPostFrameCallback((_){
      if(!_valid||_chatId!=null||!_chatListScroll.hasClients)return;
      _chatListScroll.jumpTo(_chatListOffset.clamp(0.0,_chatListScroll.position.maxScrollExtent).toDouble());
    });
  }
  final _chatScroll = ScrollController();
  final _viewportKey = GlobalKey();
  final _postKeys = <int, GlobalKey>{};
  final _pendingPosts = <int, Map<String, dynamic>>{};
  final _historyPatches = <int, Map<String,dynamic>>{};
  final _chatPatches = <int, Map<String,dynamic>>{};
  void _rememberChatPatch(int id, Map<String,dynamic> patch) {
    if(!_browseBusy)return;
    _chatPatches[id]={...?_chatPatches[id],...patch};
    while(_chatPatches.length>300) {_chatPatches.remove(_chatPatches.keys.first);}
  }
  Map<String,dynamic> _withChatPatch(Map<String,dynamic> chat) => {...chat,...?_chatPatches[chat['id']]};
  void _rememberHistoryPatch(int id, Map<String,dynamic> patch) {
    if(!_browseBusy)return;
    _historyPatches[id]={...?_historyPatches[id],...patch};
    while(_historyPatches.length>500) {_historyPatches.remove(_historyPatches.keys.first);}
  }
  Timer? _saveReadTimer;
  bool _resumedHistory = false;
  int _unreadOnResume = 0;

  String _positionKey(int chat) => 'maya.telegram.position.${widget.uid}.$chat';

  void _rememberVisiblePost() {
    final chat = _chatId;
    if (!_valid || chat == null || !_chatScroll.hasClients || _browseBusy) return;
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    final top = viewport.localToGlobal(Offset.zero).dy;
    final focus = top + viewport.size.height * .55;
    int? best;
    var distance = double.infinity;
    for (final entry in _postKeys.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y >= top + viewport.size.height || y + box.size.height <= top) continue;
      final delta = (y + box.size.height / 2 - focus).abs();
      if (delta < distance) { best = entry.key; distance = delta; }
    }
    final visible = best;
    final lastSeen = _chatScroll.offset <= 24 && !_resumedHistory ? 0 : visible;
    if (lastSeen == null) return;
    unawaited(SharedPreferences.getInstance().then((prefs) => prefs.setInt(_positionKey(chat), lastSeen)));
    if (visible != null) {
      unawaited(_td.request('viewMessages', {'chat_id': chat, 'message_ids': [visible],
        'source': {'@type': 'messageSourceChatHistory'}, 'force_read': false}).then<void>((_) {}, onError: (Object _) {}));
    }
  }

  void _rememberAfterScroll() {
    _saveReadTimer?.cancel();
    _saveReadTimer = Timer(const Duration(milliseconds: 350), _rememberVisiblePost);
  }

  Future<void> _jumpToLatest() async {
    final chat = _chatId;
    if (!_valid || chat == null || _browseBusy) return;
    if (_resumedHistory) {
      setState(() {
        _messages = _pendingPosts.values.toList()..sort((a,b)=>(b['id'] as int).compareTo(a['id'] as int));
        _olderCursor = null;
        _hasOlderMessages = false;
        _pendingPosts.clear();
        _resumedHistory = false;
        _unreadOnResume = 0;
      });
      if (_chatScroll.hasClients) _chatScroll.jumpTo(0);
      await _loadMessages(_activeChat, latest: true);
    } else if (_pendingPosts.isNotEmpty) {
      setState(() {
        final ids = _pendingPosts.keys.toSet();
        _messages = [..._pendingPosts.values, ..._messages.where((post) => !ids.contains(post['id']))]
          ..sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
        _pendingPosts.clear();
      });
    }
    if (_valid && _chatId == chat && _chatScroll.hasClients) {
      _chatScroll.jumpTo(0);
      _rememberAfterScroll();
    }
  }

  void _onMessageUpdate(Map<String,dynamic> update){
    if (!_valid) return;
    final changed = update['chat_id'];
    if (const {'updateChatLastMessage', 'updateChatReadInbox'}.contains(update['@type'])) {
      final patch=<String,dynamic>{if(update.containsKey('last_message')) 'last_message':update['last_message'],if(update.containsKey('unread_count')) 'unread_count':update['unread_count']};
      if(changed is int)_rememberChatPatch(changed,patch);
      setState(() {
        if(changed==_chatId)_activeChat={..._activeChat,...patch};
        for (final list in [_chats, _searchResults]) {
          final index = list.indexWhere((chat) => chat['id'] == changed);
          if (index >= 0) list[index] = {...list[index],
            if (update.containsKey('last_message')) 'last_message': update['last_message'],
            if (update.containsKey('unread_count')) 'unread_count': update['unread_count'],
          };
        }
      });
      return;
    }
    final kind=update['@type'];
    if(kind=='updateChatPhoto'||kind=='updateChatTitle'){
      final field=kind=='updateChatPhoto'?'photo':'title';
      if(changed is! int || !update.containsKey(field))return;
      _rememberChatPatch(changed,{field:update[field]});
      setState((){
        for(final list in [_chats,_searchResults]){
          final index=list.indexWhere((chat)=>chat['id']==changed);
          if(index>=0)list[index]={...list[index],field:update[field]};
        }
        if(changed==_chatId){
          _activeChat={..._activeChat,field:update[field]};
          if(field=='title')_chatTitle=update[field]?.toString()??_chatTitle;
        }
      });
      return;
    }
    if (_chatId == null) return;
    if (update['chat_id'] == _chatId) {
      final event = update['@type'];
      if (event == 'updateMessageInteractionInfo' || event == 'updateMessageEdited') {
        final field = event == 'updateMessageEdited' ? 'edit_date' : 'interaction_info';
        final id=update['message_id'];
        if(id is! int)return;
        _rememberHistoryPatch(id,{field:update[field]});
        final index = _messages.indexWhere((row) => row['id'] == id);
        setState(() {
          if(index>=0)_messages[index]={..._messages[index],field:update[field]};
          final pending=_pendingPosts[id];
          if(pending!=null)_pendingPosts[id]={...pending,field:update[field]};
        });
        return;
      }
    }
    if(update['chat_id']==_chatId&&update['@type']=='updateMessageContent'&&update['new_content'] is Map){
      final id=update['message_id'];
      if(id is! int)return;
      _rememberHistoryPatch(id,{'content':update['new_content']});
      final index=_messages.indexWhere((m)=>m['id']==id);
      setState(() {
        if(index>=0)_messages[index]={..._messages[index],'content':update['new_content']};
        final pending=_pendingPosts[update['message_id']];
        if(pending!=null)_pendingPosts[update['message_id'] as int]={...pending,'content':update['new_content']};
      });
      return;
    }
    if(update['chat_id']==_chatId&&update['@type']=='updateDeleteMessages'&&update['is_permanent']==true&&update['message_ids'] is List){
      final ids = (update['message_ids'] as List).whereType<int>().toSet();
      setState(() => _removeDeletedPosts(ids));
      if (_messages.isEmpty && !_browseBusy && !_manageBusy) unawaited(_loadMessages(_activeChat));
      return;
    }
    if (update['@type'] == 'updatePoll' && update['poll'] is Map) {
      final poll = update['poll'] as Map;
      final index = _messages.indexWhere((row) {
        final content = row['content'];
        return content is Map && content['poll'] is Map && content['poll']['id'] == poll['id'];
      });
      if (index >= 0) setState(() {
        _messages[index] = {..._messages[index], 'content': {..._messages[index]['content'] as Map, 'poll': poll}};
      });
      return;
    }
    final message=update['message'];
    if(!_valid||_chatId==null||message is! Map<String,dynamic>||message['chat_id']!=_chatId||message['id'] is! int)return;
    final mid=message['id'] as int;
    if(_deletedPosts.contains(mid)||_td.deletedIn(_chatId!).contains(mid))return;
    _rememberHistoryPatch(mid,message);
    if (update['@type'] == 'updateNewMessage' && message['is_outgoing'] != true &&
        (_resumedHistory || (_chatScroll.hasClients && _chatScroll.offset > 24))) {
      setState(() => _pendingPosts[message['id'] as int] = message);
      return;
    }
    setState((){
      final old=update['old_message_id'];
      if(old is int&&old!=mid){_deletedPosts.add(old);_pendingPosts.remove(old);_historyPatches.remove(old);}
      _pendingPosts.remove(mid);
      _messages.removeWhere((m)=>m['id']==mid||(old is int&&m['id']==old));
      _messages.insert(0,message);
      _messages.sort((a,b)=>(b['id'] as int).compareTo(a['id'] as int));
      if(update['@type']=='updateMessageSendFailed')_status='Telegram could not deliver a message.';
    });
  }
  @override void didUpdateWidget(covariant MayaTelegramNativeScreen oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.groupsOnly!=widget.groupsOnly&&_browse&&_state=='authorizationStateReady'){
      _search.clear();_recentSearchRevision++;_recentSearches.clear();_searchResults=[];_searchGeneration++;_searchDebounce?.cancel();_searching=false;_searchPage=false;_chatListOffset=0;_searchFocus.unfocus();
      if(!_sending&&!_picking&&!_manageBusy&&!_browseBusy)unawaited(()async{await _restoreSearchPreferences();if(_valid)await _loadChats();}());
    }
  }
  Future<void> _loadChats({bool force=false}) async {
    if(!_valid||_browseBusy||_sending)return;
    final ownedOnly=widget.groupsOnly;
    _chatPatches.clear();
    final previous=_chatId;
    _rememberVisiblePost();
    widget.onChatVisibilityChanged?.call(_searchPage);
    _canJoinChat=false;_canLeaveChat=false;_chatAdsEligible=false;
    _clearPostEditor();
    _selectedPosts.clear();
    setState((){_replyTo=null;_browseBusy=true;_status='';_chatId=null;_messages=[];_isChannelChat=false;_isGroupChat=false;_canWriteChat=true;});
    try{
      if (previous != null) {
        try { await _td.request('closeChat', {'chat_id': previous}, const Duration(seconds: 3)); } catch (_) {}
        if (!force && _chats.isNotEmpty && _loadedOwnedOnly == ownedOnly) return;
      }

      final chatIds=<int>{};
      _ownedBotChats.clear();
      final saved = ownedOnly ? null : await _savedMessagesChat();
      if (!_valid || widget.groupsOnly != ownedOnly) return;
      if (saved != null) {
        setState(() => _chats = [saved, ..._chats.where((row) => row['id'] != saved['id'])]);
      }
      await Future.wait(['chatListMain','chatListArchive'].map((list) async {
        try{
          await _td.request('loadChats',{'chat_list':{'@type':list},'limit':100},const Duration(seconds:10));
        }catch(_){}
        if(!_valid)return;
        try{
          final result=await _td.request('getChats',{'chat_list':{'@type':list},'limit':100});
          final ids=result['chat_ids'];
          if(ids is List)chatIds.addAll(ids.whereType<int>());
        }catch(_){}
      }));
      if (ownedOnly && _valid) {
        try {
          final owned = await _td.request('getOwnedBots', const {}, const Duration(seconds: 8));
          final users = owned['user_ids'];
          if (users is List) {
            final ids = users.whereType<int>().toList();
            for (var index = 0; index < ids.length && _valid; index += 12) {
              await Future.wait(ids.skip(index).take(12).map((user) async {
                try {
                  final chat = await _td.request('createPrivateChat', {'user_id': user, 'force': false},
                    const Duration(seconds: 5));
                  final id = chat['id'];
                  if (id is int) {
                    _ownedBotChats.add(id);
                    _botChats.add(id);
                    chatIds.add(id);
                  }
                } catch (_) {}
              }));
            }
          }
        } catch (_) {}
      }
      if(!_valid || widget.groupsOnly != ownedOnly)return;
      final chats=<Map<String,dynamic>>[if (saved != null) saved];
      chatIds.remove(saved?['id']);
      final allIds=chatIds.toList();
      for(var i=0;i<allIds.length;i+=12){
        if(!_valid)return;
        final batch=await Future.wait(allIds.skip(i).take(12).map((id)async{
          try {
            final chat = await _td.request('getChat', {'chat_id': id}, const Duration(seconds: 8));
            final type = chat['type'];
            if (!ownedOnly || type is Map && type['@type'] == 'chatTypePrivate') {
              if (type is Map && type['@type'] == 'chatTypePrivate' && type['user_id'] is int) {
                try {
                  final user = await _td.request('getUser', {'user_id': type['user_id']}, const Duration(seconds: 3));
                  final bot = user['type'];
                  if (bot is Map && bot['@type'] == 'userTypeBot') {
                    _botChats.add(id);
                    if (bot['can_be_edited'] == true) _ownedBotChats.add(id);
                  }
                } catch (_) {}
              }
              return !ownedOnly || _ownedBotChats.contains(id) ? chat : null;
            }
            if (!MayaTelegramUi.isGroupChat(chat) || type is! Map) return null;
            final isSupergroup = type['@type'] == 'chatTypeSupergroup';
            final group = await _td.request(isSupergroup ? 'getSupergroup' : 'getBasicGroup',
                isSupergroup ? {'supergroup_id': type['supergroup_id']} : {'basic_group_id': type['basic_group_id']},
                const Duration(seconds: 8));
            final status = group['status'];
            final owned = status is Map &&
                status['@type'] == 'chatMemberStatusCreator' && status['is_member'] == true;
            _ownedChannels[id] = owned;
            return owned ? chat : null;
          } catch (_) { return null; }
        }));
        chats.addAll(batch.whereType<Map<String,dynamic>>());
        if(!_valid || widget.groupsOnly != ownedOnly)return;
        setState(()=>_chats=chats.map(_withChatPatch).toList());
      }
      _loadedOwnedOnly = ownedOnly;
      if (ownedOnly) {
        setState(() => _chats = chats.map(_withChatPatch).toList());
        return;
      }
      final featured = await Future.wait(_officialBots.map((username) async {
        try {
          final chat = await _td.request('searchPublicChat', {'username': username},
            const Duration(seconds: 5));
          if (chat['id'] is int) return {...chat, 'maya_official_bot': username};
        } catch (_) {}
        return null;
      }));
      final official = featured.whereType<Map<String, dynamic>>();
      final idsSeen=official.map((chat)=>chat['id']).toSet();
      if (_valid && widget.groupsOnly == ownedOnly) {
        setState(() => _chats = [
          if (saved != null) _withChatPatch(saved),
          ...official.map(_withChatPatch),
          ...chats.where((chat) => chat['maya_saved_messages'] != true && !idsSeen.contains(chat['id'])).map(_withChatPatch),
        ]);
      }
    }catch(_){if(_valid)setState(()=>_status='Unable to load chats. Use refresh to retry.');}
    finally {
      if (_valid) {
        _chatPatches.clear();
        setState(() => _browseBusy = false);
        if(previous!=null){
          if(_searchPage){WidgetsBinding.instance.addPostFrameCallback((_){if(_valid&&_searchPage&&_chatId==null&&_searchListScroll.hasClients)_searchListScroll.jumpTo(_searchListOffset.clamp(0.0,_searchListScroll.position.maxScrollExtent).toDouble());});}
          else {_restoreChatListScroll();}
        }
        if (widget.groupsOnly != ownedOnly) unawaited(_loadChats());
      }
    }
  }
  final _deletedPosts = <int>{};
  int? _olderCursor;

  void _removeDeletedPosts(Set<int> ids) {
    _deletedPosts.addAll(ids);
    _historyPatches.removeWhere((id,_)=>ids.contains(id));
    if (ids.contains(_olderCursor)) _olderCursor = null;
    if (_editingPost != null && ids.contains(_editingPost)) _clearPostEditor();
    _selectedPosts.removeAll(ids);
    _postKeys.removeWhere((id, _) => ids.contains(id));
    _pendingPosts.removeWhere((id, _) => ids.contains(id));
    _messages.removeWhere((post) => ids.contains(post['id']));
    if (_olderCursor == null && _messages.isNotEmpty) _olderCursor = _messages.last['id'] as int;
  }

  Future<void> _forwardSelectedPosts() async {
    final chat = _chatId;
    final selection = _selectedPosts.toList();
    if (!_valid || chat == null || selection.isEmpty) return;
    final rows = _messages.where((row) => selection.contains(row['id'])).toList();
    if (rows.isEmpty) return;
    await _forwardPost(chat, rows.first['id'] as int, rows.first,
      selectedIds: rows.map((row) => row['id'] as int).toList());
  }

  Future<void> _loadMessages(Map<String,dynamic> chat, {bool older=false, bool latest=false}) async {
    if(!_valid||_browseBusy||_sending||chat['id'] is! int)return;
    final id=chat['id'] as int,previous=_chatId;
    final openedFromSearch=previous==null&&_searchPage&&!older&&!latest;
    if(previous==null){
      if(_searchPage){
        if(_searchListScroll.hasClients)_searchListOffset=_searchListScroll.offset;
        _searchFocus.unfocus();
        
      }else if(_chatListScroll.hasClients){_chatListOffset=_chatListScroll.offset;}
    }
    final switching=previous!=id;
    _historyPatches.clear();_chatPatches.clear();
    if (switching) {
      _rememberVisiblePost();
      _pendingPosts.clear();
      _deletedPosts.clear();_deletedPosts.addAll(_td.deletedIn(id));
      _olderCursor = null;
      _postKeys.clear();
      _resumedHistory = false;
      _unreadOnResume = 0;
    }
    if(switching){_activeChat=chat;_chatMemberCount=0;_clearPostEditor();_selectedPosts.clear();_replyTo=null;_botUserId=null;_botCommands=const [];_botMenuUrl=null;_botMenuTitle='Menu';_canJoinChat=false;_canLeaveChat=false;_chatAdsEligible=false;}
    if(older&&(_chatId!=id||!_hasOlderMessages))return;
    final cursor=older?(_olderCursor ?? (_messages.isEmpty ? 0 : _messages.last['id'])):0;
    if(cursor is! int)return;
    final keepReading = !switching && !older && !latest &&
        (_resumedHistory || (_chatScroll.hasClients && _chatScroll.offset > 24));
    widget.onChatVisibilityChanged?.call(true);
    setState((){_browseBusy=true;_loadingOlder=older;_chatId=id;_chatTitle=chat['title']?.toString()??'Chat';
      if(switching){_messages=[];_hasOlderMessages=false;_isChannelChat=false;_isGroupChat=false;_canWriteChat=false;}_status='';});
    try{
      if(switching){
        if(previous!=null){try{await _td.request('closeChat',{'chat_id':previous});}catch(_){}}
        try{await _td.request('openChat',{'chat_id':id});}catch(_){}
        Map<String,dynamic> actual=chat;
        try{
          final fresh=await _td.request('getChat',{'chat_id':id},const Duration(seconds:5));
          if(fresh['id']==id)actual={...chat,...fresh};
        }catch(_){}
        if(!_valid||_chatId!=id)return;
        setState(() {
          actual=_withChatPatch(actual);
          _activeChat=actual;
          _chatTitle=actual['title']?.toString()??_chatTitle;
          final index=_chats.indexWhere((row)=>row['id']==id);
          if(index>=0)_chats[index]={..._chats[index],...actual};
        });
        if(openedFromSearch)unawaited(_rememberOpenedSearch(actual));
        final type=actual['type'];
        final chatTitle=(actual['title']??'').toString();
        // Do not monetize Telegram chats flagged as restricted or obviously adult.
        final restricted=actual['restriction_reason'];
        _chatAdsEligible=actual['has_protected_content']!=true&&actual['is_sensitive_content']!=true&&
          (restricted==null||restricted is String&&restricted.isEmpty||restricted is List&&restricted.isEmpty)&&
          !RegExp(r'(?:adult|18\s*\+|\bnsfw\b|\bxxx\b|\bporn\b|\bmms\b)',caseSensitive:false).hasMatch(chatTitle);
        if(_valid&&_chatId==id)setState((){_isGroupChat=MayaTelegramUi.isGroupChat(actual);_canWriteChat=type is Map&&type['is_channel']!=true&&(actual['permissions'] is! Map||actual['permissions']['can_send_basic_messages']==true);});
        if(type is Map&&type['@type']=='chatTypePrivate'&&type['user_id'] is int){
          try{final user=await _td.request('getUser',{'user_id':type['user_id']});
            if (_valid && _chatId == id && user['type'] is Map && user['type']['@type'] == 'userTypeBot') {
              final bot = type['user_id'] as int;
              setState(() => _botUserId = bot);
              unawaited(_loadBotCommands(id, bot));
            }
          }catch(_){}
        }
        if(type is Map&&MayaTelegramUi.isGroupChat(actual)){
          final channel=type['is_channel']==true;
          if(_valid)setState((){_isChannelChat=channel;_canWriteChat=false;});
          try{
            final info=type['@type']=='chatTypeSupergroup'
              ?await _td.request('getSupergroup',{'supergroup_id':type['supergroup_id']})
              :await _td.request('getBasicGroup',{'basic_group_id':type['basic_group_id']});
            if (_valid && _chatId == id && info['member_count'] is int) {
              setState(() => _chatMemberCount = info['member_count'] as int);
            }
            final status=info['status'];
            if(_valid&&_chatId==id&&status is Map){
              final role=status['@type'];
              final member=role=='chatMemberStatusMember'||role=='chatMemberStatusAdministrator'||role=='chatMemberStatusCreator'||(role=='chatMemberStatusRestricted'&&status['is_member']==true);
              final rights=status['rights'];
              final permissions=actual['permissions'];
              setState((){
                _canJoinChat=role=='chatMemberStatusLeft';
                 _canLeaveChat=member&&role!='chatMemberStatusCreator';
                _canWriteChat=member&&(channel
                  ?role=='chatMemberStatusCreator'||(role=='chatMemberStatusAdministrator'&&rights is Map&&rights['can_post_messages']==true)
                  :role=='chatMemberStatusCreator'||role=='chatMemberStatusAdministrator'||(role=='chatMemberStatusRestricted'
                    ?status['permissions'] is Map&&status['permissions']['can_send_basic_messages']==true
                    :permissions is Map&&permissions['can_send_basic_messages']==true));
              });
            }
          }catch(_){}
        }
      }
      final collected = <Map<String, dynamic>>[];
      final seen=<int>{};
      var from=cursor, emptyReads=0;
      var reachedEnd=false;
      int? saved;
      if (switching) {
        saved = (await SharedPreferences.getInstance()).getInt(_positionKey(id));
        if (!_valid || _chatId != id) return;
        if (saved != null && saved > 0) {
          try {
            final message = await _td.request('getMessage', {'chat_id': id, 'message_id': saved},
              const Duration(seconds: 4));
            if (!_valid || _chatId != id) return;
            if (message['id'] == saved) {
              from = saved;
              collected.add(message);
              seen.add(saved);
              _resumedHistory = true;
              final unread = _activeChat['unread_count'];
              _unreadOnResume = unread is int ? unread : 0;
            }
          } catch (_) {}
        }
      }
      void merge(List<Map<String, dynamic>> rows) {
        final byId = <int, Map<String, dynamic>>{
          for (final item in _messages) if (item['id'] is int) item['id'] as int: item,
        };
        final newest = _messages.firstOrNull?['id'];
        for (final item in rows) {
          final messageId = item['id'] as int;
          if (_deletedPosts.contains(messageId)||_td.deletedIn(id).contains(messageId)) continue;
          final current={...item,...?_historyPatches[messageId]};
          if (keepReading && newest is int && messageId > newest && !byId.containsKey(messageId)) {
            _pendingPosts.putIfAbsent(messageId, () => current);
          } else {
            byId[messageId] = current;
          }
        }
        _messages = byId.values.toList()..sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
      }

      for (var attempt = 0; attempt < 5 && collected.length < 35; attempt++) {
        final data = await _td.request('getChatHistory', {
          'chat_id': id, 'from_message_id': from, 'offset': 0, 'limit': 50, 'only_local': false,
        }, const Duration(seconds: 8));
        if(!_valid||_chatId!=id)return;
        final messages=data['messages'];
        if(messages is! List)throw StateError('Invalid chat history');
        final next=messages.whereType<Map<String,dynamic>>().where((m){
          final mid=m['id'];return mid is int&&mid>0&&(from==0||mid<from)&&seen.add(mid);
        }).toList();
        if (next.isEmpty) {
          if(messages.isEmpty){reachedEnd=true;break;}
          if(++emptyReads>=2)break;
          await Future<void>.delayed(const Duration(milliseconds:500));
          continue;
        }
        emptyReads=0;
        collected.addAll(next);
        if (_valid && _chatId == id) setState(() => merge(next));
        from=next.map((m)=>m['id'] as int).reduce((a,b)=>a<b?a:b);
      }
      if(!_valid||_chatId!=id)return;
      setState((){
        merge(collected);
        if (from > 0 && (_olderCursor == null || from < _olderCursor!)) _olderCursor = from;
        _hasOlderMessages=!reachedEnd&&(collected.isNotEmpty||(_messages.isNotEmpty&&_hasOlderMessages));
        if(_messages.isEmpty)_status='No posts returned by Telegram. Pull down to refresh.';
      });
    }catch(_){if(_valid)setState(()=>_status='Messages unavailable. Check your Telegram access and refresh.');}
    finally {
      if (_valid) {
        _historyPatches.clear();_chatPatches.clear();
        setState(() { _browseBusy = false; _loadingOlder = false; });
        if (switching) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_valid && _chatId == id && _chatScroll.hasClients) _chatScroll.jumpTo(0);
          });
        }
      }
    }
  }
  Future<void> _loadBotCommands(int chat, int bot) async {
    try {
      final info = await _td.request('getUserFullInfo', {'user_id': bot});
      final botInfo = info['bot_info'];
      final commands = botInfo is Map ? botInfo['commands'] : info['commands'];
      final button = botInfo is Map ? botInfo['menu_button'] : null;
      final url = button is Map ? Uri.tryParse(button['url']?.toString() ?? '') : null;
      if (!_valid || _chatId != chat || _botUserId != bot) return;
      setState(() {
        _botCommands = commands is List ? commands.whereType<Map>().where((command) =>
          RegExp(r'^[a-zA-Z0-9_]{1,32}$').hasMatch(command['command']?.toString() ?? '')).toList() : [];
        _botMenuUrl = url != null && url.scheme == 'https' && url.host.isNotEmpty && url.userInfo.isEmpty ? url : null;
        final label = button is Map ? button['text']?.toString() ?? '' : '';
        _botMenuTitle = label.isEmpty || label.length > 15 ? 'Menu' : label;
      });
    } catch (_) {}
  }

  Future<void> _showBotCommands() async {
    final chat = _chatId;
    final selected = await showModalBottomSheet<String>(context: context, isScrollControlled: true,
      backgroundColor: Colors.transparent, builder: (sheet) => DraggableScrollableSheet(
        expand: false, initialChildSize: .29, minChildSize: .2, maxChildSize: .73,
        builder: (panel, controller) => Material(
          color: Theme.of(panel).colorScheme.surfaceContainerHigh,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SafeArea(top: false, child: ListView.builder(
            controller: controller, itemCount: _botCommands.length + 1,
            itemBuilder: (_, index) {
              if (index == 0) return Center(child: Container(width: 32, height: 4,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(color: Theme.of(panel).colorScheme.outline,
                  borderRadius: BorderRadius.circular(4))));
              final item = _botCommands[index - 1];
              final command = '/${item['command']}';
              final description = item['description']?.toString() ?? '';
              return ListTile(dense: true,
                leading: const Icon(Icons.terminal_rounded,color:AppThemes.kGreen),
                title: Text(command,style:const TextStyle(fontWeight:FontWeight.w700)),
                subtitle: description.isEmpty ? null : Text(description),
                onTap: () => Navigator.pop(sheet, command));
            }),
          )),
        ));
    if (selected != null && _valid && _chatId == chat && !_sending && _editingPost == null) {
      final formatted = await _formatted(selected);
      if (_valid && _chatId == chat) await _sendContent({'@type':'inputMessageText','text':formatted});
    }
  }

  void _insertBotCommand(String command) {
    _compose.value = TextEditingValue(text: command,
        selection: TextSelection.collapsed(offset: command.length));
  }

  String _messageText(Map<String,dynamic> message){
    final content=message['content'];
    if(content is! Map)return '';
    final text=content['text']??content['caption'];
    return text is Map ? (text['text']?.toString()??'') : '';
  }
  bool _isVideo(Map<String,dynamic> message){
    return _videoMedia(message)!=null;
  }
  int _videoOpenGeneration = 0;

  Future<void> _closeVideo() async {
    _videoOpenGeneration++;
    final range = _range;
    _range = null;
    if (_valid) setState(() { _opening = false; _status = ''; _premierePreparedPlayer=null;_premierePreparedPoster=null; });
    await range?.close();
    await _closeEditionRanges();
  }
  Future<Map<String,dynamic>> _formatted(String text)async{
    try{
      final result=await _td.request('getTextEntities',{'text':text},const Duration(seconds:4));
      if(result['entities'] is List)return {'@type':'formattedText','text':text,'entities':result['entities']};
    }catch(_){}
    return {'@type':'formattedText','text':text,'entities':[]};
  }

  Future<void> _expandComposer() async {
    final chat = _chatId;
    if (!_valid || chat == null || _sending) return;
    final original = _compose.text;
    final editing = _editingPost;
    var draft = original;
    final text = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (page) =>
      Scaffold(
        appBar: AppBar(title: Text(_editingCaption ? 'Edit caption' : 'Message draft'), actions: [
          TextButton(onPressed: () => Navigator.pop(page, draft), child: const Text('Done')),
        ]),
        body: SafeArea(child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: TextFormField(
            initialValue: original,
            autofocus: true,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            decoration: const InputDecoration(hintText: 'Write a message'),
            onChanged: (value) => draft = value,
          ),
        )),
      )));
    if (text != null && _valid && _chatId == chat && _editingPost == editing) {
      _compose.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    }
  }

  Future<void> _sendOptions() async {
    final chat = _chatId;
    if (!_valid || chat == null || _compose.text.trim().isEmpty) return;
    final action = await showModalBottomSheet<String>(context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.notifications_off_outlined), title: const Text('Send without sound'),
          onTap: () => Navigator.pop(sheet, 'silent')),
        ListTile(leading: const Icon(Icons.schedule), title: const Text('Schedule message'),
          onTap: () => Navigator.pop(sheet, 'schedule')),
      ])));
    if (!_valid || _chatId != chat || action == null) return;
    DateTime? scheduled;
    if (action == 'schedule') {
      final now = DateTime.now();
      final date = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 365)));
      if (!_valid || _chatId != chat || date == null) return;
      final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
      if (!_valid || _chatId != chat || time == null) return;
      scheduled = DateTime(date.year, date.month, date.day, time.hour, time.minute);
      if (!scheduled.isAfter(DateTime.now())) { _communityNotice('Choose a future time.'); return; }
    }
    await _sendText(options: {'@type': 'messageSendOptions', 'disable_notification': action == 'silent',
      if (scheduled != null) 'scheduling_state': {'@type': 'messageSchedulingStateSendAtDate',
        'send_date': scheduled.millisecondsSinceEpoch ~/ 1000}});
  }

  Future<void> _sendText({Map<String, dynamic>? options})async{
    final text=_compose.text.trim(),id=_chatId;
    if((text.isEmpty&&!_editingCaption)||_sending||!_valid)return;
    final formatted=await _formatted(text);
    if (!_valid || _chatId != id) return;
    final editing = _editingPost;
    if (editing != null) {
      setState(() => _sending = true);
      try {
        final caption = _editingCaption;
        final old = _messages.where((row) => row['id'] == editing).firstOrNull;
        final body = old?['content'];
        final updated = await _td.request(caption ? 'editMessageCaption' : 'editMessageText', {
          'chat_id': id, 'message_id': editing,
          if (old?['reply_markup'] is Map) 'reply_markup': old!['reply_markup'],
          if (caption) ...{'caption': formatted,
            'show_caption_above_media': body is Map && body['show_caption_above_media'] == true}
          else 'input_message_content': {'@type': 'inputMessageText', 'text': formatted},
        });
        if (updated['@type'] != 'message' || updated['id'] != editing) throw StateError('Edit not confirmed');
        if (_valid && _chatId == id) setState(() { final index=_messages.indexWhere((row)=>row['id']==editing); if(index>=0)_messages[index]=updated; _clearPostEditor(); });
      } catch (_) {
        _communityNotice('Telegram could not save this edit.');
      } finally {
        if (_valid) setState(() => _sending = false);
      }
      return;
    }
    await _sendContent({'@type':'inputMessageText','text':formatted},clearText:text,options:options);
  }
  Future<void> _sendContent(Map<String,dynamic> content,{String? clearText,int? replyTo, Map<String, dynamic>? options})async{
    final id=_chatId,replyId=replyTo??_replyTo?['id'];
    if(!_valid||id==null||_sending||widget.videosOnly||!_canWriteChat)return;
    setState(()=>_sending=true);
    try{
      final message=await _td.request('sendMessage',{'chat_id':id,
        if(replyId is int)'reply_to':{'@type':'inputMessageReplyToMessage','message_id':replyId},
        if (options != null) 'options': options,
        'input_message_content':content},const Duration(seconds:45));
      if(!_valid||_chatId!=id)return;
      if(message['@type']!='message')throw StateError('Telegram did not accept message');
      setState((){
        if(clearText!=null&&_compose.text.trim()==clearText)_compose.clear();
        _replyTo=null;
        if(message['@type']=='message'&&message['scheduling_state']==null&&!_messages.any((m)=>m['id']==message['id']))_messages.insert(0,message);
        _status='';
      });
    }catch(_){if(_valid&&_chatId==id)setState(()=>_status='Message not sent. Check chat permissions or connection.');}
    finally{if(_valid)setState(()=>_sending=false);}
  }
  Future<void> _attach()async{
    final id=_chatId;
    if(!_valid||id==null||_sending||_picking||!_canWriteChat)return;
    setState(()=>_picking=true);
    try{
      final mode=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ListTile(leading:const Icon(Icons.photo_outlined),title:const Text('Photo'),onTap:()=>Navigator.pop(ctx,'photo')),
        ListTile(leading:const Icon(Icons.videocam_outlined),title:const Text('Video'),onTap:()=>Navigator.pop(ctx,'video')),
        ListTile(leading:const Icon(Icons.attach_file),title:const Text('Document · original file'),onTap:()=>Navigator.pop(ctx,'document')),
        if (_isGroupChat) ListTile(leading: const Icon(Icons.poll_outlined), title: const Text('Poll'),
          onTap: () => Navigator.pop(ctx, 'poll')),
      ])));
      if(!_valid||_chatId!=id||mode==null)return;
      if (mode == 'poll') { await _createPoll(id); return; }
      final picked=await FilePicker.platform.pickFiles(type:mode=='photo'?FileType.image:mode=='video'?FileType.video:FileType.any,allowMultiple:false,withData:false);
      if(!_valid||_chatId!=id||picked==null||picked.files.isEmpty)return;
      final file=picked.files.single,p=file.path;
      if(p==null||!await File(p).exists())return;
      if(!_valid||_chatId!=id)return;
      final draft = _compose.text;
      var caption = draft;
      String? cover;
      final allowed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (sheet) => StatefulBuilder(builder: (sheet, update) =>
          Scaffold(appBar: AppBar(title: Text(_isChannelChat ? 'Publish attachment' : 'Send attachment')),
          body: SafeArea(child: SingleChildScrollView(child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(_isChannelChat ? 'Publish to $_chatTitle' : 'Send to $_chatTitle',
                style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 10),
              if (mode == 'photo')
                ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(File(p),
                  height: 220, fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)))
              else Card(child: ListTile(
                contentPadding: const EdgeInsets.all(12),
                leading: Icon(mode == 'video' ? Icons.movie_outlined : Icons.insert_drive_file_outlined),
                title: Text(file.name),
                subtitle: Text('${(file.size / 1000000).toStringAsFixed(1)} MB'),
              )),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: draft, minLines: 3, maxLines: 12, enableInteractiveSelection: true,
                keyboardType: TextInputType.multiline, textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(labelText: 'Caption', hintText:'Add a caption…',alignLabelWithHint: true),
                onChanged: (value) => caption = value,
              ),
              if (mode == 'video') ...[
                if (cover != null) Padding(padding: const EdgeInsets.only(top: 12), child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(cover!), height: 140, fit: BoxFit.contain),
                )),
                TextButton.icon(icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(cover == null ? 'Choose thumbnail' : 'Change thumbnail'),
                  onPressed: () async {
                    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
                    final path = picked?.files.single.path;
                    if (sheet.mounted && path != null) update(() => cover = path);
                  }),
              ],
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: () => Navigator.pop(sheet, true),
                icon: const Icon(Icons.send_rounded), label: const Text('Send')),
            ]),
          )))))));
      if(allowed!=true||!_valid||_chatId!=id)return;
      final formatted=await _formatted(caption.trim());
      if(!_valid||_chatId!=id)return;
      final local = {'@type': 'inputFileLocal', 'path': p};
      await _sendContent(MayaTelegramUi.attachmentContent(mode, local, formatted, cover:cover), clearText: draft.trim());
    }catch(_){if(_valid)setState(()=>_status='Unable to select or send this attachment. Try again.');}
    finally{if(_valid)setState(()=>_picking=false);}
  }
  Future<void> _startBot()async{
    final id=_chatId,bot=_botUserId;
    if(!_valid||id==null||bot==null||_sending)return;
    setState(()=>_sending=true);
    try{
      final message=await _td.request('sendBotStartMessage',{'bot_user_id':bot,'chat_id':id,'parameter':''});
      if(_valid&&_chatId==id&&message['@type']=='message')setState((){
        if(!_messages.any((m)=>m['id']==message['id']))_messages.insert(0,message);
      });
    }catch(_){if(_valid)setState(()=>_status='Bot could not be started. Try sending /start.');}
    finally{if(_valid)setState(()=>_sending=false);}
  }
  Future<void> _botButton(Map<String,dynamic> message,Map button)async{
    if(!_valid||widget.videosOnly)return;
    final chat=message['chat_id'],id=message['id'],type=button['type'];
    if(chat is! int||chat!=_chatId||id is! int||type is! Map)return;
    final kind=type['@type'],label=button['text']?.toString()??'';
    if(kind=='inlineKeyboardButtonTypeUrl'){
      final u=Uri.tryParse(type['url']?.toString()??'');
      if(u!=null&&const ['https','http'].contains(u.scheme)&&u.host.isNotEmpty&&u.userInfo.isEmpty)await _openPostLink(u);
      return;
    }
    if(kind=='keyboardButtonTypeText'){
      if(label.isEmpty)return;
      final formatted=await _formatted(label);
      if(!_valid||_chatId!=chat)return;
      await _sendContent({'@type':'inputMessageText','text':formatted},replyTo:id);
      return;
    }
    if(kind!='inlineKeyboardButtonTypeCallback'||type['data'] is! String)return;
    final key='$chat/$id/'+type['data'].toString();
    if(_callbackBusy.contains(key))return;
    final bot = _botUserId;
    final newestBefore = _messages.firstOrNull?['id'];
    setState(()=>_callbackBusy.add(key));
    final initialContent = jsonEncode(message['content']);
    final initialMarkup = jsonEncode(message['reply_markup']);
    try{
      final answer=await _td.request('getCallbackQueryAnswer',{'chat_id':chat,'message_id':id,
        'payload':{'@type':'callbackQueryPayloadData','data':type['data']}},const Duration(seconds:30));
      if(!_valid||_chatId!=chat)return;
      final text=answer['text']?.toString()??'';
      if(text.isNotEmpty){
        if(answer['show_alert']==true){await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Bot response'),content:Text(text),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('OK'))]));}
        else{ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));}
      }
      if(!_valid||_chatId!=chat)return;
      final url=Uri.tryParse(answer['url']?.toString()??'');
      if(url!=null&&const ['http','https'].contains(url.scheme)&&url.host.isNotEmpty&&url.userInfo.isEmpty){
        final open=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Open bot link?'),content:Text(url.toString()),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Open'))]));
        if(open==true&&_valid)await _openPostLink(url);
      }
      if(!_valid||_chatId!=chat)return;
      try{
        final fresh=await _td.request('getMessage',{'chat_id':chat,'message_id':id},const Duration(seconds:8));
        if(_valid&&_chatId==chat&&fresh['@type']=='message'){
          final index=_messages.indexWhere((m)=>m['id']==id);
          if(index>=0)setState(()=>_messages[index]=fresh);
        }
      }catch(_){}
      if (_valid && _chatId == chat && text.isEmpty) {
        final current = _messages.where((row)=>row['id']==id).firstOrNull;
        if (current != null && (jsonEncode(current['content']) != initialContent || jsonEncode(current['reply_markup']) != initialMarkup)) {
          _communityNotice('Bot message updated.');
        }
      }
    } catch (_) {
      if (!_valid || _chatId != chat) return;
      if (bot != null && newestBefore is int && _messages.any((post) {
        final sender = post['sender_id'];
        final messageId = post['id'];
        return sender is Map && sender['user_id'] == bot && messageId is int && messageId > newestBefore;
      })) return;
      final index = _messages.indexWhere((row) => row['id'] == id);
      if (index >= 0) {
        final current = _messages[index];
        if (jsonEncode(current['content']) != initialContent ||
            jsonEncode(current['reply_markup']) != initialMarkup) return;
      }
      _communityNotice('The bot did not confirm this action. Check the chat for a reply.');
    }
    finally{if(_valid)setState(()=>_callbackBusy.remove(key));}
  }
  Widget _botKeyboard(Map<String,dynamic> message){
    final markup=message['reply_markup'];
    if(markup is! Map||markup['rows'] is! List||widget.videosOnly)return const SizedBox.shrink();
    final kind=markup['@type'];
    if(kind!='replyMarkupInlineKeyboard'&&kind!='replyMarkupShowKeyboard')return const SizedBox.shrink();
    if(kind=='replyMarkupShowKeyboard'&&!_canWriteChat)return const SizedBox.shrink();
    final rows=MayaTelegramUi.buttonRows(markup);
    if(rows.isEmpty)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.only(top:8),child:Column(children:[
      for(final row in rows)Padding(padding:const EdgeInsets.only(bottom:4),child:Row(children:[
        for(final button in row)Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:2),
          child:_MayaBotAction(
            onPressed:button['supported']==true&&!_callbackBusy.contains("${message['chat_id']}/${message['id']}/${button['type'] is Map ? button['type']['data'] : ''}")?()=>unawaited(_botButton(message,button)):null,
            label:_callbackBusy.contains("${message['chat_id']}/${message['id']}/${button['type'] is Map ? button['type']['data'] : ''}")?'Working…':button['text']?.toString()??'Bot action'))),
      ])),
    ]));
  }
  List<Uri> _messageLinks(Map<String,dynamic> message)=>MayaTelegramUi.links(message);
  bool _openingPostLink=false;
  Future<void> _openPostLink(Uri link)async{
    if(!_valid||_openingPostLink)return;
    _openingPostLink=true;
    try{await _openPostLinkOnce(link);}
    finally{_openingPostLink=false;}
  }
  Future<void> _openPostLinkOnce(Uri link)async{
    if(!_valid)return;
    // TeraBox share links are frequently posted without HTTPS or with HTTP.
    if (link.scheme == 'http' && !link.hasPort && link.userInfo.isEmpty) {
      final secure = link.replace(scheme: 'https');
      if (mayaTelegramCanOpenLink(secure)) link = secure;
    }
    if(mayaTelegramCanOpenLink(link)){
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>mayaTelegramLinkScreen(link.toString())));
      return;
    }
    if(link.host=='t.me'||link.host=='telegram.me'){
      final parts=link.pathSegments;
      if(parts.length>=2&&int.tryParse(parts.last)!=null){
        try{
          final info=await _td.request('getMessageLinkInfo',{'url':link.toString()},const Duration(seconds:15));
          final message=info['message'];
          if(!_valid)return;
          if(message is! Map<String,dynamic>)throw StateError('Post unavailable');
          if(_isVideo(message)&&message['can_be_saved']==true){await _openVideo(message);return;}
          final chat=await _td.request('getChat',{'chat_id':message['chat_id']});
          if(!_valid)return;
          await _loadMessages(chat);
          if(_valid&&_chatId==message['chat_id'])setState((){
            _messages.removeWhere((m)=>m['id']==message['id']);_messages.insert(0,message);
          });
          return;
        }catch(_){if(_valid)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Telegram post unavailable to your account.')));return;}
      }
      if(parts.length==1&&RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$').hasMatch(parts.first)){
        try{
          final chat=await _td.request('searchPublicChat',{'username':parts.first});
          if(_valid)await _loadMessages(chat);
          return;
        }catch(_){}
      }
    }
    if(!_valid)return;
    try{if(await launchUrl(link,mode:LaunchMode.externalApplication))return;}catch(_){}
    if(_valid)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Unable to open this link.')));
  }
  void _openSearchPage(){
    if(!_valid||_chatId!=null||_searchPage)return;
    if(_chatListScroll.hasClients)_chatListOffset=_chatListScroll.offset;
    _search.clear();
    _searchListOffset=0;
    setState((){_searchPage=true;_searchFilter='All';_searchResults=[];_searching=false;});
    widget.onChatVisibilityChanged?.call(true);
    WidgetsBinding.instance.addPostFrameCallback((_){if(_valid&&_searchPage&&_chatId==null)_searchFocus.requestFocus();});
  }
  void _closeSearchPage(){
    _searchFocus.unfocus();
    _searchDebounce?.cancel();_searchGeneration++;
    _search.clear();
    setState((){_searchPage=false;_searchResults=[];_searching=false;_searchFilter='All';});
    widget.onChatVisibilityChanged?.call(false);
    _restoreChatListScroll();
  }
  void _queueSearch(String raw,{bool remember=true}){
    if(!_valid||!_searchPage)return;
    _searchListOffset=0;
    if(_searchListScroll.hasClients)_searchListScroll.jumpTo(0);
    _searchDebounce?.cancel();final generation=++_searchGeneration;
    final term=raw.trim().replaceFirst(RegExp(r'^@'),'');
    setState((){_searchResults=[];_searching=!widget.groupsOnly && term.length>=2;});
    if(widget.groupsOnly||term.length<2)return;
    _searchDebounce=Timer(const Duration(milliseconds:250),()async{
      bool valid()=>_valid&&_searchPage&&generation==_searchGeneration&&_state=='authorizationStateReady';
      final found=<int,Map<String,dynamic>>{};
      void publish(Iterable<Map<String,dynamic>> rows){
        if(!valid())return;
        for(final row in rows){final id=row['id'];if(id is int)found[id]=row;}
        setState(()=>_searchResults=found.values.toList());
      }
      Future<void> chats(String method)async{
        try{
          final response=await _td.request(method,{'query':term,if(method!='searchPublicChats')'limit':40},const Duration(seconds:8));
          if(!valid())return;
          final ids=response['chat_ids'];
          if(ids is! List)return;
          final selected=ids.whereType<int>().take(40).toList();
          for(var i=0;i<selected.length&&valid();i+=10){
            final batch=await Future.wait(selected.skip(i).take(10).map((id)async{
              try{
                final existing=_chats.where((row)=>row['id']==id).firstOrNull;
                return existing??await _td.request('getChat',{'chat_id':id},const Duration(seconds:5));
              }catch(_){return null;}
            }));
            publish(batch.whereType<Map<String,dynamic>>());
          }
        }catch(_){}
      }
      Future<void> exact()async{
        if(!RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$').hasMatch(term))return;
        try{final row=await _td.request('searchPublicChat',{'username':term},const Duration(seconds:5));publish([row]);}catch(_){}
      }
      Future<void> contacts()async{
        try{
          final ids=await _telegramContactIds(term,limit:20);
          if(!valid())return;
          final people=await Future.wait(ids.where((id)=>!found.containsKey(id)).map((id)async{
            try{
              final user=await _td.request('getUser',{'user_id':id},const Duration(seconds:3));
              if(user['type'] is Map&&user['type']['@type']=='userTypeBot')_botChats.add(id);
              return <String,dynamic>{'id':id,'title':[user['first_name'],user['last_name']].whereType<String>().join(' '),'maya_contact_user':id,'photo':user['profile_photo']};
            }catch(_){return null;}
          }));
          if(valid())publish(people.whereType<Map<String,dynamic>>().where((row)=>!found.containsKey(row['id'])));
        }catch(_){}
      }
      try{await Future.wait([exact(),chats('searchChats'),chats('searchChatsOnServer'),chats('searchPublicChats'),contacts()]);}
      finally{if(valid())setState(()=>_searching=false);}
    });
  }
  Future<void> _goBack()async{
    if(!_valid)return;
    if(_canChangeLoginPhone && !_editingLoginPhone){
      if(!_busy)_changeLoginPhone();
      return;
    }
    if(_phoneEntry && _busy)return;
    if(_opening){await _closeVideo();return;}
    if(_downloading){
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:const Text('Telegram download is still running.'),action:SnackBarAction(label:'Downloads',onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>const MayaDownloadsScreen())))));
      return;
    }
    if (_selectedPosts.isNotEmpty) { setState(_selectedPosts.clear); return; }
    if(_chatId!=null){if(!_browseBusy&&!_sending&&!_picking&&!_manageBusy)await _loadChats();return;}
    if(_searchPage){_closeSearchPage();return;}
    if(widget.onExit!=null){widget.onExit!();return;}
    if(Navigator.of(context).canPop())Navigator.of(context).pop();
  }
  Future<void> _messageOptions(Map<String,dynamic> message) async {
    final chat = _chatId, id = message['id'];
    if (widget.videosOnly || !_valid || chat == null || id is! int) return;
    Map properties = message;
    try {
      properties = await _td.request('getMessageProperties', {'chat_id': chat, 'message_id': id},
        const Duration(seconds: 3));
    } catch (_) {}
    if (!_valid || _chatId != chat) return;
    final body = message['content'];
    final text = _messageText(message);
    final isText = body is Map && body['@type'] == 'messageText';
    final hasCaption = body is Map && body['caption'] is Map;
    final saveable = properties['can_be_saved'] == true || message['can_be_saved'] == true;
    final canDelete = properties['can_be_deleted_for_all_users'] == true ||
        properties['can_be_deleted_only_for_self'] == true;
    final cachedFiles = _cachedPostFiles([message]);
    final action = await showModalBottomSheet<String>(context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, children: [
        ListTile(leading: const Icon(Icons.check_circle_outline), title: const Text('Select posts'),
          onTap: () => Navigator.pop(sheet, 'select')),
        if (properties['can_be_pinned'] == true)
          ListTile(leading: const Icon(Icons.push_pin_outlined), title: Text(message['is_pinned'] == true ? 'Unpin post' : 'Pin post'),
            onTap: () => Navigator.pop(sheet, 'pin')),
        if (_canWriteChat) ListTile(leading: const Icon(Icons.reply), title: const Text('Reply'), onTap: () => Navigator.pop(sheet, 'reply')),
        if (properties['can_be_forwarded'] == true) ListTile(leading: const Icon(Icons.forward), title: const Text('Forward'), onTap: () => Navigator.pop(sheet, 'forward')),
        if (properties['can_be_edited'] == true && (isText || hasCaption)) ListTile(leading: const Icon(Icons.edit_outlined),
          title: Text(isText ? 'Edit message' : 'Edit caption'), onTap: () => Navigator.pop(sheet, 'edit')),
        if (properties['can_edit_media'] == true && body is Map && body['@type'] == 'messageVideo')
          ListTile(leading: const Icon(Icons.image_outlined), title: const Text('Change thumbnail'),
            onTap: () => Navigator.pop(sheet, 'cover')),
        if (text.isNotEmpty && saveable) ListTile(leading: const Icon(Icons.copy), title: const Text('Copy text'), onTap: () => Navigator.pop(sheet, 'copy')),
        if (properties['can_get_link'] == true)
          ListTile(leading: const Icon(Icons.link), title: const Text('Copy post link'),
            onTap: () => Navigator.pop(sheet, 'post-link')),
        if (_isVideo(message) && saveable) ListTile(leading: const Icon(Icons.download), title: const Text('Download video'), onTap: () => Navigator.pop(sheet, 'download')),
        ListTile(leading: const Icon(Icons.add_reaction_outlined), title: const Text('React'), onTap: () => Navigator.pop(sheet, 'react')),
        if (properties['can_get_statistics'] == true) ListTile(leading: const Icon(Icons.bar_chart), title: const Text('Post statistics'), onTap: () => Navigator.pop(sheet, 'stats')),
        if (canDelete || cachedFiles.isNotEmpty)
          ListTile(leading: const Icon(Icons.delete_outline), title: Text(canDelete ? 'Delete message' : 'Clear cached attachment'),
            onTap: () => Navigator.pop(sheet, 'delete')),
      ])));
    if (!_valid || _chatId != chat || action == null) return;
    try {
      final keys = {'chat_id': chat, 'message_id': id};
      switch (action) {
        case 'reply': setState(() => _replyTo = message);
        case 'copy': await Clipboard.setData(ClipboardData(text: text));
        case 'post-link':
          final link = await _telegramPostLink(chat, id);
          if (!_valid || _chatId != chat) return;
          await Clipboard.setData(ClipboardData(text: link.toString()));
          if (_valid && _chatId == chat) _communityNotice(link.path.startsWith('/c/')
              ? 'Post link copied. Only members can open it.' : 'Post link copied.');
        case 'download': await _downloadVideo(message);
        case 'forward': await _forwardPost(chat, id, message);
        case 'cover': await _replaceVideoCover(chat, id, message);
        case 'stats': await _telegramStats(chat, message: id);
        case 'delete':
          final forAll = properties['can_be_deleted_for_all_users'] == true;
          final deletion = await _confirmPostDeletion(1, forAll: forAll,
            canClearCache: cachedFiles.isNotEmpty, canDelete: canDelete);
          if (deletion == null || !_valid || _chatId != chat) return;
          if (!deletion.filesOnly) {
            await _td.request('deleteMessages', {'chat_id': chat, 'message_ids': [id], 'revoke': forAll});
            if (_valid && _chatId == chat) {
              if (forAll) mayaTelegramPostsDeleted(widget.uid, chat, {id});
              setState(() => _removeDeletedPosts({id}));
              if (_messages.isEmpty) unawaited(_loadMessages(_activeChat));
            }
          }
          if (deletion.clearCache && _valid && _chatId == chat) await _clearPostFiles(cachedFiles);
        case 'pin':
          final pinned = message['is_pinned'] == true;
          await _td.request(pinned ? 'unpinChatMessage' : 'pinChatMessage', {...keys,
            if (!pinned) ...{'disable_notification': true, 'only_for_self': false}});
          if (_valid && _chatId == chat) {
            final index = _messages.indexWhere((row) => row['id'] == id);
            if (index >= 0) setState(() => _messages[index] = {..._messages[index], 'is_pinned': !pinned});
          }
        case 'select': _toggleSelectedPost(id);
        case 'edit':
          setState(() {
            _editingPost = id;
            _editingCaption = !isText;
            _compose.value = TextEditingValue(text: text,
              selection: TextSelection.collapsed(offset: text.length));
          });
          await _expandComposer();
        case 'react':
          final available = await _td.request('getMessageAvailableReactions', {...keys, 'row_size': 8});
          if (!_valid || _chatId != chat) return;
          final emojis = <String>{};
          for (final key in ['top_reactions', 'recent_reactions', 'popular_reactions']) {
            final list = available[key];
            if (list is List) {
              for (final item in list.whereType<Map>()) {
                final type = item['type'];
                if (item['needs_premium'] != true && type is Map && type['emoji'] is String) emojis.add(type['emoji'] as String);
              }
            }
          }
          if (emojis.isEmpty) { _communityNotice('No emoji reactions are available for this post.'); return; }
          final choice = await showModalBottomSheet<String>(context: context, showDragHandle: true,
            builder: (sheet) => SafeArea(child: SingleChildScrollView(child: Wrap(children: [
              for (final emoji in emojis) TextButton(onPressed: () => Navigator.pop(sheet, emoji),
                child: Text(emoji, style: const TextStyle(fontSize: 24))),
            ]))));
          if (choice == null || !_valid || _chatId != chat) return;
          final info = message['interaction_info'];
          final reactions = info is Map ? info['reactions'] : null;
          final rows = reactions is Map ? reactions['reactions'] : null;
          final alreadyChosen = rows is List && rows.whereType<Map>().any((row) =>
            row['is_chosen'] == true && row['type'] is Map && row['type']['emoji'] == choice);
          await _td.request(alreadyChosen ? 'removeMessageReaction' : 'addMessageReaction', {...keys,
            'reaction_type': {'@type': 'reactionTypeEmoji', 'emoji': choice},
            if (!alreadyChosen) ...{'is_big': false, 'update_recent_reactions': true}});
      }
    } on FormatException catch (error) {
      if (_valid && _chatId == chat) _communityNotice(error.message);
    } catch (_) {
      if (_valid && _chatId == chat) _communityNotice(action == 'cover'
        ? 'Telegram could not replace this video cover. Try a different photo.'
        : 'Telegram could not complete this post action.');
    }
  }
  Future<void> _searchInChat() async{
    final id=_chatId;
    if(!_valid||id==null||_browseBusy)return;
    String query='';
    final term=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Search messages'),
      content:TextField(autofocus:true,onChanged:(value)=>query=value,
        onSubmitted:(value)=>Navigator.pop(ctx,value.trim()),
        decoration:const InputDecoration(hintText:'Search this chat')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,query.trim()),child:const Text('Search'))]));
    if(!_valid||_chatId!=id||term==null||term.isEmpty)return;
    setState(()=>_browseBusy=true);
    List<Map<String,dynamic>> matches=[];
    try{
      final result=await _td.request('searchChatMessages',{'chat_id':id,'query':term,
        'from_message_id':0,'offset':0,'limit':50,'filter':{'@type':'searchMessagesFilterEmpty'}});
      final messages=result['messages'];
      if(messages is List)matches=messages.whereType<Map<String,dynamic>>().toList();
    }catch(_){
      matches=_messages.where((m)=>('${_messageText(m)} ${_videoMedia(m)?['file_name']??''}').toLowerCase().contains(term.toLowerCase())).toList();
      if(_valid)setState(()=>_status='Showing matches from loaded messages. Telegram server search unavailable.');
    }finally{if(_valid)setState(()=>_browseBusy=false);}
    if(!_valid||_chatId!=id)return;
    final selected=await showModalBottomSheet<Map<String,dynamic>>(context:context,isScrollControlled:true,
      builder:(ctx)=>SafeArea(child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.68,
        child:Column(children:[
          ListTile(title:Text('Search · '+term),subtitle:Text(matches.length.toString()+' results')),
          Expanded(child:ListView.builder(itemCount:matches.length,itemBuilder:(ctx,index){
            final message=matches[index];
            final label=_messageText(message);
            return ListTile(
              leading:Icon(_isVideo(message)?Icons.play_circle_outline:Icons.chat_bubble_outline),
              title:Text(label.isNotEmpty?label:(_videoMedia(message)?['file_name']?.toString()??'Telegram post'),maxLines:3,overflow:TextOverflow.ellipsis),
              onTap:()=>Navigator.pop(ctx,message));
          })),
        ]))));
    if(!_valid||selected==null||_chatId!=id)return;
    if(_isVideo(selected)&&selected['can_be_saved']==true){
      await _openVideo(selected);
    }else{
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Message'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[Text(_messageText(selected).isNotEmpty?_messageText(selected):'Telegram post'),for(final link in _messageLinks(selected))TextButton(onPressed:(){Navigator.pop(ctx);unawaited(_openPostLink(link));},child:Text(link.toString()))])),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));
    }
  }
  Future<Map<String,dynamic>> _readCommunityMembership(Map chat) async {
    final type=chat['type'];
    if(type is! Map)throw StateError('Community unavailable');
    if(type['@type']=='chatTypeSupergroup'&&type['supergroup_id'] is int)
      return _td.request('getSupergroup',{'supergroup_id':type['supergroup_id']},const Duration(seconds:8));
    if(type['@type']=='chatTypeBasicGroup'&&type['basic_group_id'] is int)
      return _td.request('getBasicGroup',{'basic_group_id':type['basic_group_id']},const Duration(seconds:8));
    throw StateError('Community unavailable');
  }
  bool _communityIsMember(Map status){
    final role=status['@type'];
    return role=='chatMemberStatusMember'||role=='chatMemberStatusAdministrator'||
      (role=='chatMemberStatusCreator'&&status['is_member']!=false)||
      (role=='chatMemberStatusRestricted'&&status['is_member']==true);
  }
  Future<void> _joinSelectedChat() async {
    final id=_chatId;
    if(!_valid||id==null||_manageBusy||_browseBusy)return;
    final session=_td;
    bool active()=>_valid&&_chatId==id&&identical(session,_td)&&session.auth=='authorizationStateReady';
    setState(()=>_manageBusy=true);
    try{
      final chat=await session.request('getChat',{'chat_id':id},const Duration(seconds:8));
      if(!active())return;
      final before=await _readCommunityMembership(chat);
      if(!active())return;
      final previous=before['status'];
      if(previous is! Map)throw StateError('Membership unavailable');
      if(!_communityIsMember(previous)){
        if(previous['@type']!='chatMemberStatusLeft')throw StateError('Join not allowed');
        await session.request('joinChat',{'chat_id':id},const Duration(seconds:15));
      }
      if(!active())return;
      Map<String,dynamic> info=before;
      for(var attempt=0;attempt<3;attempt++){
        info=await _readCommunityMembership(chat);
        if(!active())return;
        if(info['status'] is Map&&_communityIsMember(info['status']))break;
        await Future<void>.delayed(const Duration(milliseconds:400));
        if(!active())return;
      }
      final status=info['status'];
      if(status is! Map||!_communityIsMember(status)){
        _communityNotice('Telegram has not confirmed membership. A join request may require approval.');
        return;
      }
      final fresh=await session.request('getChat',{'chat_id':id},const Duration(seconds:8));
      if(!active()||fresh['id']!=id)return;
      setState((){
        _canJoinChat=false;_canLeaveChat=status['@type']!='chatMemberStatusCreator';
        _activeChat=fresh;
        if(info['member_count'] is int)_chatMemberCount=info['member_count'] as int;
        if(!widget.groupsOnly){
          final index=_chats.indexWhere((row)=>row['id']==id);
          if(index<0)_chats.add(fresh);else _chats[index]=fresh;
        }
        _status='';
      });
      _communityNotice(_isChannelChat?'Channel followed':'Group joined');
      if(_messages.isEmpty&&active())await _loadMessages(fresh);
    }catch(_){if(active())_communityNotice('Telegram could not join this chat. Check access or try again.');}
    finally{if(_valid)setState(()=>_manageBusy=false);}
  }
  String _lastPostTime(BuildContext context, Map<String, dynamic> chat) {
    final post = chat['last_message'];
    final seconds = post is Map ? post['date'] : null;
    if (seconds is! int || seconds <= 0 || seconds > 253402300799) return '';
    final stamp = DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal();
    final now = DateTime.now();
    final labels = MaterialLocalizations.of(context);
    final time = labels.formatTimeOfDay(TimeOfDay.fromDateTime(stamp),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
    if (DateUtils.isSameDay(stamp, now)) return time;
    final date = labels.formatShortDate(stamp);
    return '$date · $time';
  }

  String _lastPostPreview(Map<String, dynamic> chat) {
    final post = chat['last_message'];
    if (post is! Map<String, dynamic>) return 'No recent messages';
    final text = _messageText(post).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isNotEmpty) return text;
    final content = post['content'];
    if (content is! Map) return 'Message';
    return switch (content['@type']) {
      'messageDocument' => content['document'] is Map ? content['document']['file_name']?.toString() ?? 'Document' : 'Document',
      'messageVideo' => 'Video',
      'messagePhoto' => 'Photo',
      'messagePoll' => 'Poll',
      _ => 'Message',
    };
  }

  Widget _browser(){
    final searchingPage=_searchPage&&_chatId==null;
    final query=searchingPage?_search.text.trim().replaceFirst(RegExp(r'^@'),'').toLowerCase():'';
    final seen=<int>{};
    final chats=[..._chats.where((chat)=>(chat['title']?.toString()??'').toLowerCase().contains(query)),if(query.isNotEmpty)..._searchResults].where((chat)=>chat['id'] is int&&(!widget.groupsOnly||_ownedChannels[chat['id']]==true||_ownedBotChats.contains(chat['id']))&&seen.add(chat['id'] as int)).where((chat) {
      final filter=searchingPage?_searchFilter:_chatFilter;
      if (filter == 'All') return true;
      final type = chat['type'];
      return switch (filter) {
        'Channels' => type is Map && type['is_channel'] == true,
        'Groups' => MayaTelegramUi.isGroupChat(chat) && type is Map && type['is_channel'] != true,
        'Bots' => chat['maya_official_bot'] != null || _botChats.contains(chat['id']),
        'People' => chat['maya_contact_user'] is int || type is Map && type['@type']=='chatTypePrivate' && !_botChats.contains(chat['id']),
        _ => true,
      };
    }).toList();
    final showRecent=searchingPage&&query.isEmpty;
    final recentKind=switch(_searchFilter){'Channels'=>'Channel','Groups'=>'Group','Bots'=>'Bot','People'=>'Contact',_=>''};
    final recent=_recentSearches.where((row)=>_searchFilter=='All'||_recentKind(row)==recentKind).toList();
    final displayed=widget.videosOnly?_messages.where(_isVideo).toList():_messages;
    return Column(children:[
      if ((_browseBusy && !_loadingOlder && (_chatId == null || _messages.isEmpty)) || _searching || _manageBusy || _opening || _syncingContacts)
        const LinearProgressIndicator(minHeight: 2),
      if (_chatId == null && widget.groupsOnly && !searchingPage)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(children:[
            Expanded(child:FilledButton.icon(
              onPressed:_browseBusy||_manageBusy?null:()=>unawaited(_createCommunity(true)),
              icon:const Icon(Icons.campaign_outlined),label:const Text('New channel'))),
            const SizedBox(width:8),
            Expanded(child:OutlinedButton.icon(
              onPressed:_browseBusy||_manageBusy?null:()=>unawaited(_createCommunity(false)),
              icon:const Icon(Icons.group_add_outlined),label:const Text('New group'))),
          ]),
        ),
      if (_chatId == null)
        SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            for (final filter in ['All', 'Channels', 'Groups', 'Bots', if(searchingPage&&!widget.groupsOnly)'People'])
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
                label: Text(filter), selected: (searchingPage?_searchFilter:_chatFilter) == filter,
                onSelected: (_) {if(searchingPage){setState(()=>_searchFilter=filter);if(_searchListScroll.hasClients)_searchListScroll.jumpTo(0);}else{setState(() {_chatFilter=filter;_chatListOffset=0;});_restoreChatListScroll();}})),
          ])),
      if(_status.isNotEmpty)Padding(padding:const EdgeInsets.all(12),child:Text(_status)),
      if(_chatId==null&&chats.isEmpty&&!_browseBusy&&!_searching&&(!searchingPage||query.isNotEmpty))Padding(padding:const EdgeInsets.all(18),child:Text(widget.groupsOnly?'No matching channels, groups or bot chats.':'No chats found.',textAlign:TextAlign.center)),
      Expanded(child:_chatId==null?RefreshIndicator(onRefresh:()async{if(searchingPage){_queueSearch(_search.text,remember:false);}else{await _loadChats();}},child:ListView.builder(
        controller:searchingPage?_searchListScroll:_chatListScroll,key:ValueKey('${widget.groupsOnly}-$searchingPage'),physics:const AlwaysScrollableScrollPhysics(),
        itemCount:showRecent?recent.length+1:chats.length,itemBuilder:(context,index){
        if(showRecent){
          if(index==0)return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:16),title:const Text('Recent searches',style:TextStyle(fontWeight:FontWeight.w800,fontSize:18)),trailing:_recentSearches.isEmpty?null:TextButton(onPressed:()=>unawaited(_clearSearchHistory()),child:const Text('Clear all'))),
            if(recent.isEmpty)const Padding(padding:EdgeInsets.fromLTRB(16,12,16,20),child:Text('Chats, groups, channels and contacts you open from search appear here.',style:TextStyle(color:Colors.white54))),
          ]);
          return _recentSearchTile(recent[index-1]);
        }
        final chat=chats[index];
        final lastPostTime=_lastPostTime(context,chat);
        return Card(margin:const EdgeInsets.symmetric(horizontal:12,vertical:4),child:ListTile(
          leading:_image(chat['photo'] is Map&&chat['photo']['small'] is Map?chat['photo']['small'] as Map:null,
            CircleAvatar(radius:24,backgroundColor:AppThemes.kGreen.withValues(alpha:.13),child:Text((chat['title']?.toString()??'Chat').trim().isEmpty?'?':(chat['title']?.toString()??'Chat').trim().characters.first.toUpperCase(),style:const TextStyle(color:AppThemes.kGreen,fontWeight:FontWeight.w700)))),

          title:Text(chat['title']?.toString()??'Chat',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w600,fontSize:16)),
          subtitle: Text(_lastPostPreview(chat), maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.end,children:[
            if(lastPostTime.isNotEmpty) Text(lastPostTime,
              maxLines:1,style:TextStyle(fontSize:11,
                color:(chat['unread_count'] as num? ?? 0)>0?AppThemes.kGreen:Colors.white60)),
            if(lastPostTime.isNotEmpty) const SizedBox(height:5),
            if((chat['unread_count'] as num? ?? 0)>0)
              Badge(label:Text('${chat['unread_count']}'))
            else if(lastPostTime.isEmpty) const Icon(Icons.chevron_right),
          ]),
          onLongPress: _browseBusy ? null : () => unawaited(_chatListOptions(chat)),
          onTap: _browseBusy ? null : () async {
            final user = chat['maya_contact_user'];
            if (user is! int) { await _loadMessages(chat); return; }
            try {
              final direct = await _td.request('createPrivateChat', {'user_id': user, 'force': false});
              if (_valid) await _loadMessages({...direct,if(_botChats.contains(user))'maya_recent_kind':'Bot'});
            } catch (_) { _communityNotice('Telegram could not open this contact.'); }
          }));
      })):Stack(key: _viewportKey, children: [
        NotificationListener<ScrollEndNotification>(onNotification: (event) {
          if (event.depth != 0) return false;
          _rememberAfterScroll();
          final position = event.metrics;
          if (_hasOlderMessages && !_browseBusy && position.extentAfter < 180) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (_valid && _chatId != null) unawaited(_loadMessages(_activeChat, older: true));
            });
          }
          return false;
        }, child: RefreshIndicator(onRefresh: () => _loadMessages(_activeChat), child: ListView.builder(
        controller: _chatScroll, key: ValueKey(_chatId), reverse:true,physics:const AlwaysScrollableScrollPhysics(),itemCount:displayed.length+(_hasOlderMessages?1:0),itemBuilder:(context,index){
        if (index == displayed.length) return TextButton(
          onPressed: _browseBusy ? null : () => unawaited(_loadMessages(_activeChat, older: true)),
          child: Text(_loadingOlder ? 'Loading…' : 'Show older posts'));
        final message=displayed[index];final video=_isVideo(message);
        final text=_messageText(message);
        final image=_messageImage(message);
        final outgoing=message['is_outgoing']==true&&!_isChannelChat;
        final date=message['date'];
        final stamp=date is int&&date>0?DateTime.fromMillisecondsSinceEpoch(date*1000).toLocal():null;
        final mediaLabel=video?(_videoMedia(message)?['file_name']?.toString()??'Video'):
          message['content'] is Map?(message['content']['@type']=='messagePhoto'?'Photo':message['content']['@type']=='messageSticker'?'Sticker':'Telegram post'):'Telegram post';
        final playable=video&&message['can_be_saved']==true;
        final body = message['content'];
        final document = !video && body is Map && body['@type'] == 'messageDocument' ? body['document'] : null;
        final screenWidth = MediaQuery.sizeOf(context).width;
        final bubbleWidth = _isChannelChat ? screenWidth * .95 :
            min(screenWidth * (image != null || video ? .82 : .90), 520.0);
        final mediaWidth = _isChannelChat ? screenWidth * .88 : bubbleWidth;
        final post=Align(alignment:_isChannelChat?Alignment.center:outgoing?Alignment.centerRight:Alignment.centerLeft,
          child:Container(constraints:BoxConstraints(maxWidth:bubbleWidth),
            margin:const EdgeInsets.symmetric(horizontal:10,vertical:5),
            child:Material(color:outgoing?Color.alphaBlend(AppThemes.kGreen.withValues(alpha:.07),AppThemes.kCardBg):AppThemes.kCardBg,
              borderRadius:BorderRadius.circular(14),clipBehavior:Clip.antiAlias,
              // Selection belongs to the post; ordinary taps belong to the media or link.
              // No whole-card InkWell: a caption link must not flash or activate the post.
              child:GestureDetector(behavior:HitTestBehavior.opaque,
                onLongPress:widget.videosOnly?null:()=>_toggleSelectedPost(message['id'] as int),
                onTap:_selectedPosts.isNotEmpty && message['id'] is int
                  ? () => _toggleSelectedPost(message['id'] as int) : null,
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
                  if(_selectedPosts.contains(message['id'])) const Padding(padding: EdgeInsets.all(8),
                    child: Icon(Icons.check_circle, color: AppThemes.kGreen)),
                  if(_isChannelChat)Padding(padding:const EdgeInsets.fromLTRB(12,4,4,2),child:Row(children:[
                    Expanded(child:Text(_chatTitle,maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.labelLarge)),
                    if (!widget.videosOnly && _selectedPosts.isEmpty) IconButton(tooltip:'Post actions',icon:const Icon(Icons.more_horiz_rounded,size:20),onPressed:()=>unawaited(_messageOptions(message))),
                  ])),
                  if (image != null || video)
                    Center(child: Material(type:MaterialType.transparency,child: InkWell(
                      borderRadius:BorderRadius.circular(8),
                      onTap:_selectedPosts.isNotEmpty?null:playable&&!_opening&&!_downloading
                        ?()=>unawaited(_openVideo(message))
                        :!video&&image!=null?()=>unawaited(_viewImage(image)):null,
                      child: Stack(alignment: Alignment.center, children: [
                      _image(image, _inlineThumbnail(message, const SizedBox(height: 112,
                        child: Center(child: Icon(Icons.image_outlined, size: 32)))),
                        width: mediaWidth,
                        height: _postMediaHeight(message, mediaWidth, video ? 190 : 230)),
                      // The poster and play symbol share one tap target.
                      if (video) IgnorePointer(child: ExcludeSemantics(child: Container(
                        width:48,height:48,
                        decoration:BoxDecoration(color:playable&&!_opening&&!_downloading
                          ?AppThemes.kGreen:Colors.black54,shape:BoxShape.circle),
                        child:Icon(Icons.play_arrow_rounded,size:30,
                          color:playable&&!_opening&&!_downloading?Colors.black:Colors.white54),
                      ))),
                    ])))),
                  Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    if (document is Map) ListTile(
                      dense: true, contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.insert_drive_file_outlined, color: AppThemes.kGreen),
                      title: Text(document['file_name']?.toString() ?? 'Document'),
                    ),
                    if((text.isNotEmpty||(image==null && document==null)||video) && !(message['content'] is Map && message['content']['@type'] == 'messagePoll'))_MayaInlinePostText(message:message,fallback:mediaLabel,onLink:_selectedPosts.isEmpty?(link)=>unawaited(_openPostLink(link)):null),
                    _pollPost(message),
                    _botKeyboard(message),
                    if(video)Row(children:[
                      Expanded(child:Text(_videoSize(message),style:const TextStyle(color:Colors.white60,fontSize:12))),
                      if(playable && _selectedPosts.isEmpty) IconButton(tooltip:'Play in MayaJaal',icon:const Icon(Icons.play_circle_fill,color:AppThemes.kGreen),onPressed:_opening||_downloading?null:()=>unawaited(_openVideo(message))),
                      if(playable && _selectedPosts.isEmpty) IconButton(tooltip:'Download video',icon:const Icon(Icons.download_outlined),onPressed:_opening||_downloading?null:()=>unawaited(_downloadVideo(message))),
                    ]),
                    _interactionLine(message),
                    if(stamp!=null)Align(alignment:Alignment.centerRight,child:Text(MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(stamp)),style:const TextStyle(color:Colors.white38,fontSize:11))),
                  ])),
                ])))));
        final messageId = message['id'] as int;
        return Column(key: _postKeys.putIfAbsent(messageId, GlobalKey.new),mainAxisSize:MainAxisSize.min,children:[post,
          if(_communityAds&&_selectedPosts.isEmpty&&_editingPost==null&&index>0&&MayaTelegramUi.communityBannerIndex(index)&&message['can_be_saved']==true) MayaAdSlot(key:ValueKey('telegram_feed_'+message['id'].toString()),placement:'Telegram community feed'),
        ]);
      }))),
      ])),
      if (_communityAds && _chatId != null && _selectedPosts.isEmpty && _editingPost == null &&
          MediaQuery.viewInsetsOf(context).bottom == 0 && displayed.isNotEmpty &&
          displayed.first['can_be_saved'] == true)
        MayaAdSlot(key: ValueKey('telegram_community_banner_$_chatId'), placement: 'MayaGram community bottom banner'),
      if (_chatId != null && (_pendingPosts.isNotEmpty || _resumedHistory))
        TextButton(onPressed: _browseBusy ? null : () => unawaited(_jumpToLatest()),
          style: TextButton.styleFrom(backgroundColor: AppThemes.kCardBg, foregroundColor: AppThemes.kGreen,padding: const EdgeInsets.symmetric(horizontal:18,vertical:10),shape:const StadiumBorder()),
          child: Row(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.arrow_downward_rounded,size:18),const SizedBox(width:8),const Text('Latest posts',style:TextStyle(fontWeight:FontWeight.w700)),if (_pendingPosts.isNotEmpty || _unreadOnResume>0) ...[const SizedBox(width:8),Badge(label:Text('${max(_pendingPosts.length,_unreadOnResume)}'))]])),
      if(_chatId!=null&&!widget.videosOnly&&_canJoinChat) SafeArea(top:false,child:Padding(padding:const EdgeInsets.all(12),child:SizedBox(width:double.infinity,child:FilledButton.icon(
        icon:const Icon(Icons.group_add_outlined),label:Text(_isChannelChat?'Follow channel':'Join group'),
        onPressed:_manageBusy||_browseBusy?null:()=>unawaited(_joinSelectedChat()))))),
      if(_chatId!=null&&!widget.videosOnly&&_canWriteChat&&_replyTo!=null) ListTile(
        dense:true,leading:const Icon(Icons.reply),title:Text(_messageText(_replyTo!),maxLines:1,overflow:TextOverflow.ellipsis),
        trailing:IconButton(icon:const Icon(Icons.close),onPressed:()=>setState(()=>_replyTo=null))),
      if(_chatId!=null&&!widget.videosOnly&&_botUserId!=null&&_messages.isEmpty&&!_browseBusy) Padding(padding:const EdgeInsets.all(8),child:FilledButton.icon(onPressed:_sending?null:_startBot,icon:const Icon(Icons.play_arrow),label:const Text('Start bot'))),
      if (_editingPost != null) ListTile(dense: true, leading: const Icon(Icons.edit_outlined),
        title: Text(_editingCaption ? 'Editing caption' : 'Editing message'),
        trailing: IconButton(tooltip: 'Cancel edit', onPressed: _sending ? null : () => setState(_clearPostEditor),
          icon: const Icon(Icons.close))),
      if(_chatId!=null&&!widget.videosOnly&&(_canWriteChat||_editingPost!=null)) SafeArea(top:false,child:Padding(padding:const EdgeInsets.all(8),child:Row(children:[
        IconButton(tooltip:'Attach photo, video or file',onPressed:_sending||_picking?null:()=>unawaited(_attach()),icon:const Icon(Icons.attach_file)),
        if (_botUserId != null && _botMenuUrl != null)
          TextButton(onPressed: () {
            final url = _botMenuUrl;
            if (url != null) unawaited(_openPostLink(url));
          }, child: Text(_botMenuTitle))
        else if (_botUserId != null && _botCommands.isNotEmpty)
          FilledButton.tonalIcon(onPressed: () => unawaited(_showBotCommands()),icon:const Icon(Icons.menu_rounded,size:17),label:const Text('Menu')),
        Expanded(child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _compose,
          builder: (context, draft, _) => TextField(
            controller: _compose, minLines: _editingPost!=null?3:1, maxLines: _editingPost!=null?10:5,
            enableInteractiveSelection: true, textAlignVertical: TextAlignVertical.top,
            keyboardType: TextInputType.multiline, textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: _isChannelChat ? 'Write a channel post' : 'Message',
              suffixIcon: _editingPost != null || draft.text.length > 80 || draft.text.contains('\n')
                ? IconButton(tooltip: 'Expand editor', icon: const Icon(Icons.open_in_full_rounded, size: 18),
                  onPressed: _sending ? null : () => unawaited(_expandComposer()))
                : null,
            ),
          ),
        )),
        Tooltip(message: 'Send message · hold for options', triggerMode: TooltipTriggerMode.manual,
          child: Semantics(label: 'Send message', button: true, child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _sending ? null : () => unawaited(_sendText()),
            onLongPress: _sending || _editingPost != null ? null : () => unawaited(_sendOptions()),
            child: SizedBox(width: 48, height: 48, child: Center(child: _sending
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_editingPost == null ? Icons.send_rounded : Icons.check, color: AppThemes.kGreen))),
          ))),
      ]))),
    ]);
  }
  final _editionPosts=<String,Map<String,dynamic>>{};
  Future<void> _closeEditionRanges({String? keep}) async {
    _editionPosts.removeWhere((id,_)=>id!=keep);
    final ids=_editionRanges.keys.where((id)=>id!=keep).toList();
    for(final id in ids){final range=_editionRanges.remove(id);_editionUrls.remove(id);await range?.close();}
  }
  Future<Uri> _resolvePremiereEdition(String id) async {
    if(!_valid||FirebaseAuth.instance.currentUser?.uid!=widget.uid||!_premiereEditions.any((x)=>x['id']==id))throw StateError('Edition unavailable');
    final cached=_editionUrls[id];if(cached!=null)return cached;
    final generation=_videoOpenGeneration;
    final user=FirebaseAuth.instance.currentUser;
    final token=await user?.getIdToken();
    if(token==null||!_valid||generation!=_videoOpenGeneration)throw StateError('Session closed');
    final response=await http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{'playback':id}),
      headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:18));
    if(response.statusCode!=200||response.bodyBytes.length>16384)throw StateError('Edition unavailable');
    final data=jsonDecode(response.body);
    final link=data is Map&&data['success']==true&&data['playbackMode']=='telegram'?mayaPremierePlaybackMessageUrl(data):null;
    if(link==null)throw StateError('Invalid edition');
    if(!_valid||generation!=_videoOpenGeneration)throw StateError('Session closed');
    final info=await _td.request('getMessageLinkInfo',{'url':link.toString()},const Duration(seconds:12));
    if(!_valid||generation!=_videoOpenGeneration||FirebaseAuth.instance.currentUser?.uid!=widget.uid)throw StateError('Session closed');
    final message=info['message'];
    if(message is! Map||!await _telegramPlaybackPermitted(message))throw StateError('Media access unavailable');
    if(!_valid||generation!=_videoOpenGeneration)throw StateError('Session closed');
    final typed=Map<String,dynamic>.from(message);
    final media=_videoMedia(typed);
    if(media==null)throw StateError('Unsupported media');
    final file=await _telegramPlaybackFile(typed);
    if(!_valid||generation!=_videoOpenGeneration)throw StateError('Session closed');
    final declared=media['mime_type']?.toString()??'',name=media['file_name']?.toString().toLowerCase()??'';
    final mime=declared.startsWith('video/')?declared:name.endsWith('.mkv')?'video/x-matroska':name.endsWith('.webm')?'video/webm':name.endsWith('.mov')?'video/quicktime':'video/mp4';
    final range=_TelegramRangeStream(_td,file['id'] as int,file['size'] as int,mime);
    try{
      final url=await range.start();
      if(!_valid||generation!=_videoOpenGeneration||FirebaseAuth.instance.currentUser?.uid!=widget.uid)throw StateError('Session closed');
      _editionRanges[id]=range;_editionUrls[id]=url;_editionPosts[id]=typed;return url;
    }catch(_){await range.close();rethrow;}
  }
  Future<Map<String,dynamic>> _playerTelegramReaction(Map<String,dynamic> original,int? value,int generation) async {
    bool valid()=>_valid&&_videoOpenGeneration==generation&&_td.auth=='authorizationStateReady';
    final chat=original['chat_id'],id=original['id'];
    if(!valid()||chat is! int||id is! int)throw StateError('Post unavailable');
    final keys={'chat_id':chat,'message_id':id};
    var post=await _td.request('getMessage',keys,const Duration(seconds:8));
    if(!valid()||post['id']!=id)throw StateError('Post unavailable');
    Map<String,dynamic> counts(Map<String,dynamic> data){
      final info=data['interaction_info'];
      final reactions=info is Map?info['reactions']:null;
      final rows=reactions is Map?reactions['reactions']:null;
      var likes=0,dislikes=0,selected=0;
      if(rows is List)for(final row in rows.whereType<Map>()){
        final type=row['type'];if(type is! Map)continue;
        final emoji=type['emoji']?.toString().replaceAll('\uFE0F','')??'';
        final count=(row['total_count'] as num?)?.toInt()??0;
        if(emoji=='👍'){likes+=count;if(row['is_chosen']==true)selected=1;}
        if(emoji=='👎'){dislikes+=count;if(row['is_chosen']==true)selected=-1;}
      }
      return {'likes':likes,'dislikes':dislikes,'reaction':selected,'views':info is Map?info['view_count']??0:0};
    }
    if(value!=null){
      final emoji=value==1?'👍':'👎';
      final current=counts(post)['reaction'];
      final available=await _td.request('getMessageAvailableReactions',{...keys,'row_size':8});
      if(!valid())throw StateError('Post unavailable');
      final allowed=<String>{};
      for(final field in ['top_reactions','recent_reactions','popular_reactions']){
        final rows=available[field];
        if(rows is List)for(final item in rows.whereType<Map>()){
          final type=item['type'];
          if(item['needs_premium']!=true&&type is Map&&type['emoji'] is String)allowed.add(type['emoji'] as String);
        }
      }
      if(current!=value&&!allowed.contains(emoji))throw StateError('Reaction not enabled');
      if(current is int&&current!=0){
        await _td.request('removeMessageReaction',{...keys,'reaction_type':{'@type':'reactionTypeEmoji','emoji':current==1?'👍':'👎'}});
      }
      if(!valid())throw StateError('Post unavailable');
      if(current!=value)await _td.request('addMessageReaction',{...keys,'reaction_type':{'@type':'reactionTypeEmoji','emoji':emoji},'is_big':false,'update_recent_reactions':true});
      post=await _td.request('getMessage',keys);
      if(!valid())throw StateError('Post unavailable');
    }
    return counts(post);
  }

  Future<void> _playerTelegramComments(BuildContext page,Map<String,dynamic> original,int generation)async{
    bool valid()=>_valid&&_videoOpenGeneration==generation&&_td.auth=='authorizationStateReady'&&page.mounted;
    if(!valid()||original['chat_id'] is! int||original['id'] is! int)return;
    try{
      final thread=await _td.request('getMessageThread',{'chat_id':original['chat_id'],'message_id':original['id']},const Duration(seconds:10));
      final chat=thread['chat_id'],root=thread['message_thread_id'];
      if(!valid())return;
      if(chat is! int||root is! int||root<=0)throw StateError('No discussion');
      Future<List<Map<String,dynamic>>> read()async{
        final result=await _td.request('getMessageThreadHistory',{'chat_id':chat,'message_id':root,'from_message_id':0,'offset':0,'limit':50},const Duration(seconds:12));
        return (result['messages'] is List?result['messages'] as List:const []).whereType<Map>().where((r)=>r['id']!=root).map((r)=>Map<String,dynamic>.from(r)).toList();
      }
      var rows=await read();
      if(!valid())return;
      final input=TextEditingController();
      var sending=false;
      try{
        await showModalBottomSheet<void>(context:page,isScrollControlled:true,useSafeArea:true,backgroundColor:AppThemes.kCardBg,builder:(sheet)=>StatefulBuilder(builder:(ctx,update)=>Padding(
          padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
          child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.62,child:Column(children:[
            const ListTile(title:Text('Telegram comments'),subtitle:Text('Replies in the linked Telegram discussion')),
            Expanded(child:rows.isEmpty?const Center(child:Text('No comments yet')):ListView.builder(itemCount:rows.length,itemBuilder:(_,i){
              final row=rows[i],text=_messageText(row);
              return ListTile(leading:const Icon(Icons.chat_bubble_outline),title:Text(text.isEmpty?'Media reply':text));
            })),
            Padding(padding:const EdgeInsets.all(10),child:Row(children:[
              Expanded(child:TextField(controller:input,maxLength:1000,decoration:const InputDecoration(hintText:'Write a comment',counterText:''))),
              IconButton(icon:const Icon(Icons.send_rounded,color:AppThemes.kGreen),onPressed:sending?null:()async{
                final text=input.text.trim();if(text.isEmpty||!valid())return;
                update(()=>sending=true);
                try{
                  final formatted=await _formatted(text);if(!valid()||!ctx.mounted)return;
                  final result=await _td.request('sendMessage',{'chat_id':chat,'message_thread_id':root,'reply_to':{'@type':'inputMessageReplyToMessage','message_id':root},'input_message_content':{'@type':'inputMessageText','text':formatted}},const Duration(seconds:35));
                  if(!valid()||!ctx.mounted)return;
                  if(result['@type']!='message')throw StateError('Reply unavailable');
                  input.clear();final refreshed=await read();
                  if(valid()&&ctx.mounted)update(()=>rows=refreshed);
                }catch(_){if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Telegram did not confirm the comment.')));}
                finally{if(ctx.mounted)update(()=>sending=false);}
              }),
            ])),
          ])),
        )));
      }finally{input.dispose();}
    }catch(_){if(valid())ScaffoldMessenger.of(page).showSnackBar(const SnackBar(content:Text('This Telegram post has no accessible linked comments, or discussion is disabled.')));}
  }

  // Older and newer TDLib schemas expose save permission differently.
  // Never infer authorization from the channel or a missing boolean.
  Future<bool> _telegramPlaybackPermitted(Map message) async {
    if(!_valid||_td.auth!='authorizationStateReady'||message['can_be_saved']==false)return false;
    if(message['has_protected_content']==true||message['has_protected_content_by_current_user']==true||
        message['has_protected_content_by_other_user']==true)return false;
    if(message['can_be_saved']==true)return true;
    final chat=message['chat_id'],id=message['id'];
    if(chat is! int||id is! int)return false;
    try{
      final p=await _td.request('getMessageProperties',{'chat_id':chat,'message_id':id},const Duration(seconds:8));
      return _valid&&_td.auth=='authorizationStateReady'&&p['@type']=='messageProperties'&&
        p['can_be_saved']==true&&p['has_protected_content_by_current_user']!=true&&p['has_protected_content_by_other_user']!=true;
    }catch(_){return false;}
  }

  Future<Map> _telegramPlaybackFile(Map<String,dynamic> message) async {
    final file=_videoFile(message);
    if(file==null||file['id'] is! int)throw StateError('No media file');
    if(file['size'] is int&&(file['size'] as int)>0)return file;
    // Resolve the exact size from TDLib, never use estimated byte counts
    // as the length of an HTTP range stream.
    final fresh=await _td.request('getFile',{'file_id':file['id']},const Duration(seconds:8));
    if(!_valid||fresh['id']!=file['id']||fresh['size'] is! int||(fresh['size'] as int)<=0)throw StateError('Media size unavailable');
    return fresh;
  }

  // Diagnostic only. The backend authorizes the channel owner and one test clip.
  Future<void> _runInlineVideoProbe() async {
    if (!_mayaInlineProbeEnabled || !_valid || !_browse || _opening ||
        _downloading || _td.auth != 'authorizationStateReady') return;
    final session = _td;
    bool active() => _valid && identical(session, _td) &&
        session.auth == 'authorizationStateReady' &&
        FirebaseAuth.instance.currentUser?.uid == widget.uid;
    setState(() => _opening = true);
    _TelegramRangeStream? range;
    String stage = 'Resolve test bot';
    try {
      final chat = await session.request('searchPublicChat',
        {'username': 'TeraboxtoMayaJaalbot'}, const Duration(seconds: 12));
      final type = chat['type'];
      if (!active() || type is! Map || type['@type'] != 'chatTypePrivate' ||
          type['user_id'] is! int) throw StateError('Test bot unavailable');
      final botId = type['user_id'] as int;
      final bot = await session.request('getUser', {'user_id': botId});
      final botType = bot['type'];
      if (!active() || botType is! Map || botType['@type'] != 'userTypeBot' ||
          botType['is_inline'] != true) throw StateError('Inline bot unavailable');
      stage = 'Read-only inline query';
      final saved = await _savedMessagesChat();
      if (!active() || saved == null) throw StateError('Session unavailable');
      final result = await session.request('getInlineQueryResults', {
        'bot_user_id': botId, 'chat_id': saved['id'],
        'query': 'video_test', 'offset': '',
      }, const Duration(seconds: 25));
      if (!active()) throw StateError('Session closed');
      final results = result['results'];
      if (results is! List) throw StateError('No test result');
      final match = results.whereType<Map>().where((r) =>
        const {'inlineQueryResultVideo', 'inlineQueryResultDocument'}
          .contains(r['@type']) &&
        r['id'] == 'maya_video_test_001').toList();
      if (match.length != 1) throw StateError('Authorized test clip unavailable');
      stage = 'Validate test media';
      final item = match.single;
      final isDocument = item['@type'] == 'inlineQueryResultDocument';
      final media = item[isDocument ? 'document' : 'video'];
      if (media is! Map) throw StateError('Missing media');
      final name = (media['file_name'] ?? '').toString().toLowerCase();
      final declared = (media['mime_type'] ?? '').toString().toLowerCase();
      // Container candidates only: successful decoding depends on the actual
      // codecs and the Android player/device. Do not accept arbitrary documents.
      const videoContainers = <String,String>{
        'mp4':'video/mp4', 'm4v':'video/mp4',
        'mkv':'video/x-matroska', 'webm':'video/webm',
        'mov':'video/quicktime', '3gp':'video/3gpp', '3g2':'video/3gpp2',
        'ts':'video/mp2t', 'm2ts':'video/mp2t', 'mts':'video/mp2t',
        'mpg':'video/mpeg', 'mpeg':'video/mpeg', 'vob':'video/mpeg',
        'flv':'video/x-flv', 'f4v':'video/mp4',
        'avi':'video/x-msvideo', 'wmv':'video/x-ms-wmv',
        'asf':'video/x-ms-asf', 'ogv':'video/ogg',
        'rm':'application/vnd.rn-realmedia', 'rmvb':'application/vnd.rn-realmedia',
      };
      final ext = name.contains('.') ? name.split('.').last : '';
      final mime = videoContainers[ext] ??
          (!isDocument && declared == 'video/mp4' ? 'video/mp4' : null);
      final plausibleMime = declared.startsWith('video/') ||
          const {'', 'application/octet-stream', 'application/x-matroska',
            'application/ogg', 'application/vnd.rn-realmedia',
            'application/x-mpegurl'}.contains(declared);
      if (mime == null || !plausibleMime) {
        throw StateError('Unsupported test video container');
      }
      // Cached document results do not provide a duration; enforce the file cap.
      if (!isDocument && (media['duration'] is! int ||
          (media['duration'] as int) <= 0 ||
          (media['duration'] as int) > 4 * 60 * 60)) {
        throw StateError('Video duration outside test limits');
      }
      final file = media[isDocument ? 'document' : 'video'];
      if (file is! Map || file['id'] is! int || file['size'] is! int ||
          (file['size'] as int) <= 0 || (file['size'] as int) > 10 * 1024 * 1024 * 1024) {
        throw StateError('Invalid test file');
      }
      stage = 'Device-local stream';
      range = _TelegramRangeStream(session, file['id'] as int,
          file['size'] as int, mime);
      final url = await range.start();
      if (!active() || !mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => _MayaInlineProbePlayer(url: url, session: session,
          validSession: active),
      ));
    } catch (_) {
      if (active() && mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Inline test stopped: $stage. No channel joined.')));
    } finally {
      await range?.close();
      if (mounted && identical(session, _td)) setState(() => _opening = false);
    }
  }

  Future<Map<String,dynamic>> _resolvePremiereMessage() async {
    // Device-local history references never enter the MayaJaal backend.
    final local=MayaTelegramUi.parseHistoryReference(Uri.tryParse(_messageUrl));
    if(local!=null){
      final me=await _td.request('getMe',const {},const Duration(seconds:8));
      if(!_valid||me['id']!=local.account)throw StateError('Telegram video access unavailable: sign in to the original Telegram account');
      final message=await _td.request('getMessage',{'chat_id':local.chat,'message_id':local.message},const Duration(seconds:12));
      if(!_valid||message['id']!=local.message||message['chat_id']!=local.chat)throw StateError('Telegram video access unavailable');
      return {'message':message};
    }
    final generation=_videoOpenGeneration;
    bool active()=>_valid&&generation==_videoOpenGeneration&&_td.auth=='authorizationStateReady';
    Future<Map<String,dynamic>> resolve()=>_td.request('getMessageLinkInfo',{'url':_messageUrl},const Duration(seconds:12));
    Map<String,dynamic>? info;
    try{info=await resolve();}catch(_){}
    if(!active())throw StateError('Screen closed');
    if(info?['message'] is Map)return info!;
    // Only an authenticated Premiere playback item and an explicit,
    // revocable opt-in may trigger membership. Telegram enforces invite policy.
    final link=Uri.tryParse(_messageUrl);
    if(widget.premiereAds&&widget.premiereInitialId.isNotEmpty&&link!=null&&
       link.scheme=='https'&&link.host=='t.me'&&!link.hasPort&&link.userInfo.isEmpty&&!link.hasQuery&&!link.hasFragment&&
       RegExp(r'^/c/[1-9][0-9]{4,15}/[1-9][0-9]{0,15}$').hasMatch(link.path)){
      if(!await _premiereAutoJoinEnabled())throw StateError('Telegram auto join disabled');
      if(!active()||ModalRoute.of(context)?.isCurrent!=true)throw StateError('Screen closed');
      final user=FirebaseAuth.instance.currentUser;
      if(user==null||user.uid!=widget.uid)throw StateError('Session closed');
      final token=await user.getIdToken();
      if(token==null||!active()||FirebaseAuth.instance.currentUser?.uid!=widget.uid)throw StateError('Session closed');
      final response=await http.get(Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',
        {'playback':widget.premiereInitialId,'join':'1'}),headers:{'Authorization':'Bearer $token','Accept':'application/json'}).timeout(const Duration(seconds:18));
      if(!active()||FirebaseAuth.instance.currentUser?.uid!=widget.uid)throw StateError('Session closed');
      if(response.statusCode!=200||response.bodyBytes.length>16384)throw StateError('Telegram invite unavailable');
      final data=jsonDecode(response.body);
      if(data is! Map||data['success']!=true||data['playbackMode']!='telegram'||data['messageUrl']!=_messageUrl)
        throw StateError('Telegram invite unavailable');
      final invite=data['inviteLink'];
      if(invite is! String||!RegExp(r'^https://t\.me/(?:\+|joinchat/)[A-Za-z0-9_-]{8,128}$').hasMatch(invite))
        throw StateError('Telegram invite unavailable');
      final expectedChat=int.tryParse('-100'+link.pathSegments[1]);
      if(expectedChat==null)throw StateError('Telegram invite unavailable');
      try{
        final check=await _td.request('checkChatInviteLink',{'invite_link':invite},const Duration(seconds:12));
        final kind=check['type'];
        final channel=kind is Map?kind['@type']=='inviteLinkChatTypeChannel':check['is_channel']==true;
        if(!active()||check['@type']!='chatInviteLinkInfo'||!channel||check['subscription_info']!=null||check['subscription_pricing']!=null||
          (check['chat_id']!=0&&check['chat_id']!=expectedChat))throw StateError('Telegram invite unavailable');
        if(!await _premiereAutoJoinEnabled()||!active()||ModalRoute.of(context)?.isCurrent!=true||
          FirebaseAuth.instance.currentUser?.uid!=widget.uid)throw StateError('Telegram auto join disabled');
        setState(()=>_status='Joining authorized channel…');
        final chat=await _td.request('joinChatByInviteLink',{'invite_link':invite},const Duration(seconds:20));
        if(!active()||chat['id']!=expectedChat)throw StateError('Telegram join unavailable');
      }catch(e){
        if(e is StateError&&(e.message=='Telegram auto join disabled'||e.message=='Telegram invite unavailable'))rethrow;
        throw StateError('Telegram join unavailable');
      }
      if(!active()||FirebaseAuth.instance.currentUser?.uid!=widget.uid)throw StateError('Session closed');
      final result=await resolve();
      if(!active()||result['message'] is! Map||result['message']['chat_id']!=expectedChat)
        throw StateError('Telegram video access unavailable');
      return result;
    }
    if(!widget.premiereAds||widget.premiereInitialId.isEmpty||link==null||
       link.scheme!='https'||link.host!='t.me'||link.hasPort||link.userInfo.isNotEmpty||link.hasQuery||link.hasFragment||
       !RegExp(r'^/[A-Za-z][A-Za-z0-9_]{4,31}/[1-9][0-9]{0,15}$').hasMatch(link.path)||
       const {'joinchat','addlist','proxy','socks','share','login'}.contains(link.pathSegments.first.toLowerCase()))
      throw StateError('Telegram video access unavailable');
    final username=link.pathSegments.first;
    final chat=await _td.request('searchPublicChat',{'username':username},const Duration(seconds:8));
    final chatId=chat['id'],type=chat['type'];
    if(!active()||chatId is! int||type is! Map||type['@type']!='chatTypeSupergroup'||type['is_channel']!=true||
       type['supergroup_id'] is! int)throw StateError('Telegram video access unavailable');
    final group=await _td.request('getSupergroup',{'supergroup_id':type['supergroup_id']},const Duration(seconds:8));
    final membership=group['status'];
    if(!active()||membership is! Map||membership['@type']!='chatMemberStatusLeft'||
       group['is_channel']!=true)throw StateError('Telegram video access unavailable');
    if(!context.mounted||ModalRoute.of(context)?.isCurrent!=true)throw StateError('Screen closed');
    if(!await _premiereAutoJoinEnabled())throw StateError('Telegram auto join disabled');
    if(!active()||ModalRoute.of(context)?.isCurrent!=true)throw StateError('Screen closed');
    setState(()=>_status='Joining channel…');
    try{await _td.request('joinChat',{'chat_id':chatId},const Duration(seconds:15));}
    catch(_){throw StateError('Telegram join unavailable');}
    if(!active())throw StateError('Screen closed');
    final joined=await _td.request('getSupergroup',{'supergroup_id':type['supergroup_id']},const Duration(seconds:8));
    final status=joined['status'];
    if(!active()||status is! Map||!const {'chatMemberStatusMember','chatMemberStatusAdministrator','chatMemberStatusCreator'}.contains(status['@type']))
      throw StateError('Telegram join unavailable');
    final result=await resolve();
    if(!active()||result['message'] is! Map||result['message']['chat_id']!=chatId)
      throw StateError('Telegram video access unavailable');
    return result;
  }
  Future<void> _openVideo([Map<String,dynamic>? selected]) async {
    if(_opening||_downloading||!_valid)return;
    final generation = ++_videoOpenGeneration;
    _opening=true;
    try{
      setState((){_status='Checking your channel access…';_premierePreparationError='';_premiereNeedsJoin=false;});
      if(widget.preparePremiere!=null){
        final prepared=await widget.preparePremiere!();
        if(!_valid||generation!=_videoOpenGeneration||_td.auth!='authorizationStateReady')return;
        _preparedMessageUrl=prepared.$1;_preparedEditions=prepared.$2;
      }
      final info=selected==null?await _resolvePremiereMessage():null;
      if (!_valid || generation != _videoOpenGeneration) return;
      final message=selected??info?['message'];
      if(message is! Map)throw StateError('Message unavailable');
      // Do not export protected or paid media through a custom HTTP bridge.
      if(!await _telegramPlaybackPermitted(message))throw StateError('Protected media');
      if(!_valid||generation!=_videoOpenGeneration)return;
      final content=message['content'];
      if(content is! Map)throw StateError('Not a video');
      final typed=Map<String,dynamic>.from(message);
      final media=_videoMedia(typed);
      if(media==null)throw StateError('Unsupported media');
      final filename=media['file_name']?.toString().trim()??'';
      final caption=_messageText(typed).split('\n').first.trim();
      _videoTitle=filename.isNotEmpty?filename:caption.isNotEmpty?caption:widget.title;
      final duration = media['duration'];
      final seconds = duration is int && duration > 0 ? duration : 0;
      // Keep direct playback for short chat clips; longer clips share the Premiere preview.
      final direct = _browse && !widget.videosOnly && seconds > 0 && seconds < 60;
      final image = direct ? null : _messageImage(typed);
      final posterFuture = image == null ? Future<String?>.value(null) : _cachedImage(image);
      final onlinePoster = direct ? null : (_premierePreviewPosterFuture??=widget.premierePoster?.call());
      final file=await _telegramPlaybackFile(typed);
      if(!_valid||generation!=_videoOpenGeneration)return;
      final declaredMime=media['mime_type']?.toString()??'';
      final name=media['file_name']?.toString().toLowerCase()??'';
      final mime=declaredMime.startsWith('video/')?declaredMime:name.endsWith('.mkv')?'video/x-matroska':name.endsWith('.webm')?'video/webm':name.endsWith('.mov')?'video/quicktime':'video/mp4';
      final range=_TelegramRangeStream(_td,file['id'] as int,file['size'] as int,mime);
      _range=range;
      unawaited(_td.request('downloadFile', {'file_id': file['id'], 'priority': 20,
        'offset': 0, 'limit': min(widget.premiereAds ? 2 * 1024 * 1024 : 1024 * 1024, file['size'] as int),
        'synchronous': false},
        const Duration(seconds: 5)).then<void>((_) {}, onError: (Object _) {}));
      final url=await range.start();
      if (!_valid || !identical(_range, range)) return;
      if(widget.premiereInitialId.isNotEmpty){_editionRanges[widget.premiereInitialId]=range;_editionUrls[widget.premiereInitialId]=url;_editionPosts[widget.premiereInitialId]=typed;}
      final title = _videoTitle.trim().isNotEmpty ? _videoTitle.trim() : widget.title;
      final sourceChat = typed['chat_id'];
      final sourceMessage = typed['id'];
      final share = widget.shareVideo ?? (sourceChat is int && sourceMessage is int
          ? (BuildContext page) => _copyVideoPostLink(page, sourceChat, sourceMessage, typed)
          : null);
      String historySource='';
      if(sourceChat is int&&sourceMessage is int){
        try {
          final me=await _td.request('getMe',const {},const Duration(seconds:5));
          if(!_valid||generation!=_videoOpenGeneration||!identical(_range,range))return;
          if(me['id'] is int)historySource=MayaTelegramUi.historyReference(me['id'] as int,sourceChat,sourceMessage)?.toString()??'';
        }catch(_){}
      }
      if(!_valid||generation!=_videoOpenGeneration||!identical(_range,range))return;
      final publicCommunity=widget.premiereAds&&widget.premiereInitialId.isNotEmpty;
      final firstEdition=_premiereEditions.where((e)=>e['id']==widget.premiereInitialId).firstOrNull;
      final group=firstEdition?['premiereGroup']?.toString()??'';
      final episode=firstEdition?['editionEpisode']?.toString()??'';
      final communitySource=publicCommunity?Uri.https('www.mayajaal.online','/premiere-community',
        group.isNotEmpty&&episode.isNotEmpty?{'group':group,'episode':episode}:{'id':widget.premiereInitialId}).toString():'';
      final player = NativeVideoPlayerScreen(
        telegramHistorySource:historySource,
        telegramCommunitySource:communitySource,
        telegramReaction:publicCommunity?null:(value)=>_playerTelegramReaction(typed,value,generation),
        telegramComments:publicCommunity?null:(page)=>_playerTelegramComments(page,typed,generation),
        telegramDownloadAllowed:(edition)async{
          if(!_valid||generation!=_videoOpenGeneration||_td.auth!='authorizationStateReady')return false;
          final post=edition.isEmpty?typed:_editionPosts[edition];
          if(post==null||post['chat_id'] is! int||post['id'] is! int)return false;
          final fresh=await _td.request('getMessage',{'chat_id':post['chat_id'],'message_id':post['id']},const Duration(seconds:8));
          if(!_valid||generation!=_videoOpenGeneration||fresh['id']!=post['id']||fresh['chat_id']!=post['chat_id'])return false;
          if(!await _telegramPlaybackPermitted(fresh)||!_valid||generation!=_videoOpenGeneration)return false;
          return _videoFile(fresh)?['id']==_videoFile(post)?['id'];
        },
        telegramHistoryPoster:()async{
          if(!_valid||generation!=_videoOpenGeneration)return null;
          final fallback=_miniPoster(typed);
          final thumbnail=_messageImage(typed);
          if(thumbnail==null)return fallback;
          final path=await _cachedImage(thumbnail);
          if(!_valid||generation!=_videoOpenGeneration)return null;
          if(path==null)return fallback;
          final file=File(path);
          if(await file.length()>600000)return fallback;
          final bytes=await file.readAsBytes();
          if(!_valid||generation!=_videoOpenGeneration)return null;
          return bytes.isNotEmpty&&bytes.length<=600000?base64Encode(bytes):fallback;
        },
        videoUrl: url.toString(), title: title,
        thumbnailUrl: _miniPoster(typed),
        uploader: _chatTitle.isNotEmpty ? _chatTitle : 'Telegram',
        sourcePageUrl: '', videoId: '', privateTelegram: true,
        catalogReferral: widget.catalogReferral, onTelegramShare: share,
        telegramAdsAllowed: _communityAds || widget.premiereAds,
        sourceDuration: Duration(seconds: seconds),
        premiereInitialId:widget.premiereInitialId,premiereEditions:_premiereEditions,
        resolvePremiereEdition:_premiereEditions.length>1?_resolvePremiereEdition:null,
        retainPremiereEdition:(id)=>_closeEditionRanges(keep:id),
      );
      Widget makePoster(){
        final fallback = _inlineThumbnail(typed,
          const Center(child: Icon(Icons.movie_outlined, size: 48, color: Colors.white38)));
        return FutureBuilder<String?>(
          future: onlinePoster,
          builder: (_, poster) {
            Widget telegramFallback() => FutureBuilder<String?>(
              future: posterFuture,
              builder: (_, snapshot) {
                final path = snapshot.data;
                return path == null ? fallback : Image.file(File(path), fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => fallback);
              },
            );
            final url = poster.data;
            return url == null ? telegramFallback() : Image.network(url,fit:BoxFit.contain,
              errorBuilder: (_, __, ___) => telegramFallback());
          },
        );
      }
      final quality=widget.premiereQuality.isNotEmpty ? widget.premiereQuality : media['height'] is int && (media['height'] as int) > 0 ? '${media['height']}p' : '';
      final durationText=seconds > 0 ? '${seconds ~/ 3600}h ${(seconds % 3600) ~/ 60}m' : '';
      if(_inlinePremiere){
        if(!_valid||generation!=_videoOpenGeneration)return;
        setState((){
          _premierePreparedPlayer=player;
          _premierePreparedPoster=makePoster();
          _premierePreparedSize=_videoSize(typed);
          _premierePreparedQuality=quality;
          _premierePreparedDuration=durationText;
        });
        return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) {
        if (direct) return player;
        return StreamPreviewScreen.telegram(
          onTelegramShare: share,telegramPoster:makePoster(),
          localTelegramDetails:_videoSize(typed),localTelegramQuality:quality,localTelegramDuration:durationText,
          player:player,
        );
      }));
      if (!_valid || generation != _videoOpenGeneration) return;
      await _closeVideo();
      if (!_browse && _valid && _videoOpenGeneration == generation + 1 &&
          ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
    }catch(e){
      if (!_valid || generation != _videoOpenGeneration) return;
      await _closeVideo();
      if(_valid && _videoOpenGeneration == generation + 1){
        final reason=e is StateError?e.message.toString():'';
        final String status;
        if(reason=='Telegram auto join disabled'){
          status='This video requires Telegram channel membership.';
        }else if(reason=='Telegram invite unavailable'){
          status='The publisher has not provided a usable channel invitation. (TG-08)';
        }else if(reason=='Telegram join unavailable'){
          status='Telegram did not confirm channel membership. Approval may be required. (TG-07)';
        }else if(reason.startsWith('Telegram video access')||reason=='Message unavailable'){
          status='Telegram could not open this post for your account. Check channel access. (TG-01)';
        }else if(reason=='Protected media'){
          status='Telegram did not confirm permission to play this media. Check channel access or content restrictions. (TG-02)';
        }else if(reason=='Unsupported media'||reason=='Not a video'){
          status='This post is not a supported video or video document. (TG-03)';
        }else if(reason=='No media file'||reason=='Media size unavailable'){
          status='Telegram did not provide complete video file details. Retry video. (TG-04)';
        }else if(e is TimeoutException){
          status='Telegram did not respond in time. Retry video. (TG-05)';
        }else{
          status='Video could not be prepared on this device. Retry video. (TG-06)';
        }
        setState((){_status=status;_premierePreparationError=status;_premiereNeedsJoin=reason=='Telegram auto join disabled';_explicitPremiereJoinSession=null;});
      }
    }
  }
  @override void dispose(){
    _stopped=true;
    _searchDebounce?.cancel();_searchGeneration++;_imageCache.clear();
    _saveReadTimer?.cancel();
    _chatListScroll.dispose();_chatScroll.dispose();
    _resendTicker?.cancel();
    _input.dispose();_lastName.dispose();_search.dispose();_searchFocus.dispose();_searchListScroll.dispose();_compose.dispose();
    unawaited(_userSub?.cancel());unawaited(_authSub?.cancel());unawaited(_messageSub?.cancel());
    unawaited(_range?.close());
    unawaited(_closeEditionRanges());
    _releaseSession();
    super.dispose();
  }
  @override Widget build(BuildContext context){
    // Wait for TDLib's actual authorization state. An unknown/restoring
    // session must never briefly render the ten-second preview before login.
    if(_inlinePremiere&&_state=='authorizationStateReady'&&_td.auth=='authorizationStateReady'){
      final row=widget.premierePreviewRow;
      final size=row['size'],duration=row['duration'];
      final initialSize=size is num&&size>0?'${(size/(1024*1024)).toStringAsFixed(1)} MiB':'';
      final initialDuration=duration is num&&duration>0?'${duration.toInt()~/60}m ${duration.toInt()%60}s':'';
      final languages=row['languages'];
      final error=!_valid?'MayaJaal account changed. Close this screen.':_premierePreparationError.isNotEmpty?_premierePreparationError:
        (!_waitingSession&&!_ownsSession?_status:'');
      return StreamPreviewScreen.telegram(
        player:_valid&&_state=='authorizationStateReady'?_premierePreparedPlayer:null,
        initialTitle:widget.title,localTelegramPending:true,localTelegramError:error,
        retryLocalTelegram:!_valid?null:()=>unawaited(_state=='authorizationStateReady'?_openVideo():_start()),
        requestLocalTelegramJoin:_valid&&_premiereNeedsJoin&&!_opening&&_state=='authorizationStateReady'?_joinCurrentPremiere:null,
        localTelegramDetails:_premierePreparedSize.isNotEmpty?_premierePreparedSize:initialSize,
        localTelegramQuality:_premierePreparedQuality.isNotEmpty?_premierePreparedQuality:widget.premiereQuality,
        localTelegramDuration:_premierePreparedDuration.isNotEmpty?_premierePreparedDuration:initialDuration,
        localTelegramLanguage:languages is List?languages.whereType<String>().join(' / '):'',
        onTelegramShare:widget.shareVideo,
        telegramPoster:_premierePreparedPoster??FutureBuilder<String?>(
          future:_premierePreviewPosterFuture??=widget.premierePoster?.call(),
          builder:(_,snapshot){
            const fallback=Center(child:Icon(Icons.movie_outlined,size:48,color:Colors.white38));
            final url=snapshot.data;
            return url==null?fallback:Image.network(url,fit:BoxFit.contain,errorBuilder:(_,__,___)=>fallback);
          },
        ),
      );
    }
    final phone=_phoneEntry;
    final signingOut=_logoutRequested||_stateBeforeCloseWasLogout;
    final smsOtp = !phone && _state == 'authorizationStateWaitCode' && _td.smsCodeExpected;
    final telegramOtp = _state == 'authorizationStateWaitCode' && _td.telegramCodeExpected;
    final smsFallback = _state == 'authorizationStateWaitCode' && _td.nextCodeIsSms;
    final hindi = Localizations.localeOf(context).languageCode == 'hi';
    final password=!phone && _state=='authorizationStateWaitPassword';
    final email=!phone && _state=='authorizationStateWaitEmailAddress';
    final registration = !phone && _state == 'authorizationStateWaitRegistration';
    final terms = _td.registrationTerms;
    final termsText = terms?['text'];
    final input=registration||phone||password||email||const ['authorizationStateWaitCode','authorizationStateWaitEmailCode'].contains(_state);
    final searchHeader=_browse&&_searchPage&&_chatId==null&&_state=='authorizationStateReady';
    final intercept=(_canChangeLoginPhone&&!_editingLoginPhone)||(_phoneEntry&&_busy)||(_browse&&(widget.onExit!=null||_chatId!=null||_opening||searchHeader));
    return PopScope<Object?>(canPop:!intercept,onPopInvokedWithResult:(didPop,_){if(!didPop&&intercept)unawaited(_goBack());},
      child:Scaffold(
      backgroundColor:AppThemes.kBg,
      appBar:AppBar(leading:intercept?IconButton(tooltip:'Back',icon:const Icon(Icons.arrow_back),onPressed:()=>unawaited(_goBack())):null,title:searchHeader?TextField(controller:_search,focusNode:_searchFocus,autofocus:false,textInputAction:TextInputAction.search,enableIMEPersonalizedLearning:false,
        decoration:const InputDecoration(hintText:'Search',border:InputBorder.none,enabledBorder:InputBorder.none,focusedBorder:InputBorder.none,filled:false),onChanged:_queueSearch,onSubmitted:(_)=>_searchFocus.unfocus()):_selectedPosts.isNotEmpty?Text('${_selectedPosts.length} selected'):_chatId!=null?_chatHeading():FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.asset('assets/icon/logo.png', width: 32, height: 32, fit: BoxFit.cover)),
        const SizedBox(width: 9),
        const Text.rich(TextSpan(children: [TextSpan(text: 'Maya', style: TextStyle(color: Colors.white)), TextSpan(text: 'Gram', style: TextStyle(color: AppThemes.kGreen))]), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 25, letterSpacing: -.7)),
        if (widget.groupsOnly) const Padding(padding: EdgeInsets.only(left: 10), child: Text('My Channels', style: TextStyle(fontSize: 13, color: Colors.white70))),
      ])),actions:[
        if(_mayaInlineProbeEnabled && _browse && !searchHeader && !widget.groupsOnly && _chatId == null && _state == 'authorizationStateReady' && !_opening)
          IconButton(tooltip:'Inline video test', icon:const Icon(Icons.science_outlined), onPressed:()=>unawaited(_runInlineVideoProbe())),
        if(searchHeader)...[
          if(_search.text.isNotEmpty)IconButton(tooltip:'Clear search',icon:const Icon(Icons.close),onPressed:(){_search.clear();_queueSearch('');_searchFocus.requestFocus();}),
          if(!widget.groupsOnly)IconButton(tooltip:'Contacts',icon:const Icon(Icons.contacts_outlined),onPressed:()=>unawaited(_showContacts())),
        ]else if (_selectedPosts.isNotEmpty) ...[
          if (_selectedPosts.length == 1) IconButton(tooltip: 'Post actions',icon:const Icon(Icons.more_horiz),onPressed: () { final post=_messages.where((m)=>_selectedPosts.contains(m['id'])).firstOrNull; if(post!=null){setState(_selectedPosts.clear);unawaited(_messageOptions(post));} }),
          IconButton(tooltip: 'Select all loaded posts', icon: const Icon(Icons.select_all),
            onPressed: _manageBusy ? null : () => setState(() =>
              _selectedPosts.addAll(_messages.map((post) => post['id']).whereType<int>()
                .where((id) => !_selectedPosts.contains(id)).take(100 - _selectedPosts.length).toList()))),
          IconButton(tooltip: 'Forward selected posts', icon: const Icon(Icons.forward_rounded),
            onPressed: _manageBusy || _forwarding ? null : () => unawaited(_forwardSelectedPosts())),
          IconButton(tooltip: 'Delete selected posts', icon: const Icon(Icons.delete_outline),
            onPressed: _manageBusy ? null : () => unawaited(_deleteSelectedPosts())),
        ] else if (_chatId != null && !_opening) PopupMenuButton<String>(
          tooltip: 'Chat menu', enabled: !_browseBusy && !_manageBusy,
          onSelected: (action) => unawaited(_chatAction(action)),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'profile', child: Text('Chat info')),
            const PopupMenuItem(value: 'search', child: Text('Search messages')),
            const PopupMenuItem(value: 'mute', child: Text('Notifications')),
            if (_isGroupChat) ...[
              const PopupMenuItem(value: 'manage', child: Text('Manage')),
              if (_isChannelChat) ...[
                const PopupMenuItem(value: 'stories', child: Text('Channel stories')),
                if (_canWriteChat) const PopupMenuItem(value: 'post-story', child: Text('Post photo story')),
              ],
              if (_canJoinChat) PopupMenuItem(value: 'follow', child: Text(_isChannelChat ? 'Follow channel' : 'Join group')),
              if (_canLeaveChat) PopupMenuItem(value: 'leave', child: Text(_isChannelChat ? 'Unfollow channel' : 'Leave group')),
            ],
            if (_botUserId != null) ...[
              const PopupMenuItem(value: 'report', child: Text('Report bot')),
              const PopupMenuItem(value: 'clear', child: Text('Clear history')),
              const PopupMenuItem(value: 'block', child: Text('Delete and block')),
            ],
            const PopupMenuItem(value: 'chat-id', child: Text('Copy chat ID')),
            const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
          ]),
        if(_browse&&_opening)IconButton(tooltip:'Close video',icon:const Icon(Icons.close),onPressed:()=>unawaited(_closeVideo())),
        if (_browse && !searchHeader && !widget.groupsOnly && _chatId == null && _state == 'authorizationStateReady')
          PopupMenuButton<String>(
            tooltip: 'MayaGram options',
            enabled: !_browseBusy && !_manageBusy,
            onSelected: (action) async {
              if (action == 'sync') {
                await _syncTelegramContacts();
              } else {
                await _createCommunity(action=='channel');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'channel', child: Text('New channel')),
              PopupMenuItem(value: 'group', child: Text('New group')),
              PopupMenuItem(value: 'sync', child: Text('Sync contacts')),
            ],
          ),
        if(_browse&&!searchHeader&&_chatId==null&&!_opening&&_state=='authorizationStateReady')
          IconButton(tooltip:'Settings',icon:const Icon(Icons.settings_outlined),onPressed:_manageBusy?null:()=>unawaited(_openMayaGramSettings())),
        if(_browse&&!searchHeader&&_chatId==null&&!_opening&&_state=='authorizationStateReady')IconButton(tooltip:'Search',icon:const Icon(Icons.search),onPressed:_openSearchPage),
      ]),
      bottomNavigationBar:phone?SafeArea(top:false,child:Padding(
        padding:const EdgeInsets.fromLTRB(20,8,20,10),
        child:FilledButton(
          onPressed:_busy?null:_submit,
          style:FilledButton.styleFrom(minimumSize:const Size.fromHeight(52),backgroundColor:AppThemes.kGreen,foregroundColor:Colors.black,
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),textStyle:const TextStyle(fontSize:15,fontWeight:FontWeight.w700)),
          child:Text(_busy?'Connecting…':_editingLoginPhone?'Send new code':'Continue'),
        ),
      )):null,
      body:SafeArea(child:signingOut?const Center(child:Column(mainAxisSize:MainAxisSize.min,children:[CircularProgressIndicator(),SizedBox(height:12),Text('Signing out…')])):_browse&&_state=='authorizationStateReady'?_browser():Center(child:SingleChildScrollView(padding:EdgeInsets.all(phone?16:24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          Container(width:phone?54:88,height:phone?54:88,padding:const EdgeInsets.all(5),decoration:BoxDecoration(color:AppThemes.kCardBg,borderRadius:BorderRadius.circular(24),border:Border.all(color:AppThemes.kGreen.withValues(alpha:.55))),child:ClipRRect(borderRadius:BorderRadius.circular(19),child:Image.asset('assets/icon/logo.png',fit:BoxFit.cover))),
          if(!phone)...[const SizedBox(height:20),const Text.rich(TextSpan(children:[TextSpan(text:'Maya',style:TextStyle(color:Colors.white)),TextSpan(text:'Gram',style:TextStyle(color:AppThemes.kGreen))]),style:TextStyle(fontFamily:'Roboto',fontSize:32,fontWeight:FontWeight.w800,letterSpacing:-1.2))],
          const SizedBox(height: 8),
          Text(_opening ? 'Preparing your video' : _state == 'authorizationStateReady' ? 'Account connected' : registration ? 'Create your MayaGram account' : phone ? 'Welcome to MayaGram' : password ? 'Two-step verification' : email ? 'Verify your email' : input ? 'Enter verification code' : 'Connect your account',
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -.3)),
          if (phone) const Padding(padding: EdgeInsets.only(top: 10), child: Text('Sign in with Telegram', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.5))),
          if (registration) ...[
            const SizedBox(height: 10),
            const Text('Add your name to create a Telegram account.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.5, color: Colors.white70)),
            const SizedBox(height: 14),
            const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.check_circle_outline_rounded, size: 18, color: AppThemes.kGreen),
              SizedBox(width: 6),
              Text('Phone verified', style: TextStyle(color: AppThemes.kGreen, fontSize: 13, fontWeight: FontWeight.w600)),
            ]),
          ],
          if (_status.isNotEmpty && !(phone && const {'Sign in directly to Telegram on this device.','Choose your country and enter your mobile number.'}.contains(_status)))
            Padding(padding: const EdgeInsets.only(top: 12), child: Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, height: 1.4))),
          if(!_ownsSession&&!_waitingSession&&!_opening) TextButton(onPressed:()=>unawaited(_start()),child:const Text('Retry connection')),
          if(!_browse&&!_opening&&_state=='authorizationStateReady') TextButton(onPressed:()=>unawaited(_openVideo()),child:const Text('Retry video')),
          if(_opening)const Padding(padding:EdgeInsets.only(top:16),child:CircularProgressIndicator()),
          if(input)...[
            SizedBox(height: phone?12:24),
            if (phone) ...[
              const Align(alignment: Alignment.centerLeft, child: Text('COUNTRY / REGION', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1, color: Colors.white60))),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56), foregroundColor: Colors.white, backgroundColor: AppThemes.kCardBg, side: const BorderSide(color: AppThemes.kBorder), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: _busy ? null : _pickCountry,
                child: Row(children: [Text(_country.flag, style: const TextStyle(fontSize: 24)), const SizedBox(width: 12), Expanded(child: Text(_country.name)), Text(_country.dial, style: const TextStyle(color: Colors.white70)), const SizedBox(width: 8), const Icon(Icons.keyboard_arrow_down_rounded)]))),
              const SizedBox(height: 14),
            ],
             AutofillGroup(
               key: ValueKey('maya-auth-$_state-$phone-$smsOtp'),
               onDisposeAction: AutofillContextAction.cancel,
               child: TextField(controller:_input,enabled:!_busy,obscureText:password,
               autofocus:smsOtp, enableIMEPersonalizedLearning:false,
              maxLength: registration ? 64 : null,
              autocorrect:false,enableSuggestions:smsOtp,autofillHints:phone?const [AutofillHints.telephoneNumber]:smsOtp?const [AutofillHints.oneTimeCode]:null,
              textCapitalization: registration ? TextCapitalization.words : TextCapitalization.none,
              keyboardType:phone?TextInputType.phone:email?TextInputType.emailAddress:registration?TextInputType.name:password?TextInputType.text:smsOtp?TextInputType.text:TextInputType.number,
              decoration:InputDecoration(prefixText:phone?_country.dial+' ':null,labelText:phone?'Mobile number':password?'Telegram two-step password':email?'Telegram email address':registration?'First name':'Telegram verification code'))),
            if (phone) TextButton.icon(
              onPressed: _busy ? null : _chooseTelegramPhone,
              icon: const Icon(Icons.sim_card_outlined),
              label: const Text('Use phone number'),
            ),
            if(phone)CheckboxListTile(
              contentPadding:EdgeInsets.zero,
              controlAffinity:ListTileControlAffinity.leading,
              value:_autoJoinAtLogin,
              onChanged:_busy?null:(value)=>setState(()=>_autoJoinAtLogin=value==true),
              dense:true,
              visualDensity:VisualDensity.compact,
              title:const Text('Auto-join channels (optional)',style:TextStyle(fontSize:14,fontWeight:FontWeight.w600)),
              subtitle:const Text('Poster taps may join Telegram channels. Disable in Settings.',style:TextStyle(fontSize:12,height:1.3)),
            ),
            if (registration) ...[
              const SizedBox(height: 12),
              TextField(controller: _lastName, enabled: !_busy, keyboardType: TextInputType.name, textCapitalization: TextCapitalization.words,
                maxLength: 64, decoration: const InputDecoration(labelText: 'Last name (optional)')),
              if (termsText is Map && termsText['text'] is String)
                SizedBox(height: 140, child: Scrollbar(child: SingleChildScrollView(
                  child: Text(termsText['text'] as String, style: const TextStyle(height: 1.45)),
                ))),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _acceptedTelegramTerms,
                onChanged: _busy ? null : (value) => setState(() => _acceptedTelegramTerms = value == true),
                title: const Text('I accept the Telegram Terms of Service'),
                subtitle: terms?['min_user_age'] is int && (terms!['min_user_age'] as int) > 0
                    ? Text('I confirm I am at least ${terms['min_user_age']} years old.') : null,
              ),
            ],
            if(!phone)const SizedBox(height: 16),
            if(!phone)SizedBox(width: double.infinity, child: FilledButton(
              onPressed: _busy || (registration && !_acceptedTelegramTerms) ? null : _submit,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: AppThemes.kGreen, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              child: Text(_busy ? 'Connecting…' : phone ? 'Continue' :
                registration ? 'Create account' : 'Verify and continue'),
            )),

            if (!phone && _canChangeLoginPhone)
              TextButton.icon(onPressed:_busy?null:_changeLoginPhone,
                icon:const Icon(Icons.edit_outlined,size:18),
                label:Text(hindi?'मोबाइल नंबर बदलें':'Change phone number')),
            if (!phone && (_state == 'authorizationStateWaitCode' || _state == 'authorizationStateWaitEmailCode')) ...[
              if (smsOtp || telegramOtp)
                Padding(padding: const EdgeInsets.only(top: 14), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(smsOtp ? Icons.chat_bubble_outline : Icons.send_rounded, color: AppThemes.kGreen),
                  const SizedBox(width: 8),
                  Flexible(child: Text(smsOtp ? (hindi ? 'OTP मोबाइल SMS पर भेजा गया है' : 'Code sent by SMS') : (hindi ? 'OTP Telegram ऐप में भेजा गया है' : 'Code sent to Telegram'), style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white))),
                ])),
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(smsOtp ? (hindi ? 'कीबोर्ड में दिख रहा OTP चुनें और Verify दबाएँ। नहीं दिखे तो मोबाइल के SMS से कोड डालें।' : 'Tap the code suggested by your keyboard, then tap Verify. If there is no suggestion, enter the code from your SMS.') : telegramOtp ? (hindi ? 'Telegram ऐप में Telegram की आधिकारिक चैट खोलें। वहाँ से कोड लेकर यहाँ डालें।' : 'Open the official Telegram chat on a device where you are already logged in. Enter the code here.') : _td.deliveryHint.isEmpty ? 'Check the delivery method shown by Telegram, then enter the code here.' : _td.deliveryHint, textAlign: TextAlign.center)),
              if (smsFallback) ...[
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: OutlinedButton.icon(
                  onPressed: _busy || _resendSeconds > 0 ? null : _resendCode,
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: Text(_resendSeconds > 0 ? (hindi ? 'SMS के लिए ${_resendSeconds}s रुकें' : 'SMS available in ${_resendSeconds}s') : (hindi ? 'SMS से OTP मँगाएँ' : 'Send code by SMS')),
                )),
              ] else if (_td.resendAvailable)
                TextButton.icon(onPressed: _busy || _resendSeconds > 0 ? null : _resendCode,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(_resendSeconds > 0 ? 'Resend code in ${_resendSeconds}s' : 'Resend verification code'))
              else const Padding(padding: EdgeInsets.only(top: 10), child: Text('Telegram has not offered another delivery method yet.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.white60))),
            ],
          ],
          const SizedBox(height:12),
          const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.verified_user_outlined, size: 16, color: AppThemes.kGreen), SizedBox(width: 7), Flexible(child: Text('Authentication via Telegram', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white70)))]),
          const SizedBox(height: 6),
          const Text('Telegram session stays on this device.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.white60, height: 1.5)),
        ],
      ))))),
    ));
  }
}

class _MayaInlinePostText extends StatefulWidget {
  final Map<String,dynamic> message;
  final String fallback;
  final ValueChanged<Uri>? onLink;
  const _MayaInlinePostText({required this.message,required this.fallback,required this.onLink});
  @override State<_MayaInlinePostText> createState()=>_MayaInlinePostTextState();
}
class _MayaInlinePostTextState extends State<_MayaInlinePostText>{
  final _recognizers=<TapGestureRecognizer>[];
  void _clear(){for(final recognizer in _recognizers){recognizer.dispose();}_recognizers.clear();}
  @override void dispose(){_clear();super.dispose();}
  @override Widget build(BuildContext context){
    _clear();
    final content=widget.message['content'];
    final formatted=content is Map?content['text']??content['caption']:null;
    final text=formatted is Map?formatted['text']?.toString()??'':'';
    if(text.isEmpty)return Text(widget.fallback,style:const TextStyle(fontSize:15,height:1.35));
    final spans=<InlineSpan>[];
    final links=<int,MapEntry<int,Uri>>{};
    void add(int start,int end,String raw){
      if(start<0||end<=start||end>text.length)return;
      final lower=raw.toLowerCase();
      final bare=RegExp(r'^(?:www\.|t\.me/|(?:terabox\.com|1024terabox\.com|freeterabox\.com|teraboxapp\.com|terabox\.club|terabox\.link)/)').hasMatch(lower);
      final value=raw.startsWith('@')?'https://t.me/'+raw.substring(1):bare?'https://'+raw:raw;
      final uri=Uri.tryParse(value);
      if(uri==null||!const ['https','http'].contains(uri.scheme)||uri.host.isEmpty||uri.userInfo.isNotEmpty)return;
      if(links.entries.any((e)=>start<e.value.key&&end>e.key))return;
      links[start]=MapEntry(end,uri);
    }
    final entities=formatted is Map?formatted['entities']:null;
    if(entities is List){
      for(final entity in entities){
        if(entity is! Map||entity['offset'] is! int||entity['length'] is! int||entity['type'] is! Map)continue;
        final start=entity['offset'] as int,end=start+(entity['length'] as int);
        if(start<0||end<=start||end>text.length)continue;
        final type=entity['type'] as Map,kind=type['@type'];
        if(kind=='textEntityTypeTextUrl'&&type['url'] is String)add(start,end,type['url'] as String);
        if(kind=='textEntityTypeUrl'||kind=='textEntityTypeMention')add(start,end,text.substring(start,end));
      }
    }
    for(final match in RegExp(r'(?:https?://|www\.|t\.me/|\b(?:terabox\.com|1024terabox\.com|freeterabox\.com|teraboxapp\.com|terabox\.club|terabox\.link)/)[^\s<>"]+|@[A-Za-z][A-Za-z0-9_]{3,31}',caseSensitive:false).allMatches(text)){
      final raw=match.group(0)!.replaceFirst(RegExp(r'[.,!;:)\]}]+$'),'');
      add(match.start,match.start+raw.length,raw);
    }
    var cursor=0;
    final starts=links.keys.toList()..sort();
    for(final start in starts){
      final link=links[start]!;
      if(start<cursor)continue;
      if(start>cursor)spans.add(TextSpan(text:text.substring(cursor,start)));
      TapGestureRecognizer? tap;
      if(widget.onLink!=null){
        tap=TapGestureRecognizer()..onTap=(){
          final open=widget.onLink;
          if(open!=null){
            unawaited(HapticFeedback.selectionClick());
            open(link.value);
          }
        };
        _recognizers.add(tap);
      }
      spans.add(TextSpan(text:text.substring(start,link.key),style:const TextStyle(color:AppThemes.kGreen,decoration:TextDecoration.underline,fontWeight:FontWeight.w600),recognizer:tap,mouseCursor:tap!=null?SystemMouseCursors.click:null));
      cursor=link.key;
    }
    if(cursor<text.length)spans.add(TextSpan(text:text.substring(cursor)));
    return Text.rich(TextSpan(children:spans),style:const TextStyle(fontSize:15,height:1.35));
  }
}


class _MayaBotAction extends StatefulWidget {
  const _MayaBotAction({required this.label, this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  State<_MayaBotAction> createState() => _MayaBotActionState();
}

class _MayaBotActionState extends State<_MayaBotAction> with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this, duration: const Duration(seconds: 4));

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animate = widget.onPressed != null && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_phase.isAnimating) _phase.repeat();
    if (!animate && _phase.isAnimating) _phase.stop();
    return AnimatedBuilder(
      animation: _phase,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(double.infinity, 42),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          backgroundColor: AppThemes.kCardBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        ),
        onPressed: widget.onPressed,
        child: Text(widget.label, textAlign: TextAlign.center, softWrap: true),
      ),
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: SweepGradient(
            transform: GradientRotation(_phase.value * 2 * pi),
            colors: const [Color(0xff4d272a), Color(0xffff374e), Color(0xffffa0a8), Color(0xff4d272a)],
            stops: const [0, .12, .19, .29],
          ),
        ),
        child: Padding(padding: const EdgeInsets.all(1), child: child),
      ),
    );
  }
}


class _MayaInlineProbePlayer extends StatefulWidget {
  final Uri url;
  final _TdSession session;
  final bool Function() validSession;
  const _MayaInlineProbePlayer({required this.url, required this.session,
    required this.validSession});
  @override
  State<_MayaInlineProbePlayer> createState() => _MayaInlineProbePlayerState();
}
class _MayaInlineProbePlayerState extends State<_MayaInlineProbePlayer> {
  late final VideoPlayerController _controller;
  StreamSubscription<String>? _auth;
  StreamSubscription<User?>? _firebase;
  bool _ready = false, _failed = false, _revoked = false;
  int _startupMs = 0;
  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(widget.url);
    _controller.addListener(_onVideo);
    _auth = widget.session.authUpdates.stream.listen((_) => _checkSession());
    _firebase = FirebaseAuth.instance.authStateChanges().listen((_) => _checkSession());
    unawaited(_initialize());
  }
  void _checkSession() {
    if (!mounted || widget.validSession() || _revoked) return;
    setState(() => _revoked = true);
    unawaited(_controller.pause().catchError((Object _) {}));
  }
  void _onVideo() {
    if (!mounted) return;
    _checkSession();
    if (_controller.value.hasError && !_failed) setState(() => _failed = true);
  }
  Future<void> _initialize() async {
    final watch = Stopwatch()..start();
    try {
      if (!widget.validSession()) throw StateError('Session closed');
      await _controller.initialize().timeout(const Duration(seconds: 45));
      if (!mounted || !widget.validSession() || _revoked) return;
      setState(() { _ready = true; _startupMs = watch.elapsedMilliseconds; });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }
  @override
  void dispose() {
    _auth?.cancel();
    _firebase?.cancel();
    _controller.removeListener(_onVideo);
    unawaited(_controller.dispose());
    super.dispose();
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Inline video test')),
    body: SafeArea(child: Center(child: _revoked
      ? const Text('Session ended. Close the test.')
      : _failed ? const Text('Playback failed. No channel join was attempted.')
      : !_ready ? const CircularProgressIndicator()
      : Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Player initialized in ${_startupMs} ms'),
          const Text('Test only: device session, no chat message'),
          AspectRatio(aspectRatio: _controller.value.aspectRatio,
            child: VideoPlayer(_controller)),
          VideoProgressIndicator(_controller, allowScrubbing: true),
          ValueListenableBuilder<VideoPlayerValue>(
            valueListenable: _controller,
            builder: (context, value, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(tooltip: value.isPlaying ? 'Pause' : 'Play',
                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                  onPressed: () async {
                    if (!widget.validSession()) { _checkSession(); return; }
                    try {
                      if (value.isPlaying) { await _controller.pause(); }
                      else { await _controller.play(); }
                    } catch (_) { if (mounted) setState(() => _failed = true); }
                  }),
                Text('${value.position.inSeconds} / ${value.duration.inSeconds} s'),
              ]),
          ),
        ]))),
  );
}
