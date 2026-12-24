import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final home = Uri.parse('https://ghostflix.st/');
  test('Read separate GhostFlix watch controls and files once without changing the title URL', () async {
    final movie = home.resolve('/movie/93');
    final watch = home.resolve('/watch/movie/93');
    final seen = <Uri>[];
    final repo = MayaCatalogRepository(persist:false,includeGhostCatalog:true,
      client:MockClient((request) async {
        seen.add(request.url);
        return http.Response(request.url == movie
          ? '<main><h1>Sample</h1><a href="/watch/movie/93">Play</a></main>'
          : '<main><h1>Sample</h1><button data-server="1">First</button>'
            '<button data-server="2">Second</button><div class="languages">Hindi</div>'
            '<video><source label="720p" data-size="812 MB" src="https://cdn.example/a.mp4"></video></main>',200);
      }));
    final detail = await repo.detail(movie);
    expect(detail.title.uri,movie);
    expect(detail.servers.where((s)=>!s.direct).map((s)=>s.uri),[watch,watch]);
    expect(detail.downloads.single.label,'720p · 812 MB');
    expect(detail.language,contains('Hindi'));
    await repo.detail(movie);
    expect(seen,[movie,watch]);
  });
  test('GhostFlix preserves poster order, public links and real pagination', () {
    final page = MayaCatalogProviders.parsePage('''
      <a href="/movie/1"><img alt="First" data-src="/one.jpg"></a>
      <a href="/movie/1">Duplicate</a>
      <a href="/tv/2"><h2>Series</h2></a>
      <a href="https://ghostflix.st.example/movie/3">Unrelated</a>
      <a rel="next" href="?page=2">More</a>''',home,kind:MayaCatalogKind.all,page:1);
    expect(page.items.map((t)=>t.title).toList(),['First','Series']);
    expect(page.items.first.poster,'https://ghostflix.st/one.jpg');
    expect(page.items.last.kind,MayaCatalogKind.series);
    expect(page.nextPage,2);
  });
  test('Published quality and size stay paired; manifest size is not a file size', () {
    final detail = MayaCatalogProviders.parseDetail('''
      <main><h1>Sample film</h1><div class="languages">Hindi + English</div>
      <video><source label="720p" data-size="812 MB" src="https://cdn.example/a.mp4">
      <source label="1080p" src="https://cdn.example/b.m3u8"></video></main>''',home.resolve('/movie/1'));
    expect(detail.title.languages,containsAll(['hi','en']));
    expect(detail.servers.length,2);
    expect(detail.quality,'720p · 1080p');
    expect(detail.downloads.single.label,'720p · 812 MB');
    expect(detail.runtime,isEmpty);
  });
  test('Series use only published episode addresses', () {
    final detail=MayaCatalogProviders.parseDetail('''
      <h1>Example series</h1><div class="episodes">
      <a href="/tv/1/season/2/episode/4">Episode 4</a>
      <a href="https://other.example/tv/1/season/2/episode/7">Wrong source</a>
      </div>''',home.resolve('/tv/1'));
    expect(detail.episodes.single.season,2);
    expect(detail.episodes.single.number,4);
  });
  test('Discovery needs no prior playback and follows the actual second page once', () async {
    final paths=<String>[];
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,requirePlaybackEvidence:true,includeGhostCatalog:true,
      client:MockClient((request) async {
        if (request.url.host!='ghostflix.st') return http.Response('No results',200);
        paths.add(request.url.toString());
        return http.Response(request.url.hasQuery ? '<a href="/movie/2">Two</a>' :
          '<a href="/movie/1">One</a><a rel="next" href="?page=second">Next</a>',200);
      }));
    expect(MayaCatalogRepository.shared.includeGhostCatalog,isFalse);
    expect(repo.discoveryHosts,contains('ghostflix.st'));
    await repo.watchPage(force:true).toList();
    await repo.watchPage(page:2,force:true).toList();
    expect(paths,['https://ghostflix.st/','https://ghostflix.st/?page=second']);
  });

  test('A successful JS shell waits for public media, keeping title and rating separate', () async {
    final previous = MayaCatalogRepository.renderDocument;
    addTearDown(()=> MayaCatalogRepository.renderDocument = previous);
    var renders = 0;
    MayaCatalogRepository.renderDocument = (uri) async {
      renders++;
      return '''<main><h1>Example film, rated 7.5</h1>
        <time datetime="2026-03-04"></time><div class="language">Hindi + English</div>
        <video poster="/poster.jpg"><source src="https://cdn.example/feature.mp4" label="720p" data-size="490 MB"></video></main>''';
    };
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>
        http.Response('<div id="root"></div><script type="module" src="/ui.js"></script>',200)));
    final detail=await repo.detail(home.resolve('/movie/76'));
    expect(renders,1);
    expect(detail.title.title,'Example film');
    expect(detail.title.year,'2026');
    expect(detail.title.languages,containsAll(['hi','en']));
    expect(detail.servers.single.name,'720p · 490 MB');
    expect(detail.title.poster,'https://ghostflix.st/poster.jpg');
  });
  test('A public play control can start without a static video URL',(){
    final d=MayaCatalogProviders.parseDetail('<main><h1>Example</h1><button>Watch Now</button></main>',home.resolve('/movie/1'));
    expect(d.browserPlayback,isTrue);
  });
  test('An access refusal in HTML is not rendered again',() async {
    final previous=MayaCatalogRepository.renderDocument;
    addTearDown(()=>MayaCatalogRepository.renderDocument=previous);
    var calls=0;
    MayaCatalogRepository.renderDocument=(u)async{calls++;return '';};
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_)async=>
        http.Response('<title>Access denied</title><div id="root"></div>',200)));
    await expectLater(repo.detail(home.resolve('/movie/1')),throwsA(isA<MayaCatalogException>()));
    expect(calls,0);
  });

  test('Watch link preserves share identity and metadata when the card is merged', () {
    final movie = home.resolve('/movie/940009');
    final d = MayaCatalogProviders.parseDetail(
        '<main><h1>Example</h1><a href="/watch/movie/940009">Play</a></main>', movie);
    expect(d.title.uri,movie);
    expect(d.browserPlayback,isTrue);
    expect(d.withCard(d.title).ghostWatchPage,home.resolve('/watch/movie/940009'));
  });
  test('Watch targets must match title, origin and exact episode', () {
    final url = home.resolve('/tv/42?season=1&episode=3');
    for (final bad in ['https://outside.example/watch/tv/42','/watch/tv/43',
        '/watch/tv/42?season=1&episode=2','/watch/tv/42','/watch/tv/42?season=1&episode=3&next=x']) {
      final d = MayaCatalogProviders.parseDetail('<h1>Example</h1><a href="$bad">Play</a>',url);
      expect(d.ghostWatchPage,isNull);
    }
    final d = MayaCatalogProviders.parseDetail(
        '<h1>Example</h1><button data-href="/watch/tv/42?season=1&amp;episode=3">Watch</button>',url);
    expect(d.ghostWatchPage,home.resolve('/watch/tv/42?season=1&episode=3'));
  });

  test('GhostFlix HTTP refusal is displayed without exposing private links', () async {
    var requests=0;
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_)async{
      requests++;
      return http.Response('denied',403);
    }));
    await expectLater(repo.detail(home.resolve('/movie/93')),throwsA(
      predicate<Object>((error)=>ghostLoadMessage(error)=='GhostFlix HTTP 403.')));
    expect(requests,1);
    expect(ghostLoadMessage(Exception('private link')),isNot(contains('private link')));
  });
}
