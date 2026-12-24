import 'package:mayajaal/maya_cinema_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  test('Only complete 206 files can be saved', () {
    final check = MayaCinemaProbe.completeRangeLength;
    expect(check('bytes 0-999/1000', 1000), 1000);
    expect(check('bytes 0-999/1000', -1), 1000);
    expect(check('bytes 0-999/1000', 900), isNull);
    for (final range in [null, 'bytes 1-999/1000', 'bytes 0-99/1000', 'bytes 0-999/*']) {
      expect(check(range, -1), isNull);
    }
  });
  final source = Uri.parse('https://cinemalux.courses/movies/sample/');
  test('Only CinemaLux title previews use Download', () {
    expect(MayaCatalogProviders.downloadPreview(source), isTrue);
    expect(MayaCatalogProviders.downloadPreview(source.replace(host:'cinemalux.motorcycles')), isTrue);
    for (final url in [
      'https://m1.multimovies.living/movie/sample',
      'https://nightflix.st/movie/123',
      'https://cinemalux.courses/genre/movies/',
      'https://cinemalux.courses.example/movies/sample/',
      'http://cinemalux.courses/movies/sample/',
    ]) {
      expect(MayaCatalogProviders.downloadPreview(Uri.parse(url)), isFalse, reason:url);
    }
  });

  test('Keep row quality and size together, exclude duplicate and HLS links', () {
    final detail = MayaCatalogProviders.parseDetail('''
      <h1>Example title</h1>
      <table class="links_table">
        <tr><td>720p</td><td>800 MB</td><td><a href="https://cdn.example/a.mp4">Download</a></td></tr>
        <tr><td>1080p</td><td>1.5 GB</td><td><a href="https://cdn.example/b.mkv">Download</a></td></tr>
      </table>
      <div class="wp-content">
        <a href="https://cdn.example/a.mp4">Download</a>
        <a href="https://cdn.example/c.m3u8">Download</a>
      </div>''',source);
    expect(detail.downloads.map((d)=>d.label).toList(), [
      'Download · 720p · 800 MB','Download · 1080p · 1.5 GB',
    ]);
    expect(detail.downloads.last.uri.path, '/b.mkv');
  });

  test('No invented quality or file size for a missing file', () {
    final detail = MayaCatalogProviders.parseDetail('<h1>Example</h1>', source);
    expect(detail.downloads,isEmpty);
    expect(MayaCatalogProviders.downloadSizes('Unknown'),isEmpty);
    expect(MayaCatalogProviders.downloadQualities('Movie 2011'),isEmpty);
  });
}
