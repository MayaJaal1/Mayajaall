import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  final uri = Uri.parse('https://ghostflix.st/movie/example');
  final card = MayaCatalogTitle(uri:uri, title:'Example', year:'2025',
      poster:'https://images.example.org/card.jpg', languages:const ['hi']);
  test('partial refresh keeps the exact card without mixing years or URLs', () {
    final partial = MayaCatalogTitle(uri:uri,title:'Example');
    expect(partial.fillMissing(card).poster,card.poster);
    expect(partial.fillMissing(card).languages,['hi']);
    expect(MayaCatalogTitle(uri:uri,title:'Example',year:'2009').fillMissing(card).poster,isEmpty);
    expect(MayaCatalogTitle(uri:uri.resolve('/movie/b'),title:'Example').fillMissing(card).poster,isEmpty);
  });
  test('background poster shares pending detail request and display uses cache', () async {
    final response = Completer<http.Response>();
    var count = 0;
    final repository = MayaCatalogRepository(persist:false,client:MockClient((request) {
      count++;
      return response.future;
    }));
    final info = repository.libraryDetail(uri);
    final poster = repository.backgroundPoster(uri);
    response.complete(http.Response('<main><h1>Example</h1><div class="poster"><img data-src="/cover.jpg"></div></main>',200));
    await info;
    expect(await poster,uri.resolve('/cover.jpg').toString());
    expect(repository.displayCard(uri)?.title,'Example');
    expect(count,1);
  });
  test('public title carries date, actual media, languages and poster through enrichment', () {
    final info = MayaCatalogProviders.parseDetail('''
      <script type="application/ld+json">{"@type":"Movie","name":"Example","datePublished":"2025-07-01","image":"https://images.example.org/p.jpg"}</script>
      <main data-tmdbid="123"><h1>Example</h1>
      <video data-src="https://media.example.org/full.mp4"><track kind="audio" label="Hindi"><track kind="audio" label="English"></video></main>''',uri).withCard(card);
    expect(info.title.year,'2025');
    expect(info.externalId,'123');
    expect(info.title.poster,endsWith('/p.jpg'));
    expect(info.servers.single.direct,isTrue);
    expect(info.downloads.single.uri.path,'/full.mp4');
    expect(info.title.languages,containsAll(['hi','en']));
  });
  test('shared poster remains usable without rating suffix or fixed image width', () async {
    final repo = MayaCatalogRepository(persist:false);
    const poster = 'https://image.tmdb.org/t/p/w342/bEXZjPJn5jhxBbAAqkmm12gVVhj.jpg';
    repo.attachPublicPreview(uri,Future.value({'title':'Another Disaster Holiday, rated 7.0','thumbnail':poster}));
    final card = await repo.publicCard(uri);
    expect(card?.title,'Another Disaster Holiday');
    expect(repo.displayCard(uri)?.poster,poster);
    expect(MayaCatalogLibrary.artworkKey(poster),isNotEmpty);
    expect(MayaCatalogLibrary.artworkKey(poster),MayaCatalogLibrary.artworkKey(poster.replaceFirst('w342','w780')));
    expect(MayaCatalogLibrary.artworkKey(poster.replaceFirst('image.tmdb.org','other.example.org')),isEmpty);
  });
  test('undated movie matches only the same title and poster on another catalog', () async {
    const name = 'Another Disaster Holiday';
    const poster = 'https://image.tmdb.org/t/p/w342/bEXZjPJn5jhxBbAAqkmm12gVVhj.jpg';
    var artwork = poster.replaceFirst('w342','w780');
    final repo = MayaCatalogRepository(persist:false,includeAdditionalSources:true,
        client:MockClient((request) async => http.Response(
          request.url.path == '/index.php'
          ? '<a href="/movie/123-example" title="$name"><img src="$artwork"></a>'
          : '<h1>$name</h1><div class="poster"><img src="$artwork"></div><video src="https://media.example.org/test.mp4"></video>',200)));
    repo.attachPublicPreview(uri,Future.value({'title':name,'thumbnail':poster}));
    final original = MayaCatalogDetail(title:MayaCatalogTitle(uri:uri,title:name),browserPlayback:false);
    final matches = await repo.matchingDetails(original,source:uri,onlyHost:'cinegram.tv').toList();
    expect(matches.single.title.title,name);
    artwork = poster.replaceFirst('bEXZ','zXXX');
    final different = MayaCatalogDetail(title:MayaCatalogTitle(uri:uri,title:name,poster:artwork),browserPlayback:false);
    expect(await repo.matchingDetails(different,source:uri,onlyHost:'cinegram.tv').toList(),isEmpty);
  });
  test('access refusal is not a playable document', () {
    expect(()=>MayaCatalogProviders.parseDetail('<h1>Access denied</h1><video src="/file.mp4"></video>',uri),
      throwsA(isA<MayaCatalogException>()));
  });
}
