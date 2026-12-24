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

  static String playbackKey(Uri uri) {
    final host = MayaCatalogSource.siteHost(uri.host);
    var path = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    if (path.length == 6 && path[2] == 'season' && path[4] == 'episode') {
      path = path.take(2).toList();
    } else if (host == '7reels.cc' && path.length == 3 && path.last == 'watch') {
      path = path.take(2).toList();
    } else if (host == 'nightflix.st' && path.length == 3 && path.first == 'watch') {
      path = path.skip(1).toList();
    }
    return Uri(scheme: 'https', host: host, pathSegments: path).toString();
  }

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
    bool verifiedOnly = false,
    int startIndex = 0,
    bool pinDoomsday = false,
    int Function(MayaCatalogTitle)? preference,
  }) {
    final hosts = catalogHosts.toSet();
    final candidates = page.items.where((title) =>
        hosts.contains(_host(title)) &&
        (!requirePoster || title.poster.isNotEmpty) &&
        (!verifiedOnly || MayaPlaybackSources.isPlayable(playbackKey(title.uri))));
    const multi = 'm1.multimovies.living';
    if (hosts.length == 2 && hosts.contains(multi) && hosts.contains('7reels.cc')) {
      // Feed order already uses first-seen time and source order for ties.
      bool latest(MayaCatalogTitle item) =>
          _host(item) == multi && item.kind == MayaCatalogKind.movies;
      final movies = distinct(candidates.where(latest));
      final others = candidates.where((item) => !latest(item));
      final posters = <String>{};
      return distinct([...movies.take(8), ...others, ...movies.skip(8)], primary:multi)
          .where((item) => !requirePoster || posters.add(item.poster))
          .take(limit).toList();
    }
    final represented = candidates.map(_host).toSet();
    final refreshed = page.refreshedHosts;
    final primary = MayaPlaybackSources.primary(
      hosts.where(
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
    if (pinDoomsday) {
      bool matches(MayaCatalogTitle item) =>
          item.kind == MayaCatalogKind.movies &&
          (item.year.isEmpty || item.year == '2026') &&
          RegExp(r'^avengers[\s:–-]+doomsday(?:\s*[\[(]?2026[\])]?)?$',
              caseSensitive: false).hasMatch(item.title.trim());
      // Check before deduplication so a different provider cannot hide a verified copy.
      for (final item in candidates.where(matches)) {
        if (item.poster.trim().isEmpty ||
            !MayaPlaybackSources.isPlayable(playbackKey(item.uri))) continue;
        visible = [item, ...visible.where((other) => !matches(other))];
        break;
      }
    }
    final posters = <String>{};
    return visible
        .where((title) => !requirePoster || posters.add(title.poster))
        .take(limit)
        .toList();
  }
}
