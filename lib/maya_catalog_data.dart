import 'dart:async';
import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:html/dom.dart' as dom;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'maya_playback_sources.dart';

part 'maya_catalog_sources.dart';
part 'maya_ghost_catalog.dart';
part 'maya_catalog_feed.dart';
part 'maya_catalog_display.dart';
part 'maya_catalog_library.dart';

enum MayaCatalogKind { all, movies, series, anime }

extension MayaCatalogKindLabel on MayaCatalogKind {
  String get label => switch (this) {
    MayaCatalogKind.all => 'All',
    MayaCatalogKind.movies => 'Movies',
    MayaCatalogKind.series => 'Web Series',
    MayaCatalogKind.anime => 'Anime',
  };
  String get sourceValue => switch (this) {
    MayaCatalogKind.all || MayaCatalogKind.anime => '',
    MayaCatalogKind.movies => 'movie',
    MayaCatalogKind.series => 'tv',
  };
}

class MayaCatalogSource {
  static final base = Uri.parse(const String.fromEnvironment(
    'MAYAJAAL_CATALOG_BASE',
    defaultValue: 'https://m1.multimovies.living',
  ));

  static const networks = <String, String>{
    'k-drama': 'K-Drama', 'mx-player': 'MX Player',
    'netflix': 'Netflix', 'disney-hotstar': 'Jio Hotstar',
    'jio-ott': 'Jio OTT', 'zee-5': 'ZEE5',
    'sony-liv': 'Sony LIV', 'amazon-prime': 'Prime Video',
  };
  static const animeGenres = ['anime', 'anime-movies', 'anime-series', 'anime-hindi'];

  /// Keep saved links usable without depending on the retired host.
  static Uri canonicalUri(Uri uri) {
    final host = siteHost(uri.host);
    if (host == uri.host || uri.scheme != 'https' || uri.port != 443 ||
        uri.userInfo.isNotEmpty) return uri;
    return uri.replace(host: host);
  }

  static bool isCatalogUri(Uri? uri) {
    if (uri == null || !sameOrigin(uri) || uri.hasFragment) return false;
    final path = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (path.length == 2 && path[0] == 'provider') return networks.containsKey(path[1]);
    return path.length == 1 && path[0] == 'catalog' &&
        (!uri.queryParameters.containsKey('provider') ||
         networks.containsKey(uri.queryParameters['provider']));
  }

  static String providerForUri(Uri uri) => !isCatalogUri(uri) ? '' :
      uri.pathSegments.first == 'provider' ? uri.pathSegments[1] :
      uri.queryParameters['provider'] ?? '';

  static String siteHost(String host) => switch (host) {
    'm1.multimovies.bar' => 'm1.multimovies.living',
    'm1.multimovies.courses' => 'm1.multimovies.living',
    'cinemalux.motorcycles' => 'cinemalux.courses',
    _ => host,
  };

  static bool sameOrigin(Uri uri, [Uri? origin]) {
    final expected = origin ?? base;
    return uri.scheme == 'https' && uri.userInfo.isEmpty &&
        siteHost(uri.host) == siteHost(expected.host) && uri.port == 443;
  }

  static bool isWatchUri(Uri? uri, [Uri? origin]) {
    if (uri == null) return false;
    if (origin == null && MayaCatalogProviders.isTitle(uri)) return true;
    if (!sameOrigin(uri, origin)) return false;
    final p = uri.pathSegments;
    if (p.length < 2 || !const {'movie', 'series'}.contains(p[0]) ||
        p[1].isEmpty || const {'.', '..'}.contains(p[1])) return false;
    if (p.length == 2) return true;
    return p.length == 6 && p[0] == 'series' &&
        p[2] == 'season' && p[4] == 'episode' &&
        (int.tryParse(p[3]) ?? 0) > 0 && (int.tryParse(p[5]) ?? 0) > 0;
  }

  static Uri catalogUri({
    MayaCatalogKind kind = MayaCatalogKind.all,
    String query = '',
    int page = 1,
    Uri? origin,
    String provider = '',
  }) {
    if (provider.isNotEmpty && !networks.containsKey(provider)) {
      throw const MayaCatalogException('This provider is unavailable.');
    }
    final q = query.trim();
    return (origin ?? base).replace(path: '/catalog', fragment: '', queryParameters: {
      if (provider.isNotEmpty) 'provider': provider,
      if (kind.sourceValue.isNotEmpty) 'type': kind.sourceValue,
      if (kind == MayaCatalogKind.anime) 'genre': animeGenres.first,
      if (q.isNotEmpty) 'q': q.length > 200 ? q.substring(0, 200) : q,
      'sort': 'latest',
      'page': page.clamp(1, 100000).toString(),
    }).removeFragment();
  }

