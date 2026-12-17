part of 'maya_catalog_data.dart';

class MayaContentLanguage {
  static const names = <String, String>{
    'hi': 'हिन्दी', 'en': 'English', 'ta': 'தமிழ்', 'te': 'తెలుగు',
    'bn': 'বাংলা', 'ml': 'മലയാളം', 'kn': 'ಕನ್ನಡ', 'mr': 'मराठी',
    'pa': 'ਪੰਜਾਬੀ', 'gu': 'ગુજરાતી', 'ko': '한국어', 'ja': '日本語',
    'es': 'Español', 'fr': 'Français', 'ar': 'العربية', 'ru': 'Русский',
    'pt': 'Português', 'de': 'Deutsch', 'it': 'Italiano', 'tr': 'Türkçe',
    'zh': '中文', 'id': 'Bahasa Indonesia', 'th': 'ไทย', 'ur': 'اردو',
  };
  static const aliases = <String, List<String>>{
    'hi': ['hi', 'hin', 'hindi', 'हिंदी', 'हिन्दी'],
    'en': ['en', 'eng', 'english'], 'ta': ['ta', 'tam', 'tamil', 'தமிழ்'],
    'te': ['te', 'tel', 'telugu', 'తెలుగు'], 'bn': ['bn', 'ben', 'bengali', 'bangla'],
    'ml': ['ml', 'mal', 'malayalam'], 'kn': ['kn', 'kan', 'kannada'],
    'mr': ['mr', 'marathi'], 'pa': ['pa', 'punjabi'], 'gu': ['gu', 'gujarati'],
    'ko': ['ko', 'kor', 'korean'], 'ja': ['ja', 'jpn', 'japanese'],
    'es': ['es', 'spa', 'spanish'], 'fr': ['fr', 'fra', 'fre', 'french'],
    'ar': ['ar', 'ara', 'arabic'], 'ru': ['ru', 'rus', 'russian'],
    'pt': ['pt', 'por', 'portuguese'], 'de': ['de', 'deu', 'ger', 'german'],
    'it': ['it', 'ita', 'italian'], 'tr': ['tr', 'tur', 'turkish'],
    'zh': ['zh', 'zho', 'chi', 'chinese', 'mandarin'], 'id': ['id', 'ind', 'indonesian'],
    'th': ['th', 'tha', 'thai'], 'ur': ['ur', 'urd', 'urdu'],
  };
  static String code(String raw) {
    final value = raw.toLowerCase().trim().split(RegExp('[-_]')).first;
    for (final entry in aliases.entries) {
      if (entry.value.contains(value) || names[entry.key]?.toLowerCase() == value) return entry.key;
    }
    const iso = {'mar':'mr','pan':'pa','guj':'gu'};
    if (iso.containsKey(value)) return iso[value]!;
    return '';
  }
  static List<String> detect(String metadata) => aliases.entries.where((entry) =>
    entry.value.any((name) => RegExp('(^|[^a-z])${RegExp.escape(name)}([^a-z]|\$)',
      caseSensitive: false).hasMatch(metadata))).map((e) => e.key).toList();
}

class MayaCatalogProvider {
  final String host, home;
  final bool rendered;
  const MayaCatalogProvider(this.host, this.home, {this.rendered = false});
  Uri get origin => Uri.https(host);
  Uri pageUri(MayaCatalogKind kind, String query, int page) {
    if (host == 'multimovieshd.com') return origin.replace(
      path: query.isNotEmpty ? '/search' : kind == MayaCatalogKind.movies ? '/movies' : home,
      queryParameters: {if(query.isNotEmpty) 'q':query, if(page>1) 'page':'$page'});
    if (host == 'cinegram.tv') return query.isNotEmpty
      ? origin.replace(path: '/index.php', queryParameters: {'menu': 'search', 'query': query, if (page > 1) 'page': '$page'})
      : origin.replace(path: kind == MayaCatalogKind.all ? home :
          '/${kind == MayaCatalogKind.movies ? "movies" : "tv-shows"}${page > 1 ? "/date/$page" : ""}');
    if (host == '9xflix.review') return query.isNotEmpty
      ? origin.replace(path: '/m/search.html', queryParameters: {'q': query, if (page > 1) 'page': '$page'})
      : origin.replace(path: kind == MayaCatalogKind.series ? '/m/web-series/' : page > 1 ? '/m/page/$page/' : home);
    if (host == 'cinemalux.motorcycles') return origin.replace(
      path: query.isNotEmpty ? '/' : kind == MayaCatalogKind.movies ? '/genre/movies/${page>1?'page/$page/':''}' :
        kind == MayaCatalogKind.series ? '/genre/series/${page>1?'page/$page/':''}' : page>1?'/page/$page/':home,
      queryParameters: query.isNotEmpty ? {'s': query} : null);
    if (host == '7reels.cc') return origin.replace(path: query.isNotEmpty ? '/search' : kind == MayaCatalogKind.movies ? '/movies' : kind == MayaCatalogKind.series ? '/series' : home, queryParameters: query.isNotEmpty ? {'q': query} : null);
    if (host == 'nightflix.st') return origin.replace(
      path: query.isNotEmpty ? '/search' : kind == MayaCatalogKind.movies ? '/movies' : kind == MayaCatalogKind.series ? '/tv' : home,
      queryParameters: query.isNotEmpty ? {'q': query} : null);
    return origin.replace(path: home);
  }
}

class MayaCatalogProviders {
  static const sevenServers = ['VidEasy','VidFast','AdRock','VidBolt','VidSrc','VidLink'];
  static const all = <MayaCatalogProvider>[
    MayaCatalogProvider('multimovieshd.com', '/'),
    MayaCatalogProvider('cinegram.tv', '/home'),
    MayaCatalogProvider('cinemalux.motorcycles', '/'),
    MayaCatalogProvider('9xflix.review', '/m/'),
    MayaCatalogProvider('nightflix.st', '/', rendered: true),
    MayaCatalogProvider('7reels.cc', '/', rendered: true),
    MayaCatalogProvider('net11.cc', '/home'),
    MayaCatalogProvider('ghostflix.st', '/'),
  ];
  static MayaCatalogProvider? forUri(Uri uri) {
    if (uri.scheme != 'https' || uri.port != 443 || uri.userInfo.isNotEmpty || uri.hasFragment) return null;
    for (final source in all) {
      if (MayaCatalogSource.siteHost(source.host) == MayaCatalogSource.siteHost(uri.host)) return source;
    }
    return null;
  }
  static bool downloadPreview(Uri uri) =>
      MayaCatalogSource.siteHost(uri.host) == 'cinemalux.courses' && isTitle(uri);

  static List<String> downloadQualities(String label) =>
      RegExp(r'\b(?:\d{3,4}p|[248]k)\b',caseSensitive:false).allMatches(label)
          .map((m) => m[0]!.toLowerCase()).toSet().toList();

  static List<String> downloadSizes(String label) =>
      RegExp(r'\b\d+(?:[.,]\d+)?\s*(?:GB|MB|GiB|MiB)\b',caseSensitive:false).allMatches(label)
          .map((m) => m[0]!.toUpperCase()).toSet().toList();

