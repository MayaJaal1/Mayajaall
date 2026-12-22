import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('UK pagination includes the overlapping first list and reaches the last page', () async {
    final requests=<String>[];
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,
      requirePlaybackEvidence:true,includeGhostCatalog:true,client:MockClient((request) async {
        if(request.url.host!='ghostflix.uk') return http.Response('<form action="/catalog"></form>',200);
        final type=request.url.pathSegments[2];
        final n=request.url.queryParameters['page'];
        requests.add('$type/$n');
        return http.Response('{"total_pages":500,"results":[{"id":$n,"title":"Test $n","media_type":"$type","playable":true}]}',200);
      }));
    final second=await repo.page(page:2,force:true);
    expect(second.items.where((x)=>x.uri.host=='ghostflix.uk').length,4);
    expect(second.nextPage,3);
    final last=await repo.page(page:500,force:true);
    expect(last.nextPage,isNull);
    expect(requests,unorderedEquals(['movie/1','tv/1','movie/2','tv/2','movie/500','tv/500']));
  });
  test('UK feed reads JSON and deduplicates identical watch URLs', () async {
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,
      requirePlaybackEvidence:true,includeGhostCatalog:true,client:MockClient((request) async {
        if(request.url.host!='ghostflix.uk') return http.Response('No results',200);
        expect(request.url.path,'/api/home');
        expect(request.headers['Accept'],'application/json');
        return http.Response('''{"rows":[{"items":[
          {"id":940009,"media_type":"movie","title":"Ray Gunn","playable":true},
          {"id":940009,"media_type":"movie","title":"Ray Gunn","playable":true},
          {"id":1,"media_type":"tv","title":"Unavailable","playable":false}
        ]}]}''',200);
      }));
    final pages=await repo.watchPage(force:true).toList();
    final cards=pages.last.items.where((item)=>item.uri.host=='ghostflix.uk');
    expect(cards.single.uri.path,'/watch/movie/940009');
  });

  test('GhostFlix branding cannot establish playback', () {
    final uri=Uri.parse('https://ghostflix.uk/watch/movie/940009');
    const shell='<main><h1>Ray Gunn</h1><video class="wm-vid" src="/brand/logo.mp4"></video></main>';
    final detail=MayaCatalogProviders.parseDetail(shell,uri);
    expect(detail.servers,isEmpty);
    expect(detail.browserPlayback,isFalse);
    const app = '<meta property="og:url" content="https://ghostflix.uk/watch/movie/940009">'
        '<meta property="og:title" content="Ray Gunn (2026) · GhostFlix">'
        '<main id="main"></main><script src="/app.js?v=1"></script>';
    expect(MayaCatalogProviders.parseDetail(app,uri).browserPlayback,isTrue);
    expect(MayaCatalogProviders.parseDetail(app,uri.replace(path:'/watch/movie/2')).browserPlayback,isFalse);
    expect(MayaCatalogProviders.parseDetail('$shell<a href="/watch/movie/940009">Play</a>',uri).browserPlayback,isTrue);
  });
  test('GhostFlix UK keeps watch links on the listing origin', () {
    final page = MayaCatalogProviders.parsePage("""
      <a href="/watch/movie/940009"><img alt="Ray Gunn" src="/poster.jpg"></a>
      <a href="https://ghostflix.st/movie/1">Other domain</a>
    """, Uri.parse('https://ghostflix.uk/'), kind: MayaCatalogKind.movies, page: 1);
    expect(page.items.single.uri.toString(), 'https://ghostflix.uk/watch/movie/940009');
  });
  final home = Uri.parse('https://ghostflix.st/');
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
    expect(MayaCatalogRepository.shared.includeGhostCatalog,isTrue);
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
}
