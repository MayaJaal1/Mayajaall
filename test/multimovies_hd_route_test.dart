import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart' show mayaIsMultiMoviesHdPage, mayaTelegramCanOpenLink;

void main() {
  const movie = 'https://multimovieshd.com/movie/1003596/avengers-doomsday';
  test('Movie pages are eligible for the in-app website player', () {
    for (final link in [movie, '$movie/?lang=hi', '$movie#play']) {
      expect(mayaIsMultiMoviesHdPage(Uri.parse(link)), isTrue);
      expect(mayaTelegramCanOpenLink(Uri.parse(link)), isTrue);
    }
  });
  test('Reject other origins and non-movie paths', () {
    for (final link in [
      movie.replaceFirst('https:', 'http:'),
      movie.replaceFirst('.com', '.com.evil.example'),
      movie.replaceFirst('.com', '.com:8443'),
      movie.replaceFirst('https://', 'https://user@'),
      movie.replaceFirst('1003596', 'unknown'),
      '$movie/extra',
      '$movie.mp4',
      'https://multimovieshd.com/',
    ]) {
      expect(mayaIsMultiMoviesHdPage(Uri.parse(link)), isFalse, reason: link);
    }
  });
}
