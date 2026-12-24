import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  final page = Uri.parse('https://ghostflix.st/movie/123');
  MayaCatalogDetail parse(String body) => MayaCatalogProviders.parseDetail(
      '<main><h1>Example</h1>$body</main>', page);

  test('GhostFlix keeps lazy streams and deduplicates mirrors', () {
    final detail = parse('<video src="" data-src="/film.m3u8?key=one">'
        '<source src="/film.m3u8?key=one"></video>'
        '<a data-quality="720p" href="/film.mp4">720p</a>');
    expect(detail.servers.map((s) => s.uri), [
      page.resolve('/film.m3u8?key=one'), page.resolve('/film.mp4')
    ]);
    expect(detail.downloads.single.uri, page.resolve('/film.mp4'));
  });

  test('GhostFlix accepts secure video metadata and ignores invalid links', () {
    final detail = parse('<meta property="og:video:secure_url" content="/play.m3u8">'
        '<div class="download-links"><a href="/trailer.mp4">Trailer</a>'
        '<a href="/redirect">Redirect</a><a href="javascript:void(0)">Play</a></div>');
    expect(detail.servers.single.uri, page.resolve('/play.m3u8'));
  });

  test('GhostFlix keeps original button indices and ignores disabled servers', () {
    final d = parse('<button data-server="a" disabled>Offline</button>'
        '<button data-server="b">Mirror B</button><button data-server="c">Mirror C</button>');
    expect(d.browserPlayback, isTrue);
    expect(d.servers.map((s) => s.index), [1, 2]);
    expect(d.servers.every((s) => !s.direct && s.uri == page), isTrue);
  });

  test('Repeated sources retain file size, quality and published languages', () {
    final d = parse('<video src="/feature.mp4"></video>'
        '<a data-quality="720p" href="/feature.mp4">Download 812 MB</a>'
        '<span class="language">Hindi</span><span class="language">English</span>');
    expect(d.downloads.single.label, '720p · 812 MB');
    expect(d.title.languages, containsAll(['hi','en']));
  });
}
