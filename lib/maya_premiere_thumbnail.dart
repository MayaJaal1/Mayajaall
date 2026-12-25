import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

// Authenticated images only; no persistent files or public token-bearing URLs.
class MayaPremiereThumbnailLoader {
  MayaPremiereThumbnailLoader({http.Client Function()? clientFactory,
    Duration retryDelay=const Duration(milliseconds:350)})
      : _clientFactory=clientFactory??http.Client.new,_retryDelay=retryDelay;
  final http.Client Function() _clientFactory;
  final Duration _retryDelay;
  static const _maxBytes=1024*1024;
  static const _maxCacheBytes=8*1024*1024;
  final _cache=<String,({Uint8List bytes,DateTime expires})>{};
  final _pending=<String,Future<Uint8List?>>{};
  int _cacheBytes=0,_generation=0;
  String? _uid;
  void clear(){
    _generation++;_cache.clear();_pending.clear();_cacheBytes=0;_uid=null;
  }
  Uint8List? peek({required String uid,required String id,required String version,required bool ownerPreview}){
    if(_uid!=uid)return null;
    final cached=_cache[jsonEncode([uid,id,version,ownerPreview])];
    return cached!=null&&cached.expires.isAfter(DateTime.now())?cached.bytes:null;
  }
  static bool isImage(Uint8List b) {
    if(b.length>=3&&b[0]==255&&b[1]==216&&b[2]==255)return true;
    if(b.length>=8&&b[0]==137&&b[1]==80&&b[2]==78&&b[3]==71&&
        b[4]==13&&b[5]==10&&b[6]==26&&b[7]==10)return true;
    return b.length>=12&&ascii.decode(b.sublist(0,4),allowInvalid:true)=='RIFF'&&
        ascii.decode(b.sublist(8,12),allowInvalid:true)=='WEBP';
  }
  Future<Uint8List?> load({required String uid,required String id,
    required String version,required bool ownerPreview,
    required String? Function() currentUid,required Future<String?> Function(bool) token}) async {
    if(currentUid()!=uid)return null;
    if(_uid!=uid){clear();_uid=uid;}
    final generation=_generation;
    final key=jsonEncode([uid,id,version,ownerPreview]);
    final cached=_cache[key];
    if(cached!=null){
      if(cached.expires.isAfter(DateTime.now()))return cached.bytes;
      _cache.remove(key);_cacheBytes-=cached.bytes.length;
    }
    var pending=_pending[key];
    if(pending==null){
      pending=_download(id,version,ownerPreview,uid,currentUid,token).then((data){
        if(data!=null&&generation==_generation&&currentUid()==uid){
          while(_cache.isNotEmpty&&(_cache.length>=48||_cacheBytes+data.length>_maxCacheBytes)){
            final first=_cache.keys.first;
            _cacheBytes-=_cache.remove(first)!.bytes.length;
          }
          _cache[key]=(bytes:data,expires:DateTime.now().add(const Duration(minutes:2)));
          _cacheBytes+=data.length;
        }
        return data;
      }).whenComplete((){
        if(generation==_generation)_pending.remove(key);
      });
      _pending[key]=pending;
    }
    final data=await pending;
    return currentUid()==uid&&generation==_generation?data:null;
  }
  Future<Uint8List?> _download(String id,String version,bool ownerPreview,String uid,
    String? Function() currentUid,Future<String?> Function(bool) token) async {
    var refresh=false;
    for(var attempt=0;attempt<3;attempt++){
      if(currentUid()!=uid)return null;
      final client=_clientFactory();
      try{
        final auth=await token(refresh);
        if(auth==null||currentUid()!=uid)return null;
        final request=http.Request('GET',Uri.https('www.mayajaal.online',
          '/api/telegram-cinema/catalog',{
          if(ownerPreview)'view':'owner','thumbnail':id,'v':version,
        }))..followRedirects=false;
        request.headers.addAll({'Authorization':'Bearer $auth','Accept':'image/*, application/octet-stream'});
        final result=await client.send(request).timeout(const Duration(seconds:20));
        if(result.statusCode==401&&!refresh){
          refresh=true;
        }else if(result.statusCode==200){
          if((result.contentLength??0)>_maxBytes)return null;
          final bytes=BytesBuilder(copy:false);
          await for(final chunk in result.stream.timeout(const Duration(seconds:10))){
            if(bytes.length+chunk.length>_maxBytes)return null;
            bytes.add(chunk);
          }
          final data=bytes.takeBytes();
          // CDNs may deliver valid JPEG bytes as application/octet-stream.
          // Check actual image signatures rather than trusting a MIME header.
          if(isImage(data))return currentUid()==uid?data:null;
        }else if(result.statusCode!=429&&result.statusCode<500){
          return null;
        }
      }catch(_){
        // Transient failures are retried; never cache a missing image.
      }finally{client.close();}
      if(attempt<2)await Future<void>.delayed(_retryDelay*(attempt+1));
    }
    return null;
  }
}

