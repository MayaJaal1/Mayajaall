import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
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


  final primary = Uri.https('catalog.example.org', '/movie/sample');
  final alternate = Uri.https('cinegram.tv', '/movie/123-sample');

  void cacheAlternates() {
    SharedPreferences.setMockInitialValues({
      'maya_catalog_index_v3': jsonEncode([
        MayaCatalogTitle(uri: primary, title: 'Sample', year: '2026').toJson(),
        MayaCatalogTitle(uri: alternate, title: 'Sample', year: '2026').toJson(),
      ]),
    });
  }

  MayaCatalogRepository indexedRepository({
    int originalStatus = 200,
    String alternateYear = '2026',
    String alternateAudio = 'Hindi',
  }) => MayaCatalogRepository(
    origin: Uri.https(primary.host),
    client: MockClient((request) async {
      if (request.url == primary) {
        return cinemaResponse('<h1>Sample</h1><span class="cinejoy-meta-pill">2026</span>', originalStatus);
      }
      if (request.url == alternate) {
        return cinemaResponse('<h1>Sample</h1><main>$alternateYear '
          '<span class="audio">$alternateAudio</span>'
          '<video src="https://media.example.org/sample.mp4"></video></main>', 200);
      }
      throw StateError('Unexpected metadata request: ${request.url}');
    }),
  );

  test('recent confirmed plays survive restart and prioritize the matching source', () async {
    cacheAlternates();
    final repo = indexedRepository();
    await repo.recordSourcePlayback(primary);
    await repo.recordSourcePlayback(alternate);
    await repo.recordSourcePlayback(alternate);

    final order = await indexedRepository().playbackDetails(primary, audioLanguage: 'hi').toList();
    expect(order.map((detail) => detail.title.uri), [alternate, primary]);
  });

  test('keeps the selected source first when the app has no play history', () async {
    cacheAlternates();
    final order = await indexedRepository().playbackDetails(primary).toList();
    expect(order.map((detail) => detail.title.uri), [primary, alternate]);
  });

  test('a preferred source with a mismatched year or audio does not replace playback', () async {
    cacheAlternates();
    await indexedRepository().recordSourcePlayback(alternate);

    final mismatched = await indexedRepository(alternateYear: '2016').playbackDetails(primary).toList();
    expect(mismatched.map((detail) => detail.title.uri), [primary]);
    final incompatibleAudio = await indexedRepository(alternateAudio: 'English')
        .playbackDetails(primary, audioLanguage: 'hi').toList();
    expect(incompatibleAudio.map((detail) => detail.title.uri), [primary]);
  });

  test('an indexed title can use its matching alternate if its page fails', () async {
    cacheAlternates();
    final replacement = await indexedRepository(originalStatus: 503).playbackDetails(primary).first;
    expect(replacement.title.uri, alternate);
  });
}
