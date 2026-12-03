import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_cinema_links.dart';

void main() {
  test('healthy mirror wins while the first mirror is stalled', () async {
    final stalled = Completer<http.Response>();
    final client = MockClient((request) async {
      if (request.url.path == '/slow') return stalled.future;
      return http.Response(
        '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000000\nindex.m3u8\n',
        200,
        headers: {'content-type': 'application/vnd.apple.mpegurl'},
      );
    });
    try {
      final media = await MayaCinemaLinkResolver.resolve(
        [
          Uri.parse('https://media.example.com/slow'),
          Uri.parse('https://media.example.com/fast'),
        ],
        source: Uri.parse('https://player.example.com/movie/sample'),
        client: client,
      ).timeout(const Duration(seconds: 2));
      expect(media?.url.path, '/fast');
    } finally {
      stalled.complete(http.Response('Unavailable', 503));
      client.close();
    }
  });
  test(
    'all failed mirrors terminate without handing HTML to the player',
    () async {
      final client = MockClient(
        (_) async => http.Response('<html>Error</html>', 200),
      );
      expect(
        await MayaCinemaLinkResolver.resolve(
          [Uri.parse('https://media.example.com/error')],
          source: Uri.parse('https://player.example.com/movie/sample'),
          client: client,
        ),
        isNull,
      );
      client.close();
    },
  );
  test('a decoder-rejected final URL is skipped even through a redirect', () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add(request.url.path);
      if (request.url.path == '/wrapper') {
        return http.Response('', 302, headers: {'location': '/bad.m3u8'});
      }
      return http.Response('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000000\nindex.m3u8\n', 200,
        headers: {'content-type': 'application/vnd.apple.mpegurl'});
    });
    final rejected = {'https://media.example.com/bad.m3u8'};
    final media = await MayaCinemaLinkResolver.resolve([
      Uri.parse('https://media.example.com/wrapper'),
      Uri.parse('https://media.example.com/good.m3u8'),
    ], source: Uri.parse('https://player.example.com/movie/sample'),
      client: client, rejectedMedia: rejected);
    expect(media?.url.path, '/good.m3u8');
    expect(requested, isNot(contains('/bad.m3u8')));
    expect(rejected, {'https://media.example.com/bad.m3u8'});
    client.close();
  });
  test('all decoder-rejected candidates finish without returning the bad file again', () async {
    final client = MockClient((_) async => throw StateError('Rejected file must not be requested'));
    final uri = Uri.parse('https://media.example.com/bad.mp4');
    expect(await MayaCinemaLinkResolver.resolve([uri],
      source: Uri.parse('https://player.example.com/movie/sample'), client: client,
      rejectedMedia: {uri.toString()}), isNull);
    client.close();
  });

}