String mayaPremiereArtworkKey(String title) =>
    title.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

({String title, String year}) mayaPremiereArtworkQuery(Map<String, dynamic> row) {
  final series = row['seriesTitle']?.toString().trim() ?? '';
  final raw = (series.isNotEmpty ? series : (row['title'] ?? '').toString())
    .split(RegExp(r'\r?\n')).map((s)=>s.trim()).firstWhere((s)=>s.isNotEmpty,orElse:()=> '');
  var name=raw.replaceAll(RegExp(r'[\u200B-\u200F\u202A-\u202E\u2060\uFEFF]'),'')
    .replaceFirst(RegExp(r'\.(?:mkv|mp4|avi|mov|webm|m4v|ts)$',caseSensitive:false),'')
    .replaceFirst(RegExp(r'^[^\p{L}\p{N}\[(]+',unicode:true),'').trim();
  final technical=RegExp(r'(?<![\p{L}\p{N}])(?:[1-9]\d{2,3}p|[248]k|S\d{1,3}(?:[ ._-]*E(?:P)?\d{1,4})?|Season[ ._-]*\d+|Episodes?[ ._-]*\d+|Ep[ ._-]*\d+|\d{1,2}x\d{1,4}|WEB[ ._-]?(?:DL|Rip)|Blu[ ._-]*Ray|HDTC|HDTS|HDRip|DVDRip|x26[45]|HEVC)(?![\p{L}\p{N}])',unicode:true,caseSensitive:false).firstMatch(name);
  if(technical!=null&&technical.start>0)name=name.substring(0,technical.start);
  // Release captions often append language pairs and audio codec tags before
  // the first resolution marker. A bracketed release year followed by a
  // recognizable media suffix is not part of the title.
  final releaseLabel=RegExp(r'[\s._]*\(((?:19|20)\d{2})\)[\s._-]*(?=(?:[\[(]\s*)?(?:Hindi|English|Tamil|Telugu|Malayalam|Kannada|Japanese|Korean|Chinese|Bengali|Marathi|Punjabi|Gujarati|Dual[ ._-]*Audio|Multi[ ._-]*Audio|DD(?:P)?[ ._-]*[257]|AAC|DTS|Hollywood[ ._-]*Movie|Bollywood[ ._-]*Movie|ESub)\b)',caseSensitive:false).firstMatch(name);
  final explicit=row['year']?.toString().trim()??'';
  if(releaseLabel!=null&&releaseLabel.start>0&&
      (explicit.isEmpty||explicit==releaseLabel.group(1))){
    name=name.substring(0,releaseLabel.start).trim()+' ('+releaseLabel.group(1)!+')';
  }
  final hasYear=RegExp(r'^(?:19|20)\d{2}$').hasMatch(explicit);
  final years=RegExp(r'(?<!\d)((?:19|20)\d{2})(?!\d)').allMatches(name).toList();
  final release=years.isEmpty?null:years.last;
  // A title consisting of a year (e.g. 2012) is still a title.
  final before=release==null?'':name.substring(0,release.start).replaceAll(RegExp(r'[^\p{L}\p{N}]',unicode:true),'');
  final suffix=release!=null&&before.isNotEmpty&&(!hasYear||release.group(1)==explicit)
    && RegExp(r'^[\s()._\[\]+&–—-]*(?:(?:Hindi|English|Tamil|Telugu|Malayalam|Kannada|Japanese|Korean|Chinese|Mandarin|Cantonese|Bengali|Marathi|Punjabi|Gujarati|Odia|Urdu|Bhojpuri|Assamese|Spanish|French|German|Russian|Arabic|Thai|Indonesian|Italian|Portuguese|Turkish|Vietnamese|Dual[ ._-]*Audio|Multi[ ._-]*Audio|Original|Dubbed|Clean|Line|Audio|Subbed|ESub|HC[ ._-]*ESub)(?:[\s()._\[\]+&–—-]*))*$',caseSensitive:false).hasMatch(name.substring(release.end));
  final year=hasYear?explicit:suffix?release.group(1)!:'';
  if(suffix)name=name.substring(0,release.start);
  name=name.replaceAll(RegExp(r'[._]+'),' ')
    .replaceFirst(RegExp(r'[\s(\[–—-]+$'),'').replaceAll(RegExp(r'\s+'),' ').trim();
  return (title:name,year:year);
}