  static bool isTitle(Uri? uri) {
    if (uri == null || forUri(uri) == null) return false;
    final p = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (p.any((s) => s == '.' || s == '..') || p.length < 2) return false;
    switch (MayaCatalogSource.siteHost(uri.host)) {
      case 'multimovieshd.com':
        return p.length == 3 && p.first == 'movie' && (int.tryParse(p[1])??0)>0 &&
          RegExp(r'^[a-zA-Z0-9_-]+
        return (p.length==2 || p.length==3 && p[2]=='watch') && const {'movie','tv'}.contains(p[0]) && (int.tryParse(p[1])??0)>0;
      case '9xflix.review':
        return p.length == 2 && p[0] == 'm' && !p[1].contains('.') &&
          !const {'page', 'web-series', 'hindi-movies', 'dual-audio', 'adult-movies', 'hindi-dubbed', 'privacy-policy', 'dmca', 'contact-us', 'how-to-download-from-9xflix', 'epic-collections'}.contains(p[1]);
      case 'cinegram.tv':
        return p.length == 2 && const {'movie', 'tv'}.contains(p[0]) && RegExp(r'^\d+-[^/]+$').hasMatch(p[1]);
      case 'nightflix.st':
        return (p.length == 2 && const {'movie', 'tv'}.contains(p[0]) && int.tryParse(p[1]) != null) ||
          (p.length == 3 && p[0] == 'watch' && const {'movie', 'tv'}.contains(p[1]) && int.tryParse(p[2]) != null);
      case _ghostHost:
        if (p.length == 6 && p[2] == 'season' && p[4] == 'episode') {
          return const {'tv','series','show','shows'}.contains(p.first) &&
              (int.tryParse(p[3]) ?? 0) > 0 && (int.tryParse(p[5]) ?? 0) > 0;
        }
        return const {'movie','movies','series','tv','watch','show','shows','anime'}.contains(p.first)
            && p.length <= 5 && !const {'genre','page','category','search'}.contains(p[1]);
      case 'cinemalux.courses':
        return p.length == 2 && const {'movies', 'series', 'tvshows', 'episodes'}.contains(p[0]);
      default:
        return const {'movie', 'movies', 'series', 'tv', 'watch', 'show', 'shows'}.contains(p[0]) && p.length <= 5;
    }
  }
  static MayaCatalogKind kind(Uri uri) => (uri.host == _ghostHost && RegExp(r'/(?:shows?|series)/').hasMatch(uri.path)) || uri.path.contains('/tv') || uri.path.contains('/series/') ||
      uri.path.contains('/episodes/') || RegExp(r'-s\d{1,2}(?:-|/|$)').hasMatch(uri.path)
      ? MayaCatalogKind.series : MayaCatalogKind.movies;
  static Uri playbackPage(Uri source) {
    if(source.host=='7reels.cc' && source.pathSegments.length==2)return source.replace(path:'${source.path}/watch');
    if (source.host == 'nightflix.st' && !source.path.startsWith('/watch/')) {
      return source.replace(path: '/watch${source.path}');
    }
    return source;
  }
  static String _name(dom.Element link, dom.Element? card) {
    final heading = card?.querySelector('.entry-title, h3, h2, h5');
    final image = link.querySelector('img');
    return _clean(heading?.text ?? link.attributes['title'] ?? link.attributes['aria-label'] ?? image?.attributes['alt'] ?? link.text)
      .replaceFirst(RegExp(r'\s+(?:online free|online HD|poster|background)\s*$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^watch\s+', caseSensitive: false), '');
  }
  static MayaCatalogPage parsePage(String source, Uri uri, {MayaCatalogKind kind = MayaCatalogKind.all, int page = 1}) {
    final doc = html.parse(source);
    if (uri.host == _ghostHost) return _ghostPage(doc,uri,kind,page);
    final found = <String, MayaCatalogTitle>{};
    final cards = doc.querySelectorAll(MayaCatalogSource.siteHost(uri.host) == 'cinemalux.courses' ? 'article.item, .result-item' :
      uri.host == '9xflix.review' ? '.imag' : 'a[href]');
    for (final card in cards) {
      final link = card.localName == 'a' ? card : card.querySelector('.entry-title a[href], h3 a[href], a[href]');
      if (link == null) continue;
      final raw = Uri.tryParse(link.attributes['href'] ?? '');
      if (raw == null) continue;
      final target = uri.resolveUri(raw);
      if (!isTitle(target) || !MayaCatalogSource.sameOrigin(target, uri)) continue;
      final itemKind = uri.host == '9xflix.review' && card.querySelector('.category-web-series') != null
        ? MayaCatalogKind.series : MayaCatalogProviders.kind(target);
      if (kind != MayaCatalogKind.all && kind != itemKind) continue;
      final images = card.querySelectorAll('img');
      if (images.isEmpty) continue;
      final image = images.firstWhere((i) => (i.attributes['alt'] ?? '').contains('poster'), orElse: () => images.first);
      final name = _name(link, card);
      if (name.isEmpty || const {'Watch Now', 'Play', 'Watch'}.contains(name)) continue;
      final cine = uri.host=='cinegram.tv';
      final year = RegExp(r'\b(?:19|20)\d{2}\b').firstMatch((cine ? card.querySelectorAll('p').map((e)=>_clean(e.text)).join(' ') : _clean(card.text)) + ' ' + name)?.group(0) ?? '';
      final metadata = _clean(card.querySelector('.language,.audio,.poster-audio,[data-language]')?.text);
      final suffix = uri.host == '9xflix.review' && year.isNotEmpty ? name.substring(name.indexOf(year) + year.length) : '';
      found.putIfAbsent(target.toString(), () => MayaCatalogTitle(uri: target, title: name,
        poster: _imageUri(image.attributes['data-src'] ?? image.attributes['src'], uri), year: year,
        rating: _clean((cine ? card.querySelector('.fa-star')?.parent?.text : null) ?? card.querySelector('.rating')?.text), kind: itemKind,
        languages: MayaContentLanguage.detect('$metadata $suffix')));
    }
    if (found.isEmpty && !source.contains('No results') && !source.contains('Nothing Found') &&
        !source.contains('No movies found') && !source.contains('No shows found')) {
      throw const MayaCatalogException('This part of the library is temporarily unavailable.');
    }
    final next = doc.querySelector('a[rel="next"], .pagination .next a, .pagination a.next, a.next.page-numbers');
    final cineNext = const {'cinegram.tv','multimovieshd.com'}.contains(uri.host) && doc.querySelectorAll('a[href]').any((a) {
      final raw = Uri.tryParse(a.attributes['href']??'');
      if (raw == null) return false;
      final address = uri.resolveUri(raw);
      return MayaCatalogSource.sameOrigin(address,uri) && (address.path == '/movies/date/${page+1}' ||
          address.path == '/tv-shows/date/${page+1}' ||
          (address.path == uri.path && address.queryParameters['page']=='${page+1}'));
    });
    return MayaCatalogPage(items: found.values.toList(), page: page,
      nextPage: next == null && !cineNext ? null : page + 1);
  }
  static Uri? publicMediaUri(String? raw, Uri base) {
    if (raw == null || raw.isEmpty || raw.contains(RegExp(r'[\r\n\x00]'))) return null;
    final uri = base.resolve(raw);
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443 ||
        !uri.host.contains('.') || RegExp(r'^[\d.]+$').hasMatch(uri.host) ||
        uri.host.endsWith('.local') || uri.host.endsWith('.internal') || uri.host.endsWith('.localhost') || uri.hasFragment) return null;
    return uri;
  }
  static bool direct(Uri uri) => RegExp(r'\.(?:m3u8|mp4|mkv|webm|m4v)$', caseSensitive: false).hasMatch(uri.path);
  static MayaCatalogDetail? _nineDetail(dom.Document doc, Uri uri, String heading) {
    final body = doc.querySelector('.entry.clearfix,.entry-content,article .entry,.post .entry') ?? doc.body;
    if (body == null) return null;
    final lines = StringBuffer();
    void walk(dom.Node node) {
      if (node is dom.Text) { lines.write(node.data); return; }
      if (node is! dom.Element) return;
      if (const {'script','style','nav','aside','form','noscript'}.contains(node.localName)) return;
      final block = const {'br','div','p','li','h1','h2','h3','h4','section','tr'}.contains(node.localName);
      if (block) lines.writeln();
      for (final child in node.nodes) { walk(child); }
      if (block) lines.writeln();
    }
    walk(body);
    final raw = lines.toString().replaceAll('\u00a0',' ').split(
      RegExp(r'You May Also Like|Leave a Reply|Related Posts',caseSensitive:false)).first;
    String field(String key) {
      final pattern = RegExp(r'^[ \t]*(?:' + key + r')[ \t]*:[ \t]*([^\r\n]+)',multiLine:true,caseSensitive:false);
      final value = _clean(pattern.firstMatch(raw)?.group(1));
      return value;
    }
    final language = field('Languages?|Audio Languages?');
    final quality = field('(?:Movie |Video )?Quality');
    final title = field('Title|Series Name|Movie Name');
    final release = field('Released? Date');
    final rating = field('IMDB Ratings?');
    final genre = field('Genres?');
    final runtime = field('Runtime|Duration|Run Time');
    final plot = _clean(RegExp(r'(?:Movie |Series )?Plot\s*:\s*([\s\S]*?)(?=Please use VLC|$)',
        caseSensitive:false).firstMatch(raw)?.group(1));
    final poster = _imageUri(doc.querySelector('meta[property="og:image"]')?.attributes['content'] ??
        body.querySelector('img[data-src]')?.attributes['data-src'] ??
        body.querySelector('img[src]')?.attributes['src'],uri);
    final options = <({int? season,int? episode,MayaCatalogDownload file})>[];
    final episodes = <String,MayaCatalogEpisode>{};
    final seen = <Uri>{};
    final resolution = RegExp(r'\b(?:\d{3,4}p|4k)\b',caseSensitive:false);
    for (final anchor in body.querySelectorAll('h2,h3,h4,a[href]')) {
      if (anchor.localName != 'a') {
        if (RegExp('You May Also Like|Related Posts|Leave a Reply',caseSensitive:false).hasMatch(anchor.text)) break;
        continue;
      }
      final label = _clean(anchor.text);
      if (label.length > 110 || RegExp(r'\b(?:trailer|sample|screenshots?)\b',caseSensitive:false).hasMatch(label)) continue;
      final ep = RegExp(r'\bS(\d{1,3})\s*E(\d{1,4})\b',caseSensitive:false).firstMatch(label);
      if (ep == null && !resolution.hasMatch(label) &&
          !RegExp(r'^\s*(?:direct )?download(?: link)?\s*$',caseSensitive:false).hasMatch(label)) continue;
      final href = anchor.attributes['href'];
      if (href == null || Uri.tryParse(href) == null) continue;
      final target = publicMediaUri(href,uri);
      if (target == null || (target.host == uri.host && !direct(target)) || isTitle(target) || !seen.add(target) ||
          RegExp(r'\.(?:zip|rar|7z|apk)$',caseSensitive:false).hasMatch(target.path)) continue;
      final season = int.tryParse(ep?.group(1) ?? '');
      final number = int.tryParse(ep?.group(2) ?? '');
      if (season != null && number != null) {
        final page = uri.replace(queryParameters:{'season':'$season','episode':'$number'});
        episodes.putIfAbsent(page.toString(),()=>MayaCatalogEpisode(uri:page,season:season,
          number:number,title:ep!.group(0)!,poster:poster));
      }
      options.add((season:season,episode:number,file:MayaCatalogDownload(label,target)));
    }
    if (options.isEmpty && quality.isEmpty && language.isEmpty) return null;
    if (options.isEmpty && body.querySelector('video,iframe[src]') != null) return null;
    final seasons = episodes.values.map((e)=>e.season).toSet().toList()..sort();
    final season = int.tryParse(uri.queryParameters['season'] ?? '') ?? (seasons.isEmpty ? 1 : seasons.last);
    final numbers = episodes.values.where((e)=>e.season == season).map((e)=>e.number).toList()..sort();
    final episode = int.tryParse(uri.queryParameters['episode'] ?? '') ?? (numbers.isEmpty ? null : numbers.first);
    final files = options.where((o)=>episodes.isEmpty ? episode == null :
        o.season == season && o.episode == episode).map((o)=>o.file).toList();
    final facts = <String,String>{
      'IMDb':rating, 'Release date':release, 'Genres':genre, 'Director':field('Directors?'),
      'Creator':field('Creators?'), 'Writers':field('Writers?'), 'Cast':field('Stars|Cast'),
      'Format':quality, 'Plot':plot,
    }..removeWhere((key,value)=>value.isEmpty);
    return MayaCatalogDetail(
      title:MayaCatalogTitle(uri:uri,title:title.isEmpty ? heading : title,poster:poster,
        year:RegExp(r'\b(?:19|20)\d{2}\b').firstMatch('$heading $release')?.group(0) ?? '',
        kind:episodes.isEmpty ? kind(uri) : MayaCatalogKind.series,rating:rating,
        languages:MayaContentLanguage.detect(language.isEmpty ? heading : language)),
      language:language,quality:quality,runtime:runtime,genres:genre,overview:plot,backdrop:poster,
      publishedFacts:facts,episodes:episodes.values.toList(),seasons:seasons,selectedSeason:season,
      downloads:files,browserPlayback:false,
    );
  }
  static MayaCatalogDetail parseDetail(String source, Uri uri) {
    final doc = html.parse(source);
    if (uri.host == _ghostHost) return _ghostDetail(doc,uri);
    String meta(String name) => doc.querySelector('meta[property="$name"]')?.attributes['content'] ?? '';
    final cine = uri.host=='cinegram.tv';
    final tags = cine ? doc.querySelectorAll('.movspan').map((e)=>_clean(e.text)).toList() : <String>[];
    String tag(String pattern) => tags.firstWhere((t)=>RegExp(pattern,caseSensitive:false).hasMatch(t),orElse:()=>'');
    final heading = (cine ? doc.querySelector('.ploting h1')?.text : null) ?? doc.querySelector('h1.entry-title,.data h1,h1:not(.text-logo),main h1')?.text;
    final title = _clean(heading ?? meta('og:title')).replaceFirst(RegExp(r'\s*[-|]\s*(?:Cinegram|Nightflix|Ghostflix|9xflix|Cinema\s*Lux).*$', caseSensitive: false), '');
    if (title.isEmpty) throw const MayaCatalogException('Title details are unavailable. Please retry.');
    if (uri.host == '9xflix.review') {
      final nine = _nineDetail(doc,uri,title);
      if (nine != null) return nine;
    }
    final content = doc.querySelector('.entry-content,.entry.clearfix,.wp-content,.sbox,.videodetails,main') ?? doc.body;
    final text = _clean(content?.text);
    final languageLabels = doc.querySelectorAll('.custom-links p,.language,.audio,.cinejoy-badge-audio,a[href*="/search-language/"]').map((e) => _clean(e.text)).join(' ');
    final explicit = RegExp(r'Languages?\s*:\s*([^\n<]{1,110})', caseSensitive: false).firstMatch(source)?.group(1) ?? '';
    final languages = MayaContentLanguage.detect('$languageLabels $explicit ${uri.host=='9xflix.review'?title:''}');
    final year = cine && tags.isNotEmpty ? tag(r'^(19|20)\d{2}$') :
        RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(title + ' ' + text)?.group(0) ?? '';
    final servers = <MayaCatalogServer>[];
    final downloads = <MayaCatalogDownload>[];
    final episodes = <MayaCatalogEpisode>[];
    final seen = <String>{};
    void addDownload(String label, Uri target) {
      if (!downloads.any((d) => d.uri == target)) downloads.add(MayaCatalogDownload(label, target));
    }
    void addServer(Uri? target, {bool file = false}) {
      if (target == null || !seen.add(target.toString()) ||
          RegExp(r'youtube|youtu\.be|doubleclick|googletag|facebook|telegram|t\.me').hasMatch(target.host)) return;
      servers.add(MayaCatalogServer(servers.length, 'Source ${servers.length + 1}', target, direct: direct(target)));
      if (file || (direct(target) && !target.path.endsWith('.m3u8'))) addDownload('Video ${downloads.length + 1}', target);
    }
    for (final node in doc.querySelectorAll('video[src],video source[src],iframe[src]:not(#trailerIframeUnique),[data-embed]')) {
      addServer(publicMediaUri(node.attributes['src'] ?? node.attributes['data-embed'], uri));
    }
    if (uri.host == '7reels.cc') {
      final labels = doc.querySelectorAll('button:not([disabled]):not([aria-disabled="true"])')
          .map((b) => _clean(b.text).toLowerCase()).toList();
      final options = <MayaCatalogServer>[];
      for (final i in [1,0,2,3,4,5]) {
        final name = sevenServers[i];
        if (labels.any((label) => label.startsWith(name.toLowerCase()))) {
          options.add(MayaCatalogServer(i, name, playbackPage(uri)));
        }
      }
      if (options.isNotEmpty) {
        servers.removeWhere((s) => !s.direct);
        servers.addAll(options);
      } else if (servers.length == 1 && servers.first.uri.host == 'vidfast.vc') {
        servers[0] = MayaCatalogServer(1, 'VidFast', servers.first.uri);
      }
    }
    final lux = downloadPreview(uri);
    if (lux) {
      // Read only this link and its own row, never another quality's size.
      for (final link in doc.querySelectorAll(
          '.links_table a[href],.download-links a[href],.download-box a[href],'
          '.wp-content a[href],.entry-content a[href],.entry.clearfix a[href],.custom-links a[href],'
          'a.download-button[href],a[download][href],'
          r'a[href$=".mp4"],a[href$=".mkv"],a[href$=".webm"],a[href$=".m4v"]')) {
        final href = link.attributes['href'];
        if (href == null || Uri.tryParse(href) == null) continue;
        final target = publicMediaUri(href, uri);
        if (target == null || target == uri || target.path.toLowerCase().endsWith('.m3u8')) continue;
        final own = _clean(link.text);
        var row = link.parent;
        while (row != null && row.localName != 'tr') { row = row.parent; }
        final context = _clean([
          own, link.attributes['title'], link.attributes['aria-label'],
          link.attributes['data-quality'], link.attributes['data-size'],
          if (row != null && row.querySelectorAll('a[href]').length == 1)
            row.querySelectorAll('th,td').map((cell) => cell.text).join(' '),
          if (direct(target)) target.pathSegments.last.replaceAll('_',' '),
        ].whereType<String>().join(' '));
        final qualities = downloadQualities(context);
        if (!direct(target) && !link.attributes.containsKey('download') &&
            !RegExp(r'\bdownload\b|S\d+E\d+', caseSensitive:false).hasMatch(context) &&
            (qualities.isEmpty || RegExp(r'\b(?:watch|play|stream|trailer)\b',caseSensitive:false).hasMatch(own))) continue;
        final parts = <String>[
          if (own.isNotEmpty) own,
          ...qualities.where((q) => !downloadQualities(own).contains(q)),
          ...downloadSizes(context).where((v) => !downloadSizes(own).contains(v)),
        ];
        final label = parts.isEmpty ? target.host : parts.join(' · ');
        final index = downloads.indexWhere((d) => d.uri == target);
        if (index < 0) {
          addDownload(label, target);
        } else if (qualities.isNotEmpty && downloadQualities(downloads[index].label).isEmpty) {
          downloads[index] = MayaCatalogDownload(label, target);
        }
      }
    }
    final selectedEpisode = int.tryParse(uri.queryParameters['episode'] ?? uri.queryParameters['e'] ?? '');
    final requestedSeason = int.tryParse(uri.queryParameters['season'] ?? uri.queryParameters['s'] ?? '');
    for (final anchor in lux ? const <dom.Element>[] : doc.querySelectorAll(r'.entry-content a[href],.entry.clearfix a[href],.custom-links a[href],.wp-content a[href],a.download-button[href],a[href$=".mp4"],a[href$=".mkv"]')) {
      final label = _clean(anchor.text);
      final target = publicMediaUri(anchor.attributes['href'], uri);
      if (target == null) continue;
      final ep = RegExp(r'S(\d{1,2})E(\d{1,3})', caseSensitive: false).firstMatch(label);
      if (ep != null && uri.host == '9xflix.review') {
        final season = int.parse(ep[1]!), number = int.parse(ep[2]!);
        episodes.add(MayaCatalogEpisode(uri: uri.replace(queryParameters: {'season':'$season','episode': '$number'}), season: season, number: number,
          title: label, poster: meta('og:image')));
        if (selectedEpisode != null && selectedEpisode != number) continue;
        if (requestedSeason != null && requestedSeason != season) continue;
      }
      if (RegExp(r'480p|720p|1080p|2160p|\bdownload\b|S\d+E\d+', caseSensitive: false).hasMatch(label) || direct(target)) {
        addDownload(label.isEmpty ? 'Video ${downloads.length + 1}' : label, target);
        addServer(target);
      }
    }
    // These are public outbound links encoded by the page's own quality buttons.
    for (final button in doc.querySelectorAll('.btn-quality-source[data-source]')) {
      try {
        final encoded = button.attributes['data-source']!.split('').reversed.join();
        final target = publicMediaUri(utf8.decode(base64Decode(base64.normalize(encoded))), uri);
        if (target == null) continue;
        final label = _clean(button.attributes['aria-label'] ?? button.text);
        addDownload(label, target); addServer(target);
      } catch (_) {}
    }
    episodes.sort((a, b) => b.number.compareTo(a.number));
    if(uri.host=='cinegram.tv') {
      for(final node in doc.querySelectorAll('.episode[data-season][data-episode]')) {
        final season=int.tryParse(node.attributes['data-season']??'')??0;
        final number=int.tryParse(node.attributes['data-episode']??'')??0;
        if(season<1 || number<1 || episodes.any((e)=>e.season==season && e.number==number))continue;
        final image=node.querySelector('img');
        final name=_clean(node.querySelector('.tv_episode_name center')?.text??node.attributes['title']??node.text)
          .replaceFirst(RegExp(r'^S\d+E\d+\s*[-–:]?\s*',caseSensitive:false),'');
        episodes.add(MayaCatalogEpisode(uri:uri.replace(queryParameters:{'season':'$season','episode':'$number'}),
          season:season,number:number,title:name.isEmpty?'Episode $number':name,
          poster:_imageUri(image?.attributes['data-src']??image?.attributes['src'],uri),overview:_clean(node.querySelector('p')?.text)));
      }
    }
    if(uri.host=='7reels.cc'){
      for(final node in doc.querySelectorAll('[data-maya-season][data-maya-episode]')){
        final season=int.tryParse(node.attributes['data-maya-season']??'')??0,number=int.tryParse(node.attributes['data-maya-episode']??'')??0;
        if(season<1||number<1)continue;
        final image=node.querySelector('img');
        episodes.add(MayaCatalogEpisode(uri:uri.replace(queryParameters:{'s':'$season','e':'$number'}),season:season,number:number,title:_clean(image?.attributes['alt']),poster:_imageUri(image?.attributes['src'],uri)));
      }
    }
    if(uri.host=='nightflix.st') {
      for(final node in doc.querySelectorAll('[data-maya-season][data-maya-episode]')) {
        final season=int.tryParse(node.attributes['data-maya-season']??'')??0;
        final number=int.tryParse(node.attributes['data-maya-episode']??'')??0;
        if(season<1 || number<1 || episodes.any((e)=>e.season==season && e.number==number))continue;
        episodes.add(MayaCatalogEpisode(uri:uri.replace(queryParameters:{'season':'$season','episode':'$number'}),
          season:season,number:number,title:_clean(node.querySelector('h4')?.text),
          poster:_imageUri(node.querySelector('img')?.attributes['src'],uri),overview:_clean(node.querySelector('p.line-clamp-2')?.text)));
      }
    }
    if (uri.host == 'nightflix.st') {
      servers.clear();
      for (var i = 0; i < 4; i++) { servers.add(MayaCatalogServer(i, 'Source ${i + 1}', playbackPage(uri))); }
    }
    final seasons = episodes.map((e) => e.season).toSet().toList()..sort();
    if(uri.host=='nightflix.st'||uri.host=='7reels.cc') {
      for(final node in doc.querySelectorAll('[data-maya-season-option]')) {
        final season=int.tryParse(node.attributes['data-maya-season-option']??'')??0;
        if(season>0 && !seasons.contains(season))seasons.add(season);
      }
      seasons.sort();
    }
    final selectedSeason=int.tryParse(uri.queryParameters['season']??uri.queryParameters['s']??'')??(seasons.isEmpty?1:seasons.first);
    final image = uri.host=='7reels.cc'?_first(doc.querySelectorAll('img').where((e)=>e.attributes['alt']==title)):doc.querySelector('.poster img,.movie-poster img,.entry-content img,.entry.clearfix img');
    final poster = _imageUri(image?.attributes['data-src'] ?? image?.attributes['src'] ?? meta('og:image'), uri);
    final multi = uri.host == 'multimovieshd.com';
    String field(String selector) {
      final element = doc.querySelector(selector);
      return _clean(element?.attributes['content'] ?? element?.text);
    }
    final genres = multi ? doc.querySelectorAll('[itemprop="genre"],.genres a,a[href*="/genre/"]').map((e)=>_clean(e.attributes['content'] ?? e.text)).where((s)=>s.isNotEmpty).toSet().join(' · ') : cine ? doc.querySelectorAll('.movspan a[href*="/genres/"]').map((e)=>_clean(e.text)).toSet().join(' · ') : '';
    final runtime = multi ? field('[itemprop="duration"],.runtime,.duration') : cine ? tag(r'^\d+\s*(?:min|m|minutes?)$') : '';
    final rating = multi ? field('[itemprop="ratingValue"],.rating-value,.vote-average') : cine ? _clean(doc.querySelector('[itemprop="ratingValue"]')?.text) : '';
    return MayaCatalogDetail(title: MayaCatalogTitle(uri: uri, title: title, poster: poster, year: year,rating:rating,
      kind: episodes.isNotEmpty ? MayaCatalogKind.series : kind(uri), languages: languages),
      genres:genres,runtime:runtime,
      overview: _clean((cine ? doc.querySelector('.ploting p')?.text : null) ?? doc.querySelector('.wp-content p,.description,.entry-content p,.entry.clearfix p')?.text ??
        doc.querySelector('meta[name="description"]')?.attributes['content'] ?? (multi ? meta('og:description') : '')), backdrop: poster,
      language: languages.map((code) => MayaContentLanguage.names[code]).join(' · '),
      quality: cine && tags.isNotEmpty ? tag(r'^(?:HD|SD|FHD|UHD|4K|CAM|HDTC|HDRip|\d{3,4}p)$') : _clean(doc.querySelector('.quality-value,.featu')?.text),
      episodes: episodes.where((e)=>e.season==selectedSeason || uri.host=='9xflix.review').toList(), seasons: seasons,
      selectedSeason:uri.host=='9xflix.review' && requestedSeason==null && seasons.isNotEmpty?seasons.last:selectedSeason,
      servers: servers, downloads: lux ? downloads.where((d) =>
          !d.uri.path.toLowerCase().endsWith('.m3u8') && d.uri != uri).toList() : downloads,
      externalId:uri.host=='nightflix.st'?uri.pathSegments.last:uri.host=='7reels.cc'?uri.pathSegments[1]:uri.host=='cinegram.tv'?(doc.querySelector('.episode[data-tmdbid]')?.attributes['data-tmdbid']??
        RegExp(r'''["']t["']\s*:\s*["'](\d+)["']''').firstMatch(source)?.group(1)??''):'',
      browserPlayback: (uri.host == '7reels.cc' && servers.any((s) => !s.direct)) || uri.host == 'nightflix.st' || doc.querySelector('video,.video-play-button,iframe[src]:not(#trailerIframeUnique)') != null);
  }
}