  static Uri seasonUri(Uri source, int season) => source.replace(
    path: source.pathSegments.length==6 && source.pathSegments[2]=='season' && source.pathSegments[4]=='episode'
      ? '/' + source.pathSegments.take(2).join('/') : source.path,
    queryParameters: {source.host=='7reels.cc'?'s':'season': season.toString()},
    fragment: '',
  ).removeFragment();
}

String _value(dynamic value) => value?.toString() ?? '';
String _clean(String? text) => (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
T? _first<T>(Iterable<T> values) => values.isEmpty ? null : values.first;

class MayaCatalogTitle {
  final Uri uri;
  final String title, poster, year, rating;
  final MayaCatalogKind kind;
  final bool isAnime;
  final List<String> languages;
  const MayaCatalogTitle({
    required this.uri, required this.title, this.poster = '', this.year = '',
    this.rating = '', this.kind = MayaCatalogKind.movies, this.languages = const [],
    this.isAnime = false,
  });
  MayaCatalogTitle fillMissing(MayaCatalogTitle? prior) {
    if (prior == null || prior.uri != uri ||
        (year.isNotEmpty && prior.year.isNotEmpty && year != prior.year)) return this;
    return MayaCatalogTitle(uri: uri, title: title, kind: kind,
      poster: poster.isEmpty ? prior.poster : poster,
      year: year.isEmpty ? prior.year : year,
      rating: rating.isEmpty ? prior.rating : rating,
      languages: languages.isEmpty ? prior.languages : languages,
      isAnime: isAnime || prior.isAnime);
  }
  MayaCatalogTitle withMetadata({List<String>? languages, bool? isAnime}) => MayaCatalogTitle(
    uri: uri, title: title, poster: poster, year: year, rating: rating,
    kind: kind, languages: languages ?? this.languages, isAnime: isAnime ?? this.isAnime,
  );
  Map<String, dynamic> toJson() => {
    'url': uri.toString(), 'title': title, 'poster': poster,
    'year': year, 'rating': rating, 'kind': kind.name, 'languages': languages,
    if (isAnime) 'anime': true,
  };
  static MayaCatalogTitle? fromJson(Map data, Uri origin) {
    final uri = Uri.tryParse(_value(data['url']));
    if (!MayaCatalogSource.isWatchUri(uri, origin) &&
        !MayaCatalogProviders.isTitle(uri)) return null;
    final title = _value(data['title']).trim();
    if (title.isEmpty) return null;
    return MayaCatalogTitle(
      uri: uri!, title: title, poster: _value(data['poster']),
      year: _value(data['year']), rating: _value(data['rating']),
      isAnime: data['anime'] == true,
      languages: (data['languages'] is List ? data['languages'] as List : const [])
          .map((v) => v.toString()).where(MayaContentLanguage.names.containsKey).toList(),
      kind: data['kind'] == 'series' || uri.pathSegments.first == 'series' || MayaCatalogProviders.kind(uri) == MayaCatalogKind.series
          ? MayaCatalogKind.series : MayaCatalogKind.movies,
    );
  }
}

class MayaCatalogPage {
  final List<MayaCatalogTitle> items;
  final int page;
  final int? nextPage, total;
  final bool stale;
  final Set<String>? refreshedHosts;
  const MayaCatalogPage({
    required this.items, required this.page, this.nextPage, this.total,
    this.stale = false, this.refreshedHosts,
  });
  MayaCatalogPage asStale() => MayaCatalogPage(
    items: items, page: page, nextPage: nextPage, total: total, stale: true,
    refreshedHosts: refreshedHosts,
  );
}

class MayaCatalogServer {
  final int index;
  final String name;
  final Uri uri;
  final bool direct;
  const MayaCatalogServer(this.index, this.name, this.uri, {this.direct = false});
}

class MayaCatalogDownload {
  final String label;
  final Uri uri;
  const MayaCatalogDownload(this.label, this.uri);
}

class MayaCatalogEpisode {
  final Uri uri;
  final int season, number;
  final String title, poster, overview, runtime;
  const MayaCatalogEpisode({
    required this.uri, required this.season, required this.number,
    required this.title, this.poster = '', this.overview = '', this.runtime = '',
  });
}

class MayaCatalogDetail {
  final Uri? ghostWatchPage;
  final MayaCatalogTitle title;
  final String overview, backdrop, genres, quality, language, runtime,externalId;
  final List<int> seasons;
  final int selectedSeason;
  final List<MayaCatalogEpisode> episodes;
  final List<MayaCatalogServer> servers;
  final List<MayaCatalogDownload> downloads;
  final Map<String,String> publishedFacts;
  final bool browserPlayback;
  MayaCatalogDetail withCard(MayaCatalogTitle card, {String fallbackId = ''}) => MayaCatalogDetail(
    ghostWatchPage:ghostWatchPage, title:title.fillMissing(card), overview:overview, backdrop:backdrop,
    genres:genres, quality:quality, language:language, runtime:runtime, externalId:externalId.isEmpty ? fallbackId : externalId,
    seasons:seasons, selectedSeason:selectedSeason, episodes:episodes, servers:servers,
    downloads:downloads, publishedFacts:publishedFacts, browserPlayback:browserPlayback);
  const MayaCatalogDetail({
    this.ghostWatchPage,
    this.publishedFacts = const {},
    required this.title, this.overview = '', this.backdrop = '',
    this.genres = '', this.quality = '', this.language = '', this.runtime = '',this.externalId='',
    this.seasons = const [], this.selectedSeason = 1,
    this.episodes = const [], this.servers = const [], this.downloads = const [], this.browserPlayback = true,
  });
}

String ghostLoadMessage(Object error, {bool playback=false}) {
  if (error is TimeoutException) return 'GhostFlix took too long to respond.';
  if (error is MayaCatalogException) {
    if (RegExp(r'^GhostFlix HTTP [0-9]{3}[.]$').hasMatch(error.message)) return error.message;
    if (error.message == 'GhostFlix denied access.') return error.message;
    if (error.message == 'GhostFlix title unavailable.') return 'GhostFlix did not return title details.';
  }
  return playback ? 'GhostFlix playback could not start.' : 'Could not load GhostFlix details.';
}

class MayaCatalogException implements Exception {
  final String message;
  const MayaCatalogException(this.message);
  @override
  String toString() => message;
}

String _imageUri(String? value, Uri source) {
  if (value == null || value.trim().isEmpty) return '';
  final uri = source.resolve(value.trim());
  return uri.scheme == 'https' && uri.host.isNotEmpty && uri.userInfo.isEmpty
      ? uri.toString() : '';
}

class MayaCatalogParser {
  static MayaCatalogPage page(String source, Uri uri) {
    final doc = html.parse(source);
    final found = <String, MayaCatalogTitle>{};
    for (final card in doc.querySelectorAll('article.poster-card')) {
      final link = card.querySelector('.poster-art[href]') ??
          card.querySelector('a[href]');
      final href = link?.attributes['href'];
      if (href == null) continue;
      final target = uri.resolve(href);
      if (!MayaCatalogSource.isWatchUri(target, uri)) continue;
      Map payload = const {};
      try {
        final raw = card.querySelector('[data-save-title]')
            ?.attributes['data-save-title'];
        if (raw != null) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) payload = decoded;
        }
      } catch (_) {}
      final image = card.querySelector('img');
      final name = _clean(_value(payload['title'])).isNotEmpty
          ? _clean(_value(payload['title']))
          : _clean(card.querySelector('.poster-caption a')?.text ??
              link?.attributes['aria-label'] ?? image?.attributes['alt']);
      if (name.isEmpty) continue;
      final meta = _clean(card.querySelector('.poster-meta')?.text);
      final year = RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(meta)?.group(0) ?? '';
      found.putIfAbsent(target.path, () => MayaCatalogTitle(
        uri: MayaCatalogSource.canonicalUri(target.removeFragment()),
        title: name,
        poster: _imageUri(_value(payload['poster'] ?? image?.attributes['data-src'] ??
            image?.attributes['src']), uri),
        year: year,
        rating: _clean(card.querySelector('.poster-rating')?.text)
            .replaceFirst('★', '').trim(),
        languages: MayaContentLanguage.detect(_clean(card.querySelector('.poster-audio,.audio,.language')?.text)),
        isAnime: MayaCatalogSource.animeGenres.contains(uri.queryParameters['genre']),
        kind: target.pathSegments.first == 'series'
            ? MayaCatalogKind.series : MayaCatalogKind.movies,
      ));
    }
    final body = _clean(doc.body?.text);
    final hasCatalog = doc.querySelector('form[action^="/catalog"]') != null ||
        doc.querySelector('nav[aria-label="Catalog pages"]') != null;
    if (found.isEmpty && !hasCatalog) {
      throw const MayaCatalogException(
        'The movie library is temporarily unavailable. Please retry.',
      );
    }
    final current = int.tryParse(uri.queryParameters['page'] ?? '') ?? 1;
    int? next;
    final nextHref = doc.querySelector('a[rel="next"]')?.attributes['href'];
    if (nextHref != null) {
      final nextUri = uri.resolve(nextHref);
      final number = int.tryParse(nextUri.queryParameters['page'] ?? '');
      if (MayaCatalogSource.sameOrigin(nextUri, uri) &&
          nextUri.path == '/catalog' && number != null && number > current) {
        next = number;
      }
    }
    if (next == null && current < 100000) {
      final nav = doc.querySelector('nav[aria-label="Catalog pages"]');
      if (nav != null) {
        for (final anchor in nav.querySelectorAll('a[href]')) {
          final link = Uri.tryParse(anchor.attributes['href']!);
          if (link == null) continue;
          final target = uri.resolveUri(link);
          if (!MayaCatalogSource.sameOrigin(target, uri) ||
              target.path != '/catalog' ||
              int.tryParse(target.queryParameters['page'] ?? '') != current + 1) continue;
          if (const ['provider', 'type', 'genre', 'q'].any((key) =>
              target.queryParameters.containsKey(key) &&
              target.queryParameters[key] != uri.queryParameters[key])) continue;
          next = current + 1;
          break;
        }
      }
    }
    final totalMatch = RegExp(r'([\d,]+)\s+matching titles').firstMatch(body);
    return MayaCatalogPage(
      items: found.values.toList(growable: false),
      page: current, nextPage: next,
      total: int.tryParse(totalMatch?.group(1)?.replaceAll(',', '') ?? ''),
    );
  }

  static MayaCatalogDetail detail(String source, Uri uri) {
    final doc = html.parse(source);
    final heading = _clean(doc.querySelector('h1')?.text);
    if (heading.isEmpty || !MayaCatalogSource.isWatchUri(uri, uri)) {
      throw const MayaCatalogException('This title could not be loaded. Please retry.');
    }
    Map schema = const {};
    for (final script in doc.querySelectorAll('script[type="application/ld+json"]')) {
      try {
        final data = jsonDecode(script.text);
        final nodes = data is List ? data : (data is Map && data['@graph'] is List)
            ? data['@graph'] as List : [data];
        for (final node in nodes) {
          if (node is Map && const {'Movie', 'TVSeries', 'TVEpisode'}
              .contains(node['@type'])) schema = node;
        }
      } catch (_) {}
    }
    String meta(String property) =>
        doc.querySelector('meta[property="$property"]')?.attributes['content'] ?? '';
    final backdrop = _imageUri(meta('og:image').isNotEmpty
        ? meta('og:image') : _value(schema['image']), uri);
    final badges = doc.querySelectorAll('.cinejoy-meta-pill').map((e) => _clean(e.text)).toList();
    final year = _first(badges.map((v) => RegExp(r'\b(?:19|20)\d{2}\b')
        .firstMatch(v)?.group(0)).whereType<String>()) ?? '';
    final seasons = doc.querySelectorAll('.cinejoy-season-select option')
        .map((e) => int.tryParse(e.attributes['value'] ?? ''))
        .whereType<int>().where((s) => s > 0).toSet().toList()..sort();
    final selectedOption = doc.querySelector('.cinejoy-season-select option[selected]')
        ?.attributes['value'];
    final episodeSeason = uri.pathSegments.length == 6
        ? int.tryParse(uri.pathSegments[3]) : null;
    final episodes = <String, MayaCatalogEpisode>{};
    for (final card in doc.querySelectorAll('.cinejoy-ep-card')) {
      final anchor = card.querySelector('.cinejoy-ep-name[href]');
      final href = anchor?.attributes['href'];
      if (href == null) continue;
      final target = uri.resolve(href);
      if (!MayaCatalogSource.isWatchUri(target, uri) ||
          target.pathSegments.length != 6 ||
          target.pathSegments.take(2).join('/') != uri.pathSegments.take(2).join('/')) continue;
      final p = target.pathSegments;
      episodes.putIfAbsent(target.path, () => MayaCatalogEpisode(
        uri: target, season: int.parse(p[3]), number: int.parse(p[5]),
        title: _clean(anchor?.text),
        poster: _imageUri(card.querySelector('img')?.attributes['src'], uri),
        overview: _clean(card.querySelector('.cinejoy-ep-desc')?.text),
        runtime: _clean(card.querySelector('.cinejoy-ep-badge-time')?.text),
      ));
    }
    final servers = <MayaCatalogServer>[];
    final serverIndices = <int>{};
    for (final chip in doc.querySelectorAll('#playerServerGrid .server-chip[data-url]')) {
      final address = Uri.tryParse(chip.attributes['data-url'] ?? '');
      final index = int.tryParse(chip.attributes['data-server-index'] ?? '');
      final name = _clean(chip.querySelector('.server-name')?.text);
      final safe = address == null ? null : MayaCatalogProviders.publicMediaUri(address.toString(), uri);
      if (safe == null || index == null || index < 0 || index > 99 ||
          name.isEmpty || !serverIndices.add(index)) continue;
      servers.add(MayaCatalogServer(index, name, safe,
          direct: MayaCatalogProviders.direct(safe)));
    }
    return MayaCatalogDetail(
      title: MayaCatalogTitle(
        uri: uri.removeFragment(), title: heading, poster: backdrop, year: year,
        rating: _clean(doc.querySelector('.cinejoy-score-pill')?.text)
            .replaceFirst('★', '').replaceAll('TMDb', '').trim(),
        kind: uri.pathSegments.first == 'series' ? MayaCatalogKind.series : MayaCatalogKind.movies,
      ),
      overview: _clean(doc.querySelector('#cinejoyOverview')?.text ??
          schema['description']?.toString() ?? meta('og:description')),
      backdrop: backdrop,
      genres: _clean(doc.querySelector('.cinejoy-detail-genres')?.text),
      quality: _clean(doc.querySelector('.cinejoy-badge-hd')?.text),
      language: _clean(doc.querySelector('.cinejoy-badge-audio')?.text),
      runtime: _first(badges.where((s) => RegExp(r'^\d+h|\d+m$').hasMatch(s))) ?? '',
      seasons: seasons,
      selectedSeason: int.tryParse(uri.queryParameters['season'] ?? '') ??
          episodeSeason ?? int.tryParse(selectedOption ?? '') ??
          (seasons.isEmpty ? 1 : seasons.first),
      episodes: episodes.values.toList(growable: false), servers: servers,
      externalId:_first(servers.where((s)=>s.uri.host=='rozgarlelo.modiplay.xyz').map((s)=>s.uri.queryParameters['id']??'').where((s)=>s.isNotEmpty))??'',
    );
  }
}

