import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_media_choices.dart';

void main(){
  test('server-selected audible HLS master is retained for multi-language audio',(){
    final hls=MayaPlaybackVariant('Adaptive',Uri.parse('https://cdn.example.com/master.m3u8'),codec:'h264 / aac',audioAvailable:true);
    final mp4=MayaPlaybackVariant('720p',Uri.parse('https://cdn.example.com/movie.mp4'),codec:'h264 / aac',audioAvailable:true);
    expect(MayaMediaChoices.preferred([hls,mp4],hls.url),same(hls));
  });

  test('legacy portrait Instagram labels still choose the complete H264 AAC video',(){
    final complete=MayaPlaybackVariant('1280p',Uri.parse('https://www.mayajaal.online/social/q/file/complete.mp4'),
      codec:'h264 / aac',audioAvailable:MayaMediaChoices.audio({'codec':'h264 / aac'}));
    final adaptive=MayaPlaybackVariant('Original · 2560p',Uri.parse('https://www.mayajaal.online/social/q/local/mux/index.m3u8'),
      codec:'vp9 / mp4a.40.5',audioAvailable:true);
    expect(MayaMediaChoices.preferred([adaptive,complete],null),same(complete));
  });
  test('portrait resolution uses the short edge and excludes explicit silent video',(){
    final audible=MayaPlaybackVariant('Original',Uri.parse('https://cdn.example.com/a.mp4'),
      codec:'avc1 / mp4a.40.2',audioAvailable:true,width:720,height:1280);
    final silent=MayaPlaybackVariant('1080p · No audio',Uri.parse('https://cdn.example.com/b.mp4'),
      codec:'h264 / none',audioAvailable:MayaMediaChoices.audio({'label':'1080p · No audio','codec':'h264 / none'}));
    expect(audible.resolution,720);
    expect(MayaMediaChoices.preferred([silent,audible],silent.url),same(audible));
    expect(MayaMediaChoices.audio({'codec':'source codec / source audio'}),isNull);
  });
  test('stream manifests and quality routes are never complete standalone files',(){
    final manifest=MayaPlaybackVariant('1080p',Uri.parse('https://cdn.example.com/master.m3u8'),codec:'h264 / aac',audioAvailable:true);
    final dash=MayaPlaybackVariant('1080p',Uri.parse('https://cdn.example.com/manifest.mpd'),codec:'h264 / aac',audioAvailable:true);
    final route=MayaPlaybackVariant('720p',Uri.parse('https://cdn.example.com/q/local/render.mp4'),codec:'h264 / aac',audioAvailable:true);
    final file=MayaPlaybackVariant('720p',Uri.parse('https://cdn.example.com/movie.MP4?token=example'),codec:'h264 / aac',audioAvailable:true);
    expect(manifest.completeFile,isFalse);
    expect(dash.completeFile,isFalse);
    expect(route.completeFile,isFalse);
    expect(file.completeFile,isTrue);
    expect(MayaMediaChoices.preferred([manifest,dash,file],null),same(file));
  });
  test('file size uses the complete byte range total instead of the one-byte probe',(){
    final facts=MayaMediaFileFacts.fromHeaders({'content-type':'video/mp4','content-range':'bytes 0-0/6626296','content-length':'1'},206);
    expect(facts.bytes,6626296);expect(facts.label,'6.32 MB');
    expect(MayaMediaFileFacts.fromHeaders({'content-length':'1'},206).bytes,0);
    expect(MayaMediaFileFacts.fromHeaders({'Content-Length':'6626296','Content-Type':'video/mp4'},200).bytes,6626296);
    expect(MayaMediaFileFacts.fromHeaders({'content-type':'text/html','content-length':'100'},200).bytes,0);
    expect(MayaMediaFileFacts.fromHeaders({'content-type':'application/vnd.apple.mpegurl','content-length':'100'},200).bytes,0);
  });
  test('the file-size request reads headers and follows a public redirect without downloading the video',() async {
    final requests=<http.Request>[];
    final result=await MayaMediaFileFacts.load(Uri.parse('https://cdn.example.com/start'),client:MockClient((request) async {
      requests.add(request);
      if(request.url.path=='/start')return http.Response('',302,headers:{'location':'/video.mp4'});
      return http.Response('x',206,headers:{'content-range':'bytes 0-0/6626296','content-length':'1','content-type':'video/mp4'});
    }));
    expect(result.bytes,6626296);expect(requests.length,2);
    expect(requests.last.headers['Range'],'bytes=0-0');
    expect(requests.last.followRedirects,isFalse);
  });
}
