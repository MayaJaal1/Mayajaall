import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_cinema_media.dart';
import 'package:mayajaal/maya_media_choices.dart';
import 'package:mayajaal/maya_direct_media_policy.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  test('approved HTTP MP4 or HLS upgrades without changing the media path', () {
    for (final extension in ['mp4', 'm3u8']) {
      final url = 'http://media.example.org:80/public/my%20video.$extension';
      final result = MayaDirectMediaPolicy.candidates(url);
      expect(result, [Uri.parse('https://media.example.org/public/my%20video.$extension')]);
    }
  });

  test('only an exact configured media host can fall back to public HTTP MP4', () {
    const hosts = {'media.example.org'};
    final result = MayaDirectMediaPolicy.candidates(
      'http://media.example.org/public/a.mp4', cleartextHosts: hosts);
    expect(result.map((u) => u.scheme), ['https', 'http']);
    expect(MayaDirectMediaPolicy.candidates(
      'http://sub.media.example.org/public/a.mp4', cleartextHosts: hosts).length, 1);
    expect(MayaDirectMediaPolicy.candidates(
      'http://media.example.org/public/a.m3u8', cleartextHosts: hosts).length, 1);
  });

  test('reject cleartext credentials, query tokens, private literals and non-media URLs', () {
    for (final input in [
      'http://name:password@media.example.org/a.mp4',
      'http://media.example.org/a.mp4?token=secret',
      'http://media.example.org/a.mp4#fragment',
      'http://127.0.0.1/a.mp4',
      'http://media.local/a.mp4',
      'http://media.example.org:8080/a.mp4',
      'http://media.example.org/login',
      'ftp://media.example.org/a.mp4',
    ]) {
      expect(MayaDirectMediaPolicy.candidates(input), isEmpty, reason: input);
    }
  });

  test('existing approved HTTPS media query remains unchanged', () {
    final url = Uri.parse('https://media.example.org/a.mp4?token=abc');
    expect(MayaDirectMediaPolicy.candidates(url.toString()), [url]);
  });

  test('catalog playback accepts public direct HTTP links only via HTTPS upgrade', () {
    final page = Uri.parse('https://publisher.example.org/movie/demo');
    expect(MayaCatalogProviders.publishedPlaybackUri(
      'http://media.example.org/public/a.mp4', page),
      Uri.parse('https://media.example.org/public/a.mp4'));
    expect(MayaCatalogProviders.publishedPlaybackUri(
      'http://media.example.org/public/a.m3u8', page),
      Uri.parse('https://media.example.org/public/a.m3u8'));
    expect(MayaCatalogProviders.publicMediaUri(
      'http://media.example.org/public/a.mp4', page), isNull);
    expect(MayaCatalogProviders.publishedPlaybackUri(
      'http://media.example.org/login', page), isNull);
    expect(MayaCatalogProviders.publishedPlaybackUri(
      'http://media.example.org/a.mp4?token=secret', page), isNull);
  });

  test('direct media probe upgrades legacy URL before network access', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      return http.Response.bytes([0,0,0,12,102,116,121,112,0,0,0,0],200,
        headers: {'content-type':'video/mp4'});
    });
    final result = await MayaCinemaProbe.verify(MayaCinemaMedia(
      url: Uri.parse('http://media.example.org/a.mp4')), client:client);
    expect(result.url, Uri.parse('https://media.example.org/a.mp4'));
    expect(result.format,'mp4');
    expect(requests.every((url)=>url.scheme=='https'),isTrue);
    client.close();
  });

  test('metadata probe upgrades a same-host media redirect and rejects cross-host HTTP', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      if(request.url.path=='/start')return http.Response('',302,
        headers:{'location':'http://media.example.org/a.mp4'});
      return http.Response('x',206,headers:{
        'content-range':'bytes 0-0/5000','content-type':'video/mp4'});
    });
    final result = await MayaMediaFileFacts.load(
      Uri.parse('https://media.example.org/start'),client:client);
    expect(result.bytes,5000);
    expect(requests.map((url)=>url.scheme),['https','https']);
    expect(MayaCinemaMedia.secureMediaRedirect(requests.first,
      'http://other.example.org/a.mp4'),isNull);
    expect(MayaCinemaMedia.secureMediaRedirect(requests.first,
      'http://media.example.org/a.mp4?token=x'),isNull);
    client.close();
  });
}
