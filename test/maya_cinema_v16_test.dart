import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_episodes.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_test.dart' show cinemaListing,cinemaCard,cinemaResponse;

String season(int number,List<int> episodes) => '<h1 class="cinejoy-detail-title">Example Series</h1>'
  '<select class="cinejoy-season-select"><option value="1" ${number==1?'selected':''}>1</option>'
  '<option value="2" ${number==2?'selected':''}>2</option></select>'+
  episodes.map((e)=>'<div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="/series/example/season/$number/episode/$e">Episode $e</a></div>').join();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  test('a responsive source is visible before a slower source has replied',() async {
    final slow=Completer<http.Response>();
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,client:MockClient((r) async {
      if(r.url.host==MayaCatalogSource.base.host)return cinemaResponse(cinemaListing([cinemaCard('first','First Movie')]),200);
      return slow.future;
    }));
    final updates=repo.watchPage().asBroadcastStream();
    final result=await updates.first.timeout(const Duration(seconds:1));
    expect(result.items.single.title,'First Movie');
    expect(slow.isCompleted,isFalse);
    slow.complete(cinemaResponse('Unavailable',403));
    await updates.last;
  });
  test('the same title from different websites remains in the full catalog',() async {
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,client:MockClient((r) async {
      if(r.url.host==MayaCatalogSource.base.host)return cinemaResponse(cinemaListing([cinemaCard('example','Shared Title')]),200);
      if(r.url.host=='cinemalux.motorcycles')return cinemaResponse('<article class="item"><img src="https://image.tmdb.org/a.jpg">'
        '<div class="data"><h3><a href="/movies/shared/">Shared Title</a></h3></div></article>',200);
      return cinemaResponse('Unavailable',403);
    }));
    final result=await repo.watchPage().last;
    expect(result.items.where((t)=>t.title=='Shared Title').length,2);
    expect(result.items.map((t)=>t.uri.host).toSet(),{MayaCatalogSource.base.host,'cinemalux.motorcycles'});
  });
  test('a saved matching title appears before any new search request finishes',() async {
    SharedPreferences.setMockInitialValues({'maya_catalog_index_v3':jsonEncode([
      {'url':'https://m1.multimovies.courses/movie/cached','title':'Cached Film','poster':'https://image.tmdb.org/a.jpg','languages':['hi']},
    ])});
    var requested=false;
    final repo=MayaCatalogRepository(client:MockClient((r) async {requested=true;return cinemaResponse('Unavailable',403);}));
    final page=await repo.watchPage(query:'cached',language:'hi').first;
    expect(page.items.single.title,'Cached Film');
    expect(page.stale,isTrue);
    expect(requested,isFalse);
  });
  test('next follows episode numbers even when the page lists newest episodes first',() async {
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>cinemaResponse(season(1,[3,2,1]),200)));
    final current=Uri.parse('https://m1.multimovies.courses/series/example/season/1/episode/1');
    final next=await MayaCinemaEpisodes(repository:repo).next(current);
    expect(next?.number,2);
    expect(next?.uri.path,'/series/example/season/1/episode/2');
  });
  test('the last published episode advances to the first episode of the next published season',() async {
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async=>cinemaResponse(
      r.url.queryParameters['season']=='2'?season(2,[2,1]):season(1,[1]),200)));
    final next=await MayaCinemaEpisodes(repository:repo).next(Uri.parse('https://m1.multimovies.courses/series/example/season/1/episode/1'));
    expect(next?.season,2);expect(next?.number,1);
  });
  test('Cinegram uses real episode controls and retains the explicitly selected episode',() {
    final source=Uri.parse('https://cinegram.tv/tv/9481-example?season=2&episode=4');
    final detail=MayaCatalogProviders.parseDetail('<h1>Example</h1>'
      '<a class="episode" data-season="1" data-episode="1"><span class="tv_episode_name"><center>S1E1 - One</center></span></a>'
      '<a class="episode" data-season="2" data-episode="4"><span class="tv_episode_name"><center>S2E4 - Four</center></span></a>',source);
    expect(detail.seasons,[1,2]);expect(detail.selectedSeason,2);
    expect(detail.episodes.single.number,4);
    expect(MayaCinemaEpisodes.start(source,detail),source);
    expect(detail.episodes.single.title,'Four');
  });
  test('CinemaLux series use their published series route and retain category pagination',(){
    final provider=MayaCatalogProviders.all.firstWhere((p)=>p.host=='cinemalux.motorcycles');
    final listing=provider.pageUri(MayaCatalogKind.series,'',2);
    expect(listing.path,'/genre/series/page/2/');
    final page=MayaCatalogProviders.parsePage('<article class="item tvshows"><img src="https://image.tmdb.org/cafe.jpg">'
      '<div class="data"><h3><a href="/series/the-law-cafe-2022/">The Law Cafe 2022</a></h3></div></article>',listing,kind:MayaCatalogKind.series);
    expect(page.items.single.uri.path,'/series/the-law-cafe-2022/');
    expect(page.items.single.kind,MayaCatalogKind.series);
  });
  test('language enrichment retains the search words and saves the verified language',() async {
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async=>cinemaResponse(
      r.url.path=='/catalog'?cinemaListing([cinemaCard('right','Right Film'),cinemaCard('other','Other Film')]):
      '<h1 class="cinejoy-detail-title">Film</h1><span class="cinejoy-badge-audio">Hindi</span>',200)));
    final result=await repo.watchPage(query:'Right',language:'hi').last;
    expect(result.items.map((t)=>t.title),['Right Film']);
    expect(result.items.single.languages,['hi']);
  });
  test('season changes retain the actual three-part Nightflix watch route',(){
    expect(MayaCatalogSource.seasonUri(Uri.parse('https://nightflix.st/watch/tv/1399?season=1&episode=10'),2).toString(),
      'https://nightflix.st/watch/tv/1399?season=2');
  });
  test('episodes with the same number in different seasons retain distinct media choices',(){
    final page=MayaCatalogProviders.parseDetail('<h1 class="entry-title">Series</h1><div class="entry clearfix">'
      '<a href="https://files.example.com/s1e1.mkv">S01E01 720p</a>'
      '<a href="https://files.example.com/s2e1.mkv">S02E01 720p</a></div>',
      Uri.parse('https://9xflix.review/m/example/?season=2&episode=1'));
    expect(MayaCinemaEpisodes.ordered(page.episodes).length,2);
    expect(page.selectedSeason,2);expect(page.downloads.single.uri.path,'/s2e1.mkv');
  });
}
