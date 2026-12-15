import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  final uri = Uri.parse('https://9xflix.review/m/example-film/');
  test('9xFlix movie fields and file labels stay paired', () {
    final detail = MayaCatalogProviders.parseDetail('''
      <h1>Example 2025 Hindi English</h1><div class="entry clearfix">
      <p><b>Title:</b> Example 2025<br>IMDB Ratings: 7.4/10<br>Genres: Drama<br>
      Languages: Hindi + English<br>Director: A<br>Movie Quality: 1080p 720p WEB-DL</p>
      <a href="/m/how-to-download-from-9xflix/">How To Download</a>
      <h3><a href="https://files.example/a">1080p [2GB]</a></h3>
      <h3><a href="https://files.example/b">720p [800MB]</a></h3>
      <a href="https://files.example/b">720p [800MB]</a>
      <p>Movie Plot: Story here.</p><h2>You May Also Like</h2>
      <a href="https://files.example/wrong">480p</a></div>''',uri);
    expect(detail.title.languages, ['hi','en']);
    expect(detail.publishedFacts['Director'],'A');
    expect(detail.title.rating,'7.4/10');
    expect(detail.overview,'Story here.');
    expect(detail.downloads.map((d)=>d.label).toList(),['1080p [2GB]','720p [800MB]']);
    expect(detail.browserPlayback,isFalse);
  });
  test('Only files for the requested episode are returned', () {
    const page = '''<h1>Example S02</h1><p>Series Name : Example S02<br>
      Language : Hindi + Korean<br>Quality : 720p WEB-DL</p>
      <a href="https://files.example/a">S02E01 720p [500MB]</a>
      <a href="https://files.example/b">S02E02 720p [600MB]</a>
      <a href="https://files.example/c">S02E02 480p [300MB]</a>''';
    final detail = MayaCatalogProviders.parseDetail(page,uri.replace(queryParameters:{'season':'2','episode':'2'}));
    expect(detail.title.languages,['hi','ko']);
    expect(detail.episodes.length,2);
    expect(detail.downloads.map((f)=>f.uri.path).toList(),['/b','/c']);
    expect(MayaCatalogProviders.parseDetail(page,uri.replace(queryParameters:{'season':'2','episode':'3'})).downloads,isEmpty);
  });
}