extension MayaCinegramListing on MayaCatalogRepository {
  Future<MayaCatalogPage> cinegramPage(MayaCatalogKind kind,{String query='',int page=1}) async {
    final provider=MayaCatalogProviders.forUri(Uri.https('cinegram.tv'))!;
    final listing=await this._providerPage(provider,kind,query,page);
    this._rememberFeed(listing.items);
    return listing;
  }
}

extension _MayaCatalogFederation on MayaCatalogRepository {
  Future<MayaCatalogPage> _providerPage(MayaCatalogProvider provider, MayaCatalogKind kind, String query, int page) async {
    if (provider.host == _ghostHost) {
      return _ghostIndex.load(provider.origin,kind,query,page,
        (address) => _get(address,expectedOrigin:provider.origin));
    }
    if (provider.host == 'cinegram.tv' && kind==MayaCatalogKind.all && query.isEmpty) {
      final sections = await Future.wait([MayaCatalogKind.movies,MayaCatalogKind.series,
          if(page==1) MayaCatalogKind.all].map((section) async {
        try {
          final address = provider.pageUri(section,'',page);
          final source = await _get(address,expectedOrigin:provider.origin).timeout(const Duration(seconds:7));
          return MayaCatalogProviders.parsePage(source,address,kind:section,page:page);
        } on Exception { return null; }
      }));
      final found = sections.whereType<MayaCatalogPage>().toList();
      if (found.isEmpty) throw const MayaCatalogException('Cinegram could not load this page.');
      final unique = <String,MayaCatalogTitle>{};
      for (var i=0; found.any((part)=>i<part.items.length);i++) {
        for (final part in found) {
          if(i>=part.items.length) continue;
          final item=part.items[i];
          unique.putIfAbsent(item.uri.path,()=>item);
        }
      }
      return MayaCatalogPage(items:unique.values.toList(),page:page,
          nextPage:found.any((p)=>p.nextPage!=null)?page+1:null);
    }
    final uri = provider.pageUri(kind, query, page);
    var document = await _get(uri, expectedOrigin: provider.origin);
    try { return MayaCatalogProviders.parsePage(document, _redirectedUri(uri), kind: kind, page: page); }
    catch (_) {
      if (!provider.rendered || MayaCatalogRepository.renderDocument == null) rethrow;
      document = await MayaCatalogRepository.renderDocument!(uri);
      return MayaCatalogProviders.parsePage(document, _redirectedUri(uri), kind: kind, page: page);
    }
  }
  Future<MayaCatalogDetail> _providerDetail(Uri uri, {bool renderPlayback = false}) async {
    final provider = MayaCatalogProviders.forUri(uri)!;
    final renderer=MayaCatalogRepository.renderDocument;
    final page=MayaCatalogSource.canonicalUri(
      (provider.host=='nightflix.st' || provider.host=='7reels.cc') ? MayaCatalogProviders.playbackPage(uri) : uri,
    );
    String source;
    // These SPAs need their public rendered DOM; a failed preliminary HTTP
    // request must not prevent the normal WebView session from loading them.
    if(provider.rendered&&renderer!=null){
      MayaCatalogRepository.diagnostics?.call(uri.host,'rendered metadata');
      source=await renderer(page);
    }else{
      try{source=await _get(uri,expectedOrigin:provider.origin);}
      catch(_){
        // The confirmed Ghostflix access refusal is never retried by swapping
        // clients. Other supported pages may perform ordinary JS rendering.
        if(renderer==null||uri.host=='ghostflix.st')rethrow;
        MayaCatalogRepository.diagnostics?.call(uri.host,'public DOM metadata fallback');
        source=await renderer(page);
      }
    }
    if (provider.host == _ghostHost && renderer != null && _ghostNeedsRender(source)) {
      // Only a successful, public JS document is eligible for rendering.
      try {
        final rendered = await renderer(page).timeout(const Duration(seconds: 9));
        final detail = MayaCatalogProviders.parseDetail(rendered,_redirectedUri(uri));
        if (detail.browserPlayback || detail.servers.isNotEmpty || detail.episodes.isNotEmpty) return detail;
      } on Exception {
        // Keep the original poster, release date and external ID for matching.
      }
    }
    return MayaCatalogProviders.parseDetail(source, _redirectedUri(uri));
  }
  Future<MayaCatalogPage> _federated(Uri uri) async {
    final kind = uri.queryParameters['type'] == 'tv' ? MayaCatalogKind.series : uri.queryParameters['type'] == 'movie' ? MayaCatalogKind.movies : MayaCatalogKind.all;
    final query = uri.queryParameters['q'] ?? '';
    final page = int.tryParse(uri.queryParameters['page'] ?? '') ?? 1;
    final additional = discoveryProviders.where((source) =>
        page == 1 || !const {'net11.cc','nightflix.st'}.contains(source.host));
    if (additional.isEmpty) return _readPrimaryPage(uri);
    Future<MayaCatalogPage?> optionalPage(Future<MayaCatalogPage> request) async {
      try {
        return await request.timeout(const Duration(seconds: 8));
      } catch (_) {
        return null;
      }
    }
    final primary = _readPrimaryPage(uri);
    final otherPages = Future.wait(additional.map((source) =>
        optionalPage(_providerPage(source, kind, query, page))));
    // When browsing further, retry a failed main page instead of silently
    // advancing past its titles because a secondary catalog answered.
    final primaryPage = requirePlaybackEvidence && page > 1
        ? await primary : await optionalPage(primary);
    final results = [primaryPage, ...await otherPages].whereType<MayaCatalogPage>().toList();
    if (results.isEmpty) throw const MayaCatalogException('The library is unavailable. Pull down to retry.');
    final mixed = <MayaCatalogTitle>[];
    final ids = <String>{};
    for (var index = 0; results.any((p) => index < p.items.length); index++) {
      for (final result in results) {
        if (index < result.items.length && ids.add(result.items[index].uri.toString())) mixed.add(result.items[index]);
      }
    }
    if (query.isEmpty && page == 1 && persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('maya_catalog_seen_v2');
        final seen = Map<String, dynamic>.from(jsonDecode(raw ?? '{}') as Map);
        final baseline = raw == null;
        for (final item in mixed) { seen.putIfAbsent(item.uri.toString(), () => baseline ? 0 : now().millisecondsSinceEpoch); }
        final positions = {for (var i = 0; i < mixed.length; i++) mixed[i].uri.toString(): i};
        mixed.sort((a, b) {
          final order = (seen[b.uri.toString()] as num).compareTo(seen[a.uri.toString()] as num);
          return order == 0 ? positions[a.uri.toString()]!.compareTo(positions[b.uri.toString()]!) : order;
        });
        while (seen.length > 2000) { seen.remove(seen.keys.first); }
        await prefs.setString('maya_catalog_seen_v2', jsonEncode(seen));
      } catch (_) {}
    }
    return MayaCatalogPage(items: mixed, page: page,
      nextPage: primaryPage?.nextPage ?? (results.any((p) => p.nextPage != null) ? page + 1 : null),
      refreshedHosts: {for (final title in mixed) MayaCatalogSource.siteHost(title.uri.host)},
      stale: results.every((p) => p.stale));
  }
  Future<MayaCatalogPage> _languagePage(MayaCatalogPage page, String language) async {
    final code = MayaContentLanguage.code(language);
    if (code.isEmpty) return page;
    final found = <MayaCatalogTitle>[];
    final unknown = page.items.where((t) => t.languages.isEmpty && t.uri.host != 'nightflix.st').take(10);
    final checked = await Future.wait(unknown.map((item) async {
      try {
        final details = await detail(item.uri).timeout(const Duration(seconds: 10));
        final languages = details.title.languages.isNotEmpty ? details.title.languages : MayaContentLanguage.detect(details.language);
        return MapEntry(item.uri.toString(), languages);
      } catch (_) { return MapEntry(item.uri.toString(), <String>[]); }
    }));
    final verified = Map.fromEntries(checked);
    for (final item in page.items) {
      if(item.languages.contains(code)){found.add(item);continue;}
      final languages=verified[item.uri.toString()];
      if(languages?.contains(code)==true)found.add(item.withMetadata(languages: languages!));
    }
    return MayaCatalogPage(items: found, page: page.page, nextPage: page.nextPage, stale: page.stale,
      refreshedHosts: page.refreshedHosts);
  }
}
).hasMatch(p[2]);
      case '7reels.cc':
        return (p.length==2 || p.length==3 && p[2]=='watch') && const {'movie','tv'}.contains(p[0]) && (int.tryParse(p[1])??0)>0;
      case '9xflix.review':
        return p.length == 2 && p[0] == 'm' && !p[1].contains('.') &&
          !const {'page', 'web-series', 'hindi-movies', 'dual-audio', 'adult-movies', 'hindi-dubbed', 'privacy-policy', 'dmca', 'contact-us', 'how-to-download-from-9xflix', 'epic-collections'}.contains(p[1]);
      case 'cinegram.tv':
        return p.length == 2 && const {'movie', 'tv'}.contains(p[0]) && RegExp(r'^\d+-[^/]+$').hasMatch(p[1]);
      case 'nightflix.st':
        return (p.length == 2 && const {'movie', 'tv'}.contains(p[0]) && int.tryParse(p[1]) != null) ||
          (p.length == 3 && p[0] == 'watch' && const {'movie', 'tv'}.contains(p[1]) && int.tryParse(p[2]) != null);
      case _ghostHost:
        if (p.length == 6 && p[2] == 'season' && p[4] == 'episode') {
          return const {'tv','series','show','shows'}.contains(p.first) &&
              (int.tryParse(p[3]) ?? 0) > 0 && (int.tryParse(p[5]) ?? 0) > 0;
        }
        return const {'movie','movies','series','tv','watch','show','shows','anime'}.contains(p.first)
            && p.length <= 5 && !const {'genre','page','category','search'}.contains(p[1]);
      case 'cinemalux.courses':
        return p.length == 2 && const {'movies', 'series', 'tvshows', 'episodes'}.contains(p[0]);
      default:
        return const {'movie', 'movies', 'series', 'tv', 'watch', 'show', 'shows'}.contains(p[0]) && p.length <= 5;
    }
  }
  static MayaCatalogKind kind(Uri uri) => (uri.host == _ghostHost && RegExp(r'/(?:shows?|series)/').hasMatch(uri.path)) || uri.path.contains('/tv') || uri.path.contains('/series/') ||
      uri.path.contains('/episodes/') || RegExp(r'-s\d{1,2}(?:-|/|$)').hasMatch(uri.path)
      ? MayaCatalogKind.series : MayaCatalogKind.movies;
  static Uri playbackPage(Uri source) {
    if(source.host=='7reels.cc' && source.pathSegments.length==2)return source.replace(path:'${source.path}/watch');
    if (source.host == 'nightflix.st' && !source.path.startsWith('/watch/')) {
      return source.replace(path: '/watch${source.path}');
    }
    return source;
  }
  static String _name(dom.Element link, dom.Element? card) {
    final heading = card?.querySelector('.entry-title, h3, h2, h5');
    final image = link.querySelector('img');
    return _clean(heading?.text ?? link.attributes['title'] ?? link.attributes['aria-label'] ?? image?.attributes['alt'] ?? link.text)
      .replaceFirst(RegExp(r'\s+(?:online free|online HD|poster|background)\s*$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'^watch\s+', caseSensitive: false), '');
  }
  static MayaCatalogPage parsePage(String source, Uri uri, {MayaCatalogKind kind = MayaCatalogKind.all, int page = 1}) {
    final doc = html.parse(source);
    if (uri.host == _ghostHost) return _ghostPage(doc,uri,kind,page);
    final found = <String, MayaCatalogTitle>{};
    final cards = doc.querySelectorAll(MayaCatalogSource.siteHost(uri.host) == 'cinemalux.courses' ? 'article.item, .result-item' :
      uri.host == '9xflix.review' ? '.imag' : 'a[href]');
    for (final card in cards) {
      final link = card.localName == 'a' ? card : card.querySelector('.entry-title a[href], h3 a[href], a[href]');
      if (link == null) continue;
      final raw = Uri.tryParse(link.attributes['href'] ?? '');
      if (raw == null) continue;
      final target = uri.resolveUri(raw);
      if (!isTitle(target) || !MayaCatalogSource.sameOrigin(target, uri)) continue;
      final itemKind = uri.host == '9xflix.review' && card.querySelector('.category-web-series') != null
        ? MayaCatalogKind.series : MayaCatalogProviders.kind(target);
      if (kind != MayaCatalogKind.all && kind != itemKind) continue;
      final images = card.querySelectorAll('img');
      if (images.isEmpty) continue;
      final image = images.firstWhere((i) => (i.attributes['alt'] ?? '').contains('poster'), orElse: () => images.first);
      final name = _name(link, card);
      if (name.isEmpty || const {'Watch Now', 'Play', 'Watch'}.contains(name)) continue;
      final cine = uri.host=='cinegram.tv';
      final year = RegExp(r'\b(?:19|20)\d{2}\b').firstMatch((cine ? card.querySelectorAll('p').map((e)=>_clean(e.text)).join(' ') : _clean(card.text)) + ' ' + name)?.group(0) ?? '';
      final metadata = _clean(card.querySelector('.language,.audio,.poster-audio,[data-language]')?.text);
      final suffix = uri.host == '9xflix.review' && year.isNotEmpty ? name.substring(name.indexOf(year) + year.length) : '';
      found.putIfAbsent(target.toString(), () => MayaCatalogTitle(uri: target, title: name,
        poster: _imageUri(image.attributes['data-src'] ?? image.attributes['src'], uri), year: year,
        rating: _clean((cine ? card.querySelector('.fa-star')?.parent?.text : null) ?? card.querySelector('.rating')?.text), kind: itemKind,
        languages: MayaContentLanguage.detect('$metadata $suffix')));
    }
    if (found.isEmpty && !source.contains('No results') && !source.contains('Nothing Found') &&
        !source.contains('No movies found') && !source.contains('No shows found')) {
      throw const MayaCatalogException('This part of the library is temporarily unavailable.');
    }
    final next = doc.querySelector('a[rel="next"], .pagination .next a, .pagination a.next, a.next.page-numbers');
    final cineNext = uri.host=='cinegram.tv' && doc.querySelectorAll('a[href]').any((a) {
      final raw = Uri.tryParse(a.attributes['href']??'');
      if (raw == null) return false;
      final address = uri.resolveUri(raw);
      return MayaCatalogSource.sameOrigin(address,uri) && (address.path == '/movies/date/${page+1}' ||
          address.path == '/tv-shows/date/${page+1}' ||
          (address.path == uri.path && address.queryParameters['page']=='${page+1}'));
    });
    return MayaCatalogPage(items: found.values.toList(), page: page,
      nextPage: next == null && !cineNext ? null : page + 1);
  }
  static Uri? publicMediaUri(String? raw, Uri base) {
    if (raw == null || raw.isEmpty || raw.contains(RegExp(r'[\r\n\x00]'))) return null;
    final uri = base.resolve(raw);
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443 ||
        !uri.host.contains('.') || RegExp(r'^[\d.]+$').hasMatch(uri.host) ||
        uri.host.endsWith('.local') || uri.host.endsWith('.internal') || uri.host.endsWith('.localhost') || uri.hasFragment) return null;
    return uri;
  }
  static bool direct(Uri uri) => RegExp(r'\.(?:m3u8|mp4|mkv|webm|m4v)$', caseSensitive: false).hasMatch(uri.path);
  static MayaCatalogDetail? _nineDetail(dom.Document doc, Uri uri, String heading) {
    final body = doc.querySelector('.entry.clearfix,.entry-content,article .entry,.post .entry') ?? doc.body;
    if (body == null) return null;
    final lines = StringBuffer();
    void walk(dom.Node node) {
      if (node is dom.Text) { lines.write(node.data); return; }
      if (node is! dom.Element) return;
      if (const {'script','style','nav','aside','form','noscript'}.contains(node.localName)) return;
      final block = const {'br','div','p','li','h1','h2','h3','h4','section','tr'}.contains(node.localName);
      if (block) lines.writeln();
      for (final child in node.nodes) { walk(child); }
      if (block) lines.writeln();
    }
    walk(body);
    final raw = lines.toString().replaceAll('\u00a0',' ').split(
      RegExp(r'You May Also Like|Leave a Reply|Related Posts',caseSensitive:false)).first;
    String field(String key) {
      final pattern = RegExp(r'^[ \t]*(?:' + key + r')[ \t]*:[ \t]*([^\r\n]+)',multiLine:true,caseSensitive:false);
      final value = _clean(pattern.firstMatch(raw)?.group(1));
      return value;
    }
    final language = field('Languages?|Audio Languages?');
    final quality = field('(?:Movie |Video )?Quality');
    final title = field('Title|Series Name|Movie Name');
    final release = field('Released? Date');
    final rating = field('IMDB Ratings?');
    final genre = field('Genres?');
    final runtime = field('Runtime|Duration|Run Time');
    final plot = _clean(RegExp(r'(?:Movie |Series )?Plot\s*:\s*([\s\S]*?)(?=Please use VLC|$)',
        caseSensitive:false).firstMatch(raw)?.group(1));
    final poster = _imageUri(doc.querySelector('meta[property="og:image"]')?.attributes['content'] ??
        body.querySelector('img[data-src]')?.attributes['data-src'] ??
        body.querySelector('img[src]')?.attributes['src'],uri);
    final options = <({int? season,int? episode,MayaCatalogDownload file})>[];
    final episodes = <String,MayaCatalogEpisode>{};
    final seen = <Uri>{};
    final resolution = RegExp(r'\b(?:\d{3,4}p|4k)\b',caseSensitive:false);
    for (final anchor in body.querySelectorAll('h2,h3,h4,a[href]')) {
      if (anchor.localName != 'a') {
        if (RegExp('You May Also Like|Related Posts|Leave a Reply',caseSensitive:false).hasMatch(anchor.text)) break;
        continue;
      }
      final label = _clean(anchor.text);
      if (label.length > 110 || RegExp(r'\b(?:trailer|sample|screenshots?)\b',caseSensitive:false).hasMatch(label)) continue;
      final ep = RegExp(r'\bS(\d{1,3})\s*E(\d{1,4})\b',caseSensitive:false).firstMatch(label);
      if (ep == null && !resolution.hasMatch(label) &&
          !RegExp(r'^\s*(?:direct )?download(?: link)?\s*$',caseSensitive:false).hasMatch(label)) continue;
      final href = anchor.attributes['href'];
      if (href == null || Uri.tryParse(href) == null) continue;
      final target = publicMediaUri(href,uri);
      if (target == null || (target.host == uri.host && !direct(target)) || isTitle(target) || !seen.add(target) ||
          RegExp(r'\.(?:zip|rar|7z|apk)$',caseSensitive:false).hasMatch(target.path)) continue;
      final season = int.tryParse(ep?.group(1) ?? '');
      final number = int.tryParse(ep?.group(2) ?? '');
      if (season != null && number != null) {
        final page = uri.replace(queryParameters:{'season':'$season','episode':'$number'});
        episodes.putIfAbsent(page.toString(),()=>MayaCatalogEpisode(uri:page,season:season,
          number:number,title:ep!.group(0)!,poster:poster));
      }
      options.add((season:season,episode:number,file:MayaCatalogDownload(label,target)));
    }
    if (options.isEmpty && quality.isEmpty && language.isEmpty) return null;
    if (options.isEmpty && body.querySelector('video,iframe[src]') != null) return null;
    final seasons = episodes.values.map((e)=>e.season).toSet().toList()..sort();
    final season = int.tryParse(uri.queryParameters['season'] ?? '') ?? (seasons.isEmpty ? 1 : seasons.last);
    final numbers = episodes.values.where((e)=>e.season == season).map((e)=>e.number).toList()..sort();
    final episode = int.tryParse(uri.queryParameters['episode'] ?? '') ?? (numbers.isEmpty ? null : numbers.first);
    final files = options.where((o)=>episodes.isEmpty ? episode == null :
        o.season == season && o.episode == episode).map((o)=>o.file).toList();
    final facts = <String,String>{
      'IMDb':rating, 'Release date':release, 'Genres':genre, 'Director':field('Directors?'),
      'Creator':field('Creators?'), 'Writers':field('Writers?'), 'Cast':field('Stars|Cast'),
      'Format':quality, 'Plot':plot,
    }..removeWhere((key,value)=>value.isEmpty);
    return MayaCatalogDetail(
      title:MayaCatalogTitle(uri:uri,title:title.isEmpty ? heading : title,poster:poster,
        year:RegExp(r'\b(?:19|20)\d{2}\b').firstMatch('$heading $release')?.group(0) ?? '',
        kind:episodes.isEmpty ? kind(uri) : MayaCatalogKind.series,rating:rating,
        languages:MayaContentLanguage.detect(language.isEmpty ? heading : language)),
      language:language,quality:quality,runtime:runtime,genres:genre,overview:plot,backdrop:poster,
      publishedFacts:facts,episodes:episodes.values.toList(),seasons:seasons,selectedSeason:season,
      downloads:files,browserPlayback:false,
    );
  }
  static MayaCatalogDetail parseDetail(String source, Uri uri) {
    final doc = html.parse(source);
    if (uri.host == _ghostHost) return _ghostDetail(doc,uri);
    String meta(String name) => doc.querySelector('meta[property="$name"]')?.attributes['content'] ?? '';
    final cine = uri.host=='cinegram.tv';
    final tags = cine ? doc.querySelectorAll('.movspan').map((e)=>_clean(e.text)).toList() : <String>[];
    String tag(String pattern) => tags.firstWhere((t)=>RegExp(pattern,caseSensitive:false).hasMatch(t),orElse:()=>'');
    final heading = (cine ? doc.querySelector('.ploting h1')?.text : null) ?? doc.querySelector('h1.entry-title,.data h1,h1:not(.text-logo),main h1')?.text;
    final title = _clean(heading ?? meta('og:title')).replaceFirst(RegExp(r'\s*[-|]\s*(?:Cinegram|Nightflix|Ghostflix|9xflix|Cinema\s*Lux).*$', caseSensitive: false), '');
    if (title.isEmpty) throw const MayaCatalogException('Title details are unavailable. Please retry.');
    if (uri.host == '9xflix.review') {
      final nine = _nineDetail(doc,uri,title);
      if (nine != null) return nine;
    }
    final content = doc.querySelector('.entry-content,.entry.clearfix,.wp-content,.sbox,.videodetails,main') ?? doc.body;
    final text = _clean(content?.text);
    final languageLabels = doc.querySelectorAll('.custom-links p,.language,.audio,.cinejoy-badge-audio,a[href*="/search-language/"]').map((e) => _clean(e.text)).join(' ');
    final explicit = RegExp(r'Languages?\s*:\s*([^\n<]{1,110})', caseSensitive: false).firstMatch(source)?.group(1) ?? '';
    final languages = MayaContentLanguage.detect('$languageLabels $explicit ${uri.host=='9xflix.review'?title:''}');
    final year = cine && tags.isNotEmpty ? tag(r'^(19|20)\d{2}$') :
        RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(title + ' ' + text)?.group(0) ?? '';
    final servers = <MayaCatalogServer>[];
    final downloads = <MayaCatalogDownload>[];
    final episodes = <MayaCatalogEpisode>[];
    final seen = <String>{};
    void addDownload(String label, Uri target) {
      if (!downloads.any((d) => d.uri == target)) downloads.add(MayaCatalogDownload(label, target));
    }
    void addServer(Uri? target, {bool file = false}) {
      if (target == null || !seen.add(target.toString()) ||
          RegExp(r'youtube|youtu\.be|doubleclick|googletag|facebook|telegram|t\.me').hasMatch(target.host)) return;
      servers.add(MayaCatalogServer(servers.length, 'Source ${servers.length + 1}', target, direct: direct(target)));
      if (file || (direct(target) && !target.path.endsWith('.m3u8'))) addDownload('Video ${downloads.length + 1}', target);
    }
    for (final node in doc.querySelectorAll('video[src],video source[src],iframe[src]:not(#trailerIframeUnique),[data-embed]')) {
      addServer(publicMediaUri(node.attributes['src'] ?? node.attributes['data-embed'], uri));
    }
    if (uri.host == '7reels.cc') {
      final labels = doc.querySelectorAll('button:not([disabled]):not([aria-disabled="true"])')
          .map((b) => _clean(b.text).toLowerCase()).toList();
      final options = <MayaCatalogServer>[];
      for (final i in [1,0,2,3,4,5]) {
        final name = sevenServers[i];
        if (labels.any((label) => label.startsWith(name.toLowerCase()))) {
          options.add(MayaCatalogServer(i, name, playbackPage(uri)));
        }
      }
      if (options.isNotEmpty) {
        servers.removeWhere((s) => !s.direct);
        servers.addAll(options);
      } else if (servers.length == 1 && servers.first.uri.host == 'vidfast.vc') {
        servers[0] = MayaCatalogServer(1, 'VidFast', servers.first.uri);
      }
    }
    final lux = downloadPreview(uri);
    if (lux) {
      // Read only this link and its own row, never another quality's size.
      for (final link in doc.querySelectorAll(
          '.links_table a[href],.download-links a[href],.download-box a[href],'
          '.wp-content a[href],.entry-content a[href],.entry.clearfix a[href],.custom-links a[href],'
          'a.download-button[href],a[download][href],'
          r'a[href$=".mp4"],a[href$=".mkv"],a[href$=".webm"],a[href$=".m4v"]')) {
        final href = link.attributes['href'];
        if (href == null || Uri.tryParse(href) == null) continue;
        final target = publicMediaUri(href, uri);
        if (target == null || target == uri || target.path.toLowerCase().endsWith('.m3u8')) continue;
        final own = _clean(link.text);
        var row = link.parent;
        while (row != null && row.localName != 'tr') { row = row.parent; }
        final context = _clean([
          own, link.attributes['title'], link.attributes['aria-label'],
          link.attributes['data-quality'], link.attributes['data-size'],
          if (row != null && row.querySelectorAll('a[href]').length == 1)
            row.querySelectorAll('th,td').map((cell) => cell.text).join(' '),
          if (direct(target)) target.pathSegments.last.replaceAll('_',' '),
        ].whereType<String>().join(' '));
        final qualities = downloadQualities(context);
        if (!direct(target) && !link.attributes.containsKey('download') &&
            !RegExp(r'\bdownload\b|S\d+E\d+', caseSensitive:false).hasMatch(context) &&
            (qualities.isEmpty || RegExp(r'\b(?:watch|play|stream|trailer)\b',caseSensitive:false).hasMatch(own))) continue;
        final parts = <String>[
          if (own.isNotEmpty) own,
          ...qualities.where((q) => !downloadQualities(own).contains(q)),
          ...downloadSizes(context).where((v) => !downloadSizes(own).contains(v)),
        ];
        final label = parts.isEmpty ? target.host : parts.join(' · ');
        final index = downloads.indexWhere((d) => d.uri == target);
        if (index < 0) {
          addDownload(label, target);
        } else if (qualities.isNotEmpty && downloadQualities(downloads[index].label).isEmpty) {
          downloads[index] = MayaCatalogDownload(label, target);
        }
      }
    }
    final selectedEpisode = int.tryParse(uri.queryParameters['episode'] ?? uri.queryParameters['e'] ?? '');
    final requestedSeason = int.tryParse(uri.queryParameters['season'] ?? uri.queryParameters['s'] ?? '');
    for (final anchor in lux ? const <dom.Element>[] : doc.querySelectorAll(r'.entry-content a[href],.entry.clearfix a[href],.custom-links a[href],.wp-content a[href],a.download-button[href],a[href$=".mp4"],a[href$=".mkv"]')) {
      final label = _clean(anchor.text);
      final target = publicMediaUri(anchor.attributes['href'], uri);
      if (target == null) continue;
      final ep = RegExp(r'S(\d{1,2})E(\d{1,3})', caseSensitive: false).firstMatch(label);
      if (ep != null && uri.host == '9xflix.review') {
        final season = int.parse(ep[1]!), number = int.parse(ep[2]!);
        episodes.add(MayaCatalogEpisode(uri: uri.replace(queryParameters: {'season':'$season','episode': '$number'}), season: season, number: number,
          title: label, poster: meta('og:image')));
        if (selectedEpisode != null && selectedEpisode != number) continue;
        if (requestedSeason != null && requestedSeason != season) continue;
      }
      if (RegExp(r'480p|720p|1080p|2160p|\bdownload\b|S\d+E\d+', caseSensitive: false).hasMatch(label) || direct(target)) {
        addDownload(label.isEmpty ? 'Video ${downloads.length + 1}' : label, target);
        addServer(target);
      }
    }
    // These are public outbound links encoded by the page's own quality buttons.
    for (final button in doc.querySelectorAll('.btn-quality-source[data-source]')) {
      try {
        final encoded = button.attributes['data-source']!.split('').reversed.join();
        final target = publicMediaUri(utf8.decode(base64Decode(base64.normalize(encoded))), uri);
        if (target == null) continue;
        final label = _clean(button.attributes['aria-label'] ?? button.text);
        addDownload(label, target); addServer(target);
      } catch (_) {}
    }
    episodes.sort((a, b) => b.number.compareTo(a.number));
    if(uri.host=='cinegram.tv') {
      for(final node in doc.querySelectorAll('.episode[data-season][data-episode]')) {
        final season=int.tryParse(node.attributes['data-season']??'')??0;
        final number=int.tryParse(node.attributes['data-episode']??'')??0;
        if(season<1 || number<1 || episodes.any((e)=>e.season==season && e.number==number))continue;
        final image=node.querySelector('img');
        final name=_clean(node.querySelector('.tv_episode_name center')?.text??node.attributes['title']??node.text)
          .replaceFirst(RegExp(r'^S\d+E\d+\s*[-–:]?\s*',caseSensitive:false),'');
        episodes.add(MayaCatalogEpisode(uri:uri.replace(queryParameters:{'season':'$season','episode':'$number'}),
          season:season,number:number,title:name.isEmpty?'Episode $number':name,
          poster:_imageUri(image?.attributes['data-src']??image?.attributes['src'],uri),overview:_clean(node.querySelector('p')?.text)));
      }
    }
    if(uri.host=='7reels.cc'){
      for(final node in doc.querySelectorAll('[data-maya-season][data-maya-episode]')){
        final season=int.tryParse(node.attributes['data-maya-season']??'')??0,number=int.tryParse(node.attributes['data-maya-episode']??'')??0;
        if(season<1||number<1)continue;
        final image=node.querySelector('img');
        episodes.add(MayaCatalogEpisode(uri:uri.replace(queryParameters:{'s':'$season','e':'$number'}),season:season,number:number,title:_clean(image?.attributes['alt']),poster:_imageUri(image?.attributes['src'],uri)));
      }
    }
    if(uri.host=='nightflix.st') {
      for(final node in doc.querySelectorAll('[data-maya-season][data-maya-episode]')) {
        final season=int.tryParse(node.attributes['data-maya-season']??'')??0;
        final number=int.tryParse(node.attributes['data-maya-episode']??'')??0;
        if(season<1 || number<1 || episodes.any((e)=>e.season==season && e.number==number))continue;
        episodes.add(MayaCatalogEpisode(uri:uri.replace(queryParameters:{'season':'$season','episode':'$number'}),
          season:season,number:number,title:_clean(node.querySelector('h4')?.text),
          poster:_imageUri(node.querySelector('img')?.attributes['src'],uri),overview:_clean(node.querySelector('p.line-clamp-2')?.text)));
      }
    }
    if (uri.host == 'nightflix.st') {
      servers.clear();
      for (var i = 0; i < 4; i++) { servers.add(MayaCatalogServer(i, 'Source ${i + 1}', playbackPage(uri))); }
    }
    final seasons = episodes.map((e) => e.season).toSet().toList()..sort();
    if(uri.host=='nightflix.st'||uri.host=='7reels.cc') {
      for(final node in doc.querySelectorAll('[data-maya-season-option]')) {
        final season=int.tryParse(node.attributes['data-maya-season-option']??'')??0;
        if(season>0 && !seasons.contains(season))seasons.add(season);
      }
      seasons.sort();
    }
    final selectedSeason=int.tryParse(uri.queryParameters['season']??uri.queryParameters['s']??'')??(seasons.isEmpty?1:seasons.first);
    final image = uri.host=='7reels.cc'?_first(doc.querySelectorAll('img').where((e)=>e.attributes['alt']==title)):doc.querySelector('.poster img,.movie-poster img,.entry-content img,.entry.clearfix img');
    final poster = _imageUri(image?.attributes['data-src'] ?? image?.attributes['src'] ?? meta('og:image'), uri);
    final genres = cine ? doc.querySelectorAll('.movspan a[href*="/genres/"]').map((e)=>_clean(e.text)).toSet().join(' · ') : '';
    final runtime = cine ? tag(r'^\d+\s*(?:min|m|minutes?)$') : '';
    final rating = cine ? _clean(doc.querySelector('[itemprop="ratingValue"]')?.text) : '';
    return MayaCatalogDetail(title: MayaCatalogTitle(uri: uri, title: title, poster: poster, year: year,rating:rating,
      kind: episodes.isNotEmpty ? MayaCatalogKind.series : kind(uri), languages: languages),
      genres:genres,runtime:runtime,
      overview: _clean((cine ? doc.querySelector('.ploting p')?.text : null) ?? doc.querySelector('.wp-content p,.description,.entry-content p,.entry.clearfix p')?.text ??
        doc.querySelector('meta[name="description"]')?.attributes['content']), backdrop: poster,
      language: languages.map((code) => MayaContentLanguage.names[code]).join(' · '),
      quality: cine && tags.isNotEmpty ? tag(r'^(?:HD|SD|FHD|UHD|4K|CAM|HDTC|HDRip|\d{3,4}p)$') : _clean(doc.querySelector('.quality-value,.featu')?.text),
      episodes: episodes.where((e)=>e.season==selectedSeason || uri.host=='9xflix.review').toList(), seasons: seasons,
      selectedSeason:uri.host=='9xflix.review' && requestedSeason==null && seasons.isNotEmpty?seasons.last:selectedSeason,
      servers: servers, downloads: lux ? downloads.where((d) =>
          !d.uri.path.toLowerCase().endsWith('.m3u8') && d.uri != uri).toList() : downloads,
      externalId:uri.host=='nightflix.st'?uri.pathSegments.last:uri.host=='7reels.cc'?uri.pathSegments[1]:uri.host=='cinegram.tv'?(doc.querySelector('.episode[data-tmdbid]')?.attributes['data-tmdbid']??
        RegExp(r'''["']t["']\s*:\s*["'](\d+)["']''').firstMatch(source)?.group(1)??''):'',
      browserPlayback: (uri.host == '7reels.cc' && servers.any((s) => !s.direct)) || uri.host == 'nightflix.st' || doc.querySelector('video,.video-play-button,iframe[src]:not(#trailerIframeUnique)') != null);
  }
}