class MayaCatalogRepository {
  static final shared = MayaCatalogRepository(requirePlaybackEvidence: true, includeSevenReels: true, twoSiteFeed:true);
  static final _networkRepositories = <String, MayaCatalogRepository>{};
  static MayaCatalogRepository forProvider(String provider) {
    if (provider.isEmpty) return shared;
    if (!MayaCatalogSource.networks.containsKey(provider)) {
      throw const MayaCatalogException('This provider is unavailable.');
    }
    return _networkRepositories.putIfAbsent(provider,
        () => MayaCatalogRepository(provider: provider));
  }
  final http.Client _client;
  final Uri origin;
  final String provider;
  final bool persist;
  final bool additionalSources;
  final bool requirePlaybackEvidence;
  // The combined app feed opts in. Strict playback-only feeds retain their
  // existing rule for every host, including GhostFlix.
  final bool twoSiteFeed;
  final bool includeGhostCatalog;
  final bool includeSevenReels;
  final bool includeCinegram;
  final _ghostIndex = _GhostIndex();
  static Future<String> Function(Uri)? renderDocument;
  final DateTime Function() now;
  final updates = StreamController<MayaCatalogPage>.broadcast();
  final Map<String,int> _firstSeen={};
  bool _seenLoaded=false;
  static void Function(String,String)? diagnostics;
  final Map<String, (DateTime, MayaCatalogPage)> _pages = {};
  final Map<String, Future<MayaCatalogPage>> _pending = {};
  final Map<String, (DateTime, MayaCatalogDetail)> _details = {};
  final Map<String,Future<MayaCatalogDetail>> _pendingDetails={};
  final _feedEvents = StreamController<_MayaFeedEvent>.broadcast();
  final _liveFeeds = <String,Future<void>>{};
  final _localTitles = <String,MayaCatalogTitle>{};
  final _redirectedHosts = <String, String>{};
  final _animeCursors = <Uri, Map<String, int>>{};
  Future<void>? _hydrateFeed;
  Timer? _saveFeed;
  MayaCatalogRepository({
    http.Client? client, Uri? origin, this.persist = true, this.provider = '', DateTime Function()? clock,
    bool? includeAdditionalSources, this.requirePlaybackEvidence = false, this.twoSiteFeed = false, this.includeGhostCatalog = false, this.includeSevenReels = false, this.includeCinegram = false,
  }) : _client = client ?? http.Client(),
       origin = origin ?? MayaCatalogSource.base,
       additionalSources = provider.isEmpty && (includeAdditionalSources ?? (client == null && origin == null)),
       now = clock ?? DateTime.now;

