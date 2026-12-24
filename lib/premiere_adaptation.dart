/// Estimate download headroom from contiguous playable media added per second.
/// File switches re-open the decoder, so require sustained evidence and cooldown.
class PremiereAdaptation {
  int? _start, _lastPosition, _edge, _low;
  int _after=0;
  void reset(int now,{int delay=0}){
    _start=_lastPosition=_edge=_low=null;
    _after=now+delay;
  }
  String? sample({required int now,required int position,required int bufferedEnd,
      required bool buffering,required double speed,required String currentId,
      required List<Map<String,dynamic>> rows}){
    if(now<_after || speed<=0)return null;
    if(_lastPosition!=null && (position<_lastPosition! || position-_lastPosition!>3500)){
      reset(now,delay:4000);return null;
    }
    _lastPosition=position;
    _start??=now;
    _edge??=bufferedEnd;
    final ahead=bufferedEnd-position;
    if(buffering && ahead<2500){_low??=now;}else{_low=null;}
    final down=_low!=null && now-_low!>=3200;
    final elapsed=now-_start!;
    if(!down && elapsed<12000)return null;
    final growth=elapsed>0?(bufferedEnd-_edge!)/elapsed:0.0;
    _start=now;_edge=bufferedEnd;
    if(!down && (buffering || ahead<14000*speed || growth<=speed))return null;
    final current=rows.where((r)=>r['id']==currentId).firstOrNull;
    if(current==null || currentId.isEmpty)return null;
    Set<String> langs(Map r)=>(r['languages'] as List? ?? const []).whereType<String>()
        .map((l)=>l.trim().toLowerCase()).where((l)=>l.isNotEmpty).toSet();
    int height(Map r){
      final q='${r['quality']}'.trim().toLowerCase();
      return q=='4k'?2160:q=='8k'?4320:int.tryParse(RegExp(r'\d+').firstMatch(q)?.group(0)??'')??0;
    }
    num size(Map r)=>num.tryParse('${r['size']}')??0;
    num seconds(Map r)=>num.tryParse('${r['duration']}')??0;
    final names=langs(current),h=height(current),bytes=size(current);
    if(names.isEmpty || h<=0 || bytes<=0)return null;
    final choices=rows.where((r){
      if(r['id'] is! String || r['id']=='' || r['id']==currentId || r['draft']==true ||
          r['playbackAvailable']==false || (r['playbackMode']??'telegram')!='telegram' ||
          r['premiereGroup']!=current['premiereGroup'] || r['editionEpisode']!=current['editionEpisode'])return false;
      final languages=langs(r);
      if(!languages.containsAll(names)||languages.length!=names.length)return false;
      if(seconds(current)>0 && seconds(r)>0 && (seconds(current)-seconds(r)).abs()>5)return false;
      final target=size(r),quality=height(r);
      if(target<=0 || quality<=0)return false;
      if(down)return quality<h && target<bytes;
      return quality>h && target>bytes && growth*bytes>=target*speed*1.35;
    }).toList()..sort((a,b)=>size(a).compareTo(size(b)));
    if(choices.isEmpty)return null;
    reset(now,delay:down?90000:6000);
    return choices.first['id'] as String;
  }
}
