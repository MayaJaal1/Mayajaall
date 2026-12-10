import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/main.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_test.dart' show cinemaCard, cinemaListing, cinemaResponse, cinemaSeries;
import 'maya_catalog_widget_test.dart' show waitForCatalog;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('all six supplied provider links open a library and never masquerade as a video', () {
    for (final provider in MayaCatalogSource.networks.keys) {
      final uri = Uri.https('m1.multimovies.bar', '/provider/$provider');
      expect(MayaCatalogSource.isCatalogUri(uri), isTrue, reason: '$uri');
      expect(MayaCatalogSource.providerForUri(uri), provider);
      expect(MayaCatalogSource.isWatchUri(uri), isFalse);
      expect(mayaTelegramCanOpenLink(uri), isTrue);
      expect(MayaCatalogSource.isCatalogUri(uri.replace(host: 'm1.multimovies.bar.evil.test')), isFalse);
      expect(MayaCatalogSource.isCatalogUri(uri.replace(userInfo: 'user:password')), isFalse);
    }
    expect(MayaCatalogSource.isCatalogUri(Uri.parse('https://m1.multimovies.bar/provider/unknown')), isFalse);
    expect(MayaCatalogSource.isCatalogUri(Uri.parse('https://m1.multimovies.bar/catalog?provider=unknown')), isFalse);
  });

  test('all five supplied titles and numbered episodes remain in the main player flow', () {
    for (final slug in ['kauriburi-the-cursed-temple', 'dhai-chaal', 'watchmen-105479',
      'poison-176378', 'indian-game-show-172976']) {
      final uri = Uri.https('m1.multimovies.bar', '/series/$slug');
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
    expect(calls.every((uri) => uri.host == 'm1.multimovies.bar' && uri.path == '/catalog'), isTrue);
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

  test('episode selection rejects another series and invalid advertised servers', () {
    final source = Uri.https('m1.multimovies.bar', '/series/example/season/2/episode/1');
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
