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

  test('7Reels races up to four servers and keeps audio selection single', () {
    for (final path in ['/tv/1', '/movie/1']) {
      for (var n = 0; n <= 9; n++) {
        expect(count('7reels.cc', path, n), n > 4 ? 4 : n);
        expect(count('7reels.cc', path, n, selecting: true), n == 0 ? 0 : 1);
      }
    }
    expect(count('m1.multimovies.living', '/movie/sample', 8, selecting: true), 1);
    expect(count('cinegram.tv', '/movie/sample', 8), 1);
  });
}
