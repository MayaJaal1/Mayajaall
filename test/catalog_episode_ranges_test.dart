import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_episodes.dart';

void main() {
  final root = MayaCatalogSource.base.resolve('/series/example');
  var failLast = false;
  MayaCatalogRepository fixture() => MayaCatalogRepository(persist:false,client:MockClient((req) async {
    final path=req.url.pathSegments;
    final season=path.length==6 ? path[3] : req.url.queryParameters['season']??'1';
    final start=int.parse(req.url.queryParameters['ep_range']??'1');
    if (start==25 && failLast) return http.Response('offline',503);
    final end=start==1?24:26;
    return http.Response('''
      <h1>Example</h1>
      <select class="cinejoy-season-select episode-range-select" id="episodeRangeSelect">
        <option value="1" ${start==1?'selected':''}>1-24</option>
        <option value="25" ${start==25?'selected':''}>25-26</option>
      </select>
      <select class="cinejoy-season-select" aria-label="Season">
        <option value="1" ${season=='1'?'selected':''}>1</option>
        <option value="2" ${season=='2'?'selected':''}>2</option>
      </select>
      ${List.generate(end-start+1,(i)=>'<div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="/series/example/season/$season/episode/${end-i}">Title</a></div>').join()}
      <div class="cinejoy-ep-card"><a class="cinejoy-ep-name" href="/series/wrong/season/1/episode/27">Other</a></div>
      ''',200);
  }));
  test('two seasons, both ranges, no bogus season 25',() async {
    final repo=fixture();
    for(final s in [1,2]) {
      final page=await repo.libraryDetail(MayaCatalogSource.seasonUri(root,s));
      expect(page.seasons,[1,2]);
      expect(page.episodes.map((e)=>e.number),List.generate(26,(i)=>i+1));
      expect(page.episodes.every((e)=>e.season==s),isTrue);
      expect(page.incompleteRanges,isFalse);
    }
  });
  test('next crosses ranges before seasons',() async {
    final nav=MayaCinemaEpisodes(repository:fixture());
    Uri ep(int s,int e)=>Uri.parse('$root/season/$s/episode/$e');
    expect((await nav.next(ep(1,24)))?.uri,ep(1,25));
    expect((await nav.next(ep(1,26)))?.uri,ep(2,1));
    expect(await nav.next(ep(2,26)),isNull);
  });
  test('failed range keeps first page, retry restores missing rows',() async {
    final repo=fixture();
    failLast=true;
    final page=await repo.libraryDetail(root);
    expect(page.incompleteRanges,isTrue);
    expect(page.episodes.length,24);
    failLast=false;
    expect((await repo.libraryDetail(root,force:true)).episodes.length,26);
  });
}
