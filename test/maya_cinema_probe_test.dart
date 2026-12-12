import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_cinema_media.dart';

void main() {
  MayaCinemaMedia media({String path = 'playlist', String format = 'hls'}) =>
      MayaCinemaMedia(
        url: Uri.parse('https://media.example.com/$path'),
        headers: const {
          'Referer': 'https://player.example.com/embed/42',
          'Origin': 'https://player.example.com',
        },
        duration: const Duration(minutes: 91),
        format: format,
      );
  const playlist =
      '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1000000\nquality/index.m3u8\n';

  test(
    'extensionless playlists are verified using native request headers and bytes',
    () async {
      final client = MockClient((request) async {
        expect(
          request.headers['Referer'],
          'https://player.example.com/embed/42',
        );
        expect(request.headers['Origin'], 'https://player.example.com');
        expect(request.headers['Range'], 'bytes=0-4095');
        expect(request.followRedirects, isFalse);
        return http.Response(
          playlist,
          200,
          headers: {'content-type': 'application/octet-stream'},
        );
      });
      final checked = await MayaCinemaProbe.verify(
        media(format: ''),
        client: client,
      );
      expect(checked.format, 'hls');
      expect(checked.duration, const Duration(minutes: 91));
      expect(checked.headers, media().headers);
    },
  );

  test(
    'HTTP 200 HTML and JSON errors never reach the native decoder as video',
    () async {
      for (final body in [
        '<!doctype html><h1>Access denied</h1>',
        '{"error":"expired"}',
        '',
      ]) {
        await expectLater(
          MayaCinemaProbe.verify(
            media(path: 'master.m3u8'),
            client: MockClient(
              (_) async => http.Response(
                body,
                200,
                headers: {'content-type': 'application/vnd.apple.mpegurl'},
              ),
            ),
          ),
          throwsA(
            isA<MayaCinemaSourceException>().having(
              (e) => e.message,
              'message',
              contains('instead of video'),
            ),
          ),
        );
      }
    },
  );

  test(
    'expired and unavailable sources report the HTTP status before decoding',
    () async {
      for (final status in [403, 404, 410, 503]) {
        await expectLater(
          MayaCinemaProbe.verify(
            media(),
            client: MockClient(
              (_) async => http.Response('Unavailable', status),
            ),
          ),
          throwsA(
            isA<MayaCinemaSourceException>().having(
              (e) => e.message,
              'message',
              contains('HTTP $status'),
            ),
          ),
        );
      }
    },
  );

  test(
    'a normal HTTPS media redirect is followed and the final format is retained',
    () async {
      final paths = <String>[];
      final checked = await MayaCinemaProbe.verify(
        media(),
        client: MockClient((request) async {
          paths.add(request.url.path);
          if (paths.length == 1)
            return http.Response(
              '',
              302,
              headers: {'location': '/actual/manifest'},
            );
          return http.Response.bytes(
            utf8.encode(
              '\uFEFF#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\npart.ts\n',
            ),
            206,
          );
        }),
      );
      expect(paths, ['/playlist', '/actual/manifest']);
      expect(checked.url.path, '/actual/manifest');
      expect(checked.format, 'hls');
    },
  );

  test(
    'redirects to local services, credentials and HTTP are rejected without requesting them',
    () async {
      for (final location in [
        'http://media.example.com/a',
        'https://127.0.0.1/a',
        'https://localhost/a',
        'https://x.local/a',
        'https://user:password@other.example.com/a',
      ]) {
        var calls = 0;
        await expectLater(
          MayaCinemaProbe.verify(
            media(),
            client: MockClient((_) async {
              calls++;
              return http.Response('', 302, headers: {'location': location});
            }),
          ),
          throwsA(isA<MayaCinemaSourceException>()),
        );
        expect(calls, 1);
      }
    },
  );

  test('redirect loops stop immediately when the same URL repeats', () async {
    var calls = 0;
    await expectLater(
      MayaCinemaProbe.verify(
        media(),
        client: MockClient((_) async {
          calls++;
          return http.Response('', 302, headers: {'location': '/playlist'});
        }),
      ),
      throwsA(isA<MayaCinemaSourceException>()),
    );
    expect(calls, 1);
  });

  test(
    'MP4 and WebM signatures correct an inaccurate observed format',
    () async {
      for (final sample
          in <String, List<int>>{
            'mp4': [0, 0, 0, 24, ...ascii.encode('ftypisom'), 0, 0, 0, 0],
            'webm': [0x1a, 0x45, 0xdf, 0xa3, 0, 0, 0, 0],
          }.entries) {
        final checked = await MayaCinemaProbe.verify(
          media(),
          client: MockClient(
            (_) async => http.Response.bytes(sample.value, 206),
          ),
        );
        expect(checked.format, sample.key);
      }
    },
  );

  test('large video responses are cancelled after the probe prefix', () async {
    var cancelled = false;
    final client = MockClient.streaming((request, body) async {
      final prefix = [
        0,
        0,
        0,
        24,
        ...ascii.encode('ftypisom'),
        ...List.filled(4096, 0),
      ];
      final stream = Stream<List<int>>.multi((controller) {
        controller.onCancel = () {
          cancelled = true;
        };
        controller.add(prefix);
      });
      return http.StreamedResponse(stream, 200);
    });
    expect(
      (await MayaCinemaProbe.verify(media(), client: client)).format,
      'mp4',
    );
    expect(cancelled, isTrue);
  });
}
