import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_links.dart';
import 'package:mayajaal/maya_cinema_media.dart';
import 'package:mayajaal/maya_media_tracks.dart';

http.Response page(String html, {int status = 200}) => http.Response.bytes(utf8.encode(html), status,
  headers: {'content-type': 'text/html; charset=utf-8'});
const movieCard = '<article class="item"><div class="poster"><img data-src="https://image.tmdb.org/poster.jpg"></div>'
  '<div class="data"><h3><a href="/movies/arrival/">Arrival</a></h3></div></article>';
const mediaBytes = [0, 0, 0, 24, 102, 116, 121, 112, 105, 115, 111, 109];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('approved title routes exclude lookalikes, categories, credentials and local addresses', () {
    for (final url in ['https://cinegram.tv/movie/123-arrival', 'https://nightflix.st/tv/123',
      'https://9xflix.review/m/example-2026-s20/', 'https://cinemalux.motorcycles/movies/arrival/',
      'https://net11.cc/movie/123', 'https://ghostflix.st/series/123']) {
      expect(MayaCatalogSource.isWatchUri(Uri.parse(url)), isTrue, reason: url);
    }
    for (final url in ['https://cinegram.tv.evil.com/movie/123-arrival', 'https://cinegram.tv/home',
      'https://u:p@nightflix.st/tv/123', 'http://9xflix.review/m/example/',
      'https://9xflix.review/m/web-series/', 'https://nightflix.st/movie/not-an-id']) {
      expect(MayaCatalogSource.isWatchUri(Uri.parse(url)), isFalse, reason: url);
    }
    for (final raw in ['https://127.0.0.1/video.mp4', 'https://server.local/video.mp4', 'javascript:alert(1)', 'https://u:p@media.example.com/a']) {
      expect(MayaCatalogProviders.publicMediaUri(raw, Uri.https('cinegram.tv')), isNull);
    }
  });
  test('Cinegram cards use lazy posters and title metadata without its brand suffix', () {
    final result = MayaCatalogProviders.parsePage('<a class="hthis" href="/movie/123-arrival" title="Arrival online free">'
      '<img alt="Arrival background" src="/back.jpg"><img alt="Arrival poster" data-src="https://image.tmdb.org/front.jpg"></a>', Uri.https('cinegram.tv', '/home'));
    expect(result.items.single.title, 'Arrival');
    expect(result.items.single.poster, 'https://image.tmdb.org/front.jpg');
    final detail = MayaCatalogProviders.parseDetail('<meta property="og:title" content="Arrival - Cinegram"><h1>Arrival</h1>'
      '<a href="/search-language/hindi">Hindi</a>', result.items.single.uri);
    expect(detail.title.languages, ['hi']);
    expect(detail.title.title, 'Arrival');
    expect(detail.browserPlayback, isFalse);
  });
  test('public quality buttons decode file URLs and do not invent streaming servers', () {
    final encoded = base64Encode(utf8.encode('https://files.example.com/arrival.mkv')).split('').reversed.join();
    final detail = MayaCatalogProviders.parseDetail('<div class="data"><h1>Arrival</h1></div><div class="custom-links"><p>Languages: Hindi, English</p></div>'
      '<button class="btn-quality-source" data-source="$encoded">1080p 2 GB</button><p>No video servers configured</p>', Uri.https('cinemalux.motorcycles', '/movies/arrival/'));
    expect(detail.title.languages, containsAll(['hi', 'en']));
    expect(detail.downloads.single.uri.toString(), 'https://files.example.com/arrival.mkv');
    expect(detail.downloads.single.label, '1080p 2 GB');
    expect(detail.browserPlayback, isFalse);
    expect(detail.servers.single.direct, isTrue);
  });
  test('episode links keep title identity and filter qualities to the chosen episode', () {
    const body = '<h1 class="entry-title">Example S20</h1><div class="entry clearfix">'
      '<a href="https://files.example.com/86.mkv">S20E86 720p</a>'
      '<a href="https://files.example.com/85.mkv">S20E85 720p</a></div>';
    final uri = Uri.https('9xflix.review', '/m/example-s20/', {'episode': '85'});
    final detail = MayaCatalogProviders.parseDetail(body, uri);
    expect(detail.episodes.first.number, 86);
    expect(detail.episodes.first.uri.host, uri.host);
    expect(detail.episodes.first.uri.queryParameters['episode'], '86');
    expect(detail.downloads.single.uri.path, '/85.mkv');
  });
  test('one failing provider does not suppress a usable catalog and metadata language filter', () async {
    final client = MockClient((request) async => request.url.host == 'cinemalux.courses'
      ? page(request.url.path.startsWith('/movies/')
        ? '<div class="data"><h1>Arrival</h1></div><div class="custom-links"><p>Languages: Hindi</p></div>'
        : movieCard)
      : page('Unavailable', status: 403));
    final repo = MayaCatalogRepository(client: client, persist: false, includeAdditionalSources: true);
    final result = await repo.page(language: 'hi');
    expect(result.items.single.title, 'Arrival');
    expect((await repo.page(language: 'ta')).items, isEmpty);
    client.close();
  });
  test('language normalization supports real three-letter tags, regions and multi-audio metadata', () {
    expect(MayaContentLanguage.code('eng-US'), 'en');
    expect(MayaContentLanguage.code('hin'), 'hi');
    expect(MayaContentLanguage.code('por-BR'), 'pt');
    expect(MayaContentLanguage.code('unknown'), '');
    expect(MayaContentLanguage.detect('Languages: Hindi + English + Tamil'), ['hi', 'en', 'ta']);
    expect(MayaContentLanguage.detect('This title has no verified language'), isEmpty);
  });
  test('download resolver follows public redirects and retains the referring path', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/start') return http.Response('', 302, headers: {'location': '/file'});
      expect(request.headers['referer'], 'https://cinegram.tv/movie/123-arrival');
      expect(request.headers['origin'], 'https://cinegram.tv');
      return http.Response.bytes(mediaBytes, 200, headers: {'content-type': 'video/mp4'});
    });
    final result = await MayaCinemaLinkResolver.resolve([Uri.https('files.example.com', '/start')],
      source: Uri.parse('https://cinegram.tv/movie/123-arrival?token=private'), downloadOnly: true, client: client);
    expect(result?.format, 'mp4');
    expect(result?.url.path, '/file');
  });
  test('a player can reject one file and try the next verified link', () async {
    final tried = <Uri>[];
    final files = ['first', 'second', 'third']
        .map((name) => Uri.https('files.example.com', '/$name.mp4'))
        .toList();
    final client = MockClient((request) async {
      tried.add(request.url);
      return http.Response.bytes(mediaBytes, 200,
        headers: {'content-type': 'video/mp4'});
    });
    final source = Uri.https('cinegram.tv', '/movie/123-arrival');
    final first = await MayaCinemaLinkResolver.resolve(files,
      source: source, client: client);
    expect(first?.url, files.first);
    expect(tried, files.take(1));

    tried.clear();
    Uri? opened;
    await for (final candidate in MayaCinemaLinkResolver.playableFiles(files,
        source: source, client: client)) {
      if (candidate.url == first?.url) continue;
      opened = candidate.url;
      break;
    }
    expect(opened, files[1]);
    expect(tried, files.take(2));
  });
  test('an HTML page with an mp4 name, a challenge and a local redirect are not files', () async {
    for (final mode in ['html', 'challenge', 'local']) {
      final client = MockClient((request) async {
        expect(request.url.host, 'files.example.com');
        if (mode == 'local') return http.Response('', 302, headers: {'location': 'https://127.0.0.1/file.mp4'});
        return page(mode == 'html' ? '<h1>Error</h1>' : '<title>Verify you are human</title><a download href="/b.mp4">Download</a>');
      });
      expect(await MayaCinemaLinkResolver.resolve([Uri.https('files.example.com', '/a.mp4')],
        source: Uri.https('cinegram.tv', '/movie/123-arrival'), downloadOnly: true, client: client), isNull);
    }
  });
  test('HLS is playable but is not mislabeled as a downloadable MP4', () async {
    final client = MockClient((_) async => http.Response('#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\npart.ts', 200,
      headers: {'content-type': 'application/vnd.apple.mpegurl'}));
    final uri = Uri.https('files.example.com', '/stream');
    final result = await MayaCinemaLinkResolver.resolve([uri], source: Uri.https('cinegram.tv'), client: client);
    expect(result?.format, 'hls');
    expect(result?.downloadable, isFalse);
    expect(await MayaCinemaLinkResolver.resolve([uri], source: Uri.https('cinegram.tv'), client: client, downloadOnly: true), isNull);
  });
  test('ordinary public file Download button follows its documented page action without credentials', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.method == 'POST') {
        expect(request.body, isEmpty);
        expect(request.headers['X-Requested-With'], 'XMLHttpRequest');
        return http.Response(jsonEncode({'status':'success','url':'https://media.example.com/file'}), 200,
          headers: {'content-type':'application/json'});
      }
      if (request.url.host == 'media.example.com') return http.Response.bytes(mediaBytes, 200,
        headers: {'content-type':'application/octet-stream'});
      return page('<form method="POST" action="/abcdefgh1234/token"><button>Download Now</button></form>');
    });
    final result = await MayaCinemaLinkResolver.resolve([Uri.https('files.indi-share.com','/abcdefgh1234')],
      source: Uri.https('9xflix.review','/m/example/'), client: client, downloadOnly: true);
    expect(result?.format,'mp4');
    expect(calls,['GET /abcdefgh1234','POST /abcdefgh1234/token','GET /file']);
  });
  test('file challenges and credential forms never submit or follow a hidden link', () async {
    for (final markup in ['<div class="cf-turnstile" data-sitekey="public-site"></div>',
      '<input name="password" type="password">']) {
      final client = MockClient((request) async {
        expect(request.method,'GET');
        return page('<form method="POST" action="/abcdefgh1234/token">$markup<button>Download Now</button></form>');
      });
      final result = await MayaCinemaLinkResolver.resolve([Uri.https('files.indi-share.com','/abcdefgh1234')],
        source: Uri.https('9xflix.review','/m/example/'), client: client, downloadOnly: true);
      expect(result,isNull);
    }
  });
  test('the public Fast Cloud button uses its issued session and exports only verified media', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'cdn.example.com') {
        expect(request.headers.containsKey('cookie'), isFalse);
        return http.Response.bytes(mediaBytes,200,headers:{'content-type':'video/mp4'});
      }
      if (request.method == 'POST') {
        expect(request.url.path,'/api/r2link');
        expect(jsonDecode(request.body),{'code':'abcdefgh1234','token':'issued_token_1234'});
        expect(request.headers['cookie'],'public_session=fixture');
        return http.Response(jsonEncode({'status':'success','url':'https://cdn.example.com/file'}),200,
          headers:{'content-type':'application/json'});
      }
      return http.Response('<button onclick="fetchR2Url(this)">Fast Cloud</button>'
        '<script>const _r2Code = "abcdefgh1234"; const _r2Token = "issued_token_1234";</script>',200,
        headers:{'content-type':'text/html','set-cookie':'public_session=fixture; Secure; HttpOnly; Path=/'});
    });
    final result = await MayaCinemaLinkResolver.resolve([Uri.https('files.indi-share.com','/download/issued')],
      source: Uri.https('9xflix.review','/m/example/'), client:client,downloadOnly:true);
    expect(result?.format,'mp4');
    expect(result?.headers.containsKey('Cookie'),isFalse);
    expect(result?.headers.toString(),isNot(contains('issued_token')));
  });
  test('OpenFile supports public share IDs and rejects lookalike hosts', () {
    for (final url in ['https://openfile.one/s/8c10fea43000423fad1d3152acafbc09',
      'https://www.openfile.one/s/anotherShare123/']) {
      expect(MayaOpenFileResolver.isShareUri(Uri.parse(url)), isTrue);
    }
    for (final url in ['https://openfile.one.evil.test/s/abcdefgh',
      'https://openfile.one/login', 'http://openfile.one/s/abcdefgh',
      'https://u:p@openfile.one/s/abcdefgh']) {
      expect(MayaOpenFileResolver.isShareUri(Uri.parse(url)), isFalse);
    }
  });
  test('OpenFile follows public advertised media and validates actual bytes', () async {
    final source = Uri.https('openfile.one', '/s/abcdefgh1234');
    final client = MockClient((request) async {
      if (request.url == source) return page('<video><source src="https://cdn.example.com/file"></video>');
      expect(request.url.host, 'cdn.example.com');
      expect(request.headers['referer'], source.toString());
      return http.Response.bytes(mediaBytes, 200, headers: {'content-type':'video/mp4','content-length':'12'});
    });
    final media = await MayaOpenFileResolver.resolve(source, client: client);
    expect(media?.format, 'mp4');
    expect(media?.url.host, 'cdn.example.com');
  });
  test('OpenFile resolves rendered public video URLs and verifies bytes', () async {
    final source = Uri.https('openfile.one', '/s/abcdefgh1234');
    final client = MockClient((request) async {
      if (request.url == source) return page('<div id="root"></div>');
      expect(request.url.host, 'cdn.example.com');
      return http.Response.bytes(mediaBytes, 200, headers: {'content-type':'video/mp4'});
    });
    final media = await MayaOpenFileResolver.resolve(source, client: client,
      renderedLinks: (uri) async => ['blob:https://openfile.one/not-a-file','https://127.0.0.1/video.mp4','https://cdn.example.com/file']);
    expect(media?.format, 'mp4');
    expect(media?.url.host, 'cdn.example.com');
  });
  test('OpenFile does not follow links on password-protected pages', () async {
    final source = Uri.https('openfile.one', '/s/abcdefgh1234');
    final client = MockClient((request) async {
      expect(request.url, source);
      return page('<input type="password"><a download href="/file.mp4">Download</a>');
    });
    expect(await MayaOpenFileResolver.resolve(source, client: client), isNull);
  });
  test('Matroska without a filename is recognized by its EBML document type', () {
    final bytes = [0x1a,0x45,0xdf,0xa3,0x42,0x82,0x88,...ascii.encode('matroska')];
    expect(MayaCinemaProbe.formatForBytes(bytes,uri:Uri.https('cdn.example.com','/file')),'mkv');
  });
  test('native track bridge rejects malformed identities and sends the actual renderer indices', () async {
    expect(MayaNativeAudioTrack.fromMap({'renderer': -1, 'group': 0, 'track': 1}), isNull);
    expect(MayaNativeAudioTrack.fromMap({'renderer': '1', 'group': 0, 'track': 1}), isNull);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(MayaNativeMediaTracks.channel, (call) async {
      if (call.method == 'mayaGetAudioTracks') return [
        {'renderer': 1, 'group': 2, 'track': 0, 'language': 'hin', 'label': 'Hindi\u0000', 'selected': true}];
      expect(call.method, 'mayaSelectAudioTrack');
      expect(call.arguments, {'textureId': 99, 'renderer': 1, 'group': 2, 'track': 0});
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(MayaNativeMediaTracks.channel, null));
    final tracks = await MayaNativeMediaTracks.audio(99);
    expect(tracks.single.label, 'Hindi');
    expect(await MayaNativeMediaTracks.select(99, tracks.single), isTrue);
    expect(await MayaNativeMediaTracks.audio(null), isEmpty);
  });
}
