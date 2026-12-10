import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_playback_sources.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_test.dart' show cinemaListing,cinemaCard,cinemaResponse;

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final source=Uri.parse('https://nightflix.st/movie/123');
  MayaCatalogDetail original({String year='2026',String id='123'})=>MayaCatalogDetail(
    title:MayaCatalogTitle(uri:source,title:'Sample',year:year),externalId:id);
  MayaCatalogRepository repository({String year='2026',String id='123',String audio='Hindi &amp; English'})=>MayaCatalogRepository(
    persist:false,client:MockClient((r) async=>cinemaResponse(r.url.path=='/catalog'?
      cinemaListing([cinemaCard('sample','Sample',year:year)]):
      '<h1 class="cinejoy-detail-title">Sample</h1><span class="cinejoy-meta-pill">$year</span>'
      '<span class="cinejoy-badge-audio">$audio</span><div id="playerServerGrid">'
      '<button class="server-chip" data-url="https://rozgarlelo.modiplay.xyz/player?id=$id" data-server-index="0"><span class="server-name">Cineverse</span></button></div>',200)));
  test('an unavailable provider can use the same published movie with the requested audio',() async {
    final detail=await repository().matchingDetail(original(),source:source,audioLanguage:'hi');
    expect(detail?.title.uri.toString(),'https://m1.multimovies.courses/movie/sample');
    expect(detail?.externalId,'123');expect(detail?.servers,isNotEmpty);
  });
  test('matching names and years never override a conflicting public movie ID',() async {
    expect(await repository(id:'999').matchingDetail(original(),source:source),isNull);
  });
  test('remakes and ambiguous titles without a year or ID are not substitutions',() async {
    expect(await repository(year:'2010').matchingDetail(original(),source:source),isNull);
    expect(await repository().matchingDetail(original(year:'',id:''),source:source),isNull);
  });
  test('fallback cannot silently replace requested Hindi with advertised English-only audio',() async {
    expect(await repository(audio:'English').matchingDetail(original(),source:source,audioLanguage:'hi'),isNull);
  });
  test('an unnumbered episode slug is never guessed to be episode one',() async {
    final episode=Uri.parse('https://cinemalux.motorcycles/episodes/show-chapter/');
    expect(await repository().matchingDetail(original(),source:episode),isNull);
  });
  test('episode-only links retain the source selected season during fallback',() async {
    final selected=Uri.parse('https://cinegram.tv/tv/123-sample?episode=3');
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async=>cinemaResponse(
      r.url.path=='/catalog'?cinemaListing([cinemaCard('sample','Sample',year:'2026',type:'series')]):
      '<h1 class="cinejoy-detail-title">Sample</h1><span class="cinejoy-meta-pill">2026</span>'
      '<div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="/series/sample/season/1/episode/3">S1 E3</a></div>'
      '<div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="/series/sample/season/2/episode/3">S2 E3</a></div>'
      '<div id="playerServerGrid"><button class="server-chip" data-url="https://rozgarlelo.modiplay.xyz/player?id=123" data-server-index="0"><span class="server-name">Cineverse</span></button></div>',200)));
    final detail=await repo.matchingDetail(MayaCatalogDetail(title:MayaCatalogTitle(uri:selected,title:'Sample',year:'2026',kind:MayaCatalogKind.series),externalId:'123',selectedSeason:2),source:selected);
    expect(detail?.title.uri.path,'/series/sample/season/2/episode/3');
  });

  test('one unavailable matching record does not suppress the next valid record',() async {
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async {
      if(r.url.path=='/catalog')return cinemaResponse(cinemaListing([cinemaCard('dead','Sample'),cinemaCard('healthy','Sample')]),200);
      if(r.url.path=='/movie/dead')return cinemaResponse('File Not Found',404);
      return cinemaResponse('<h1 class="cinejoy-detail-title">Sample</h1><span class="cinejoy-meta-pill">2026</span>'
        '<div id="playerServerGrid"><button class="server-chip" data-url="https://rozgarlelo.modiplay.xyz/player?id=123" data-server-index="0"><span class="server-name">Cineverse</span></button></div>',200);
    }));
    expect((await repo.matchingDetail(original(),source:source))?.title.uri.path,'/movie/healthy');
  });
  test('an episode card from another series is never selected by its episode number',() async {
    final selected=Uri.parse('https://cinegram.tv/tv/123-sample?season=2&episode=3');
    var unrelatedRequested=false;
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async {
      if(r.url.path.contains('unrelated'))unrelatedRequested=true;
      return cinemaResponse(r.url.path=='/catalog'?cinemaListing([cinemaCard('sample','Sample',year:'2026',type:'series')]):
        '<h1 class="cinejoy-detail-title">Sample</h1><span class="cinejoy-meta-pill">2026</span>'
        '<div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="/series/unrelated/season/2/episode/3">S2 E3</a></div>'
        '<div id="playerServerGrid"><button class="server-chip" data-url="https://rozgarlelo.modiplay.xyz/player?id=123" data-server-index="0"><span class="server-name">Cineverse</span></button></div>',200);
    }));
    final result=await repo.matchingDetail(MayaCatalogDetail(title:MayaCatalogTitle(uri:selected,title:'Sample',year:'2026',kind:MayaCatalogKind.series),externalId:'123',selectedSeason:2),source:selected);
    expect(result,isNull);expect(unrelatedRequested,isFalse);
  });

  test('the new domain and old share links resolve to the same approved catalog', () async {
    final old = Uri.https('m1.multimovies.courses', '/movie/sample');
    final current = Uri.https('m1.multimovies.bar', '/movie/sample');
    final requests = <Uri>[];
    final repo = MayaCatalogRepository(persist: false, client: MockClient((request) async {
      requests.add(request.url);
      if (request.url == old) {
        return http.Response('', 301, headers: {'location': current.toString()});
      }
      return cinemaResponse('<h1 class="cinejoy-detail-title">Sample</h1>', 200);
    }));
    final detail = await repo.detail(old);
    expect(requests, [old, current]);
    expect(detail.title.uri, current);
    expect(MayaCatalogSource.isWatchUri(current), isTrue);
    expect(MayaCatalogSource.isWatchUri(current.replace(host: 'm1.multimovies.bar.example.invalid')), isFalse);
  });

  test('provider preference uses measured starts and preserves the order of ties', () {
    final hosts = ['m1.multimovies.bar', 'cinemalux.courses', '9xflix.review'];
    try {
      MayaPlaybackSources.replaceTotals({'9xflix.review': 11, 'cinemalux.courses': 4});
      expect(MayaPlaybackSources.preferred(hosts), ['9xflix.review', 'cinemalux.courses', 'm1.multimovies.bar']);
      expect(MayaPlaybackSources.primary(hosts.take(2)), 'cinemalux.courses');
      MayaPlaybackSources.replaceTotals({'9xflix.review': 5, 'cinemalux.courses': 5});
      expect(MayaPlaybackSources.primary(hosts), 'cinemalux.courses');
    } finally {
      MayaPlaybackSources.replaceTotals({});
    }
  });


  test('a verified cached match is checked before searching its catalog', () async {
    final cached = Uri.https('m1.multimovies.courses', '/movie/sample');
    SharedPreferences.setMockInitialValues({
      'maya_catalog_index_v3': jsonEncode([
        MayaCatalogTitle(uri: cached, title: 'Sample', year: '2026').toJson(),
      ]),
    });
    final requests = <Uri>[];
    final repo = MayaCatalogRepository(client: MockClient((request) async {
      requests.add(request.url);
      if (request.url != cached) return cinemaResponse('Unavailable', 503);
      return cinemaResponse(
        '<h1>Sample</h1><span class="cinejoy-meta-pill">2026</span>'
        '<span class="cinejoy-badge-audio">Hindi</span>'
        '<div id="playerServerGrid"><button class="server-chip" '
        'data-url="https://rozgarlelo.modiplay.xyz/player?id=123" data-server-index="0">'
        '<span class="server-name">Server</span></button></div>', 200,
      );
    }));
    final result = await repo.matchingDetails(original(), source: source,
        audioLanguage: 'hi', onlyHost: MayaCatalogSource.siteHost(cached.host)).first;
    expect(result.title.uri, cached);
    expect(requests, [cached]);
  });

  test('a malformed episode or season cannot fall back to another video', () async {
    for (final query in [
      {'season': '2', 'episode': 'bad'},
      {'season': 'bad', 'episode': '2'},
    ]) {
      final selected = source.replace(queryParameters: query);
      expect(await repository().matchingDetail(original(), source: selected), isNull);
    }
  });
}