String? mayaPremierePosterUrl(Iterable<Map<String,dynamic>> candidates, Map<String,dynamic> row) {
  final target=mayaPremiereArtworkQuery(row);
  final name=mayaPremiereArtworkKey(target.title);
  if(name.length<2)return null;
  final matches=<({String year,String url})>[];
  for(final candidate in candidates){
    final query=mayaPremiereArtworkQuery(candidate);
    if(mayaPremiereArtworkKey(query.title)!=name)continue;
    if(target.year.isNotEmpty&&query.year!=target.year)continue;
    final uri=Uri.tryParse(candidate['poster']?.toString()??'');
    if(uri==null||uri.scheme!='https'||uri.host!='image.tmdb.org'||uri.port!=443||
       uri.userInfo.isNotEmpty||uri.hasQuery||uri.hasFragment||
       !RegExp(r'^/t/p/(?:w\d+|original)/[A-Za-z0-9_-]+\.(?:jpe?g|png|webp)$').hasMatch(uri.path))continue;
    matches.add((year:query.year,url:uri.replace(path:uri.path.replaceFirst(RegExp(r'/t/p/[^/]+/'),'/t/p/w780/')).toString()));
  }
  // Missing year must not select the wrong remake or a similarly named title.
  if(target.year.isEmpty&&matches.map((v)=>v.year).toSet().length>1)return null;
  return matches.isEmpty?null:matches.first.url;
}


// A metadata-only lookup for explicitly identified TV adaptations. These IDs
// are fixed to the public TVmaze show records, never a playback or user URL.
int? mayaPremiereTvmazeId(Map<String,dynamic> row) {
  final query=mayaPremiereArtworkQuery(row);
  final name=mayaPremiereArtworkKey(query.title);
  final category=row['category']?.toString()??'';
  // Exact public show IDs prevent the 2010 live-action comedy with a
  // similar title from being used as the animated Avengers poster.
  if(const {'anime','series'}.contains(category)&&(query.year.isEmpty||query.year=='2013')&&
      const {'avengersassemble','marvelsavengersassemble','avengerssecretwars','avengersultronrevolution','avengersblackpanthersquest'}.contains(name))return 2540;
  if(const {'anime','series'}.contains(category)&&(query.year.isEmpty||query.year=='2009')&&
      const {'dragonballkai','dragonballzkai','dargonballzkai','anitoonnetworkindiadragonballzkai','9animeflixindiadargonballzkai','9animeflixindiadragonballzkai'}.contains(name))return 1676;
  if(category=='anime'&&name=='onepiece')return 1505;
  if(category=='series'&&name=='vikings'&&(query.year.isEmpty||query.year=='2013'))return 29;
  if(category=='series'&&name=='spartacus'&&(query.year.isEmpty||query.year=='2010'))return 716;
  return null;
}

