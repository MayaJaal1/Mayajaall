import 'dart:convert';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_data.dart';

class MayaWatchPoint {
  final Uri source;
  final Duration position,duration;
  final String audio;
  final int updated;
  const MayaWatchPoint({required this.source,this.position=Duration.zero,this.duration=Duration.zero,this.audio='',this.updated=0});
  bool get completed=>duration.inSeconds>15 && position>=duration-const Duration(seconds:5);
  Duration get resume=>completed?Duration.zero:position;
  Map<String,dynamic> toJson()=>{'source':source.toString(),'position':position.inMilliseconds,
    'duration':duration.inMilliseconds,'audio':audio,'updated':updated};
  static MayaWatchPoint? parse(dynamic raw){
    if(raw is! Map)return null;
    final source=Uri.tryParse('${raw['source']??''}');
    if(source?.scheme!='https')return null;
    int number(String key)=>(raw[key] is num?(raw[key] as num).toInt():0).clamp(0,key=='updated'?8640000000000000:31536000000).toInt();
    return MayaWatchPoint(source:source!,position:Duration(milliseconds:number('position')),
      duration:Duration(milliseconds:number('duration')),audio:'${raw['audio']??''}',updated:number('updated'));
  }
}

class MayaWatchProgress {
  static Future<void> _writes=Future<void>.value();
  // Per-account, per-title sync. Never upload signed media URL query tokens.
  static DatabaseReference? _cloud(String owner, String key) {
    if (FirebaseAuth.instance.currentUser?.uid != owner) return null;
    final id = crypto.sha256.convert(utf8.encode(key)).toString();
    return FirebaseDatabase.instance.ref('users/$owner/watchProgressV2/$id');
  }
  static Future<MayaWatchPoint?> _syncedPoint(String owner, String key, MayaWatchPoint? local) async {
    try {
      final ref = _cloud(owner,key);
      if(ref == null) return local;
      final snap = await ref.get().timeout(const Duration(seconds:2));
      if(FirebaseAuth.instance.currentUser?.uid != owner) return local;
      final remote = MayaWatchPoint.parse(snap.value);
      return remote != null && (local == null || remote.updated > local.updated) ? remote : local;
    } catch (_) { return local; }
  }
  static Future<void> _publish(String owner, String key, MayaWatchPoint point) async {
    try {
      final ref = _cloud(owner,key);
      if(ref == null || point.source.scheme != 'https' || point.source.userInfo.isNotEmpty) return;
      final safe = MayaWatchPoint(source:Uri.parse(identity(point.source)),position:point.position,
        duration:point.duration,audio:point.audio,updated:point.updated);
      await ref.runTransaction((raw) {
        if(FirebaseAuth.instance.currentUser?.uid != owner) return Transaction.abort();
        final previous = MayaWatchPoint.parse(raw);
        if(previous != null && previous.updated >= safe.updated) return Transaction.abort();
        return Transaction.success(safe.toJson());
      },applyLocally:false).timeout(const Duration(seconds:8));
    } catch (_) { /* Local progress remains available. */ }
  }

