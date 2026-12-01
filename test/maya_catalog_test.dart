import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_catalog_player_script.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response cinemaResponse(String body, int status, {Map<String, String>? headers}) =>
    http.Response.bytes(utf8.encode(body), status,
      headers: headers ?? const {'content-type': 'text/html; charset=utf-8'});

String cinemaCard(String slug, String name, {
  String type = 'movie', String year = '2026',
}) => '''
<article class="poster-card">
  <a class="poster-art" href="/$type/$slug" aria-label="$name">
    <img src="https://image.tmdb.org/t/p/w500/$slug.jpg" alt="$name">
    <span class="poster-rating">★ 7.7</span>
  </a>
  <div class="poster-caption"><a href="/$type/$slug">$name</a></div>
  <p class="poster-meta">$year · $type</p>
</article>''';

String cinemaListing(List<String> cards, {bool next = false}) =>
    '<html><body><form action="/catalog#main-content"><input name="q"></form>'
    '<h1>Explore movies</h1><p>2,824 matching titles</p>' +
    cards.join() +
    (next ? '<nav aria-label="Catalog pages"><a rel="next" href="/catalog?type=tv&amp;q=A%26B&amp;sort=latest&amp;page=2">Next</a></nav>' : '') +
    '</body></html>';

const cinemaSeries = '''
<html><head>
<meta property="og:image" content="https://image.tmdb.org/t/p/w1280/series.jpg">
<script type="application/ld+json">{"@type":"TVSeries","name":"Example Series","description":"Short synopsis","image":"https://image.tmdb.org/t/p/w1280/series.jpg"}</script>
</head><body>
<h1 class="cinejoy-detail-title">Example Series</h1>
<div class="cinejoy-detail-genres">Drama</div>
<span class="cinejoy-meta-pill">2015–</span>
<span class="cinejoy-meta-pill cinejoy-badge-hd">1080p</span>
<span class="cinejoy-meta-pill cinejoy-score-pill">★ 7.4 <small>TMDb</small></span>
<p id="cinejoyOverview">The complete episode synopsis, rather than the short search preview.</p>
<select class="cinejoy-season-select"><option value="1">Season 1</option><option value="2" selected>Season 2</option></select>
<div class="cinejoy-ep-card">
  <a class="cinejoy-ep-thumb-link" href="/series/example/season/2/episode/1"><img src="https://image.tmdb.org/t/p/w500/episode.jpg"></a>
  <a class="cinejoy-ep-name" href="/series/example/season/2/episode/1">Episode One</a>
  <span class="cinejoy-ep-badge-time">43m</span><p class="cinejoy-ep-desc">Episode description.</p>
</div>
<div id="playerServerGrid">
  <button class="server-chip" data-url="https://embed.vidrift.net/embed/tv/1/2/1" data-server-index="3"><span class="server-name">Vidrift</span></button>
  <button class="server-chip" data-url="javascript:alert(1)" data-server-index="4"><span class="server-name">Bad link</span></button>
</div></body></html>
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final origin = Uri.parse('https://m1.multimovies.courses');
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('source link validation excludes unrelated IDs, unsafe URLs and lookalike hosts', () {
    expect(MayaCatalogSource.isWatchUri(origin.resolve('/movie/drishyam-the-conclusion')), isTrue);
    expect(MayaCatalogSource.isWatchUri(origin.resolve('/series/example/season/2/episode/1')), isTrue);
    for (final address in [
      'https://m1.multimovies.courses.evil.test/movie/a',
      'https://name:secret@m1.multimovies.courses/movie/a',
      'http://m1.multimovies.courses/movie/a',
      'https://m1.multimovies.courses:444/movie/a',
      'https://m1.multimovies.courses/catalog',
      'https://m1.multimovies.courses/series/a/season/0/episode/1',
      'https://app1.flixfox.com.in/en-US/video/5824727880012800',
    ]) {
      expect(MayaCatalogSource.isWatchUri(Uri.parse(address)), isFalse, reason: address);
    }
  });

  test('series search uses the verified tv type and always requests newest additions', () {
    final uri = MayaCatalogSource.catalogUri(
      kind: MayaCatalogKind.series, query: ' A&B हिंदी ', page: 2,
    );
    expect(uri.path, '/catalog');
    expect(uri.queryParameters, {
      'type': 'tv', 'q': 'A&B हिंदी', 'sort': 'latest', 'page': '2',
    });
    expect(MayaCatalogSource.seasonUri(
      origin.resolve('/series/example/season/1/episode/2'), 2,
    ).toString(), 'https://m1.multimovies.courses/series/example?season=2');
  });

  test('posters retain source order, decode names, deduplicate and retain pagination', () {
    final first = cinemaCard('old-newly-added', 'Old &amp; New', year: '1999');
    final parsed = MayaCatalogParser.page(cinemaListing([
      first, first, cinemaCard('new-release', 'New Release', type: 'series'),
      '<article class="poster-card"><a class="poster-art" href="https://evil.test/movie/x" aria-label="Ad"></a></article>',
    ], next: true), MayaCatalogSource.catalogUri(kind: MayaCatalogKind.series, query: 'A&B'));
    expect(parsed.items.map((e) => e.title), ['Old & New', 'New Release']);
    expect(parsed.items.first.year, '1999');
    expect(parsed.items.first.poster, contains('/old-newly-added.jpg'));
    expect(parsed.items.last.kind, MayaCatalogKind.series);
    expect(parsed.nextPage, 2);
    expect(parsed.total, 2824);
  });

  test('encoded card metadata and lazy posters are read without inventing file IDs', () {
    final result = MayaCatalogParser.page(cinemaListing([
      '''<article class="poster-card"><a class="poster-art" href="/movie/a"><img data-src="/a.jpg"></a>
      <button data-save-title="{&quot;title&quot;:&quot;Real Title&quot;,&quot;poster&quot;:&quot;https://image.tmdb.org/t/p/w500/a.jpg&quot;}"></button>
      <p class="poster-meta">2026 · Movie</p></article>''',
    ]), MayaCatalogSource.catalogUri());
    expect(result.items.single.title, 'Real Title');
    expect(result.items.single.uri.path, '/movie/a');
    expect(result.items.single.poster, 'https://image.tmdb.org/t/p/w500/a.jpg');
  });

  test('a source failure is distinguished from a genuine empty search', () {
    expect(MayaCatalogParser.page(cinemaListing([]), MayaCatalogSource.catalogUri()).items, isEmpty);
    expect(() => MayaCatalogParser.page(
      '<html><h1>Service Unavailable</h1></html>', MayaCatalogSource.catalogUri(),
    ), throwsA(isA<MayaCatalogException>()));
  });

  test('details expose only real seasons, episode routes and HTTPS player choices', () {
    final result = MayaCatalogParser.detail(
      cinemaSeries, origin.resolve('/series/example?season=2'),
    );
    expect(result.title.title, 'Example Series');
    expect(result.title.kind, MayaCatalogKind.series);
    expect(result.overview, startsWith('The complete episode'));
    expect(result.seasons, [1, 2]);
    expect(result.selectedSeason, 2);
    expect(result.episodes.single.season, 2);
    expect(result.episodes.single.number, 1);
    expect(result.episodes.single.uri.path, '/series/example/season/2/episode/1');
    expect(result.episodes.single.poster, contains('episode.jpg'));
    expect(result.servers.single.name, 'Vidrift');
    expect(result.servers.single.index, 3);
    expect(result.quality, '1080p');
  });

  test('refresh puts newly added source titles first, independent of release year', () async {
    var fresh = false;
    var calls = 0;
    final repo = MayaCatalogRepository(
      persist: false,
      client: MockClient((request) async {
        calls++;
        expect(request.url.queryParameters['sort'], 'latest');
        expect(request.headers.keys.map((e) => e.toLowerCase()),
          isNot(contains('authorization')));
        expect(request.headers.keys.map((e) => e.toLowerCase()), isNot(contains('cookie')));
        return cinemaResponse(cinemaListing([
          if (fresh) cinemaCard('new-addition', 'New Addition', year: '1999'),
          cinemaCard('existing', 'Existing', year: '2026'),
        ]), 200);
      }),
    );
    expect((await repo.page()).items.first.title, 'Existing');
    await repo.page();
    expect(calls, 1);
    fresh = true;
    final changed = await repo.page(force: true);
    expect(changed.items.map((e) => e.title), ['New Addition', 'Existing']);
    expect(calls, 2);
  });

  test('pasted episode links select their own season without a season query', () {
    final result = MayaCatalogParser.detail(
      cinemaSeries, origin.resolve('/series/example/season/2/episode/1'),
    );
    expect(result.selectedSeason, 2);
    expect(result.episodes.single.uri.path, '/series/example/season/2/episode/1');
  });

  test('simultaneous matching requests are coalesced', () async {
    final response = Completer<http.Response>();
    var calls = 0;
    final repo = MayaCatalogRepository(persist: false,
      client: MockClient((_) { calls++; return response.future; }));
    final first = repo.page();
    final second = repo.page();
    response.complete(cinemaResponse(cinemaListing([cinemaCard('a', 'A')]), 200));
    expect((await first).items.single.title, 'A');
    expect((await second).items.single.title, 'A');
    expect(calls, 1);
  });

  test('outages return labelled cached posters instead of replacing the catalog with an error page', () async {
    var fail = false;
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async =>
      fail ? cinemaResponse('Unavailable', 503) :
        cinemaResponse(cinemaListing([cinemaCard('a', 'Saved Movie')]), 200)));
    await repo.page();
    fail = true;
    final saved = await repo.page(force: true);
    expect(saved.stale, isTrue);
    expect(saved.items.single.title, 'Saved Movie');
  });

  test('first-page posters survive reopening while uncached outages remain errors', () async {
    final first = MayaCatalogRepository(client: MockClient((_) async =>
      cinemaResponse(cinemaListing([cinemaCard('a', 'Saved Movie')]), 200)));
    await first.page();
    final reopened = MayaCatalogRepository(client: MockClient((_) async =>
      cinemaResponse('Unavailable', 503)));
    expect((await reopened.page()).items.single.title, 'Saved Movie');
    expect((await reopened.page()).stale, isTrue);
    await expectLater(reopened.page(query: 'uncached'), throwsA(isA<MayaCatalogException>()));
  });

  test('titles indexed on later pages survive a partial remote search', () async {
    final repo = MayaCatalogRepository(persist: false,
      client: MockClient((request) async {
        if (request.url.queryParameters.containsKey('q')) {
          return cinemaResponse(cinemaListing([
            cinemaCard('remote-film', 'Example Remote Film'),
          ]), 200);
        }
        return cinemaResponse(cinemaListing([
          cinemaCard('indexed-film', 'Example Indexed Film'),
        ]), 200);
      }));
    await repo.page(page: 2);
    final results = await repo.watchPage(query: 'Example').toList();
    expect(results.last.items.map((e) => e.title),
      containsAll(['Example Remote Film', 'Example Indexed Film']));
    expect(results.last.stale, isTrue);
  });

  test('redirects cannot send catalog requests or account data to another origin', () async {
    final calls = <Uri>[];
    final repo = MayaCatalogRepository(persist: false, client: MockClient((request) async {
      calls.add(request.url);
      return cinemaResponse('', 302, headers: {'location': 'https://evil.test/private'});
    }));
    await expectLater(repo.page(), throwsA(isA<MayaCatalogException>()));
    expect(calls, hasLength(1));
  });

  test('player adaptation uses normal source controls and does not build forged media URLs', () {
    final script = mayaCinemaPlayerScript(origin.resolve('/movie/a'), 3);
    expect(script, contains("location.origin !== \"https://m1.multimovies.courses\""));
    expect(script, contains('const wanted = 3'));
    expect(script, contains('preferred.click()'));
    expect(script, isNot(contains('__MAYA_')));
    expect(script, isNot(contains('document.cookie')));
    expect(script, isNot(contains('fetch(')));
  });
}