  MayaCatalogRepository withProvider(String value) => value == provider ? this :
      MayaCatalogRepository(client: _client, origin: origin, persist: persist,
          clock: now, provider: value, includeAdditionalSources: additionalSources,
          requirePlaybackEvidence: requirePlaybackEvidence, twoSiteFeed:twoSiteFeed, includeGhostCatalog: includeGhostCatalog, includeSevenReels: includeSevenReels, includeCinegram:includeCinegram);

  Iterable<MayaCatalogProvider> get discoveryProviders => additionalSources
      ? MayaCatalogProviders.all.where((source) => twoSiteFeed ? source.host == '7reels.cc' : (includeCinegram && source.host=='cinegram.tv') || (includeSevenReels && source.host == '7reels.cc') || (includeGhostCatalog && source.host == _ghostHost) || !requirePlaybackEvidence ||
          MayaPlaybackSources.hasRecentStarts(MayaCatalogSource.siteHost(source.host)))
      : const [];

  Set<String> get discoveryHosts => {
    MayaCatalogSource.siteHost(origin.host),
    ...discoveryProviders.map((source) => MayaCatalogSource.siteHost(source.host)),
  };

  String get _discoveryCacheKey =>
      requirePlaybackEvidence ? '|hosts=${discoveryHosts.join(',')}' : '';

