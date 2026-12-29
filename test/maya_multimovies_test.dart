import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/main.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_session.dart';
import 'package:mayajaal/maya_playback_sources.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_test.dart' show cinemaCard, cinemaListing, cinemaResponse, cinemaSeries;
import 'maya_catalog_widget_test.dart' show waitForCatalog;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('all six supplied provider links open a library and never masquerade as a video', () {
    for (final provider in MayaCatalogSource.networks.keys) {
      final uri = Uri.https('m1.multimovies.living', '/provider/$provider');
      expect(MayaCatalogSource.isCatalogUri(uri), isTrue, reason: '$uri');
      expect(MayaCatalogSource.providerForUri(uri), provider);
      expect(MayaCatalogSource.isWatchUri(uri), isFalse);
      expect(mayaTelegramCanOpenLink(uri), isTrue);
      expect(MayaCatalogSource.isCatalogUri(uri.replace(host: 'm1.multimovies.living.evil.test')), isFalse);
      expect(MayaCatalogSource.isCatalogUri(uri.replace(userInfo: 'user:password')), isFalse);
    }
    expect(MayaCatalogSource.isCatalogUri(Uri.parse('https://m1.multimovies.living/provider/unknown')), isFalse);
    expect(MayaCatalogSource.isCatalogUri(Uri.parse('https://m1.multimovies.living/catalog?provider=unknown')), isFalse);
  });

  test('all five supplied titles and numbered episodes remain in the main player flow', () {
    for (final slug in ['kauriburi-the-cursed-temple', 'dhai-chaal', 'watchmen-105479',
      'poison-176378', 'indian-game-show-172976']) {
      final uri = Uri.https('m1.multimovies.living', '/series/$slug');
      expect(MayaCatalogSource.isWatchUri(uri), isTrue);
      expect(MayaCatalogSource.isWatchUri(uri.replace(path: '${uri.path}/season/2/episode/3')), isTrue);
      expect(MayaCatalogSource.isCatalogUri(uri), isFalse);
    }
  });

  test('provider search and later pages retain the network and newest sorting', () async {
    final calls = <Uri>[];
    final repo = MayaCatalogRepository(provider: 'netflix', persist: false,
      includeAdditionalSources: true, client: MockClient((request) async {
        calls.add(request.url);
        return cinemaResponse(cinemaListing([cinemaCard('sample', 'Sample', type: 'series')], next: true), 200);
      }));
    final first = await repo.watchPage(kind: MayaCatalogKind.series, query: 'Sample').toList();
    expect(first.single.items.single.title, 'Sample');
    expect(repo.additionalSources, isFalse);
    await repo.page(kind: MayaCatalogKind.series, query: 'Sample', page: 2);
    expect(calls, hasLength(2));
    expect(calls.every((uri) => uri.host == 'm1.multimovies.living' && uri.path == '/catalog'), isTrue);
    for (final uri in calls) {
      expect(uri.queryParameters['provider'], 'netflix');
      expect(uri.queryParameters['q'], 'Sample');
      expect(uri.queryParameters['type'], 'tv');
      expect(uri.queryParameters['sort'], 'latest');
    }
    expect(calls.last.queryParameters['page'], '2');
    expect(MayaCatalogSource.providerForUri(calls.last), 'netflix');
  });

  test('provider first page caches remain separate when reopening offline', () async {
    Future<MayaCatalogRepository> connected(String provider, String title) async {
      final repo = MayaCatalogRepository(provider: provider, client: MockClient((_) async =>
        cinemaResponse(cinemaListing([cinemaCard(provider, title)]), 200)));
      await repo.page();
      return repo;
    }
    await connected('netflix', 'Netflix title');
    await connected('sony-liv', 'Sony title');
    for (final provider in ['netflix', 'sony-liv']) {
      final offline = MayaCatalogRepository(provider: provider,
        client: MockClient((_) async => cinemaResponse('Unavailable', 503)));
      final page = await offline.page();
      expect(page.stale, isTrue);
      expect(page.items.single.title, provider == 'netflix' ? 'Netflix title' : 'Sony title');
    }
    // Let the normal debounced index write finish before the test zone closes.
    await Future<void>.delayed(const Duration(milliseconds: 2100));
  });

  test('Anime includes movie and series categories and keeps each published cursor', () async {
    final requests = <String>[];
    final repo = MayaCatalogRepository(persist: false, clock: () => DateTime.utc(2026), client: MockClient((request) async {
      final genre = request.url.queryParameters['genre'];
      final page = request.url.queryParameters['page'];
      expect(request.url.queryParameters['q'], 'anime');
      requests.add('$genre:$page');
      final (String card, int? next) = switch ((genre, page)) {
        ('anime', '1') => (cinemaCard('anime-show', 'Anime Show', type: 'series'), 3),
        ('anime', '3') => (cinemaCard('anime-show-2', 'Anime Show 2', type: 'series'), null),
        ('anime-movies', '1') => (cinemaCard('anime-film', 'Anime Film'), null),
        ('anime-series', '1') => (cinemaCard('anime-show', 'Anime Show', type: 'series'), 2),
        ('anime-series', '2') => (cinemaCard('anime-sequel', 'Anime Sequel', type: 'series'), null),
        ('anime-hindi', '1') => (cinemaCard('anime-hindi', 'Anime Hindi'), null),
        _ => throw StateError('Exhausted category was requested again: $genre:$page'),
      };
      final html = cinemaListing([card]).replaceFirst('</body>',
        '${next == null ? '' : '<a rel="next" href="/catalog?genre=$genre&amp;page=$next">Next</a>'}</body>');
      return cinemaResponse(html, 200);
    }));
    final first = await repo.watchPage(kind: MayaCatalogKind.anime, query: 'anime').last;
    expect(first.items.map((item) => item.title), ['Anime Show', 'Anime Film', 'Anime Hindi']);
    expect(first.items.map((item) => item.kind).toSet(), {MayaCatalogKind.movies, MayaCatalogKind.series});
    expect(first.items.every((item) => item.isAnime), isTrue);
    expect(first.nextPage, 2);
    final second = await repo.page(kind: MayaCatalogKind.anime, query: 'anime', page: first.nextPage!);
    expect(second.items.map((item) => item.title), ['Anime Show 2', 'Anime Sequel']);
    expect(second.nextPage, isNull);
    expect(requests.skip(4), ['anime:3', 'anime-series:2']);
  });

  test('poster discovery requires a recent start and later primary pages can be retried', () async {
    MayaPlaybackSources.replaceTotals(const {});
    MayaPlaybackSources.replaceDeviceTotals(const {});
    addTearDown(() => MayaPlaybackSources.replaceTotals(const {}));
    final requests = <Uri>[];
    var primaryAvailable = false;
    final repo = MayaCatalogRepository(persist: false, includeAdditionalSources: true,
      requirePlaybackEvidence: true, client: MockClient((request) async {
        requests.add(request.url);
        if (request.url.host == 'cinemalux.courses') {
          return cinemaResponse('<article class="item"><img src="https://image.tmdb.org/additional.jpg">'
            '<a href="/movies/additional/">Additional Film</a></article>', 200);
        }
        final later = request.url.queryParameters['page'] == '2';
        if (later && !primaryAvailable) return cinemaResponse('Unavailable', 503);
        return cinemaResponse(cinemaListing([
          cinemaCard(later ? 'later' : 'main', later ? 'Later Film' : 'Main Film'),
        ], next: !later), 200);
      }));
    final initial = await repo.watchPage().last;
    expect(initial.items.single.title, 'Main Film');
    expect(requests.map((uri) => uri.host), ['m1.multimovies.living']);

    MayaPlaybackSources.replaceTotals({'cinemalux.courses': 3, '9xflix.review': 0});
    final withProof = await repo.watchPage().last;
    expect(withProof.items.map((item) => item.title), contains('Additional Film'));
    expect(requests.map((uri) => uri.host), isNot(contains('9xflix.review')));
    await expectLater(repo.page(page: 2), throwsA(isA<MayaCatalogException>()));
    primaryAvailable = true;
    expect((await repo.page(page: 2)).items.map((item) => item.title), contains('Later Film'));

    MayaPlaybackSources.replaceTotals(const {});
    final noLongerVerified = await repo.watchPage().last;
    expect(noLongerVerified.items.map((item) => item.title), ['Main Film']);
  });

  test('MultiMovies opens its player before a higher-ranked alternate is searched', () async {
    const host = 'm1.multimovies.living';
    final source = Uri.https(host, '/movie/sample');
    final opened = Completer<String>();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(MayaCinemaSession.bridge, (call) async {
      if (call.method == 'open') opened.complete((call.arguments as Map)['source'] as String);
      return null;
    });
    MayaPlaybackSources.replaceTotals({'cinemalux.courses': 100});
    addTearDown(() {
      messenger.setMockMethodCallHandler(MayaCinemaSession.bridge, null);
      MayaPlaybackSources.replaceTotals(const {});
    });
    final requests = <Uri>[];
    final repo = MayaCatalogRepository(persist: false, includeAdditionalSources: true,
      client: MockClient((request) async {
        requests.add(request.url);
        if (request.url.host != host) return cinemaResponse('Unavailable', 503);
        return cinemaResponse('<h1>Sample</h1><span class="cinejoy-meta-pill">2026</span>', 200);
      }));
    final session = MayaCinemaSession.prepare(source, repository: repo, exclusive: true);
    addTearDown(session.dispose);
    expect(await opened.future.timeout(const Duration(seconds: 1)), source.toString());
    expect(requests, [source]);
  });

  test('MultiMovies limits discovery to four concurrent servers and stops on exit', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final active = <int>{};
    final opened = <int>[];
    final closed = <int>[];
    final channels = <MethodChannel>[];
    final started = List.generate(6, (_) => Completer<void>());
    final stopped = Completer<void>();
    var maximumActive = 0;
    messenger.setMockMethodCallHandler(MayaCinemaSession.bridge, (call) async {
      if (call.method == 'open') {
        final id = opened.length + 1;
        opened.add(id);
        active.add(id);
        if (active.length > maximumActive) maximumActive = active.length;
        final channel = MethodChannel('mayajaal/cinema_source/$id');
        channels.add(channel);
        messenger.setMockMethodCallHandler(channel, (message) async {
          if (message.method == 'start') started[id - 1].complete();
          return null;
        });
        return id;
      }
      if (call.method == 'close') {
        final id = (call.arguments as Map)['id'] as int;
        closed.add(id);
        active.remove(id);
        if (closed.length == 6) stopped.complete();
      }
      return null;
    });
    addTearDown(() {
      for (final channel in channels) {
        messenger.setMockMethodCallHandler(channel, null);
      }
      messenger.setMockMethodCallHandler(MayaCinemaSession.bridge, null);
    });
    final chips = List.generate(6, (index) => '''
      <button class="server-chip" data-server-index="$index" data-url="https://server-$index.example/watch">
        <span class="server-name">Mirror $index</span>
      </button>
    ''').join();
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async =>
        cinemaResponse('<h1>Slow start fixture</h1><div id="playerServerGrid">$chips</div>', 200)));
    final session = MayaCinemaSession.prepare(
      Uri.https('m1.multimovies.living', '/movie/slow-start-fixture'),
      repository: repo, exclusive: true,
    );
    addTearDown(session.dispose);
    await started[0].future.timeout(const Duration(seconds: 3));
    await started[1].future.timeout(const Duration(seconds: 3));
    await started[2].future.timeout(const Duration(seconds: 3));
    await started[3].future.timeout(const Duration(seconds: 3));
    expect(active, {1, 2, 3, 4});
    await Future<void>.delayed(const Duration(milliseconds:2200));
    expect(opened, [1, 2, 3, 4]);
    await messenger.handlePlatformMessage(
      channels[0].name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('sourceFailed')),
      (_) {},
    );
    await started[4].future.timeout(const Duration(seconds: 4));
    expect(opened, [1, 2, 3, 4, 5]);
    expect(active, {2, 3, 4, 5});
    await messenger.handlePlatformMessage(
      channels[1].name,
      const StandardMethodCodec().encodeMethodCall(const MethodCall('sourceFailed')),
      (_) {},
    );
    await started[5].future.timeout(const Duration(seconds: 3));
    expect(opened, [1, 2, 3, 4, 5, 6]);
    expect(active, {3, 4, 5, 6});
    session.dispose();
    await stopped.future.timeout(const Duration(seconds: 3));
    expect(active, isEmpty);
    expect(closed, unorderedEquals([1, 2, 3, 4, 5, 6]));
    expect(maximumActive, 4);
  });

  test('a stalled decoder is released before the next server initializes', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const codec = StandardMethodCodec();
    const playerChannel = MethodChannel('better_player_channel');
    final channels = <MethodChannel>[MayaCinemaSession.bridge, playerChannel];
    final buffered = <String>[];
    final released = <int>[];
    var browserId = 0;
    var textureId = 0;
    final addresses = ['https://slow.example/clip.mp4', 'https://ready.example/clip.mp4'];

    messenger.setMockMethodCallHandler(MayaCinemaSession.bridge, (call) async {
      if (call.method == 'open') {
        final id = ++browserId;
        final channel = MethodChannel('mayajaal/cinema_source/$id');
        channels.add(channel);
        messenger.setMockMethodCallHandler(channel, (message) async {
          if (message.method == 'start') {
            Timer.run(() => unawaited(messenger.handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(MethodCall('media', {
                'url': addresses[id - 1], 'duration': 180, 'format': 'mp4',
                'context': 'fixture-$id', 'drm': false,
              })),
              (_) {},
            )));
          }
          return null;
        });
        return id;
      }
      if (call.method == 'probe') {
        final args = call.arguments as Map;
        return {
          'url': args['url'], 'format': 'mp4',
          'headers': {MayaCinemaSession.mediaHeader: args['context']},
        };
      }
      return null;
    });
    messenger.setMockMethodCallHandler(playerChannel, (call) async {
      if (call.method == 'create') {
        final id = ++textureId;
        final events = MethodChannel('better_player_channel/videoEvents$id');
        channels.add(events);
        messenger.setMockMethodCallHandler(events, (_) async => null);
        return {'textureId': id};
      }
      if (call.method == 'setDataSource') {
        final args = call.arguments as Map;
        final data = args['dataSource'] as Map;
        final address = data['uri'] as String;
        buffered.add(address);
        if (address == addresses.last) {
          Timer.run(() => unawaited(messenger.handlePlatformMessage(
            'better_player_channel/videoEvents${args['textureId']}',
            codec.encodeSuccessEnvelope({
              'event': 'initialized', 'key': data['key'],
              'duration': 180000, 'width': 1280, 'height': 720,
            }),
            (_) {},
          )));
        }
      }
      if (call.method == 'dispose') released.add((call.arguments as Map)['textureId'] as int);
      return null;
    });
    addTearDown(() {
      for (final channel in channels) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });

    final chips = List.generate(2, (index) => '''
      <button class="server-chip" data-server-index="$index" data-url="https://mirror-$index.example/player">
        <span class="server-name">Buffer fixture $index</span>
      </button>
    ''').join();
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async =>
      cinemaResponse('<h1>Buffer fixture</h1><div id="playerServerGrid">$chips</div>', 200)));
    final session = MayaCinemaSession.prepare(
      Uri.https('m1.multimovies.living', '/movie/buffering-fixture'),
      repository: repo, exclusive: true,
    );
    addTearDown(session.dispose);
    final media = await session.media.timeout(const Duration(seconds: 12));
    expect(buffered, addresses);
    expect(media.url.toString(), addresses.last);
    expect(released, contains(1));
    session.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  test('episode selection rejects another series and invalid advertised servers', () {
    final source = Uri.https('m1.multimovies.living', '/series/example/season/2/episode/1');
    final markup = cinemaSeries.replaceFirst('</body>', '''
      <div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="/series/unrelated/season/2/episode/1">Wrong title</a></div>
      <div id="playerServerGrid">
        <button class="server-chip" data-url="https://127.0.0.1/video.mp4" data-server-index="0"><span class="server-name">Invalid</span></button>
        <button class="server-chip" data-url="https://files.example.com/video.mp4" data-server-index="4"><span class="server-name">Direct file</span></button>
      </div></body>''');
    final detail = MayaCatalogParser.detail(markup, source);
    expect(detail.episodes.single.uri.path, '/series/example/season/2/episode/1');
    expect(detail.servers.map((server) => server.index), [3, 4]);
    expect(detail.servers.last.direct, isTrue);
  });

  testWidgets('provider chips change the native catalog and preserve search', (tester) async {
    final calls = <Uri>[];
    final repo = MayaCatalogRepository(persist: false, client: MockClient((request) async {
      calls.add(request.url);
      final label = request.url.queryParameters['provider'] ?? 'all';
      return cinemaResponse(cinemaListing([cinemaCard(label, '$label title')]), 200);
    }));
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(useMaterial3: true),
      home: MayaCatalogScreen(repository: repo, initialProvider: 'netflix', initialQuery: 'title')));
    await waitForCatalog(tester, find.text('netflix title'));
    expect(calls.last.queryParameters['provider'], 'netflix');
    final sony = find.byKey(const ValueKey('cinema_provider_sony-liv'));
    await tester.scrollUntilVisible(sony, 160, scrollable: find.descendant(
      of: find.byKey(const ValueKey('cinema_provider_filters')),
      matching: find.byType(Scrollable)));
    await tester.tap(sony);
    await waitForCatalog(tester, find.text('sony-liv title'));
    expect(calls.last.queryParameters['provider'], 'sony-liv');
    expect(calls.last.queryParameters['q'], 'title');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
