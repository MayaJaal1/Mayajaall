import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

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
  static String identity(Uri source){
    final parameters={for(final key in source.host=='7reels.cc'?['s','e']:['season','episode'])if(source.queryParameters.containsKey(key))key:source.queryParameters[key]!};
    return source.replace(query:parameters.isEmpty?'':null,queryParameters:parameters.isEmpty?null:parameters,fragment:'').removeFragment().toString().replaceFirst(RegExp(r'/$'),'');
  }
  static String family(Uri source){
    var path=source.path;
    if(source.pathSegments.length==6 && source.pathSegments[2]=='season' && source.pathSegments[4]=='episode')path='/'+source.pathSegments.take(2).join('/');
    return identity(source.replace(path:path,queryParameters:{},fragment:''));
  }
  static String _key(String owner)=>'maya_watch_progress_v1_$owner';
  static Future<Map<String,dynamic>> _read(String owner) async {
    try{final data=jsonDecode((await SharedPreferences.getInstance()).getString(_key(owner))??'{}');if(data is Map)return Map<String,dynamic>.from(data);}catch(_){}
    return {};
  }
  static Future<MayaWatchPoint?> episode(String owner,Uri source) async=>MayaWatchPoint.parse((await _read(owner))['episode:${identity(source)}']);
  static String _root(Map<String,dynamic> data,Uri source){
    var root=family(source);final seen=<String>{root};
    for(var i=0;i<8;i++){
      final next=data['alias:$root'];if(next is! String||!seen.add(next))break;
      root=next;
    }
    return root;
  }
  static Future<MayaWatchPoint?> last(String owner,Uri source) async{
    final data=await _read(owner);return MayaWatchPoint.parse(data['series:${_root(data,source)}']);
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
  static Future<void> save(String owner,MayaWatchPoint point)=>_mutate(owner,(data)=>{
    'episode:${identity(point.source)}':point.toJson(),'series:${_root(data,point.source)}':point.toJson(),
    if(point.audio.isNotEmpty)'audio:${_root(data,point.source)}':point.audio,
  });
}
