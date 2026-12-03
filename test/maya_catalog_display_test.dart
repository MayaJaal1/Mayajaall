import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'maya_catalog_test.dart' show cinemaListing,cinemaCard,cinemaResponse;

void main(){
  MayaCatalogTitle title(String host,String name,{String year='2026',String poster='poster',MayaCatalogKind kind=MayaCatalogKind.movies})=>MayaCatalogTitle(uri:Uri.https(host,'/movie/sample'),title:name,year:year,poster:poster,kind:kind);
  test('home shelves merge identical provider titles without merging remakes or seasons',(){
    final rows=MayaCatalogDisplay.distinct([
      title('one.example','The Odyssey'),title('two.example','The Odyssey 2026 Hindi 1080p'),
      title('three.example','The Odyssey',year:'1997'),
      title('one.example','Bigg Boss Season 19',kind:MayaCatalogKind.series),title('two.example','Bigg Boss Season 20',kind:MayaCatalogKind.series),
    ]);
    expect(rows.length,4);expect(rows.first.uri.host,'one.example');
  });
  test('a duplicate with a real poster repairs a missing homepage thumbnail',(){
    final rows=MayaCatalogDisplay.distinct([title('one.example','Film',poster:''),title('two.example','Film',poster:'https://image.tmdb.org/real.jpg')]);
    expect(rows.single.poster,'https://image.tmdb.org/real.jpg');
  });
  test('a newly discovered title moves ahead of remembered arrivals on the next refresh',() async {
    var newer=false;var clock=DateTime.utc(2026,12,1);
    final repo=MayaCatalogRepository(persist:false,clock:()=>clock,client:MockClient((_) async=>cinemaResponse(cinemaListing([
      cinemaCard('old','Older Film'),if(newer)cinemaCard('new','New Film'),
    ]),200)));
    expect((await repo.watchPage().last).items.first.title,'Older Film');
    newer=true;clock=clock.add(const Duration(minutes:1));
    expect((await repo.watchPage(force:true).last).items.first.title,'New Film');
  });
  test('older titles discovered on later pages do not replace fresh arrivals',() async {
    var clock=DateTime.utc(2026,12,2);
    final repo=MayaCatalogRepository(persist:false,clock:()=>clock,client:MockClient((request) async=>cinemaResponse(cinemaListing([
      request.url.queryParameters['page']=='2'?cinemaCard('older-page','Older catalog page'):cinemaCard('fresh','Fresh arrival'),
    ]),200)));
    await repo.watchPage().last;
    clock=clock.add(const Duration(minutes:1));await repo.page(page:2);
    clock=clock.add(const Duration(minutes:1));
    expect((await repo.watchPage(force:true).last).items.first.title,'Fresh arrival');
  });

}
