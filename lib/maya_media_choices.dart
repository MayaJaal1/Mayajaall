import 'dart:async';
import 'package:http/http.dart' as http;
import 'maya_cinema_media.dart';

class MayaPlaybackVariant {
  final String label;
  final Uri url;
  final String codec;
  final Duration duration;
  final bool? audioAvailable;
  final int width,height,sizeBytes;
  final bool sizeIsEstimate;
  const MayaPlaybackVariant(this.label,this.url,{this.codec='',this.duration=Duration.zero,
    this.audioAvailable,this.width=0,this.height=0,this.sizeBytes=0,this.sizeIsEstimate=false});
  int get resolution => width>0 && height>0?(width<height?width:height):height;
  // Only standalone video files qualify; DASH/HLS manifests and pending
  // server-side quality routes are not complete playable files.
  bool get completeFile {
    final path = url.path.toLowerCase();
    return const {'.mp4', '.m4v', '.mkv', '.webm'}.any(path.endsWith) &&
        !path.contains('/q/local/') && !path.contains('/q/hls/');
  }
  bool get compatibleVideo => RegExp(r'h264|avc',caseSensitive:false).hasMatch(codec);
}

class MayaMediaChoices {
  static bool? audio(Map row) {
    if(row['audio_available'] is bool)return row['audio_available'] as bool;
    final text='${row['codec']??''} ${row['label']??''}'.toLowerCase();
    if(RegExp(r'no audio|/\s*none\b').hasMatch(text))return false;
    if(RegExp(r'/\s*(?:aac|mp4a|opus|vorbis|mp3|eac3|ac3)').hasMatch(text))return true;
    return null;
  }
  static MayaPlaybackVariant? preferred(List<MayaPlaybackVariant> rows,Uri? serverDefault) {
    if(rows.isEmpty)return null;
    final audible=rows.where((v)=>v.audioAvailable==true).toList();
    final pool=audible.isNotEmpty?audible:rows.where((v)=>v.audioAvailable!=false).toList();
    final usable=pool.isNotEmpty?pool:rows;
    // Prefer the server's adaptive HLS source when it is explicitly offered.
    // A standalone MP4 may contain only the default audio language, whereas
    // the HLS master playlist can advertise alternative audio renditions.
    // Never force a source that the server marks as silent.
    if (serverDefault != null) {
      for (final variant in usable) {
        if (variant.url == serverDefault &&
            variant.url.path.toLowerCase().endsWith('.m3u8') &&
            variant.audioAvailable != false) {
          return variant;
        }
      }
    }
    // Prefer an explicitly advertised adaptive HLS variant before a standalone
    // MP4: HLS master playlists can expose alternate language renditions.
    // Only choose an HLS candidate when it is actually present in the
    // resolver's playable variants, and never choose a known-silent source.
    final adaptive=usable.where((v) =>
      v.url.path.toLowerCase().endsWith('.m3u8') &&
      v.audioAvailable != false).toList();
    if (adaptive.isNotEmpty) {
      if (serverDefault != null) {
        for (final variant in adaptive) {
          if (variant.url == serverDefault) return variant;
        }
      }
      return adaptive.first;
    }
    final complete=usable.where((v)=>v.completeFile && v.compatibleVideo).toList();
    if(complete.isNotEmpty) {
      final known=complete.where((v)=>v.resolution>0 && v.resolution<=1080).toList()
        ..sort((a,b)=>b.resolution.compareTo(a.resolution));
      if(known.isNotEmpty)return known.first;
      // Older servers report portrait height as a p-resolution. Choose the
      // lightest complete audible format instead of a larger pending DASH mux.
      complete.sort((a,b) {
        int hint(MayaPlaybackVariant v)=>v.resolution>0?v.resolution:
          int.tryParse(RegExp(r'(\d{3,4})p').firstMatch(v.label)?.group(1)??'')??0;
        return hint(a).compareTo(hint(b));
      });
      return complete.first;
    }
    for(final row in usable)if(row.url==serverDefault)return row;
    return usable.first;
  }
}

class MayaMediaFileFacts {
  final int bytes;
  final bool estimated;
  const MayaMediaFileFacts({this.bytes=0,this.estimated=false});
  String get label {
    if(bytes<=0)return '';
    final value=bytes>=1024*1024*1024?'${(bytes/(1024*1024*1024)).toStringAsFixed(2)} GB':
      bytes>=1024*1024?'${(bytes/(1024*1024)).toStringAsFixed(2)} MB':'${(bytes/1024).toStringAsFixed(1)} KB';
    return estimated?'Approx. $value':value;
  }
  static MayaMediaFileFacts fromHeaders(Map<String,String> headers,int status) {
    final lower={for(final e in headers.entries)e.key.toLowerCase():e.value};
    final type=(lower['content-type']??'').toLowerCase();
    if(type.contains('text/html') || type.contains('json') || type.contains('mpegurl'))return const MayaMediaFileFacts();
    final total=RegExp(r'^bytes\s+\d+-\d+/(\d+)$',caseSensitive:false).firstMatch(lower['content-range']??'');
    if(total!=null)return MayaMediaFileFacts(bytes:int.tryParse(total[1]!)??0);
    if(status==200)return MayaMediaFileFacts(bytes:int.tryParse(lower['content-length']??'')??0);
    return const MayaMediaFileFacts();
  }
  static final _cache=<String,(DateTime,Future<MayaMediaFileFacts>)>{};
  static Future<MayaMediaFileFacts> load(Uri uri,{http.Client? client}) {
    if(client!=null)return _load(uri,client);
    if(_cache.length>60)_cache.remove(_cache.keys.first);
    final cached=_cache[uri.toString()];
    if(cached!=null && DateTime.now().difference(cached.$1)<const Duration(minutes:1))return cached.$2;
    final future=_load(uri,null);_cache[uri.toString()]=(DateTime.now(),future);return future;
  }
  static Future<MayaMediaFileFacts> _load(Uri start,http.Client? supplied) async {
    final client=supplied??http.Client();
    try {
      var uri=start;
      for(var i=0;i<4;i++) {
        if(!MayaCinemaMedia.publicHttps(uri) || uri.path.endsWith('.m3u8'))return const MayaMediaFileFacts();
        final response=await client.send(http.Request('GET',uri)..followRedirects=false..headers.addAll({
          'Range':'bytes=0-0','Accept-Encoding':'identity',
        })).timeout(const Duration(seconds:6));
        await response.stream.listen((_){}).cancel();
        if(const {301,302,303,307,308}.contains(response.statusCode)) {
          final location=response.headers['location'];if(location==null)return const MayaMediaFileFacts();
          uri=uri.resolve(location);continue;
        }
        if(response.statusCode!=200 && response.statusCode!=206)return const MayaMediaFileFacts();
        return fromHeaders(response.headers,response.statusCode);
      }
    }catch(_){} finally {if(supplied==null)client.close();}
    return const MayaMediaFileFacts();
  }
}
