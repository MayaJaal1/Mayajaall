// Playback is restricted to a current, rights-reviewed catalog descriptor
// and the exact Telegram message visible to the authenticated account.
// Do not expose Telegram file IDs, credentials, or the local streaming URL
// to share links, resume storage, analytics, or any remote HTTP request.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'maya_telegram_session.dart';
import 'maya_telegram_cinema_auth.dart';

class MayaTelegramPlaybackDescriptor {
  final String id, uniqueId, mimeType, title, revision, invite;
  final int chatId, groupId, postId, size;
  const MayaTelegramPlaybackDescriptor._(this.id,this.uniqueId,this.mimeType,
    this.title,this.revision,this.invite,this.chatId,this.groupId,this.postId,this.size);

  static MayaTelegramPlaybackDescriptor parse(Map<String,dynamic> data,String expectedId) {
    final raw=data['playback'];
    if(data['success']!=true||raw is! Map||raw['id']!=expectedId) {
      throw StateError('Approved playback is unavailable');
    }
    final chat=raw['chatId'],group=raw['supergroupId'],post=raw['messageId'],size=raw['size'];
    final unique=raw['fileUniqueId'],mime=raw['mimeType'],title=raw['title'],rev=raw['sourceFingerprint'];
    if(chat is! int||group is! int||group<=0||chat.toString()!='-100'+group.toString()||
        post is! int||post<=0||size is! int||size<=0||size>5*1024*1024*1024||
        unique is! String||!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(unique)||
        mime is! String||!const {'video/mp4','video/webm','video/x-matroska','video/quicktime','video/mpeg'}.contains(mime)||
        title is! String||title.trim().isEmpty||title.length>220||
        rev is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(rev)) {
      throw StateError('Invalid playback approval');
    }
    final invite=data['invite'] is String?data['invite'] as String:'';
    return MayaTelegramPlaybackDescriptor._(expectedId,unique,mime,title,rev,invite,chat,group,post,size);
  }

  static Future<MayaTelegramPlaybackDescriptor> fetch(String id,String uid,{bool joinConsent=false}) async {
    if(!RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(id)||id.startsWith('draft_')) {
      throw StateError('Only approved publications can be played');
    }
    final user=FirebaseAuth.instance.currentUser;
    if(user?.uid!=uid)throw StateError('MayaJaal login required');
    final token=await user!.getIdToken();
    if(token==null)throw StateError('MayaJaal login required');
    final address=Uri.https('www.mayajaal.online','/api/telegram-cinema/catalog',{
      'playback':id,if(joinConsent)'join':'consent',
    });
    final client=http.Client();
    try {
      final request=http.Request('GET',address)..followRedirects=false;
      request.headers.addAll({'Authorization':'Bearer '+token,'Accept':'application/json'});
      final response=await client.send(request).timeout(const Duration(seconds:12));
      if(response.statusCode!=200||(response.contentLength??0)>16384)throw StateError('Approved playback unavailable');
      final bytes=<int>[];
      await for(final part in response.stream.timeout(const Duration(seconds:8))) {
        if(bytes.length+part.length>16384||FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Approved playback unavailable');
        bytes.addAll(part);
      }
      if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed');
      final json=jsonDecode(utf8.decode(bytes));
      if(json is! Map)throw StateError('Invalid playback approval');
      return parse(Map<String,dynamic>.from(json),id);
    } finally { client.close(); }
  }
}

/// An approved record cannot be swapped for an arbitrary Telegram file.
/// Membership, live message properties, and exact identity are checked
/// before returning a file identifier to the private local player.
Future<int> mayaVerifyTelegramFile(MayaTelegramSession session,MayaTelegramPlaybackDescriptor descriptor) async {
  if(session.auth.step!=TelegramCinemaStep.ready)throw StateError('Connect Telegram first');
  final client=session.client;
  final result=await client.request({'@type':'getMessageLinkInfo',
    'url':Uri.https('t.me','/c/'+descriptor.groupId.toString()+'/'+descriptor.postId.toString()).toString()});
  final message=result['message'];
  if(result['@type']!='messageLinkInfo'||result['chat_id']!=descriptor.chatId||
      message is! Map||message['chat_id']!=descriptor.chatId||message['id'] is! int) {
    throw StateError('Telegram video is no longer accessible');
  }
  final chat=await client.request({'@type':'getChat','chat_id':descriptor.chatId});
  final type=chat['type'];
  if(chat['@type']!='chat'||chat['id']!=descriptor.chatId||chat['has_protected_content']!=false||
      type is! Map||type['@type']!='chatTypeSupergroup'||type['supergroup_id']!=descriptor.groupId||
      type['is_channel']!=true)throw StateError('Protected or invalid channel');
  final me=await client.request({'@type':'getMe'});
  if(me['@type']!='user'||me['id'] is! int)throw StateError('Telegram identity unavailable');
  final member=await client.request({'@type':'getChatMember','chat_id':descriptor.chatId,
    'member_id':{'@type':'messageSenderUser','user_id':me['id']}});
  final status=member['status'];
  if(member['@type']!='chatMember'||status is! Map||
      !(const {'chatMemberStatusMember','chatMemberStatusAdministrator','chatMemberStatusCreator'}.contains(status['@type'])||
      (status['@type']=='chatMemberStatusRestricted'&&status['is_member']==true))) {
    throw StateError('Channel membership required');
  }
  final properties=await client.request({'@type':'getMessageProperties','chat_id':descriptor.chatId,'message_id':message['id']});
  if(properties['@type']!='messageProperties'||properties['can_be_saved']!=true||
      properties['has_protected_content_by_current_user']==true||properties['has_protected_content_by_other_user']==true) {
    throw StateError('Protected media cannot be played through this client');
  }
  final content=message['content'];
  if(content is! Map||content['has_spoiler']==true||content['is_secret']==true)throw StateError('Unsupported media');
  Map? media;
  Map? file;
  if(content['@type']=='messageVideo'&&content['video'] is Map) {
    media=content['video'] as Map;
    file=media['video'] is Map?media['video'] as Map:null;
  } else if(content['@type']=='messageDocument'&&content['document'] is Map) {
    media=content['document'] as Map;
    file=media['document'] is Map?media['document'] as Map:null;
  }
  final remote=file?['remote'],fileId=file?['id'];
  if(file==null||media==null||media['mime_type']!=descriptor.mimeType||
      fileId is! int||fileId<=0||file['size']!=descriptor.size||
      remote is! Map||remote['unique_id']!=descriptor.uniqueId) {
    throw StateError('The Telegram media changed or cannot be verified');
  }
  return fileId;
}

class MayaTelegramByteRange {
  final int start,end;
  final bool partial;
  const MayaTelegramByteRange(this.start,this.end,this.partial);
  int get length=>end-start+1;
  static MayaTelegramByteRange? parse(String? header,int size) {
    if(size<=0)return null;
    if(header==null)return MayaTelegramByteRange(0,size-1,false);
    final m=RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header.trim());
    if(m==null||m[1]!.isEmpty&&m[2]!.isEmpty)return null;
    if(m[1]!.isEmpty) {
      final suffix=int.tryParse(m[2]!);
      if(suffix==null||suffix<=0)return null;
      return MayaTelegramByteRange(math.max(0,size-suffix),size-1,true);
    }
    final start=int.tryParse(m[1]!);
    final last=m[2]!.isEmpty?size-1:int.tryParse(m[2]!);
    if(start==null||last==null||start<0||start>=size||last<start)return null;
    return MayaTelegramByteRange(start,math.min(last,size-1),true);
  }
}

