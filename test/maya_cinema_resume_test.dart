import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_episodes.dart';

void main() {
  const duration = Duration(minutes: 45);
  test('resume preserves an unfinished episode position', () {
    const position = Duration(minutes: 12, seconds: 34);
    expect(MayaCinemaEpisodes.resumePosition(position, duration), position);
  });
  test('finished and invalid positions restart at zero', () {
    for (final position in [
      const Duration(seconds: -1),
      const Duration(seconds: 2),
      const Duration(minutes: 44, seconds: 59),
      const Duration(minutes: 46),
    ]) {
      expect(MayaCinemaEpisodes.resumePosition(position, duration), Duration.zero);
    }
  });
  test('episode identity separates episodes and seasons', () {
    final first = Uri.parse('https://example.com/series/demo?season=1&episode=1');
    final second = Uri.parse('https://example.com/series/demo?season=1&episode=2');
    final nextSeason = Uri.parse('https://example.com/series/demo?season=2&episode=1');
    expect(MayaCinemaEpisodes.identity(first), isNot(MayaCinemaEpisodes.identity(second)));
    expect(MayaCinemaEpisodes.identity(first), isNot(MayaCinemaEpisodes.identity(nextSeason)));
  });
}
