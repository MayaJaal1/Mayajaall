import 'package:http/testing.dart';
import 'maya_catalog_test.dart' show cinemaResponse,cinemaListing,cinemaCard;
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_catalog_player_script.dart';

void main() {
  test('7Reels does not look for missing episodes on other catalogs', () async {
    final source = Uri.parse('https://7reels.cc/tv/22');
    final detail = MayaCatalogProviders.parseDetail('<h1>Series</h1><button>VidReal</button>',source);
    final repo = MayaCatalogRepository(persist:false,includeAdditionalSources:true,
        client:MockClient((request) async => throw StateError('Unexpected catalog request')));
    expect(await repo.matchingDetails(detail,source:source,requireEpisodes:true).toList(),isEmpty);
  });
  test("7Reels Anime filter keeps labeled titles only",(){
    final p=MayaCatalogProviders.parsePage('<a href="/movie/1" data-anime="1"><img alt="A"></a><a href="/tv/2"><img alt="B"></a>',Uri.parse("https://7reels.cc/search?q=anime"),kind:MayaCatalogKind.anime);
    expect(p.items.single.isAnime,true);
    expect(p.items.single.uri.path,"/movie/1");
  });
  test('movie and series pagination preserve their own paths',(){
    final provider=MayaCatalogProviders.forUri(Uri.parse('https://7reels.cc/'))!;
    expect(provider.pageUri(MayaCatalogKind.movies,'',9).toString(),'https://7reels.cc/movies?page=9');
    expect(provider.pageUri(MayaCatalogKind.series,'',9).toString(),'https://7reels.cc/series?page=9');
  });
  test('home combines rendered movie and TV sections despite a failed landing page',() async {
    final previous=MayaCatalogRepository.renderDocument;
    addTearDown(()=>MayaCatalogRepository.renderDocument=previous);
    final seen=<String>[];
    MayaCatalogRepository.renderDocument=(uri) async {
      seen.add(uri.path);
      if(uri.path=='/movies')return '<a href="/movie/21"><img alt="Example film" src="/m.jpg"></a>';
      if(uri.path=='/series')return '<a href="/tv/22"><img alt="Example show" src="/s.jpg"></a>';
      throw const MayaCatalogException('Unavailable');
    };
    final repo=MayaCatalogRepository(persist:false,twoSiteFeed:true,includeAdditionalSources:true,
      includeSevenReels:true,requirePlaybackEvidence:true,client:MockClient((request) async {
        expect(request.url.host,'m1.multimovies.living');
        return cinemaResponse(cinemaListing([cinemaCard('new','Primary')]),200);
      }));
    final page=await repo.watchPage(force:true).last;
    expect(seen,unorderedEquals(['/','/movies','/series']));
    expect(page.items.map((item)=>item.title),containsAll(['Example film','Example show','Primary']));
  });
  test('a loaded title can open its normal watch page before controls mount',(){
    final uri=Uri.parse('https://7reels.cc/movie/14');
    final item=MayaCatalogProviders.parseDetail('<main><h1>Example</h1></main>',uri);
    expect(item.browserPlayback,isTrue);
    expect(item.servers,isEmpty);
    expect(MayaCatalogProviders.parseDetail('<h1>Unavailable</h1>',uri).browserPlayback,isFalse);
  });
  test('Seven shows enabled controls even before the iframe appears', () {
    final uri = Uri.parse('https://7reels.cc/movie/1515392');
    final detail = MayaCatalogProviders.parseDetail(
      '<h1>Sample</h1><button>VidEasy<span>4K</span></button>'
      '<button>VidFast4K</button><button>VidFast</button>'
      '<button disabled>VidBolt</button><button>VidLink</button>'
      '<button>VidReal</button><button><img alt="Server status: Down — unreachable">VidNest</button>'
      '<button>Vidzee</button><button>Download</button>', uri);
    expect(detail.browserPlayback, isTrue);
    expect(detail.servers.map((s) => s.index), [1,0,5,6,8]);
    expect(detail.servers.last.uri.path, '/movie/1515392/watch');
    expect(mayaCinemaPlayerScript(uri,5), contains('VidLink'));
    expect(MayaCatalogRepository.shared.discoveryHosts, contains('7reels.cc'));
  });
  test('7Reels accessible controls retain episode identity on trailing slash URLs',(){
    final uri=Uri.parse('https://7reels.cc/tv/22/?s=2&e=3');
    final item=MayaCatalogProviders.parseDetail('<h1>Series</h1><button aria-label="VidLink"></button>',uri);
    expect(item.servers.single.name,'VidLink');
    expect(item.servers.single.uri.toString(),'https://7reels.cc/tv/22/watch?s=2&e=3');
  });
  test('Watch URL retains season and episode and is idempotent', () {
    final page = MayaCatalogProviders.playbackPage(Uri.parse('https://7reels.cc/tv/45?s=2&e=4'));
    expect(page.toString(), 'https://7reels.cc/tv/45/watch?s=2&e=4');
    expect(MayaCatalogProviders.playbackPage(page), page);
  });
}
