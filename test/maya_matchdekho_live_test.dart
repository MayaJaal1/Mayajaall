import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_matchdekho_live.dart';

const directUrl = 'https://cdn.example.org/cricket/live.m3u8';
const playlist = '''
#EXTM3U
#EXT-X-TARGETDURATION:6
#EXTINF:6,
chunk.ts
''';

Map<String, Object> fixture(String slug, String status, String title) => {
  'slug': slug,
  'status': status,
  'title': title,
  'hlsStreams': [
    {'title': 'English', 'language': 'English', 'url': directUrl},
  ],
  'event': {'logo': 'https://images.fancode.com/match.jpg'},
};

void main() {
  test('only an exact unique match can take directory streams after denial',(){
    final m=MayaMatchDekhoMatch(Uri.https('matchdekho.in','/live/test'),'India vs Sri Lanka','',const [],issue:'HTTP 403');
    final c=MayaMatchDekhoChannel(Uri.parse(directUrl),'Sports','Hindi','hls');
    final map={MayaMatchDekhoMatch.eventKey(' INDIA  vs Sri Lanka '):[c,c]};
    final rescued=MayaMatchDekhoMatch.withDirectory([m],map).single;
    expect(rescued.channels.single.url,c.url);
    expect(rescued.issue,isEmpty);
    expect(MayaMatchDekhoMatch.withDirectory([m,m],map).first.channels,isEmpty);
    expect(MayaMatchDekhoMatch.withDirectory([m],{'india vs sri lanka women':[c]}).single.channels,isEmpty);
  });
  test('warming Live fetches the schedule without probing video', () async {
    var scheduleReads = 0;
    var probes = 0;
    final feed = MayaMatchDekhoFeed(client: MockClient((request) async {
      if(request.url == MayaMatchDekhoMatch.schedule){
        scheduleReads++;
        return http.Response(jsonEncode([
          fixture('a-vs-b','live','A vs B'),
          fixture('c-vs-d','ended','C vs D'),
        ]),200);
      }
      probes++;
      return http.Response(playlist,200);
    }));
    await feed.listing();
    expect(feed.cachedListing!.single.title,'A vs B');
    expect(probes,0);
    expect((await feed.load()).single.channels,hasLength(1));
    expect(scheduleReads,1);
    expect(probes,1);
  });

  test('alternate live listing shapes and second working rendition', () async {
    final row = fixture('test', 'live', 'A vs B');
    row['hlsStreams'] = [
      {'stream_url':'https://cdn.example.org/master','label':'Hindi'},
      directUrl,
    ];
    final feed = MayaMatchDekhoFeed(client:MockClient((request) async {
      if (request.url == MayaMatchDekhoMatch.schedule) {
        return http.Response(jsonEncode([row]),200);
      }
      if (request.url.path == '/master') {
        return http.Response('''#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=500000
offline.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=200000
working.m3u8
''',200);
      }
      if (request.url.path == '/offline.m3u8') return http.Response('',404);
      return http.Response(playlist,200);
    }));
    final channels = (await feed.load()).single.channels;
    expect(channels,hasLength(2));
    expect(channels.first.language,'Hindi');
    expect(channels.first.url.path,'/working.m3u8');
    expect(channels.last.url.toString(),directUrl);
  });

  test(
    'only live fixtures are listed and carry the published native media choices',
    () {
      final matches = MayaMatchDekhoMatch.parse(
        jsonEncode([
          fixture('India-vs-Sri-Lanka', 'live', 'India vs Sri Lanka'),
          fixture(
            'Australia-vs-New-Zealand',
            'upcoming',
            'Australia vs New Zealand',
          ),
          fixture(
            'South-Africa-vs-Bangladesh',
            'upcoming',
            'South Africa vs Bangladesh',
          ),
          fixture(
            'ilt-international-league-t20',
            'live',
            'International League T20',
          ),
          fixture('bbl', 'ended', 'Big Bash League'),
          fixture('India-vs-South-Africa', 'ended', 'India vs South Africa'),
          fixture('india-vs-sri-lanka', 'live', 'Duplicate'),
          {
            'slug': 'no-channels',
            'status': 'live',
            'title': 'Missing channels',
          },
        ]),
      );

      expect(matches.map((m) => m.title), [
        'India vs Sri Lanka',
        'International League T20',
      ]);
      expect(
        matches.first.page.toString(),
        'https://matchdekho.in/live/ind-vs-srl',
      );
      expect(matches.first.channels.single.url.toString(), directUrl);
      expect(
        matches[1].page.toString(),
        'https://matchdekho.in/cricket/?slug=ilt-international-league-t20',
      );
    },
  );

  test(
    'the directory probes the public media and refreshes when a fixture ends',
    () async {
      var requests = 0;
      var mediaRequests = 0;
      var now = DateTime.utc(2026);
      final feed = MayaMatchDekhoFeed(
        clock: () => now,
        client: MockClient((request) async {
          expect(request.followRedirects, isFalse);
          expect(request.headers.containsKey('Authorization'), isFalse);
          if (request.url.toString() == directUrl) {
            mediaRequests++;
            return http.Response(
              '',
              302,
              headers: {'location': 'https://cdn.example.org/edge/master.m3u8'},
            );
          }
          if (request.url.path == '/edge/master.m3u8') {
            mediaRequests++;
            return http.Response(
              '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1200000\nvideo.m3u8',
              200,
            );
          }
          if (request.url.path == '/edge/video.m3u8') {
            mediaRequests++;
            return http.Response(playlist, 200);
          }
          expect(request.url, MayaMatchDekhoMatch.schedule);
          requests++;
          return http.Response(
            jsonEncode([
              fixture(
                'ilt-international-league-t20',
                requests == 1 ? 'live' : 'ended',
                'Desert vs Abu Dhabi',
              ),
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      final first = feed.load();
      expect(identical(first, feed.load()), isTrue);
      expect((await first).single.channels.single.name, 'English');
      expect(await feed.load(), hasLength(1));
      expect(requests, 1);
      expect(mediaRequests, 3);

      now = now.add(const Duration(seconds: 46));
      expect(await feed.load(), isEmpty);
      expect(await feed.load(refresh: true), isEmpty);
      expect(requests, 3);
      expect(mediaRequests, 3);
    },
  );

  test(
    'a denied or encrypted source offers no native playback option',
    () async {
      final record = fixture(
        'India-vs-Sri-Lanka',
        'live',
        'India vs Sri Lanka',
      );
      record['dashStreams'] = [
        {
          'title': 'Protected',
          'url': 'https://cdn.example.org/protected.mpd',
          'drm': 'license-required',
        },
      ];
      final feed = MayaMatchDekhoFeed(
        client: MockClient((request) async {
          if (request.url == MayaMatchDekhoMatch.schedule)
            return http.Response(jsonEncode([record]), 200);
          expect(request.url.toString(), directUrl);
          return http.Response('Forbidden', 403);
        }),
      );
      final updates=<MayaMatchDekhoMatch>[];
      final denied=(await feed.load(onChecked:updates.add)).single;
      expect(updates.single,same(denied));
      expect(denied.channels, isEmpty);
      expect(denied.issue,'HTTP 403');
      expect(MayaMatchDekhoChannel.clearLiveManifest(playlist, 'hls'), isTrue);
      expect(
        MayaMatchDekhoChannel.clearLiveManifest(
          playlist + '#EXT-X-ENDLIST',
          'hls',
        ),
        isFalse,
      );
      expect(
        MayaMatchDekhoChannel.clearLiveManifest(
          playlist + '#EXT-X-KEY:METHOD=SAMPLE-AES',
          'hls',
        ),
        isFalse,
      );
      expect(
        MayaMatchDekhoChannel.clearLiveManifest(
          '<MPD type="dynamic"><Period/></MPD>',
          'dash',
        ),
        isTrue,
      );
      expect(
        MayaMatchDekhoChannel.clearLiveManifest(
          '<MPD type="dynamic"><ContentProtection/></MPD>',
          'dash',
        ),
        isFalse,
      );
    },
  );

  test('supplied match links and schedule URLs share the same fixture key', () {
    const aliases = {
      'aus-vs-nz': 'Australia-vs-New-Zealand',
      'sa-vs-ban': 'South-Africa-vs-Bangladesh',
      'ilt': 'ilt-international-league-t20',
      'bbl': 'bbl',
      'ind-vs-sa': 'India-vs-South-Africa',
      'ind-vs-srl': 'India-vs-Sri-Lanka',
    };
    for (final alias in aliases.entries) {
      final pasted = Uri.https('matchdekho.in', '/live/' + alias.key);
      final scheduled = Uri.https('matchdekho.in', '/cricket', {
        'slug': alias.value,
      });
      expect(
        MayaMatchDekhoMatch.fixtureKey(pasted),
        MayaMatchDekhoMatch.fixtureKey(scheduled),
      );
    }
    expect(
      () => MayaMatchDekhoMatch.parse('<h1>Page unavailable</h1>'),
      throwsFormatException,
    );
    expect(
      MayaMatchDekhoMatch.watchPage(
        Uri.parse('https://user@matchdekho.in/live/bbl'),
      ),
      isNull,
    );
  });
}
