import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_session.dart';

void main() {
  int count(String host, String path, int n, {bool selecting = false}) {
    final uri = Uri.https(host, path);
    return MayaCinemaSession.initialProbeCount(uri, uri, n, selectingAudio: selecting);
  }

  test('MultiMovies starts only the available first four probes', () {
    for (final path in ['/movie/sample', '/series/sample']) {
      for (var n = 0; n <= 9; n++) {
        expect(count('m1.multimovies.living', path, n), n > 4 ? 4 : n);
      }
    }
  });

  test('Keep paired 7Reels and single audio selection', () {
    expect(count('7reels.cc', '/tv/1', 8), 2);
    expect(count('7reels.cc', '/movie/1', 8), 2);
    expect(count('m1.multimovies.living', '/movie/sample', 8, selecting: true), 1);
    expect(count('cinegram.tv', '/movie/sample', 8), 1);
  });
}
