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
  static Future<MayaWatchPoint?> last(String owner,Uri source) async=>MayaWatchPoint.parse((await _read(owner))['series:${family(source)}']);
  static Future<String> audio(String owner,Uri source) async=>'${(await _read(owner))['audio:${family(source)}']??''}';
  static Future<Map<String,MayaWatchPoint>> episodes(String owner,Iterable<Uri> sources) async {
    final data=await _read(owner);return {for(final source in sources)if(MayaWatchPoint.parse(data['episode:${identity(source)}']) case final point?)identity(source):point};
  }
  static Future<void> _write(String owner,Map<String,dynamic> values) {
    final next=_writes.then((_) async {
      final data=await _read(owner);data.addAll(values);
      while(data.length>2000)data.remove(data.keys.first);
      await (await SharedPreferences.getInstance()).setString(_key(owner),jsonEncode(data));
    });
    _writes=next.catchError((Object _){});return next;
  }
  static Future<void> setAudio(String owner,Uri source,String audio)=>_write(owner,{'audio:${family(source)}':audio});
  static Future<void> save(String owner,MayaWatchPoint point)=>_write(owner,{
    'episode:${identity(point.source)}':point.toJson(),'series:${family(point.source)}':point.toJson(),
    if(point.audio.isNotEmpty)'audio:${family(point.source)}':point.audio,
  });
}