Future<String?> mayaPremiereTvmazePoster(Map<String,dynamic> row,{http.Client? client}) async {
  final id=mayaPremiereTvmazeId(row);
  final query=mayaPremiereArtworkQuery(row);
  if(id==null&&(!const {'series','anime'}.contains(row['category'])||query.title.length<2||query.title.length>160))return null;
  final owned=client==null;
  final transport=client??http.Client();
  try{
    final endpoint=id==null?Uri.https('api.tvmaze.com','/search/shows',{'q':query.title}):Uri.https('api.tvmaze.com','/shows/$id');
    final request=http.Request('GET',endpoint)
      ..followRedirects=false
      ..headers['Accept']='application/json';
    final response=await transport.send(request).timeout(const Duration(seconds:6));
    if(response.statusCode!=200||(response.contentLength??0)>256*1024)return null;
    final bytes=<int>[];
    await for(final chunk in response.stream.timeout(const Duration(seconds:6))){
      if(bytes.length+chunk.length>256*1024)return null;
      bytes.addAll(chunk);
    }
    final data=jsonDecode(utf8.decode(bytes));
    Map? show;
    if(id!=null){
      if(data is! Map||data['id']!=id)return null;
      show=data;
    }else{
      if(data is! List)return null;
      final name=mayaPremiereArtworkKey(query.title);
      final matches=data.whereType<Map>().map((entry)=>entry['show']).whereType<Map>().where((item){
        if(mayaPremiereArtworkKey(item['name']?.toString()??'')!=name)return false;
        final premiered=item['premiered']?.toString()??'';
        // Anime must not use a similarly named live-action show.
        if(row['category']=='anime'&&item['type']!='Animation')return false;
        return query.year.isEmpty||premiered.startsWith('${query.year}-');
      }).toList();
      if(matches.length!=1)return null;
      show=matches.single;
    }
    if(show['image'] is! Map)return null;
    final images=show['image'] as Map;
    for(final candidate in [images['original'],images['medium']]){
      final uri=Uri.tryParse(candidate?.toString()??'');
      if(uri!=null&&uri.scheme=='https'&&uri.host=='static.tvmaze.com'&&uri.port==443&&
        uri.userInfo.isEmpty&&!uri.hasQuery&&!uri.hasFragment&&
        RegExp(r'^/uploads/images/[a-zA-Z0-9_]+/\d+/\d+\.(?:jpe?g|png|webp)$',caseSensitive:false).hasMatch(uri.path)){
        return uri.toString();
      }
    }
    return null;
  }catch(_){return null;}finally{if(owned)transport.close();}
}


// Compatibility with catalog servers that still return individual uploads.
String mayaPremiereGroupKey(Map row) {
  final local=row['_localEditions'];
  if(local is List && local.isNotEmpty && local.first is Map) return mayaPremiereGroupKey(local.first as Map);
  final remote=row['premiereGroup'];
  if(remote is String&&remote.isNotEmpty)return 'server:'+remote;
  final category=row['category']?.toString()??'';
  final q=mayaPremiereArtworkQuery(Map<String,dynamic>.from(row));
  final key=mayaPremiereArtworkKey(q.title);
  final series=const {'series','anime'}.contains(category);
  final explicitSeries=series&&((row['seriesTitle']?.toString().trim().isNotEmpty??false)||row['episodeStart'] is int);
  // A season's release year is not a new show. Keep movie years and
  // distinct adaptation names; never override a canonical backend group.
  if(key.length>=3&&explicitSeries){
    return 'local:'+category+':'+key+':'+(row['season'] is int?'':q.year);
  }
  if(key.length>=3&&q.year.isNotEmpty&&category=='movies'){
    return 'local:'+category+':'+key+':'+q.year;
  }
  return 'id:'+row['id'].toString();
}