extension MayaCinegramListing on MayaCatalogRepository {
  Future<MayaCatalogPage> cinegramPage(MayaCatalogKind kind,{String query='',int page=1}) async {
    final provider=MayaCatalogProviders.forUri(Uri.https('cinegram.tv'))!;
    final listing=await this._providerPage(provider,kind,query,page);
    this._rememberFeed(listing.items);
    return listing;
  }
}

extension _MayaCatalogFederation on MayaCatalogRepository {
  Future<MayaCatalogPage> _providerPage(MayaCatalogProvider provider, MayaCatalogKind kind, String query, int page) async {
    if (provider.host == _ghostHost) {
      return _ghostIndex.load(provider.origin,kind,query,page,
        (address) => _get(address,expectedOrigin:provider.origin));
    }
    if (provider.host == 'cinegram.tv' && kind==MayaCatalogKind.all && query.isEmpty) {
      final sections = await Future.wait([MayaCatalogKind.movies,MayaCatalogKind.series,
          if(page==1) MayaCatalogKind.all].map((section) async {
        try {
          final address = provider.pageUri(section,'',page);
          final source = await _get(address,expectedOrigin:provider.origin).timeout(const Duration(seconds:7));
          return MayaCatalogProviders.parsePage(source,address,kind:section,page:page);
        } on Exception { return null; }
      }));
      final found = sections.whereType<MayaCatalogPage>().toList();
      if (found.isEmpty) throw const MayaCatalogException('Cinegram could not load this page.');
      final unique = <String,MayaCatalogTitle>{};
      for (var i=0; found.any((part)=>i<part.items.length);i++) {
        for (final part in found) {
          if(i>=part.items.length) continue;
          final item=part.items[i];
          unique.putIfAbsent(item.uri.path,()=>item);
        }
      }
      return MayaCatalogPage(items:unique.values.toList(),page:page,
          nextPage:found.any((p)=>p.nextPage!=null)?page+1:null);
    }
    final uri = provider.pageUri(kind, query, page);
    var document = await _get(uri, expectedOrigin: provider.origin);
    try { return MayaCatalogProviders.parsePage(document, _redirectedUri(uri), kind: kind, page: page); }
    catch (_) {
      if (!provider.rendered || MayaCatalogRepository.renderDocument == null) rethrow;
      document = await MayaCatalogRepository.renderDocument!(uri);
      return MayaCatalogProviders.parsePage(document, _redirectedUri(uri), kind: kind, page: page);
    }
  }
  Future<MayaCatalogDetail> _providerDetail(Uri uri, {bool renderPlayback = false}) async {
    final provider = MayaCatalogProviders.forUri(uri)!;
    final renderer=MayaCatalogRepository.renderDocument;
    final page=MayaCatalogSource.canonicalUri(
      (provider.host=='nightflix.st' || provider.host=='7reels.cc') ? MayaCatalogProviders.playbackPage(uri) : uri,
    );
    String source;
    // These SPAs need their public rendered DOM; a failed preliminary HTTP
    // request must not prevent the normal WebView session from loading them.
    if(provider.rendered&&renderer!=null){
      MayaCatalogRepository.diagnostics?.call(uri.host,'rendered metadata');
      source=await renderer(page);
    }else{
      try{source=await _get(uri,expectedOrigin:provider.origin);}
      catch(_){
        // The confirmed Ghostflix access refusal is never retried by swapping
        // clients. Other supported pages may perform ordinary JS rendering.
        if(renderer==null||uri.host=='ghostflix.st')rethrow;
        MayaCatalogRepository.diagnostics?.call(uri.host,'public DOM metadata fallback');
        source=await renderer(page);
      }
    }
    if (provider.host == _ghostHost && renderer != null && _ghostNeedsRender(source)) {
      // Only a successful, public JS document is eligible for rendering.
      try {
        final rendered = await renderer(page).timeout(const Duration(seconds: 9));
        final detail = MayaCatalogProviders.parseDetail(rendered,_redirectedUri(uri));
        if (detail.browserPlayback || detail.servers.isNotEmpty || detail.episodes.isNotEmpty) return detail;
      } on Exception {
        // Keep the original poster, release date and external ID for matching.
      }
    }
    return MayaCatalogProviders.parseDetail(source, _redirectedUri(uri));
  }
  Future<MayaCatalogPage> _federated(Uri uri) async {
    final kind = uri.queryParameters['type'] == 'tv' ? MayaCatalogKind.series : uri.queryParameters['type'] == 'movie' ? MayaCatalogKind.movies : MayaCatalogKind.all;
    final query = uri.queryParameters['q'] ?? '';
    final page = int.tryParse(uri.queryParameters['page'] ?? '') ?? 1;
    final additional = discoveryProviders.where((source) =>
        page == 1 || !const {'net11.cc','nightflix.st'}.contains(source.host));
    if (additional.isEmpty) return _readPrimaryPage(uri);
    Future<MayaCatalogPage?> optionalPage(Future<MayaCatalogPage> request) async {
      try {
        return await request.timeout(const Duration(seconds: 8));
      } catch (_) {
        return null;
      }
    }
    final primary = _readPrimaryPage(uri);
    final otherPages = Future.wait(additional.map((source) =>
        optionalPage(_providerPage(source, kind, query, page))));
    // When browsing further, retry a failed main page instead of silently
    // advancing past its titles because a secondary catalog answered.
    final primaryPage = requirePlaybackEvidence && page > 1
        ? await primary : await optionalPage(primary);
    final results = [primaryPage, ...await otherPages].whereType<MayaCatalogPage>().toList();
    if (results.isEmpty) throw const MayaCatalogException('The library is unavailable. Pull down to retry.');
    final mixed = <MayaCatalogTitle>[];
    final ids = <String>{};
    for (var index = 0; results.any((p) => index < p.items.length); index++) {
      for (final result in results) {
        if (index < result.items.length && ids.add(result.items[index].uri.toString())) mixed.add(result.items[index]);
      }
    }
    if (query.isEmpty && page == 1 && persist) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('maya_catalog_seen_v2');
        final seen = Map<String, dynamic>.from(jsonDecode(raw ?? '{}') as Map);
        final baseline = raw == null;
        for (final item in mixed) { seen.putIfAbsent(item.uri.toString(), () => baseline ? 0 : now().millisecondsSinceEpoch); }
        final positions = {for (var i = 0; i < mixed.length; i++) mixed[i].uri.toString(): i};
        mixed.sort((a, b) {
          final order = (seen[b.uri.toString()] as num).compareTo(seen[a.uri.toString()] as num);
          return order == 0 ? positions[a.uri.toString()]!.compareTo(positions[b.uri.toString()]!) : order;
        });
        while (seen.length > 2000) { seen.remove(seen.keys.first); }
        await prefs.setString('maya_catalog_seen_v2', jsonEncode(seen));
      } catch (_) {}
    }
    return MayaCatalogPage(items: mixed, page: page,
      nextPage: primaryPage?.nextPage ?? (results.any((p) => p.nextPage != null) ? page + 1 : null),
      refreshedHosts: {for (final title in mixed) MayaCatalogSource.siteHost(title.uri.host)},
      stale: results.every((p) => p.stale));
  }
  Future<MayaCatalogPage> _languagePage(MayaCatalogPage page, String language) async {
    final code = MayaContentLanguage.code(language);
    if (code.isEmpty) return page;
    final found = <MayaCatalogTitle>[];
    final unknown = page.items.where((t) => t.languages.isEmpty && t.uri.host != 'nightflix.st').take(10);
    final checked = await Future.wait(unknown.map((item) async {
      try {
        final details = await detail(item.uri).timeout(const Duration(seconds: 10));
        final languages = details.title.languages.isNotEmpty ? details.title.languages : MayaContentLanguage.detect(details.language);
        return MapEntry(item.uri.toString(), languages);
      } catch (_) { return MapEntry(item.uri.toString(), <String>[]); }
    }));
    final verified = Map.fromEntries(checked);
    for (final item in page.items) {
      if(item.languages.contains(code)){found.add(item);continue;}
      final languages=verified[item.uri.toString()];
      if(languages?.contains(code)==true)found.add(item.withMetadata(languages: languages!));
    }
    return MayaCatalogPage(items: found, page: page.page, nextPage: page.nextPage, stale: page.stale,
      refreshedHosts: page.refreshedHosts);
  }
}
