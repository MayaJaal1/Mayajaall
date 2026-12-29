part of 'maya_catalog_data.dart';

extension MayaCatalogLibrary on MayaCatalogRepository {
  static String name(String text)=>text.toLowerCase().replaceAll(RegExp(r'\b(?:19|20)\d{2}(?:\s*[–-]\s*)?\b'),'')
    .replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'),' ').trim();
  // Match only a real TMDB artwork file, independent of the thumbnail width.
  static String artworkKey(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host != 'image.tmdb.org' ||
        uri.userInfo.isNotEmpty || uri.port != 443) return '';
    return RegExp(r'^/t/p/(?:w\d+|original)/([a-zA-Z0-9]{20,40}\.(?:jpg|png|webp))$')
        .firstMatch(uri.path)?.group(1) ?? '';
  }
  /// Resolve the same published title to a player catalog when an imported
  /// series only links season archives, or a source's embed is unavailable.
  Future<MayaCatalogDetail> libraryDetail(Uri source,{bool force=false, void Function(MayaCatalogDetail)? onMetadata}) async {
    var original=await detail(source,force:force);
    if (source.host == '7reels.cc' && original.title.uri.host != source.host) {
      throw const MayaCatalogException('Unexpected 7Reels source.');
    }
    onMetadata?.call(original);
    if (source.host == '7reels.cc') return original;
    final primary=MayaCatalogSource.sameOrigin(source,origin);
    final needsEpisodes=original.title.kind==MayaCatalogKind.series && original.episodes.isEmpty;
    // This supplied CinemaLux title is the Hindi S20 season folder. Its
    // supplied 9xflix counterpart publishes individual episode records.
    if(MayaCatalogSource.siteHost(source.host)=='cinemalux.courses' && needsEpisodes &&
        RegExp(r'^Bigg Boss\s*\[\s*Season\s+20\b',caseSensitive:false).hasMatch(original.title.title) &&
        (source.queryParameters['season']==null||source.queryParameters['season']=='20')){
      try{
        final published=Uri.parse('https://9xflix.review/m/bigg-boss-2026-s20/').replace(queryParameters:{
          'season':'20',if(source.queryParameters['episode']!=null)'episode':source.queryParameters['episode']!});
        final episodes=await detail(published,force:force);
        if(RegExp(r'^Bigg Boss\s+2026\s+S20\s+Hindi\b',caseSensitive:false).hasMatch(episodes.title.title) &&
            episodes.episodes.isNotEmpty && episodes.episodes.every((e)=>e.season==20))return episodes;
      }catch(_){}
    }
    if (source.host == _ghostHost && original.title.year.isEmpty &&
        original.externalId.isEmpty) {
      final saved = await rememberedDetail(source);
      if (saved != null && saved.title.kind == original.title.kind &&
          name(_ghostName(saved.title.title)) == name(original.title.title)) {
        original = original.withCard(saved.title);
      }
    }
    if(primary || !needsEpisodes)return original;
    return await matchingDetail(original,source:source,requireEpisodes:needsEpisodes)??original;
  }

  List<String> get playbackHosts => [
    MayaCatalogSource.siteHost(origin.host),
    if (additionalSources)
      ...MayaCatalogProviders.all.map((provider) => MayaCatalogSource.siteHost(provider.host)),
  ];

  Future<MayaCatalogDetail?> rememberedDetail(Uri source) async {
    if ((source.queryParameters.containsKey('e') || source.queryParameters.containsKey('episode')) &&
        !source.queryParameters.containsKey('s') && !source.queryParameters.containsKey('season')) return null;
    await _hydrateLocalFeed();
    final segments = source.pathSegments;
    final root = segments.length == 6 && segments[2] == 'season' && segments[4] == 'episode'
        ? source.resolve('/' + segments.take(2).join('/'))
        : Uri.parse(source.toString().split('?').first);
    final title = _localTitles[source.toString()] ?? _localTitles[root.toString()];
    if (title == null || title.year.isEmpty) return null;
    return MayaCatalogDetail(title: title);
  }

  Future<MayaCatalogDetail?> matchingDetail(
    MayaCatalogDetail original, {
    required Uri source,
    bool requireEpisodes = false,
    String audioLanguage = '',
  }) async {
    await for (final detail in matchingDetails(
      original,
      source: source,
      requireEpisodes: requireEpisodes,
      audioLanguage: audioLanguage,
    )) {
      return detail;
    }
    return null;
  }

  /// Search the connected catalogs for the same kind, year or public ID.
  /// A matching URL must also identify the requested season and episode.
  Stream<MayaCatalogDetail> matchingDetails(
    MayaCatalogDetail original, {
    required Uri source,
    bool requireEpisodes = false,
    String audioLanguage = '',
    Set<String> excludeHosts = const {},
    String? onlyHost,
  }) async* {
    final title = original.title;
    if (source.host == '7reels.cc' || title.uri.host == '7reels.cc') return;
    var art = '';
    if (title.uri.host == _ghostHost && title.kind == MayaCatalogKind.movies &&
        title.year.isEmpty && original.externalId.isEmpty) {
      art = artworkKey(title.poster);
      if (art.isEmpty) {
        final shared = displayCard(source)?.poster.isNotEmpty == true ? displayCard(source) : await publicCard(source).timeout(const Duration(seconds:2),onTimeout:()=>null);
        if (shared != null && name(shared.title) == name(title.title)) art = artworkKey(shared.poster);
      }
    }
    if (title.year.isEmpty && original.externalId.isEmpty && art.isEmpty) return;
    final titleKey = name(title.title);
    if (titleKey.isEmpty) return;
    final path = source.pathSegments;
    final episodePath = path.length == 6 && path[2] == 'season' && path[4] == 'episode';
    final episode = int.tryParse(episodePath ? path[5]
        : source.queryParameters['episode'] ?? source.queryParameters['e'] ?? '');
    final season = int.tryParse(episodePath ? path[3]
        : source.queryParameters['season'] ?? source.queryParameters['s'] ?? '') ??
        (episode != null ? original.selectedSeason : null);
    if (source.path.startsWith('/episodes/') && (season == null || episode == null)) return;
    final query = title.title.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'), '').trim();
    final hosts = MayaPlaybackSources.preferred({
      ...discoveryHosts,
      if (title.uri.host=='cinegram.tv' && original.externalId.isNotEmpty && additionalSources && onlyHost=='nightflix.st') 'nightflix.st',
    }).where((host) =>
        host != MayaCatalogSource.siteHost(title.uri.host) && !excludeHosts.contains(host) &&
        (onlyHost == null || host == onlyHost));
    for (final host in hosts) {
      final cinegramNative = title.uri.host == 'cinegram.tv' &&
          host == 'm1.multimovies.living';
      final candidates = <Uri, MayaCatalogTitle>{};
      if (const {'cinegram.tv',_ghostHost}.contains(title.uri.host) && const {'7reels.cc','nightflix.st'}.contains(host) &&
          RegExp(r'^[1-9]\d{0,10}$').hasMatch(original.externalId)) {
        final target=Uri.https(host,'/${title.kind==MayaCatalogKind.series?"tv":"movie"}/${original.externalId}');
        candidates[target]=MayaCatalogTitle(uri:target,title:title.title,kind:title.kind,year:title.year);
      }
      bool sameTitle(MayaCatalogTitle candidate) =>
          candidate.kind == title.kind && name(candidate.title) == titleKey;
      for (final candidate in _localTitles.values.where((t) => MayaCatalogSource.siteHost(t.uri.host) == host && sameTitle(t)).take(3)) {
        candidates[candidate.uri] = candidate;
      }
      if (candidates.length < 3 && !(const {'7reels.cc','nightflix.st'}.contains(host) && candidates.isNotEmpty && (title.uri.host=="cinegram.tv" ||
          (title.uri.host==_ghostHost && original.externalId.isNotEmpty)))) {
        try {
          final address = MayaCatalogSource.catalogUri(kind: title.kind, query: query, origin: origin);
          final provider = MayaCatalogProviders.forUri(Uri.https(host));
          final lookup = host == MayaCatalogSource.siteHost(origin.host)
              ? _get(address).then((html) => MayaCatalogParser.page(html, _redirectedUri(address)))
              : _providerPage(provider!, title.kind, query, 1);
          final listing = await lookup.timeout(Duration(seconds: cinegramNative ? 12 : 6));
          for (final candidate in listing.items.where(sameTitle).take(3)) {
            candidates[candidate.uri] = candidate;
          }
        } catch (_) {}
      }
      for (final candidate in candidates.values.take(3)) {
        try {
          var alternative = await detail(candidate.uri).timeout(Duration(seconds: cinegramNative ? 13 : 8));
          if (alternative.title.kind != title.kind) continue;
          if (const {'cinegram.tv',_ghostHost}.contains(title.uri.host) && name(alternative.title.title)!=titleKey) continue;
          final year = alternative.title.year;
          final id = alternative.externalId;
          if (title.year.isNotEmpty && year.isNotEmpty && title.year != year) continue;
          if (original.externalId.isNotEmpty && id.isNotEmpty && original.externalId != id) continue;
          final sameYear = title.year.isNotEmpty && title.year == year;
          final sameId = original.externalId.isNotEmpty && original.externalId == id;
          final sameArtwork = art.isNotEmpty && (artworkKey(alternative.title.poster) == art ||
              (alternative.title.poster.isEmpty && artworkKey(candidate.poster) == art));
          if (!sameYear && !sameId && !sameArtwork) continue;
          if (season != null && season != alternative.selectedSeason) {
            alternative = await detail(MayaCatalogSource.seasonUri(candidate.uri, season))
                .timeout(const Duration(seconds: 8));
          }
          if (episode != null) {
            final row = _first(alternative.episodes.where((e) =>
                e.number == episode && (season == null || e.season == season) &&
                MayaCatalogSource.sameOrigin(e.uri, candidate.uri) &&
                e.uri.pathSegments.take(2).join('/') == candidate.uri.pathSegments.take(2).join('/')));
            if (row == null) continue;
            alternative = await detail(row.uri).timeout(const Duration(seconds: 8));
            if (alternative.title.kind != title.kind) continue;
          }
          if (id.isNotEmpty && alternative.externalId.isNotEmpty && id != alternative.externalId) continue;
          final languages = {...alternative.title.languages, ...MayaContentLanguage.detect(alternative.language)};
          if (audioLanguage.isNotEmpty && languages.isNotEmpty && !languages.contains(audioLanguage)) continue;
          if (requireEpisodes && alternative.episodes.isEmpty) continue;
          if (alternative.browserPlayback || alternative.servers.isNotEmpty || alternative.downloads.isNotEmpty) {
            yield alternative;
            break;
          }
        } catch (_) {}
      }
    }
  }
}