  static String identity(Uri source){
    source=MayaCatalogSource.canonicalUri(source);
    final parameters={for(final key in source.host=='7reels.cc'?['s','e']:['season','episode'])if(source.queryParameters.containsKey(key))key:source.queryParameters[key]!};
    return source.replace(query:parameters.isEmpty?'':null,queryParameters:parameters.isEmpty?null:parameters,fragment:'').removeFragment().toString().replaceFirst(RegExp(r'/$'),'');
  }
  static String family(Uri source){
    var path=source.path;
    if(source.pathSegments.length==6 && source.pathSegments[2]=='season' && source.pathSegments[4]=='episode')path='/'+source.pathSegments.take(2).join('/');
    return identity(source.replace(path:path,queryParameters:{},fragment:''));
  }
  static String _key(String owner)=>'maya_watch_progress_v1_$owner';
  static String _canonicalKey(String key) {
    for (final prefix in ['episode:', 'series:', 'audio:', 'alias:']) {
      if (!key.startsWith(prefix)) continue;
      final source=Uri.tryParse(key.substring(prefix.length));
      if(source!=null)return '$prefix${identity(source)}';
    }
    return key;
  }
  static Future<Map<String,dynamic>> _read(String owner) async {
    try {
      final raw=jsonDecode((await SharedPreferences.getInstance()).getString(_key(owner))??'{}');
      if(raw is! Map)return {};
      final saved=Map<String,dynamic>.from(raw);
      dynamic value(String key,dynamic raw) {
        final target=key.startsWith('alias:')&&raw is String?Uri.tryParse(raw):null;
        return target==null?raw:identity(target);
      }
      final data=<String,dynamic>{for(final entry in saved.entries)
        if(_canonicalKey(entry.key)==entry.key)entry.key:value(entry.key,entry.value)};
      for(final entry in saved.entries) {
        final key=_canonicalKey(entry.key);
        if(key==entry.key)continue;
        final previous=MayaWatchPoint.parse(data[key]);
        final incoming=MayaWatchPoint.parse(entry.value);
        if(!data.containsKey(key)||(incoming!=null&&previous!=null&&incoming.updated>previous.updated)) {
          data[key]=value(entry.key,entry.value);
        }
      }
      return data;
    }catch(_){}
    return {};
  }
  static Future<MayaWatchPoint?> episode(String owner,Uri source) async {
    final key='episode:${identity(source)}';
    return _syncedPoint(owner,key,MayaWatchPoint.parse((await _read(owner))[key]));
  }
  static String _root(Map<String,dynamic> data,Uri source){
    var root=family(source);final seen=<String>{root};
    for(var i=0;i<8;i++){
      final next=data['alias:$root'];if(next is! String||!seen.add(next))break;
      root=next;
    }
    return root;
  }
  static Future<MayaWatchPoint?> last(String owner,Uri source) async{
    final data=await _read(owner);final key='series:${_root(data,source)}';
    return _syncedPoint(owner,key,MayaWatchPoint.parse(data[key]));
  }
  static Future<String> audio(String owner,Uri source) async{
    final data=await _read(owner);return '${data['audio:${_root(data,source)}']??''}';
  }
  static Future<Map<String,MayaWatchPoint>> episodes(String owner,Iterable<Uri> sources) async {
    final data=await _read(owner);return {for(final source in sources)if(MayaWatchPoint.parse(data['episode:${identity(source)}']) case final point?)identity(source):point};
  }
  static Future<void> _mutate(String owner,Map<String,dynamic> Function(Map<String,dynamic>) values) {
    final next=_writes.then((_) async {
      final data=await _read(owner);data.addAll(values(data));
      while(data.length>2000)data.remove(data.keys.first);
      await (await SharedPreferences.getInstance()).setString(_key(owner),jsonEncode(data));
    });
    _writes=next.catchError((Object _){});return next;
  }
  static Future<void> setAudio(String owner,Uri source,String audio)=>_mutate(owner,(data)=>{'audio:${_root(data,source)}':audio});
  /// Called only after the player resolved the same published title/episode.
  /// All provider entry points then share continuation and audio preference.
  static Future<void> linkSeries(String owner,Uri from,Uri to)=>_mutate(owner,(data){
    final previous=_root(data,from),canonical=_root(data,to);
    if(previous==canonical)return {};
    final oldPoint=MayaWatchPoint.parse(data['series:$previous']);
    final newPoint=MayaWatchPoint.parse(data['series:$canonical']);
    return {
      'alias:$previous':canonical,
      if(oldPoint!=null && (newPoint==null||oldPoint.updated>newPoint.updated))'series:$canonical':oldPoint.toJson(),
      if(data.containsKey('audio:$previous'))'audio:$canonical':data['audio:$previous'],
    };
  });
  static Future<void> save(String owner,MayaWatchPoint point) async {
    var seriesKey = '';
    final episodeKey='episode:${identity(point.source)}';
    await _mutate(owner,(data) {
      seriesKey='series:${_root(data,point.source)}';
      return {episodeKey:point.toJson(),seriesKey:point.toJson(),
        if(point.audio.isNotEmpty)'audio:${_root(data,point.source)}':point.audio};
    });
    unawaited(_publish(owner,episodeKey,point));
    unawaited(_publish(owner,seriesKey,point));
  }
}
