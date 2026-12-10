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
    if(source.host=='cinemalux.motorcycles' && needsEpisodes &&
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
    if(primary || (!needsEpisodes && source.host!='cinegram.tv'))return original;
    return await matchingDetail(original,source:source,requireEpisodes:needsEpisodes,audioLanguage:audioLanguage)??original;
  }

  Future<MayaCatalogDetail?> matchingDetail(
    MayaCatalogDetail original, {
    required Uri source,
    bool requireEpisodes = false,
    String audioLanguage = '',
  }) async {
    if (MayaCatalogSource.sameOrigin(original.title.uri, origin)) return null;
    await for (final match in _verifiedMatches(
      await _searchOrigin(original), original, source,
      requireEpisodes: requireEpisodes, audioLanguage: audioLanguage,
    )) {
      return match;
    }
    return null;
  }

  /// Offer a proven provider first when it has the same title in the catalog.
  /// Keep the selected provider and the other verified records available.
  Stream<MayaCatalogDetail> playbackDetails(
    Uri source, {
    String audioLanguage = '',
  }) async* {
    await _hydrateLocalFeed();
    final counts = await _playedSourceCounts();
    Object? metadataError;
    final original = await libraryDetail(source, audioLanguage: audioLanguage).catchError((Object error) {
      final cached = _details[source.removeFragment().toString()]?.$2;
      final baseAddress = source.toString().split(RegExp(r'[?#]')).first;
      final title = _localTitles[source.toString()] ?? _localTitles[baseAddress];
      final query = source.queryParameters;
      final unknownEpisodeSeason = (query.containsKey('episode') || query.containsKey('e')) &&
          !query.containsKey('season') && !query.containsKey('s');
      if (cached == null && (title == null || unknownEpisodeSeason)) throw error;
      metadataError = error;
      return cached ?? MayaCatalogDetail(title: title!);
    });
    final originalHost = original.title.uri.host;
    final known = _localTitles.values.where((title) =>
      title.uri.host != originalHost && _sameTitle(title, original.title)
    ).indexed.toList()..sort((a, b) {
      final byPlays = (counts[b.$2.uri.host] ?? 0).compareTo(counts[a.$2.uri.host] ?? 0);
      return byPlays == 0 ? a.$1.compareTo(b.$1) : byPlays;
    });
    final tried = <Uri>{};
    final preferred = known.firstOrNull?.$2;
    if (preferred != null && (counts[preferred.uri.host] ?? 0) > (counts[originalHost] ?? 0)) {
      final candidate = await _verifyMatch(preferred, original, source, audioLanguage: audioLanguage);
      tried.add(preferred.uri);
      if (candidate != null) yield candidate;
    }
    if (metadataError == null) yield original;

    final candidates = <MayaCatalogTitle>[];
    final hostAttempts = <String, int>{};
    for (final (_, title) in known) {
      final attempts = hostAttempts[title.uri.host] ?? 0;
      if (attempts >= 3 || !tried.add(title.uri)) continue;
      hostAttempts[title.uri.host] = attempts + 1;
      candidates.add(title);
    }
    yield* _verifiedMatches(candidates, original, source, audioLanguage: audioLanguage);
    if (originalHost != origin.host) {
      yield* _verifiedMatches(
        (await _searchOrigin(original)).where((title) => tried.add(title.uri)).take(3),
        original, source, audioLanguage: audioLanguage,
      );
    }
    if (metadataError != null) throw metadataError!;
  }

  static bool _sameTitle(MayaCatalogTitle a, MayaCatalogTitle b) {
    final normalized = name(a.title);
    final sameName = normalized.isEmpty
        ? _clean(a.title).toLowerCase() == _clean(b.title).toLowerCase()
        : normalized == name(b.title);
    return a.kind == b.kind && sameName &&
        (a.year.isEmpty || b.year.isEmpty || a.year == b.year);
  }

  Future<List<MayaCatalogTitle>> _searchOrigin(MayaCatalogDetail original) async {
    final title = original.title;
    final query = title.title.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'), '').trim();
    final address = MayaCatalogSource.catalogUri(kind: title.kind, query: query, origin: origin);
    try {
      final page = MayaCatalogParser.page(await _get(address), address);
      return page.items.where((candidate) => _sameTitle(candidate, title)).take(3).toList();
    } catch (_) {
      return const [];
    }
  }

  Stream<MayaCatalogDetail> _verifiedMatches(
    Iterable<MayaCatalogTitle> candidates,
    MayaCatalogDetail original,
    Uri source, {
    bool requireEpisodes = false,
    required String audioLanguage,
  }) async* {
    for (final candidate in candidates) {
      final match = await _verifyMatch(candidate, original, source,
        requireEpisodes: requireEpisodes, audioLanguage: audioLanguage);
      if (match != null) yield match;
    }
  }

  Future<MayaCatalogDetail?> _verifyMatch(
    MayaCatalogTitle candidate,
    MayaCatalogDetail original,
    Uri source, {
    bool requireEpisodes = false,
    required String audioLanguage,
  }) async {
    final path = source.pathSegments;
    final episodePath = path.length == 6 && path[2] == 'season' && path[4] == 'episode';
    final episode = int.tryParse(episodePath ? path[5] :
        source.queryParameters['episode'] ?? source.queryParameters['e'] ?? '');
    final season = int.tryParse(episodePath ? path[3] :
        source.queryParameters['season'] ?? source.queryParameters['s'] ?? '') ??
        (episode != null ? original.selectedSeason : null);
    // An episode-only slug is insufficient to identify the season and episode.
    if (source.path.startsWith('/episodes/') && (season == null || episode == null)) return null;
    if ((source.queryParameters.containsKey('episode') || source.queryParameters.containsKey('e') ||
         episodePath) && (episode == null || episode < 1 || season == null || season < 1)) return null;
    try {
      var alternative = await detail(candidate.uri);
      if (!_sameTitle(alternative.title, original.title)) return null;
      if (original.externalId.isNotEmpty && alternative.externalId != original.externalId) return null;
      final sameYear = original.title.year.isNotEmpty && original.title.year == alternative.title.year;
      final sameId = original.externalId.isNotEmpty && original.externalId == alternative.externalId;
      if (!sameYear && !sameId) return null;
      final verifiedId = alternative.externalId;
      if (season != null && alternative.selectedSeason != season) {
        alternative = await detail(MayaCatalogSource.seasonUri(candidate.uri, season));
        if (!_sameTitle(alternative.title, original.title) || alternative.selectedSeason != season) return null;
      }
      if (episode != null) {
        final row = _first(alternative.episodes.where((e) =>
          e.number == episode && e.season == season && e.uri.origin == candidate.uri.origin &&
          e.uri.pathSegments.take(2).join('/') == candidate.uri.pathSegments.take(2).join('/')
        ));
        if (row == null) return null;
        alternative = await detail(row.uri);
        if (alternative.title.kind != original.title.kind) return null;
      }
      if (verifiedId.isNotEmpty && alternative.externalId.isNotEmpty && verifiedId != alternative.externalId) return null;
      final languages = {...alternative.title.languages, ...MayaContentLanguage.detect(alternative.language)};
      if (audioLanguage.isNotEmpty && languages.isNotEmpty && !languages.contains(audioLanguage)) return null;
      if (requireEpisodes && alternative.episodes.isEmpty) return null;
      if (alternative.servers.isEmpty && alternative.downloads.isEmpty &&
          (!alternative.browserPlayback || MayaCatalogSource.sameOrigin(alternative.title.uri, origin))) return null;
      return alternative;
    } catch (_) {
      return null;
    }
  }
}
