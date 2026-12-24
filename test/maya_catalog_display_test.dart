import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_playback_sources.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_test.dart' show cinemaListing,cinemaCard,cinemaResponse;

void main(){
  MayaCatalogTitle title(String host,String name,{String year='2026',String poster='poster',MayaCatalogKind kind=MayaCatalogKind.movies})=>MayaCatalogTitle(uri:Uri.https(host,'/movie/sample'),title:name,year:year,poster:poster,kind:kind);
  test('app feed keeps only two sites and new MultiMovies films lead both home views',(){
    const multi='m1.multimovies.living';
    final hosts=MayaCatalogRepository.shared.discoveryHosts;
    expect(hosts,unorderedEquals([multi,'7reels.cc']));
    final page=MayaCatalogPage(page:1,items:[
      title('ghostflix.st','Cached',poster:'a'),
      title('7reels.cc','Other',poster:'b'),
      title(multi,'Show',kind:MayaCatalogKind.series,poster:'c'),
      title(multi,'Newest',poster:'d'),title(multi,'Older',poster:'e'),
    ]);
    for(final posters in [false,true]){
      final items=MayaCatalogDisplay.home(page,catalogHosts:hosts,limit:10,
          requirePoster:posters,startIndex:2,pinDoomsday:true);
      expect(items.map((t)=>t.title),['Newest','Older','Other','Show']);
    }
  });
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

  group('home distribution by verified playback starts', () {
    const primary = 'nightflix.st';
    const other = 'm1.multimovies.living';
    const hosts = [other, primary];
    final rows = [
      for (var n = 0; n < 12; n++)
        title(other, 'Other Film $n', poster: 'other-$n'),
      for (var n = 0; n < 12; n++)
        title(primary, 'Preferred Film $n', poster: 'primary-$n'),
      title(other, 'Preferred Film 0', poster: 'alternative-poster'),
    ];
    tearDown(() {
      MayaPlaybackSources.replaceTotals(const {});
      MayaPlaybackSources.replaceDeviceTotals(const {});
    });

    test(
      'a leading provider still needs a playable title for its home card',
      () {
        SharedPreferences.setMockInitialValues({});
        MayaPlaybackSources.setVerificationOwner('home-test');
        addTearDown(() => MayaPlaybackSources.setVerificationOwner(null));
        MayaPlaybackSources.replaceTotals({primary: 90, other: 12});
        final movie = title(other, 'Playable Film');
        final unverified = title(primary, 'New Film');
        MayaPlaybackSources.markPlayable(MayaCatalogDisplay.playbackKey(movie.uri));
        final page = MayaCatalogPage(items: [unverified, movie], page: 1);
        expect(
          MayaCatalogDisplay.home(page, catalogHosts: hosts, limit: 10, verifiedOnly: true),
          [movie],
        );
        MayaPlaybackSources.markUnavailable(MayaCatalogDisplay.playbackKey(movie.uri));
        expect(
          MayaCatalogDisplay.home(page, catalogHosts: hosts, limit: 10, verifiedOnly: true),
          isEmpty,
        );
      },
    );

    test(
      'the leader gets seven of ten posters and eleven of sixteen cards',
      () {
        MayaPlaybackSources.replaceTotals({primary: 90, other: 12});
        final page = MayaCatalogPage(items: rows, page: 1);
        final orbit = MayaCatalogDisplay.home(
          page,
          catalogHosts: hosts,
          limit: 10,
          requirePoster: true,
        );
        final shelf = MayaCatalogDisplay.home(
          page,
          catalogHosts: hosts,
          limit: 16,
          startIndex: 8,
        );
        expect(orbit.where((t) => t.uri.host == primary).length, 7);
        expect(shelf.where((t) => t.uri.host == primary).length, 11);
        expect(shelf.first.uri.host, primary);
        expect(
          shelf.where((t) => t.title == 'Preferred Film 0').single.uri.host,
          primary,
        );
      },
    );

    test(
      'a refreshed catalog takes over when the leader has only cached titles',
      () {
        MayaPlaybackSources.replaceTotals({primary: 90, other: 12});
        final page = MayaCatalogPage(
          items: rows,
          page: 1,
          refreshedHosts: const {other},
        );
        final result = MayaCatalogDisplay.home(
          page,
          catalogHosts: hosts,
          limit: 10,
        );
        expect(result.first.uri.host, other);
        expect(result.where((t) => t.uri.host == other).length, 7);
      },
    );

    test(
      'device starts work without a network ranking and yield to official starts',
      () {
        MayaPlaybackSources.replaceDeviceTotals({primary: 6, other: 1});
        expect(MayaPlaybackSources.primary(hosts), primary);
        MayaPlaybackSources.replaceTotals({primary: 0, other: 0});
        expect(MayaPlaybackSources.primary(hosts), primary);
        MayaPlaybackSources.replaceTotals({primary: 30, other: 100});
        expect(MayaPlaybackSources.primary(hosts), other);
      },
    );
  });
}
