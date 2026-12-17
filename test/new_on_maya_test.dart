import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_playback_sources.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('New on MayaJaal promotes only a verified movie with artwork', () async {
    SharedPreferences.setMockInitialValues({});
    MayaPlaybackSources.setVerificationOwner('shelf-test');
    addTearDown(() => MayaPlaybackSources.setVerificationOwner(null));
    MayaCatalogTitle card(String id, String name, [String poster = 'art']) =>
        MayaCatalogTitle(uri: Uri.https('example.org', '/movie/$id'),
            title: name, poster: poster, year: '2026');
    final first = card('1', 'Another movie');
    final target = card('2', 'Avengers: Doomsday (2026)');
    final key = MayaCatalogDisplay.playbackKey(target.uri);
    List<MayaCatalogTitle> shelf(MayaCatalogTitle movie) =>
        MayaCatalogDisplay.home(MayaCatalogPage(page: 1, items: [
          first, card('3', 'Avengers Doomsday'), movie,
        ]), catalogHosts: ['example.org'], limit: 2, pinDoomsday: true);
    expect(shelf(target).first, first);
    MayaPlaybackSources.markPlayable(key);
    expect(shelf(target), [target, first]);
    expect(shelf(card('2', target.title, '')).first, first);
    expect(shelf(card('2', 'Avengers: Doomsday Trailer')).first, first);
    MayaPlaybackSources.markUnavailable(key);
    expect(shelf(target).first, first);
  });
}
