part of 'maya_catalog_data.dart';

extension MayaCatalogLibrary on MayaCatalogRepository {
  static String name(String text)=>text.toLowerCase().replaceAll(RegExp(r'\b(?:19|20)\d{2}(?:\s*[–-]\s*)?\b'),'')
    .replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'),' ').trim();
  /// Resolve the same published title to a player catalog when an imported
  /// series only links season archives, or a source's embed is unavailable.
  Future<MayaCatalogDetail> libraryDetail(Uri source,{bool force=false,String audioLanguage=''}) async {
    final original=await detail(source,force:force);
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
    if(primary || !needsEpisodes)return original;
    return await matchingDetail(original,source:source,requireEpisodes:needsEpisodes,audioLanguage:audioLanguage)??original;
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
    if (title.year.isEmpty && original.externalId.isEmpty) return;
    final titleKey = name(title.title);
    if (titleKey.isEmpty) return;
    final path = source.pathSegments;
    final episodePath = path.length == 6 && path[2] == 'season' && path[4] == 'episode';
    final episode = int.tryParse(episodePath ? path[5]
        : source.queryParameters['episode'] ?? source.queryParameters['e'] ?? '');
    final seasonParam = episodePath ? path[3]
        : source.queryParameters['season'] ?? source.queryParameters['s'];
    final season = seasonParam == null
        ? (episode != null ? original.selectedSeason : null)
        : int.tryParse(seasonParam);
    if (seasonParam != null && (season == null || season < 1)) return;
    final requestedEpisode = episodePath || source.path.startsWith('/episodes/') ||
        source.queryParameters.containsKey('episode') || source.queryParameters.containsKey('e');
    if (requestedEpisode && (season == null || season < 1 || episode == null || episode < 1)) return;

    await _hydrateLocalFeed();
    final query = title.title.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'), '').trim();
    final hosts = MayaPlaybackSources.preferred(playbackHosts).where((host) =>
        host != MayaCatalogSource.siteHost(title.uri.host) && !excludeHosts.contains(host) &&
        (onlyHost == null || host == onlyHost));
    bool sameTitle(MayaCatalogTitle candidate) =>
        candidate.kind == title.kind && name(candidate.title) == titleKey;

    Stream<MayaCatalogTitle> candidatesFor(String host) async* {
      final seen = <Uri>{};
      // Verify a cached match before waiting on a fresh catalog search.
      for (final candidate in _localTitles.values.where((row) =>
          MayaCatalogSource.siteHost(row.uri.host) == host && sameTitle(row)).take(3).toList()) {
        if (seen.add(candidate.uri)) yield candidate;
        if (seen.length == 3) return;
      }
      try {
        final address = MayaCatalogSource.catalogUri(kind: title.kind, query: query, origin: origin);
        final provider = MayaCatalogProviders.forUri(Uri.https(host));
        final lookup = host == MayaCatalogSource.siteHost(origin.host)
            ? _get(address).then((html) => MayaCatalogParser.page(html, _redirectedUri(address)))
            : _providerPage(provider!, title.kind, query, 1);
        final listing = await lookup.timeout(const Duration(seconds: 6));
        for (final candidate in listing.items.where(sameTitle)) {
          if (seen.add(candidate.uri)) yield candidate;
          if (seen.length == 3) return;
        }
      } catch (_) {}
    }

    for (final host in hosts) {
      await for (final candidate in candidatesFor(host)) {
        try {
          var alternative = await detail(candidate.uri).timeout(const Duration(seconds: 8));
          if (alternative.title.kind != title.kind) continue;
          final year = alternative.title.year;
          final id = alternative.externalId;
          if (title.year.isNotEmpty && year.isNotEmpty && title.year != year) continue;
          if (original.externalId.isNotEmpty && id.isNotEmpty && original.externalId != id) continue;
          final sameYear = title.year.isNotEmpty && title.year == year;
          final sameId = original.externalId.isNotEmpty && original.externalId == id;
          if (!sameYear && !sameId) continue;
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
          if (alternative.servers.isNotEmpty || alternative.downloads.isNotEmpty) {
            yield alternative;
            break;
          }
        } catch (_) {}
      }
    }
  }
}
