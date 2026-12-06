import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_search.dart';

void main() {
  test('typos, transpositions, punctuation and natural request words', () {
    for (final query in [
      'drishym',
      'drsihyam',
      'Drishyam!',
      'mujhe drishyam movie dikhao',
    ]) {
      expect(
        MayaCatalogSearch.score(query, 'Drishyam'),
        greaterThan(0),
        reason: query,
      );
    }
    expect(
      MayaCatalogSearch.score('money heist', 'Money Heist'),
      greaterThan(MayaCatalogSearch.score('money heist', 'Money Heist Korea')),
    );
  });
  test('intent expands only against known metadata', () {
    expect(
      MayaCatalogSearch.score('bhoot wali movie', 'Horror Story'),
      greaterThan(0),
    );
    expect(
      MayaCatalogSearch.score('pyar wali movie', 'Romance'),
      greaterThan(0),
    );
    expect(MayaCatalogSearch.score('bhoot wali movie', 'Drishyam'), -1);
  });
  test('short words, numbers and unrelated titles stay distinct', () {
    expect(MayaCatalogSearch.score('it', 'Up'), -1);
    expect(MayaCatalogSearch.score('2026', 'Sample', metadata: '2025'), -1);
    expect(MayaCatalogSearch.score('batman', 'Superman'), -1);
    expect(
      MayaCatalogSearch.score(
        'hindi drishym',
        'Drishyam',
        metadata: 'Hindi 2015',
      ),
      greaterThan(0),
    );
  });
}
