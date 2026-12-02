/// Local title retrieval tolerates spelling mistakes without changing playback
/// identity. Intent words expand only to metadata actually present in a record.
class MayaCatalogSearch {
  static String normalize(String value) =>
      value
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'), ' ')
          .trim();
  static const _phrases = {
    'darawani': 'horror',
    'daravni': 'horror',
    'bhoot': 'horror',
    'hasne': 'comedy',
    'majedar': 'comedy',
    'pyar': 'romance',
    'pyaar': 'romance',
    'romantic': 'romance',
  };
  static const _filler = {
    'movie',
    'movies',
    'web',
    'series',
    'film',
    'dikhao',
    'chahiye',
    'wali',
    'wala',
    'ki',
    'ka',
    'ke',
    'mujhe',
    'please',
  };

  /// Negative means unrelated; higher values rank closer title matches first.
  static int score(String query, String title, {String metadata = ''}) {
    final q = normalize(query), name = normalize(title);
    if (q.isEmpty) return 0;
    if (name == q) return 10000;
    if (name.contains(q)) return 8000;
    final tokens = q.split(RegExp(r'\s+'));
    final significant = tokens.where((w) => !_filler.contains(w)).toList();
    final wanted = significant.isEmpty ? tokens : significant;
    final names = name.split(RegExp(r'\s+'));
    final extra = normalize(metadata).split(RegExp(r'\s+'));
    var total = 0;
    for (final raw in wanted) {
      final word = _phrases[raw] ?? raw;
      var best = -1;
      for (final candidate in [...names, ...extra]) {
        final inTitle = names.contains(candidate);
        final value =
            candidate == word
                ? (inTitle ? 100 : 60)
                : candidate.startsWith(word) && word.length >= 3
                ? (inTitle ? 70 : 40)
                : _near(word, candidate)
                ? (inTitle ? 45 : 20)
                : -1;
        if (value > best) best = value;
      }
      if (best < 0) return -1;
      total += best;
    }
    return total;
  }

  static bool _near(String a, String b) {
    if (a.length < 4 || b.length < 4 || RegExp(r'\d').hasMatch(a + b))
      return false;
    final limit = a.length >= 8 ? 2 : 1;
    if ((a.length - b.length).abs() > limit) return false;
    // Optimal string alignment also accepts adjacent swapped letters.
    var previous = List<int>.generate(b.length + 1, (i) => i);
    List<int>? before;
    for (var i = 1; i <= a.length; i++) {
      final row = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        var value = previous[j] + 1;
        if (row[j - 1] + 1 < value) value = row[j - 1] + 1;
        final replace = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
        if (replace < value) value = replace;
        if (before != null &&
            j > 1 &&
            a[i - 1] == b[j - 2] &&
            a[i - 2] == b[j - 1] &&
            before[j - 2] + 1 < value)
          value = before[j - 2] + 1;
        row[j] = value;
      }
      before = previous;
      previous = row;
    }
    return previous.last <= limit;
  }
}
