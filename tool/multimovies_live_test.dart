// Explicit live metadata audit; external uptime does not affect the unit suite.
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  for (final provider in MayaCatalogSource.networks.keys) {
    test('live $provider catalog retains pagination and source posters', () async {
      final repo = MayaCatalogRepository(provider: provider, persist: false);
      final first = await repo.page();
      expect(first.items, isNotEmpty);
      expect(first.items.every((title) => title.poster.startsWith('https://')), isTrue);
      expect(first.nextPage, 2);
      final second = await repo.page(page: first.nextPage!);
      expect(second.items, isNotEmpty);
      expect(second.items.first.uri, isNot(first.items.first.uri));
      print('MULTIMOVIES_CATALOG ${jsonEncode({'provider': provider, 'first': first.items.length,
        'second': second.items.length, 'total': first.total})}');
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
  for (final slug in ['kauriburi-the-cursed-temple', 'dhai-chaal', 'watchmen-105479',
    'poison-176378', 'indian-game-show-172976']) {
    test('live $slug exposes its own episodes and advertised servers', () async {
      final source = Uri.https('m1.multimovies.living', '/series/$slug');
      final repo = MayaCatalogRepository(persist: false, includeAdditionalSources: false);
      final detail = await repo.detail(source);
      expect(detail.title.kind, MayaCatalogKind.series);
      expect(detail.episodes, isNotEmpty);
      expect(detail.servers, isNotEmpty);
      expect(detail.episodes.every((episode) => episode.uri.path.startsWith('/series/$slug/season/')), isTrue);
      final episode = await repo.detail(detail.episodes.last.uri);
      expect(episode.title.uri, detail.episodes.last.uri);
      expect(episode.servers, isNotEmpty);
      print('MULTIMOVIES_EPISODES ${jsonEncode({'title': slug, 'episodes': detail.episodes.length,
        'seasons': detail.seasons, 'servers': detail.servers.length,
        'selected': episode.title.uri.path})}');
    }, timeout: const Timeout(Duration(minutes: 2)));
  }
}
