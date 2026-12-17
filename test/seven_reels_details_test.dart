import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  final page = Uri.parse('https://7reels.cc/movie/123');
  test('7reels uses title facts and only enabled player options', () {
    final data = MayaCatalogProviders.parseDetail('''
      <meta property="og:title" content="Sample | 7REELS">
      <meta property="og:description" content="A short synopsis.">
      <main>
        <p>Other release 1994</p>
        <time itemprop="datePublished" datetime="2025-06-09"></time>
        <time itemprop="duration" datetime="PT1H42M"></time>
        <span itemprop="genre">Adventure</span>
        <span itemprop="ratingValue">7.5</span>
        <button>VidFast</button><button disabled>VidLink</button>
      </main>
    ''', page);
    expect(data.title.title, 'Sample');
    expect(data.title.year, '2025');
    expect(data.title.rating, '7.5');
    expect(data.genres, 'Adventure');
    expect(data.overview, 'A short synopsis.');
    expect(data.runtime, '1h 42m');
    expect(data.servers.map((s) => s.name), ['VidFast']);
  });

  test('missing runtime, rating and languages stay unknown', () {
    final data = MayaCatalogProviders.parseDetail('<main><h1>Sample</h1></main>', page);
    expect(data.runtime, isEmpty);
    expect(data.title.rating, isEmpty);
    expect(data.language, isEmpty);
  });
}