List<Map<String,dynamic>> mayaPremiereGroupRows(Iterable<Map<String,dynamic>> rows) {
  final groups=<String,List<Map<String,dynamic>>>{};
  for(final row in rows){
    final key=mayaPremiereGroupKey(row);
    final members=groups.putIfAbsent(key,()=>[]);
    if(row['_localEditions'] is List){
      members.addAll((row['_localEditions'] as List).whereType<Map>().map((m)=>Map<String,dynamic>.from(m)));
    }else{
      members.add(row);
    }
  }
  final result=<Map<String,dynamic>>[];
  for(final entry in groups.entries){
    final ids=<String>{};
    final members=entry.value.where((m)=>ids.add(m['id'].toString())).toList();
    if(members.isEmpty)continue;
    if(!entry.key.startsWith('local:')||members.first['draft']==true){result.addAll(members.first['draft']==true?members:[members.first]);continue;}
    final primary=members.firstWhere((m)=>m['thumbnailAvailable']==true,orElse:()=>members.first);
    final query=mayaPremiereArtworkQuery(primary);
    final editions=members.map((m){
      final label=m['title']?.toString()??'';
      final langs=RegExp(r'\b(Hindi|English|Tamil|Telugu|Malayalam|Kannada|Japanese|Korean|Chinese|Marathi|Bengali|Punjabi|Gujarati|Spanish|French|Russian|Arabic)\b',caseSensitive:false)
        .allMatches(label.replaceAll('_',' ')).map((x){final v=x.group(0)!.toLowerCase();return v[0].toUpperCase()+v.substring(1);}).toSet().toList();
      final series=const {'series','anime'}.contains(m['category']);
      final episode=m['episodeStart'];
      final ep=series?(episode is int?jsonEncode([m['season'],episode,m['episodeEnd']??episode,if(m['episodePart'] is int)m['episodePart']]):'single:'+m['id'].toString()):'movie';
      return <String,dynamic>{...m,'languages':m['languages']??langs,'editionEpisode':ep};
    }).toList()..sort((a,b){
      int number(Map row,String field)=>row[field] is int?row[field] as int:99999;
      final season=number(a,'season').compareTo(number(b,'season'));
      if(season!=0)return season;
      final episode=number(a,'episodeStart').compareTo(number(b,'episodeStart'));
      if(episode!=0)return episode;
      return number(a,'episodePart').compareTo(number(b,'episodePart'));
    });
    result.add({...primary,'title':query.title,'year':int.tryParse(query.year),'seriesTitle':null,
      '_localEditions':editions,'editionCount':editions.length,
      'episodeCount':editions.map((m)=>m['editionEpisode']).toSet().length,
      'languages':editions.expand((m)=>(m['languages'] as List? ?? const []).whereType<String>()).toSet().toList(),
      'qualities':editions.map((m)=>m['quality']?.toString()??'').where((v)=>v.isNotEmpty).toSet().toList()});
  }
  return result;
}


// Resolve known heights when an edition has no byte count.
int? mayaPremiereHeight(Map<String,dynamic> row) {
  for (final raw in [row['quality'],row['title']]) {
    final label = (raw ?? '').toString().toLowerCase().replaceAll('_',' ').trim();
    final match = RegExp(r'\b(8k|4k|2k|(?:144|240|360|480|540|576|720|900|1080|1440|2160|4320)\s*p?)\b').firstMatch(label);
    if (match != null) {
      final value = match[1]!.trim();
      if (value == '8k') return 4320;
      if (value == '4k') return 2160;
      if (value == '2k') return 1440;
      return int.tryParse(value.replaceAll('p','').trim());
    }
  }
  return null;
}

Map<String,dynamic> mayaPremiereStartEdition(
    Map<String,dynamic> original, List<Map<String,dynamic>> editions) {
  final available = editions.where((row) => row['playbackAvailable'] == true &&
      row['draft'] != true && row['id'] is String && (row['id'] as String).isNotEmpty &&
      (row['playbackMode'] == null || row['playbackMode'] == 'telegram')).toList();
  final current = available.firstWhere((row) => row['id'] == original['id'], orElse:()=>original);
  Set<String> languages(Map<String,dynamic> row) => (row['languages'] is List
      ? row['languages'] as List : const []).whereType<String>()
      .map((v)=>v.trim().toLowerCase()).where((v)=>v.isNotEmpty).toSet();
  final preferred = languages(current);
  final candidates = available.where((row) {
    if (row['editionEpisode'] != current['editionEpisode'] ||
        row['premiereGroup'] != current['premiereGroup']) return false;
    final audio = languages(row);
    if (preferred.contains('hindi') || preferred.contains('hi')) {
      return audio.contains('hindi') || audio.contains('hi');
    }
    return preferred.isEmpty ? audio.isEmpty : audio.any(preferred.contains);
  }).toList();
  if (candidates.isEmpty) return current;
  candidates.sort((a,b) {
    final size = mayaPremiereBytes(a).compareTo(mayaPremiereBytes(b));
    if (size != 0) return size;
    final height = (mayaPremiereHeight(a)??99999).compareTo(mayaPremiereHeight(b)??99999);
    if (height != 0) return height;
    return (a['id']==current['id']?0:1).compareTo(b['id']==current['id']?0:1);
  });
  return candidates.first;
}

int mayaPremiereBytes(Map<String,dynamic> row) {
  final raw=row['size'];
  final value=raw is num ? raw : num.tryParse(raw?.toString()??'');
  return value!=null && value.isFinite && value>=1 ? value.toInt() : 0x7fffffffffffffff;
}
