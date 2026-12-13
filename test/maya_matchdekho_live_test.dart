import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_matchdekho_live.dart';

Map<String, Object> fixture(String slug, String status, String title) => {
      'slug': slug,
      'status': status,
      'title': title,
      'hlsStreams': [
        {'title': 'English'}
      ],
      'event': {'logo': 'https://images.fancode.com/match.jpg'},
    };

void main() {
  test(
      'the live directory follows fixture status when promotional cards are stale',
      () {
    final matches = MayaMatchDekhoMatch.parse(jsonEncode([
      fixture('India-vs-Sri-Lanka', 'live', 'India vs Sri Lanka'),
      fixture(
          'Australia-vs-New-Zealand', 'upcoming', 'Australia vs New Zealand'),
      fixture('South-Africa-vs-Bangladesh', 'upcoming',
          'South Africa vs Bangladesh'),
      fixture(
          'ilt-international-league-t20', 'live', 'International League T20'),
      fixture('bbl', 'ended', 'Big Bash League'),
      fixture('India-vs-South-Africa', 'ended', 'India vs South Africa'),
      fixture('india-vs-sri-lanka', 'live', 'Duplicate'),
      fixture('Final', 'live', 'Final'),
      fixture('https://other.test/', 'live', 'Invalid'),
      {'slug': 'missing-channel', 'status': 'live', 'title': 'No channels'},
    ]));

    expect(matches.map((m) => m.title), [
      'India vs Sri Lanka',
      'International League T20',
      'Final',
    ]);
    expect(
        matches.first.page.toString(), 'https://matchdekho.in/live/ind-vs-srl');
    expect(matches[1].page.toString(),
        'https://matchdekho.in/cricket/?slug=ilt-international-league-t20');
    expect(matches.first.poster, 'https://images.fancode.com/match.jpg');
  });

  test('a refresh removes finished matches and replaces the cached schedule',
      () async {
    var requests = 0;
    var now = DateTime.utc(2026);
    final feed = MayaMatchDekhoFeed(
        clock: () => now,
        client: MockClient((request) async {
          expect(request.url, MayaMatchDekhoMatch.schedule);
          expect(request.followRedirects, isFalse);
          expect(request.headers.containsKey('Authorization'), isFalse);
          requests++;
          return http.Response(
            jsonEncode([
              fixture('ilt-international-league-t20',
                  requests == 1 ? 'live' : 'ended', 'Desert vs Abu Dhabi')
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }));

    final first = feed.load();
    expect(identical(first, feed.load()), isTrue);
    expect((await first).single.title, 'Desert vs Abu Dhabi');
    expect(await feed.load(), hasLength(1));
    expect(requests, 1);

    now = now.add(const Duration(seconds: 46));
    expect(await feed.load(), isEmpty);
    expect(await feed.load(refresh: true), isEmpty);
    expect(requests, 3);
  });

  test('schedule redirects and supplied match links share a stable event key',
      () {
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
      final fixture =
          Uri.https('matchdekho.in', '/cricket', {'slug': alias.value});
      expect(MayaMatchDekhoMatch.fixtureKey(pasted),
          MayaMatchDekhoMatch.fixtureKey(fixture));
      expect(MayaMatchDekhoMatch.watchPage(fixture)?.path, '/cricket/');
    }
  });

  test('an unexpected page cannot be interpreted as a confirmed empty schedule',
      () {
    expect(() => MayaMatchDekhoMatch.parse('<h1>Page unavailable</h1>'),
        throwsFormatException);
    expect(
        MayaMatchDekhoMatch.watchPage(
            Uri.parse('https://matchdekho.in:444/live/bbl')),
        isNull);
    expect(
        MayaMatchDekhoMatch.watchPage(
            Uri.parse('https://user@matchdekho.in/live/bbl')),
        isNull);
    expect(
        MayaMatchDekhoMatch.watchPage(
            Uri.parse('https://matchdekho.in/live/bbl/watch')),
        isNull);
  });

  test('the channel picker reads only choices returned by the provider player',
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
  });
}