/// One local player, one file, one active range request. Bytes never traverse
/// the MayaJaal VPS. All paths returned by TDLib must stay in this account's
/// private cache. The URL is a random, ephemeral loopback capability.
class MayaTelegramLocalStream {
  MayaTelegramLocalStream._(this.session,this.descriptor,this.uid,this.fileId,this._server,this._key);
  final MayaTelegramSession session;
  final MayaTelegramPlaybackDescriptor descriptor;
  final String uid;
  final int fileId;
  final HttpServer _server;
  final String _key;
  bool _closed=false;
  int _generation=0;
  Future<void>? _active;
  DateTime _approvedAt=DateTime.now();
  Uri get url=>Uri(scheme:'http',host:'127.0.0.1',port:_server.port,path:'/'+_key);
  bool get _valid=>!_closed&&FirebaseAuth.instance.currentUser?.uid==uid&&
    session.auth.step==TelegramCinemaStep.ready;

  static Future<MayaTelegramLocalStream> open(MayaTelegramSession session,
      MayaTelegramPlaybackDescriptor descriptor,String uid) async {
    if(FirebaseAuth.instance.currentUser?.uid!=uid)throw StateError('Account changed');
    final fileId=await mayaVerifyTelegramFile(session,descriptor);
    final random=math.Random.secure();
    final key=base64UrlEncode(List<int>.generate(32,(_)=>random.nextInt(256))).replaceAll('=','');
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,0,shared:false);
    final stream=MayaTelegramLocalStream._(session,descriptor,uid,fileId,server,key);
    server.listen((request)=>unawaited(stream._handle(request)));
    return stream;
  }

  Future<void> _handle(HttpRequest request) async {
    final response=request.response;
    var headersSent=false;
    try {
      response.headers.set(HttpHeaders.cacheControlHeader,'no-store');
      if(!_valid||request.uri.path!='/'+_key||request.uri.hasQuery||
          request.connectionInfo?.remoteAddress.isLoopback!=true) {
        response.statusCode=HttpStatus.notFound;return;
      }
      if(request.method!='GET'&&request.method!='HEAD') {
        response.statusCode=HttpStatus.methodNotAllowed;return;
      }
      final range=MayaTelegramByteRange.parse(request.headers.value(HttpHeaders.rangeHeader),descriptor.size);
      if(range==null) {
        response.statusCode=416;
        response.headers.set(HttpHeaders.contentRangeHeader,'bytes */'+descriptor.size.toString());
        return;
      }
      // Recheck approval when opening new ranges. Existing local reads
      // cannot extend a revoked publication indefinitely.
      if(DateTime.now().difference(_approvedAt)>const Duration(minutes:2)) {
        final now=await MayaTelegramPlaybackDescriptor.fetch(descriptor.id,uid);
        if(now.revision!=descriptor.revision||now.uniqueId!=descriptor.uniqueId||
            await mayaVerifyTelegramFile(session,now)!=fileId) {
          response.statusCode=HttpStatus.forbidden;return;
        }
        _approvedAt=DateTime.now();
      }
      response.statusCode=range.partial?HttpStatus.partialContent:HttpStatus.ok;
      response.headers.contentType=ContentType.parse(descriptor.mimeType);
      response.headers.set('Accept-Ranges','bytes');
      if(range.partial)response.headers.set(HttpHeaders.contentRangeHeader,
        'bytes '+range.start.toString()+'-'+range.end.toString()+'/'+descriptor.size.toString());
      response.contentLength=range.length;
      if(request.method=='HEAD')return;
      final generation=++_generation;
      final previous=_active;
      // Do not overlap TDLib offset/limit requests. A new seek cancels the
      // previous generation and waits for it to release its file handle.
      if(previous!=null) {
        try { await previous.timeout(const Duration(seconds:35)); } catch (_) {}
      }
      if(!_valid||generation!=_generation) {
        response.contentLength=0;response.statusCode=HttpStatus.serviceUnavailable;return;
      }
      headersSent=true;
      final transfer=_serveRange(response,range,generation);
      _active=transfer;
      try { await transfer; }
      finally { if(identical(_active,transfer))_active=null; }
    } catch (_) {
      if(!headersSent) {
        try { response.contentLength=0;response.statusCode=HttpStatus.serviceUnavailable; } catch (_) {}
      }
    } finally {
      try { await response.close(); } catch (_) {}
    }
  }

  Future<void> _serveRange(HttpResponse response,MayaTelegramByteRange range,int generation) async {
    final client=session.client;
    var position=range.start;
    var disconnected=false;
    unawaited(response.done.then<void>((_) { disconnected=true; },onError:(Object _,StackTrace __){disconnected=true;}));
    bool valid()=>_valid&&!disconnected&&generation==_generation;
    while(position<=range.end&&valid()) {
      // Do not allow an open range to keep downloading after revocation.
      if(DateTime.now().difference(_approvedAt)>const Duration(minutes:2)) {
        final now=await MayaTelegramPlaybackDescriptor.fetch(descriptor.id,uid);
        if(now.revision!=descriptor.revision||now.uniqueId!=descriptor.uniqueId||
            await mayaVerifyTelegramFile(session,now)!=fileId)return;
        _approvedAt=DateTime.now();
      }
      final window=math.min(4*1024*1024,range.end-position+1);
      final boundary=position+window;
      final start=await client.request({'@type':'downloadFile','file_id':fileId,'priority':16,
        'offset':position,'limit':window,'synchronous':false},timeout:const Duration(seconds:15));
      if(start['@type']!='file'||start['id']!=fileId)return;
      final clock=Stopwatch()..start();
      while(position<boundary&&valid()) {
        final prefix=await client.request({'@type':'getFileDownloadedPrefixSize','file_id':fileId,'offset':position},
          timeout:const Duration(seconds:8));
        final bytes=prefix['size'];
        if(prefix['@type']!='fileDownloadedPrefixSize'||bytes is! int||bytes<0)return;
        if(bytes==0) {
          if(clock.elapsed>const Duration(seconds:30))return;
          await Future<void>.delayed(const Duration(milliseconds:150));continue;
        }
        final current=await client.request({'@type':'getFile','file_id':fileId},timeout:const Duration(seconds:8));
        final local=current['local'];
        final path=local is Map?local['path']:null;
        if(current['@type']!='file'||current['id']!=fileId||path is! String||path.isEmpty)return;
        final file=File(path);
        final real=await file.resolveSymbolicLinks();
        final root=await Directory(session.directory.path+'/files').resolveSymbolicLinks();
        if(!real.startsWith(root+Platform.pathSeparator))return;
        final count=math.min(math.min(bytes,boundary-position),256*1024);
        final handle=await File(real).open();
        try {
          await handle.setPosition(position);
          final data=await handle.read(count);
          if(data.length!=count||!valid())return;
          response.add(data);
          await response.flush().timeout(const Duration(seconds:10));
          position+=count;
          clock.reset();
        } finally { await handle.close(); }
      }
    }
  }

  Future<void> close() async {
    if(_closed)return;
    _closed=true;_generation++;
    await _server.close(force:true);
    try { await _active?.timeout(const Duration(seconds:35)); } catch (_) {}
    // This only cancels the local download and deletes local TDLib cache;
    // never delete a Telegram channel post or a user's cloud media.
    try { await session.client.request({'@type':'cancelDownloadFile','file_id':fileId,'only_if_pending':false}); } catch (_) {}
    try { await session.client.request({'@type':'deleteFile','file_id':fileId}); } catch (_) {}
  }
}
