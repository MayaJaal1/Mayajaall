import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  const provider = MayaCatalogProvider('cinegram.tv','/home');
  test('Cinegram feeds follow date pagination and retain poster, year and rating',(){
    expect(MayaCatalogRepository.shared.discoveryHosts,contains('cinegram.tv'));
    for(final kind in [MayaCatalogKind.movies,MayaCatalogKind.series]){
      final path = kind==MayaCatalogKind.movies ? 'movies' : 'tv-shows';
      final row = kind==MayaCatalogKind.movies ? 'movie' : 'tv';
      expect(provider.pageUri(kind,'',2).path,'/$path/date/2');
      final page = MayaCatalogProviders.parsePage('''
        <a href="/$row/42-example" title="Example online free">
          <img alt="Example background" src="/cover.jpg">
          <p><i class="fa fa-star"></i>7.5</p><p>2024</p>
          <img alt="Example poster" data-src="/poster.jpg"></a>
        <a href="/$row/42-example" title="Example"><img src="/other.jpg"></a>
        <a href="/$path/date/2">Next »</a>''',provider.pageUri(kind,'',1),kind:kind);
      final title = page.items.single;
      expect(title.title,'Example');
      expect(title.year,'2024');
      expect(title.rating,'7.5');
      expect(title.poster,endsWith('/poster.jpg'));
      expect(page.nextPage,2);
    }
  });
  test('Cinegram keeps episode identity and excludes trailers and other years',(){
    final detail = MayaCatalogProviders.parseDetail('''
    <div class="ploting"><h1>Example</h1><p>Example plot</p></div>
    <span class="movspan">2023</span><span class="movspan">HD</span>
    <span class="movspan">45min</span><span class="movspan"><a href="/genres/drama">Drama</a></span>
    <a href="/search-language/English/1">English</a>
    <iframe id="trailerIframeUnique" src="https://example.org/trailer"></iframe>
    <div class="video-play-button"></div>
    <a class="episode" data-season="2" data-episode="3" data-tmdbid="345">Pilot</a>
    <a class="episode" data-season="2" data-episode="3">Pilot</a>''',
      Uri.parse('https://cinegram.tv/tv/55-example?season=2&episode=3'));
    expect(detail.episodes.single.uri.queryParameters,{'season':'2','episode':'3'});
    expect(detail.servers,isEmpty);
    expect(detail.title.languages,contains('en'));
    expect(detail.overview,'Example plot');
    expect([detail.title.year,detail.runtime,detail.genres,detail.quality],['2023','45min','Drama','HD']);
  });
}
