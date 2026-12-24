import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_cinema_links.dart';

void main() {
  test('9xFlix follows multiple public mirrors without changing other sources', () async {
    final page = Uri.parse('https://files.example.org/share');
    final client = MockClient((request) async {
      if (request.url == page) {
        return http.Response('<a href="/a">Mirror 1</a><a href="/b">Watch online</a>', 200);
      }
      return http.Response.bytes([0,0,0,16,102,116,121,112,0,0,0,0,0,0,0,0], 200);
    });
    addTearDown(client.close);
    Future<List<String>> paths(String host) => MayaCinemaLinkResolver.playableFiles(
        [page], source: Uri.https(host, '/m/test'), client: client)
        .map((media) => media.url.path).toList();
    expect(await paths('9xflix.review'), ['/a','/b']);
    expect(await paths('m1.multimovies.living'), isEmpty);
  });
}