  Stream<MayaCatalogPage> watchPage({MayaCatalogKind kind = MayaCatalogKind.all,
    String query = '', int page = 1, bool force = false, String language = ''}) =>
      provider.isEmpty ? this._watchFeed(kind,query.trim(),page,force,language) :
      this.page(kind:kind,query:query,page:page,force:force,language:language).asStream();

  Uri _redirectedUri(Uri uri) => MayaCatalogSource.canonicalUri(
      uri.replace(host: _redirectedHosts[uri.host] ?? uri.host));

  Future<String> _get(Uri uri, {Uri? expectedOrigin}) async {
    final allowedOrigin = expectedOrigin ?? origin;
    final requested = uri;
    uri = MayaCatalogSource.canonicalUri(uri);
    for (var redirect = 0; redirect < 4; redirect++) {
      if (!MayaCatalogSource.sameOrigin(uri, allowedOrigin)) {
        throw const MayaCatalogException('The library address is unavailable.');
      }
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers['Accept'] = 'text/html'
        ..headers['User-Agent'] = 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
      // Use the standard Dart HTTP client defaults for Cinegram listings.
      if (uri.host == 'cinegram.tv') {
        request.headers.remove('User-Agent');
        request.headers.remove('Accept');
      }
      final response = await _client.send(request).timeout(const Duration(seconds: 18));
      diagnostics?.call(uri.host,'metadata HTTP ${response.statusCode}');
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        final location = response.headers['location'];
        await response.stream.drain<void>().timeout(const Duration(seconds: 5));
        if (location == null) break;
        uri = uri.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        await response.stream.drain<void>().timeout(const Duration(seconds: 5));
        if (uri.host == _ghostHost) {
          throw MayaCatalogException('GhostFlix HTTP ${response.statusCode}.');
        }
        throw const MayaCatalogException(
          'The movie library could not be reached. Please retry shortly.',
        );
      }
      final buffer = <int>[];
      await for (final chunk in response.stream.timeout(const Duration(seconds: 15))) {
        buffer.addAll(chunk);
        if (buffer.length > 6 * 1024 * 1024) {
          throw const MayaCatalogException('This library page is too large to load.');
        }
      }
      if (requested.host != uri.host) _redirectedHosts[requested.host] = uri.host;
      return utf8.decode(buffer, allowMalformed: true);
    }
    throw const MayaCatalogException('The library moved. Please retry later.');
  }

  Future<MayaCatalogPage> page({
    MayaCatalogKind kind = MayaCatalogKind.all, String query = '',
    int page = 1, bool force = false, String language = '',
  }) {
    final uri = MayaCatalogSource.catalogUri(kind: kind, query: query, page: page, origin: origin, provider: provider);
    final key = uri.toString() + (language.isEmpty ? '' : '|language=$language') + _discoveryCacheKey;
    if (_pending.containsKey(key)) return _pending[key]!;
    final cached = _pages[key];
    if (!force && cached != null && now().difference(cached.$1) < const Duration(seconds: 60)) {
      return Future.value(cached.$2);
    }
    late Future<MayaCatalogPage> task;
    task = _loadPage(uri, key: key, language: language).whenComplete(() {
      if (identical(_pending[key], task)) _pending.remove(key);
    });
    _pending[key] = task;
    return task;
  }

  Future<MayaCatalogPage> _readPrimaryPage(Uri uri) async {
    Future<MayaCatalogPage> read(Uri address) async =>
        MayaCatalogParser.page(await _get(address), _redirectedUri(address));

    if (uri.queryParameters['genre'] != MayaCatalogSource.animeGenres.first) {
      return read(uri);
    }
    final pageNumber = int.parse(uri.queryParameters['page']!);
    final cursors = _animeCursors[uri] ?? {
      for (final genre in MayaCatalogSource.animeGenres) genre: pageNumber,
    };
    final pages = await Future.wait(cursors.entries.map((cursor) async {
      final address = uri.replace(queryParameters: {
        ...uri.queryParameters, 'genre': cursor.key, 'page': cursor.value.toString(),
      });
      try {
        return MapEntry<String, MayaCatalogPage?>(cursor.key, await read(address).timeout(const Duration(seconds: 9)));
      } catch (_) {
        return MapEntry<String, MayaCatalogPage?>(cursor.key, null);
      }
    }));
    final available = pages.map((entry) => entry.value).whereType<MayaCatalogPage>();
    if (available.isEmpty) throw const MayaCatalogException('The Anime catalog could not connect. Please retry.');
    final items = <Uri, MayaCatalogTitle>{
      for (final result in available)
        for (final title in result.items) title.uri: title,
    };
    final nextCursors = {
      for (final result in pages)
        if (result.value == null) result.key: cursors[result.key]!
        else if (result.value?.nextPage case final int next) result.key: next,
    };
    final next = pageNumber + 1;
    final nextUri = uri.replace(queryParameters: {...uri.queryParameters, 'page': next.toString()});
    if (nextCursors.isEmpty) {
      _animeCursors.remove(nextUri);
    } else {
      if (_animeCursors.length >= 120) _animeCursors.remove(_animeCursors.keys.first);
      _animeCursors[nextUri] = nextCursors;
    }
    return MayaCatalogPage(
      items: items.values.toList(),
      page: pageNumber,
      nextPage: nextCursors.isEmpty ? null : next,
    );
  }

  Future<MayaCatalogPage> _loadPage(Uri uri, {required String key, String language = ''}) async {
    final disk = persist && !uri.queryParameters.containsKey('q') &&
        uri.queryParameters['page'] == '1';
    final cacheKey = 'maya_cinema_v1_' + base64Url.encode(utf8.encode(key));
    MayaCatalogPage? fallback = _pages[key]?.$2;
    if (disk && fallback == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = jsonDecode(prefs.getString(cacheKey) ?? 'null');
        if (raw is Map && raw['items'] is List) {
          fallback = MayaCatalogPage(
            items: (raw['items'] as List).whereType<Map>()
                .map((v) => MayaCatalogTitle.fromJson(v, origin))
                .whereType<MayaCatalogTitle>()
                .where((title) => !requirePlaybackEvidence || discoveryHosts.contains(MayaCatalogSource.siteHost(title.uri.host)))
                .toList(),
            page: 1, nextPage: raw['next'] as int?, total: raw['total'] as int?,
          );
        }
      } catch (_) {}
    }
    try {
      final isAnime = uri.queryParameters['genre'] == MayaCatalogSource.animeGenres.first;
      final kind=isAnime?MayaCatalogKind.anime:uri.queryParameters['type']=='tv'?MayaCatalogKind.series:
          uri.queryParameters['type']=='movie'?MayaCatalogKind.movies:MayaCatalogKind.all;
      final query=uri.queryParameters['q']??'';
      final number=int.tryParse(uri.queryParameters['page']??'')??1;
      Future<MayaCatalogPage?> optional(Future<MayaCatalogPage> input)async{
        try{return await input;}catch(_){return null;}
      }
      final archive=twoSiteFeed&&additionalSources&&persist?optional(this._sevenArchive(kind,query,number)):null;
      final anime=twoSiteFeed&&additionalSources&&isAnime&&renderDocument!=null?
          optional(this._providerPage(discoveryProviders.firstWhere((p)=>p.host=='7reels.cc'),kind,query.isEmpty?'anime':query,number)):null;
      var result = additionalSources && !isAnime
          ? await this._federated(uri)
          : await _readPrimaryPage(uri);
      if(archive!=null)result=await this._withSeven(result,await archive);
      if(anime!=null)result=await this._withSeven(result,await anime);
      // Index every page, not just the progressive first-page feed. Keep
      // the unfiltered metadata available to subsequent title searches.
      await this._hydrateLocalFeed();
      this._rememberFeed(result.items);
      if (language.isNotEmpty) {
        result = await this._languagePage(result, language);
        this._rememberFeed(result.items);
      }
      if (_pages.length >= 40) _pages.remove(_pages.keys.first);
      _pages[key] = (now(), result);
      if (provider.isEmpty && language.isEmpty && !isAnime && !uri.queryParameters.containsKey('q') &&
          !uri.queryParameters.containsKey('type') && uri.queryParameters['page'] == '1') {
        updates.add(result);
      }
      if (disk) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(cacheKey, jsonEncode({
            'items': result.items.map((e) => e.toJson()).toList(),
            'next': result.nextPage, 'total': result.total,
          }));
        } catch (_) {}
      }
      return result;
    } catch (_) {
      if (fallback != null && fallback.items.isNotEmpty) return fallback.asStale();
      rethrow;
    }
  }

  final _shareCards = <String, MayaCatalogTitle>{};
  final _pendingCards = <String, Future<void>>{};
  void attachPublicPreview(Uri source, Future<Map?> metadata) {
    final key = source.toString();
    if (_pendingCards.containsKey(key)) return;
    _pendingCards[key] = () async {
      try {
        final row = await metadata;
        if (row == null || row['success'] == false || row['error'] != null) return;
        final name = _ghostName(_value(row['filename'] ?? row['name'] ?? row['title']));
        if (name.isEmpty || name.length > 240) return;
        final poster = [row['thumbnail'],row['thumbnailFallback'],row['thumbnailUrl'],row['thumbUrl']]
            .whereType<String>().firstWhere((raw) => raw.startsWith('https://') &&
                MayaCatalogProviders.publicMediaUri(raw,source) != null,orElse:()=>'');
        if (poster.isEmpty) return;
        if (_shareCards.length >= 40) _shareCards.remove(_shareCards.keys.first);
        _shareCards[key] = MayaCatalogTitle(uri:source,title:name,poster:poster,
            kind:MayaCatalogProviders.kind(source));
      } catch (_) {
        // Missing share art must not stop an authenticated playback request.
      } finally { _pendingCards.remove(key); }
    }();
  }
  Future<MayaCatalogTitle?> publicCard(Uri source) async {
    final key = source.toString();
    final pending = _pendingCards[key];
    if (pending != null) await pending;
    return _shareCards[key];
  }

  // Display only. Never use a stale stream URL or server for playback.
  MayaCatalogTitle? displayCard(Uri uri) {
    final key = uri.removeFragment().toString();
    final shared = _shareCards[key];
    final local = _localTitles[key]?.fillMissing(shared) ?? shared;
    return _details[key]?.$2.title.fillMissing(local) ?? local;
  }

  Future<MayaCatalogTitle?> restoreCard(Uri uri) async {
    await _hydrateLocalFeed();
    if (displayCard(uri)?.poster.isNotEmpty != true) await publicCard(uri);
    return displayCard(uri);
  }

  /// Background artwork lookup must never open a WebView or execute site scripts.
  /// Keep interactive rendering confined to user-requested detail/playback routes.
  Future<String> backgroundPoster(Uri uri) async {
    final key=uri.removeFragment().toString();
    final cached=_details[key]?.$2.title.poster;
    if(cached!=null&&cached.isNotEmpty)return cached;
    final local=_localTitles[key]?.poster;
    if(local!=null&&local.isNotEmpty)return local;
    final inflight = _pendingDetails[key];
    if (inflight != null) {
      try {
        final info = await inflight;
        return info.title.poster.isEmpty ? info.backdrop : info.title.poster;
      } catch (_) { return ''; }
    }
    try {
      final provider=MayaCatalogProviders.forUri(uri);
      if(provider!=null&&MayaCatalogProviders.isTitle(uri)){
        final source=await _get(uri,expectedOrigin:provider.origin);
        return MayaCatalogProviders.parseDetail(source,_redirectedUri(uri)).title.poster;
      }
      if(MayaCatalogSource.isWatchUri(uri,origin)){
        return MayaCatalogParser.detail(await _get(uri.removeFragment()),_redirectedUri(uri)).title.poster;
      }
    }catch(_){}
    return '';
  }

  Future<MayaCatalogDetail> detail(Uri uri, {bool force = false, bool renderPlayback = false}) async {
    if (!MayaCatalogSource.isWatchUri(uri, origin) && !MayaCatalogProviders.isTitle(uri)) {
      throw const MayaCatalogException('This is not a supported movie or episode link.');
    }
    final key = uri.removeFragment().toString() + (renderPlayback ? '|playback' : '');
    final cached = _details[key];
    if (!force && cached != null && now().difference(cached.$1) < const Duration(minutes: 2)) {
      return cached.$2;
    }
    final pending=_pendingDetails[key];if(pending!=null)return pending;
    final request=() async {
      var detail=MayaCatalogProviders.isTitle(uri)
        ?await this._providerDetail(uri,renderPlayback:renderPlayback)
        :MayaCatalogParser.detail(await _get(uri.removeFragment()),_redirectedUri(uri));
      final watch = detail.ghostWatchPage;
      if (uri.host == _ghostHost && watch != null && detail.servers.isEmpty &&
          detail.downloads.isEmpty && MayaCatalogSource.sameOrigin(watch,uri)) {
        try {
          final player = await this._providerDetail(watch,renderPlayback:renderPlayback);
          if (player.title.uri != watch) {
            throw const MayaCatalogException('GhostFlix watch page changed.');
          }
          detail = MayaCatalogDetail(
            title:detail.title.withMetadata(languages:{...detail.title.languages,...player.title.languages}.toList()), ghostWatchPage:watch,
            overview:detail.overview, backdrop:detail.backdrop, genres:detail.genres,
            externalId:detail.externalId, seasons:detail.seasons, episodes:detail.episodes,
            selectedSeason:detail.selectedSeason, publishedFacts:detail.publishedFacts,
            language:player.language.isEmpty ? detail.language : player.language,
            quality:player.quality.isEmpty ? detail.quality : player.quality,
            runtime:detail.runtime.isEmpty ? player.runtime : detail.runtime,
            downloads:player.downloads, servers:player.servers,
            browserPlayback:detail.browserPlayback);
        } on MayaCatalogException catch (error) {
          // Public JS shells may have no HTML heading. Preserve the browser route.
          if (error.message != 'GhostFlix title unavailable.') rethrow;
        }
      }
      if(_details.length>=20)_details.remove(_details.keys.first);
      _details[key]=(now(),detail);return detail;
    }();
    _pendingDetails[key]=request;
    try{return await request;}finally{if(identical(_pendingDetails[key],request))_pendingDetails.remove(key);}

  }
}
