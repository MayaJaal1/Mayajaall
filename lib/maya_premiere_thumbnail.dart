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
  final raw = (series.isNotEmpty ? series : (row['title'] ?? '').toString()).trim();
  final technicalSuffix = RegExp(r'(?<![A-Za-z0-9])(?:2160p|1080p|720p|480p|360p|4k|S\d{1,2}(?:[ ._-]*E\d{1,3})?|Season[ ._-]*\d+|Episode[ ._-]*\d+|WEB[ ._-]?(?:DL|Rip)|BluRay|HDTC|HDTS)(?![A-Za-z0-9])',
      caseSensitive: false).firstMatch(raw);
  final titleAndYear = technicalSuffix == null ? raw : raw.substring(0, technicalSuffix.start);
  final years = RegExp(r'(?<![0-9])((?:19|20)\d{2})(?![0-9])').allMatches(titleAndYear);
  final release = years.isEmpty ? null : years.last;
  final releaseYear = row['year']?.toString() ?? '';
  final hasExplicitYear = RegExp(r'^(?:19|20)\d{2}$').hasMatch(releaseYear);
  final year = hasExplicitYear ? releaseYear : release?.group(1) ?? '';
  final hasReleaseSuffix = release != null && (!hasExplicitYear || release.group(1) == releaseYear);
  final name = (hasReleaseSuffix ? titleAndYear.substring(0, release.start) : titleAndYear)
      .replaceFirst(RegExp(r'\bS\d{1,2}\s*E\d{1,3}\b.*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'[._]+'), ' ').replaceFirst(RegExp(r'[(\[ -]+$'), '').trim();
  return (title: name, year: year);
}


String? mayaPremierePosterUrl(Iterable<Map<String,dynamic>> candidates, Map<String,dynamic> row) {
  final target=mayaPremiereArtworkQuery(row);
  final name=mayaPremiereArtworkKey(target.title);
  if(name.length<3)return null;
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
