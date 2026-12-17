import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_catalog_player_script.dart';

void main() {
  test('Seven shows enabled controls even before the iframe appears', () {
    final uri = Uri.parse('https://7reels.cc/movie/1515392');
    final detail = MayaCatalogProviders.parseDetail(
      '<h1>Sample</h1><button>VidEasy<span>4K</span></button>'
      '<button>VidFast4K</button><button>VidFast</button>'
      '<button disabled>VidBolt</button><button>VidLink</button>'
      '<button>Download</button>', uri);
    expect(detail.browserPlayback, isTrue);
    expect(detail.servers.map((s) => s.index), [1,0,5]);
    expect(detail.servers.last.uri.path, '/movie/1515392/watch');
    expect(mayaCinemaPlayerScript(uri,5), contains('VidLink'));
    expect(MayaCatalogRepository.shared.discoveryHosts, contains('7reels.cc'));
  });
  test('Watch URL retains season and episode and is idempotent', () {
    final page = MayaCatalogProviders.playbackPage(Uri.parse('https://7reels.cc/tv/45?s=2&e=4'));
    expect(page.toString(), 'https://7reels.cc/tv/45/watch?s=2&e=4');
    expect(MayaCatalogProviders.playbackPage(page), page);
  });
}
