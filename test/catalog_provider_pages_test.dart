import 'package:flutter_test/flutter_test.dart';
import '../lib/maya_catalog_data.dart';

void main() {
  for (final provider in ['', 'netflix', 'disney-hotstar', 'jio-ott',
      'zee-5', 'sony-liv', 'amazon-prime', 'mx-player', 'k-drama']) {
    test('catalog and title search pagination for "$provider"', () {
      for (final query in ['', 'Sample title']) {
        Uri page(int n) => MayaCatalogSource.catalogUri(
          query: query, provider: provider, page: n);
        final next = page(2).toString().replaceAll('&', '&amp;');
        final html = '<nav aria-label="Catalog pages"><a href="$next">2</a></nav>';
        expect(MayaCatalogParser.page(html, page(1)).nextPage, 2);
        expect(MayaCatalogParser.page(html, page(2)).nextPage, isNull);
        expect(page(2).queryParameters['q'] ?? '', query);
        expect(page(2).queryParameters['provider'] ?? '', provider);
      }
    });
  }
  test('ignore unrelated pages', () {
    final uri = MayaCatalogSource.catalogUri(provider: 'mx-player');
    for (final link in ['https://example.org/catalog?page=2',
        '/catalog?page=2&amp;provider=netflix', '/catalog?page=5']) {
      final html = '<nav aria-label="Catalog pages"><a href="$link">2</a></nav>';
      expect(MayaCatalogParser.page(html, uri).nextPage, isNull);
    }
  });
}
