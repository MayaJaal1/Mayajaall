part of 'maya_catalog_data.dart';

/// Homepage identity: one published title per kind/year/season. Search results
/// retain provider records, including duplicates requested by the user.
class MayaCatalogDisplay {
  static String identity(MayaCatalogTitle title) {
    var name = title.title.toLowerCase().trim();
    final season =
        RegExp(
          r'\b(?:season\s*|s)(\d{1,3})\b',
          caseSensitive: false,
        ).firstMatch(name)?.group(1) ??
        '';
    if (title.year.isNotEmpty) {
      final index = name.indexOf(title.year);
      if (index > 0) name = name.substring(0, index);
    }
    name = name.replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'), ' ').trim();
    return '${title.kind.name}|$name|${title.year}|$season';
  }

  static String _host(MayaCatalogTitle title) =>
      MayaCatalogSource.siteHost(title.uri.host);

  static List<MayaCatalogTitle> distinct(
    Iterable<MayaCatalogTitle> titles, {
    String? primary,
  }) {
    final result = <String, MayaCatalogTitle>{};
    for (final title in titles) {
      final key = identity(title);
      final existing = result[key];
      if (existing == null ||
          (existing.poster.isEmpty && title.poster.isNotEmpty) ||
          (_host(title) == primary &&
              _host(existing) != primary &&
              (title.poster.isNotEmpty || existing.poster.isEmpty))) {
        result[key] = title;
      }
    }
    return result.values.toList();
  }

  static List<MayaCatalogTitle> home(
    MayaCatalogPage page, {
    required Iterable<String> catalogHosts,
    required int limit,
    bool requirePoster = false,
    int startIndex = 0,
    int Function(MayaCatalogTitle)? preference,
  }) {
    final candidates =
        requirePoster
            ? page.items.where((title) => title.poster.isNotEmpty)
            : page.items;
    final represented = candidates.map(_host).toSet();
    final refreshed = page.refreshedHosts;
    final primary = MayaPlaybackSources.primary(
      catalogHosts.where(
        (host) =>
            represented.contains(host) &&
            (refreshed == null ||
                refreshed.isEmpty ||
                refreshed.contains(host)),
      ),
    );
    final distinctTitles = distinct(candidates, primary: primary);
    var ordered = distinctTitles;
    if (preference != null && ordered.length > 8) {
      final tail =
          ordered.skip(8).indexed.toList()..sort((a, b) {
            final score = preference(b.$2).compareTo(preference(a.$2));
            return score != 0 ? score : a.$1.compareTo(b.$1);
          });
      ordered = [...ordered.take(8), ...tail.map((entry) => entry.$2)];
    }

    Iterable<MayaCatalogTitle> visible;
    if (primary != null) {
      final preferred = ordered.where((title) => _host(title) == primary);
      final other = ordered.where((title) => _host(title) != primary);
      final preferredSlots = (limit * 2 + 2) ~/ 3;
      visible = preferred
          .take(preferredSlots)
          .followedBy(other)
          .followedBy(preferred.skip(preferredSlots));
    } else if (startIndex > 0 && startIndex < ordered.length) {
      visible = ordered.skip(startIndex).followedBy(ordered.take(startIndex));
    } else {
      visible = ordered;
    }
    final posters = <String>{};
    return visible
        .where((title) => !requirePoster || posters.add(title.poster))
        .take(limit)
        .toList();
  }
}
