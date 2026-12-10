import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'maya_catalog_test.dart' show cinemaListing,cinemaCard,cinemaResponse;

void main(){
  final source=Uri.parse('https://cinemalux.motorcycles/series/the-law-cafe-2022/');
  final primary=MayaCatalogSource.base.resolve('/series/the-law-cafe-47249');
  const imported='<html><body><h1 class="entry-title">The Law Cafe 2022</h1><div class="entry-content"><p>language: Hindi</p><a href="https://example.org/folder/season-one">Season 01 720p Download</a></div></body></html>';
  String published({String year='2022',int episodes=16})=>'<h1 class="cinejoy-detail-title">The Law Cafe</h1><span class="cinejoy-meta-pill">$year</span><div id="playerServerGrid"><button class="server-chip" data-url="https://embed.vidrift.net/embed/tv/156248/1/1" data-server-index="3"><span class="server-name">Vidrift</span></button></div>'+List.generate(episodes,(i)=>'<div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="${primary.path}/season/1/episode/${i+1}">Published episode ${i+1}</a></div>').join();
  test('a season folder gains only real published episode records from the matching title',() async {
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async=>cinemaResponse(r.url.host=='cinemalux.courses'?imported:r.url.path=='/catalog'?cinemaListing([cinemaCard('the-law-cafe-47249','The Law Cafe',type:'series',year:'2022')]):published(),200)));
    final detail=await repo.libraryDetail(source);
    expect(detail.title.uri,primary);expect(detail.episodes.length,16);
    expect(detail.episodes.first.uri.path,'${primary.path}/season/1/episode/1');
    expect(detail.episodes.last.uri.path,'${primary.path}/season/1/episode/16');
  });
  test('a same-name title from a different year is never substituted',() async {
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async=>cinemaResponse(r.url.host=='cinemalux.courses'?imported:r.url.path=='/catalog'?cinemaListing([cinemaCard('the-law-cafe-47249','The Law Cafe',type:'series')]):published(year:'2010'),200)));
    final detail=await repo.libraryDetail(source);
    expect(detail.title.uri,source.replace(host:'cinemalux.courses'));expect(detail.episodes,isEmpty);
  });
  test('7reels accepts only published numeric movie and TV routes',(){
    expect(MayaCatalogSource.isWatchUri(Uri.parse('https://7reels.cc/movie/1368337/watch')),isTrue);
    expect(MayaCatalogSource.isWatchUri(Uri.parse('https://7reels.cc/tv/91239/watch?s=1&e=2')),isTrue);
    for(final address in ['https://7reels.cc/movie/no-id/watch','https://7reels.cc.evil.test/movie/1368337/watch','https://7reels.cc/person/1','https://7reels.cc/movie/1368337/unknown'])expect(MayaCatalogSource.isWatchUri(Uri.parse(address)),isFalse);
  });
  test('the supplied Hindi S20 folder uses only its published S20 episode links',() async {
    final source=Uri.parse('https://cinemalux.motorcycles/series/bigg-boss-s20-episode-65-added-full-download-now-01/');
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async=>cinemaResponse(
      r.url.host=='cinemalux.courses'?'<h1 class="entry-title">Bigg Boss [ Season 20 Episode 86 Added ]</h1><div class="entry-content">language- Hindi</div>':
      '<h1 class="entry-title">Bigg Boss 2026 S20 Hindi 720p WEB-DL [Ep 86 Added]</h1><div class="entry-content"><a href="https://example.org/e85">S20E85 720p</a><a href="https://example.org/e86">S20E86 720p</a></div>',200)));
    final detail=await repo.libraryDetail(source);
    expect(detail.title.uri.host,'9xflix.review');
    expect(detail.selectedSeason,20);expect(detail.episodes.map((e)=>e.number).toSet(),{85,86});
    expect(detail.title.languages,contains('hi'));
  });

}
