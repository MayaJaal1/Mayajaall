import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'maya_catalog_test.dart' show cinemaListing,cinemaCard,cinemaResponse;

void main(){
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
}
