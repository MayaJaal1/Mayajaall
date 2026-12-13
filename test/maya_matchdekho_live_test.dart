import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_matchdekho_live.dart';

String matchCard(String path, String label, String status, String action) => '''
<article class="slide on" data-t="$status">
  <img class="poster" src="https://images.fancode.com/match.jpg">
  <span class="tag">LIVE</span>
  <h2 class="teams">$label</h2>
  <a class="watch" href="$path">$action</a>
</article>
''';

void main() {
  test(
    'only published live matches appear, including newly featured pages',
    () {
      final matches = MayaMatchDekhoMatch.parse(
        [
          matchCard('live/ind-vs-srl', 'India∨Srilanka', 'live', 'WATCH NOW'),
          matchCard(
            '/live/aus-vs-nz',
            'Australia∨Newzealand',
            'live',
            'WATCH NOW',
          ),
          matchCard(
            '/live/sa-vs-ban',
            'South Africa∨Bangladesh',
            'result',
            'NO RESULT DUE TO RAIN',
          ),
          matchCard(
            '/live/ilt',
            'Desert∨Abudhabi',
            'result',
            'ABUDHABI WON BY 1 WKT',
          ),
          matchCard('/live/bbl', 'Perth∨Melbourne', 'result', 'WATCH NOW'),
          matchCard(
            '/live/ind-vs-sa',
            'India∨SouthAfrica',
            'live',
            'WATCH NOW',
          ),
          matchCard(
            '/live/ind-vs-srl/?utm_source=featured',
            'Duplicate',
            'live',
            'WATCH LIVE',
          ),
          matchCard(
            '/live/women-final',
            'India Women∨England Women',
            'live',
            'WATCH LIVE',
          ),
          matchCard(
            'https://matchdekho.in.other.test/live/unrelated',
            'Other',
            'live',
            'WATCH NOW',
          ),
          matchCard('/live/one-day', 'Finished', 'live', 'Match ended'),
        ].join(),
      );

      expect(matches.map((m) => m.title), [
        'India vs Sri Lanka',
        'Australia vs New Zealand',
        'India vs South Africa',
        'India Women vs England Women',
      ]);
      expect(
        matches.first.page.toString(),
        'https://matchdekho.in/live/ind-vs-srl',
      );
      expect(matches.first.poster, 'https://images.fancode.com/match.jpg');
    },
  );

  test(
    'a refresh removes finished matches and replaces the cached schedule',
    () async {
      var requests = 0;
      var now = DateTime.utc(2026);
      final feed = MayaMatchDekhoFeed(
        clock: () => now,
        client: MockClient((request) async {
          expect(request.url, MayaMatchDekhoMatch.home);
          expect(request.followRedirects, isFalse);
          expect(request.headers.containsKey('Authorization'), isFalse);
          requests++;
          return http.Response(
            requests == 1
                ? matchCard(
                  '/live/ilt',
                  'Desert∨Abu Dhabi',
                  'live',
                  'WATCH NOW',
                )
                : matchCard(
                  '/live/ilt',
                  'Desert∨Abu Dhabi',
                  'result',
                  'Finished',
                ),
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }),
      );

      final first = feed.load();
      expect(identical(first, feed.load()), isTrue);
      expect((await first).single.title, 'Desert vs Abu Dhabi');
      expect(await feed.load(), hasLength(1));
      expect(requests, 1);

      now = now.add(const Duration(seconds: 46));
      expect(await feed.load(), isEmpty);
      expect(await feed.load(refresh: true), isEmpty);
      expect(requests, 3);
    },
  );

  test(
    'an unexpected page cannot be interpreted as a confirmed empty schedule',
    () {
      expect(
        () => MayaMatchDekhoMatch.parse('<h1>Page unavailable</h1>'),
        throwsFormatException,
      );
      expect(
        MayaMatchDekhoMatch.watchPage(
          Uri.parse('https://matchdekho.in:444/live/bbl'),
        ),
        isNull,
      );
      expect(
        MayaMatchDekhoMatch.watchPage(
          Uri.parse('https://user@matchdekho.in/live/bbl'),
        ),
        isNull,
      );
      expect(
        MayaMatchDekhoMatch.watchPage(
          Uri.parse('https://matchdekho.in/live/bbl/watch'),
        ),
        isNull,
      );
    },
  );

  test(
    'the channel picker reads only choices returned by the provider player',
    () {
      final response = jsonEncode([
        {'index': '0', 'name': 'Hindi', 'selected': false},
        {'index': '1', 'name': 'All Device', 'selected': true},
        {'index': '3', 'name': 'English', 'selected': false},
        {'index': '-1', 'name': 'Invalid', 'selected': true},
      ]);
      for (final input in [response, jsonEncode(response)]) {
        final channels = MayaMatchDekhoChannel.read(input);
        expect(channels.map((c) => c.name), ['Hindi', 'All Device', 'English']);
        expect(channels.singleWhere((c) => c.selected).index, 1);
      }
      expect(MayaMatchDekhoChannel.read('bad response'), isEmpty);
    },
  );
}
