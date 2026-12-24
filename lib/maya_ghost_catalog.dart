part of 'maya_catalog_data.dart';

const _ghostHost = 'ghostflix.st';

Uri? _ghostUrl(Uri base, String? raw) {
  if (raw == null || raw.trim().isEmpty || raw.startsWith('#')) return null;
  try { return MayaCatalogProviders.publicMediaUri(raw.trim(),base); }
  on FormatException { return null; }
}

bool _ghostRestricted(dom.Element element) {
  final label = [element.attributes['data-rating'],element.attributes['aria-label'],
    element.attributes['href'],element.text].join(' ');
  return RegExp(r'\b(?:adult|xxx|nc-17)\b|18\+',caseSensitive:false).hasMatch(label);
}

List<Uri> _ghostMore(dom.Document doc,Uri base) {
  final pages = <Uri>{};
  for (final link in doc.querySelectorAll(
    'a[rel="next"],link[rel="next"],.pagination a[href],a.next[href],nav a[href],header a[href]')) {
    final uri = _ghostUrl(base,link.attributes['href']);
    if (uri == null || !MayaCatalogSource.sameOrigin(uri,base) || uri == base ||
        _ghostRestricted(link) || MayaCatalogProviders.isTitle(uri)) continue;
    if (RegExp(r'^/(?:movies?|tv|series|shows?|anime|animation|asian-drama|platforms/\d+/(?:movie|tv))/?$').hasMatch(uri.path) ||
        (uri.path == base.path && (link.attributes['rel']=='next' || link.classes.contains('next') ||
        uri.queryParameters.containsKey('page'))) || RegExp(r'^/page/\d+/?$').hasMatch(uri.path)) pages.add(uri);
  }
  return pages.toList();
}

// Only visit actual navigation URLs on the catalog origin. A refused page
// is never retried in a webview. Each query consumes one page at a time.
class _GhostIndex {
  final _paths = <String,List<Uri>>{};
  final _pending = <Uri,Future<String>>{};
  Future<MayaCatalogPage> load(Uri origin,MayaCatalogKind kind,String query,int page,
      Future<String> Function(Uri) read) async {
    final key = kind.name + '|' + query.toLowerCase();
    if (!_paths.containsKey(key) && _paths.length >= 24) _paths.remove(_paths.keys.first);
    final path = _paths.putIfAbsent(key,()=>[origin.replace(path:'/')]);
    if (page < 1 || page > path.length) return MayaCatalogPage(items:const [],page:page);
    final uri = path[page-1];
    var htmlText = await _pending.putIfAbsent(uri,()=>read(uri).whenComplete((){_pending.remove(uri);}));
    final renderer = MayaCatalogRepository.renderDocument;
    if (renderer != null && _ghostNeedsRender(htmlText) &&
        html.parse(htmlText).querySelector('a[href*="/movie/"],a[href*="/tv/"]') == null) {
      htmlText = await renderer(uri).timeout(const Duration(seconds:7));
    }
    final doc = html.parse(htmlText);
    if (_ghostDenied(doc)) throw const MayaCatalogException('GhostFlix catalog unavailable.');
    final parsed = _ghostPage(doc,uri,kind,page);
    if (page == 1 && path.length > 1) path.removeRange(1,path.length);
    for (final next in _ghostMore(doc,uri)) {
      if (!path.contains(next)) path.add(next);
    }
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w)=>w.isNotEmpty);
    final matches = parsed.items.where((t)=>words.every((word)=>(t.title.toLowerCase()+' '+t.year).contains(word)));
    return MayaCatalogPage(items:matches.toList(),page:page,nextPage:page<path.length?page+1:null);
  }
}

final _ghostRating = RegExp(r',\s*rated\s+(\d{1,2}(?:\.\d+)?)(?:/10)?\s*$',caseSensitive:false);
String _ghostName(String value) => _clean(value.replaceFirst(_ghostRating,''));

bool _ghostDenied(dom.Document doc) {
  final heading = doc.querySelectorAll('title,h1').map((e)=>e.text).join(' ');
  return RegExp(r'access denied|forbidden|you have been blocked|attention required.*cloudflare|verify you are human|just a moment|captcha|sign in required|not available in your region',caseSensitive:false).hasMatch(heading) ||
    doc.querySelector('input[type="password"],.cf-turnstile,.g-recaptcha,[data-sitekey]')!=null;
}

bool _ghostNeedsRender(String source) {
  final doc=html.parse(source);
  if (_ghostDenied(doc)) return false;
  for (final el in doc.querySelectorAll('video[src],video source[src],iframe[src],meta[property="og:video"],a[download]')) {
    final raw = (el.attributes['src'] ?? el.attributes['content'] ?? el.attributes['href'] ?? '').trim();
    if (raw.isNotEmpty && !raw.startsWith('#') && !raw.startsWith('about:') &&
        !raw.startsWith('blob:') && !raw.startsWith('data:')) return false;
  }
  return doc.querySelector('#root,#__next,#app,[data-reactroot],script[type="module"][src]')!=null;
}

MayaCatalogPage _ghostPage(dom.Document doc,Uri base,MayaCatalogKind kind,int page) {
  final titles = <Uri,MayaCatalogTitle>{};
  for (final link in doc.querySelectorAll('a[href]')) {
    final uri = _ghostUrl(base,link.attributes['href']);
    if (uri == null || uri.host != _ghostHost || !MayaCatalogProviders.isTitle(uri) ||
        _ghostRestricted(link)) continue;
    final image = link.querySelector('img');
    final name = _ghostName(link.querySelector('.title,h2,h3,h4,h5')?.text ??
      link.attributes['title'] ?? image?.attributes['alt'] ?? link.attributes['aria-label'] ?? link.text);
    if (name.isEmpty || name.length>240 || RegExp(r'^(play|watch)( now)?$',caseSensitive:false).hasMatch(name)) continue;
    final poster = _imageUri(image?.attributes['data-src'] ?? image?.attributes['src'] ??
      link.attributes['data-poster'],base);
    if (titles.containsKey(uri) && (titles[uri]!.poster.isNotEmpty || poster.isEmpty)) continue;
    final itemKind = MayaCatalogProviders.kind(uri);
    final anime = uri.path.startsWith('/anime/') || base.path.startsWith('/anime');
    final tags = _clean(link.attributes['data-language'] ?? link.querySelector('.language,.audio')?.text);
    titles[uri] = MayaCatalogTitle(uri:uri,title:name,poster:poster,kind:itemKind,isAnime:anime,
      year:RegExp(r'\b(?:19|20)\d{2}\b').firstMatch([link.attributes['data-year'],
          link.querySelector('time')?.attributes['datetime'],link.text,name].join(' '))?.group(0) ?? '',
      rating:_clean(link.querySelector('.rating')?.text),languages:MayaContentLanguage.detect(tags));
  }
  final more = _ghostMore(doc,base);
  if (titles.isEmpty && more.isEmpty) throw const MayaCatalogException('GhostFlix catalog is unavailable.');
  return MayaCatalogPage(items:titles.values.where((t)=>kind==MayaCatalogKind.all ||
    t.kind==kind || (kind==MayaCatalogKind.anime && t.isAnime)).toList(),
    page:page,nextPage:more.isEmpty?null:page+1);
}

// Follow only a published Watch link for this exact movie or episode.
Uri? _ghostWatchLink(dom.Document doc, Uri page) {
  final path = page.path.replaceFirst(RegExp(r'/+$'), '');
  if (page.host != _ghostHost || path.startsWith('/watch/') ||
      !RegExp(r'^/(movie|movies|tv|series|shows?)/[a-zA-Z0-9_-]+(/season/[1-9]\d*/episode/[1-9]\d*)?$').hasMatch(path)) return null;
  for (final el in doc.querySelectorAll('a[href],button[data-href],button[data-url]')) {
    if (_ghostRestricted(el) || el.attributes.containsKey('disabled') ||
        el.attributes['aria-disabled'] == 'true' || el.classes.contains('trailer')) continue;
    final target = _ghostUrl(page,el.attributes['href'] ?? el.attributes['data-href'] ?? el.attributes['data-url']);
    if (target == null || !MayaCatalogSource.sameOrigin(target,page) ||
        target.path.replaceFirst(RegExp(r'/+$'), '') != '/watch$path') continue;
    if (target.queryParametersAll.entries.any((e) =>
        !const {'season','episode','s','e'}.contains(e.key) || e.value.length != 1 ||
        !RegExp(r'^[1-9]\d*$').hasMatch(e.value.single))) continue;
    if (const ['season','episode','s','e'].any((k) =>
        page.queryParameters[k] != target.queryParameters[k])) continue;
    return target;
  }
  return null;
}

MayaCatalogDetail _ghostDetail(dom.Document doc,Uri page) {
  String meta(String property)=>_clean(doc.querySelector('meta[property="$property"]')?.attributes['content']);
  String label(String css)=>_clean(doc.querySelector(css)?.text);
  if (_ghostDenied(doc)) throw const MayaCatalogException('GhostFlix denied access.');
  // Only accept structured metadata for this title, never a recommended item.
  final heading = _clean(doc.querySelector('main h1,h1,.movie-title')?.text);
  final publishedTitle = heading.isEmpty ? meta('og:title') : heading;
  Map schema = const {};
  for (final script in doc.querySelectorAll('script[type="application/ld+json"]')) {
    try {
      final row = jsonDecode(script.text);
      if (row is! Map || !const {'Movie','TVSeries','TVEpisode'}.contains(row['@type'])) continue;
      final name = _clean(_value(row['name']));
      if (name.isEmpty || (publishedTitle.isNotEmpty &&
          MayaCatalogLibrary.name(name) != MayaCatalogLibrary.name(_ghostName(publishedTitle)
              .replaceFirst(RegExp(r'\s*[-|]\s*Ghostflix.*$',caseSensitive:false),'')))) continue;
      schema = row;
      break;
    } on FormatException { continue; }
  }
  final title = _ghostName(publishedTitle.isEmpty ? _value(schema['name']) : publishedTitle)
      .replaceFirst(RegExp(r'\s*[-|]\s*Ghostflix.*$',caseSensitive:false),'');
  if (title.isEmpty || RegExp(r'access denied|forbidden|verify you are human',caseSensitive:false).hasMatch(title)) {
    throw const MayaCatalogException('GhostFlix title unavailable.');
  }
  final art = schema['image'];
  final img = doc.querySelector('.poster img,main img[itemprop="image"]');
  var poster = '';
  for (final value in [doc.querySelector('video[poster]')?.attributes['poster'],
      img?.attributes['data-src'], meta('og:image'), img?.attributes['src'],
      doc.querySelector('meta[name="twitter:image"]')?.attributes['content'],
      if (art is String) art, if (art is Map) _value(art['url']),
      if (art is List && art.isNotEmpty) _value(art.first)]) {
    if (value == null || value.isEmpty || value.startsWith('data:')) continue;
    try { poster = _imageUri(value,page); } on FormatException { continue; }
    if (poster.isNotEmpty) break;
  }
  final qualities = <String>{};
  final files = <Uri,MayaCatalogDownload>{};
  final servers = <Uri,MayaCatalogServer>{};
  final episodes = <Uri,MayaCatalogEpisode>{};
  final languages = <String>{};
  void language(String? value) {
    final text = _clean(value);
    if (text.isNotEmpty) languages.add(text);
  }
  for (final el in doc.querySelectorAll('.audio-language,.languages,.language,[itemprop="inLanguage"],video[lang],video source[srclang]')) {
    if (!_ghostRestricted(el)) language(el.attributes['content'] ?? el.attributes['srclang'] ?? el.attributes['lang'] ?? el.text);
  }
  final inLanguage = schema['inLanguage'];
  for (final item in inLanguage is List ? inLanguage : [inLanguage]) {
    if (item is String) language(item);
    if (item is Map && item['name'] is String) language(item['name'] as String);
  }
  for (final audio in doc.querySelectorAll('video track[kind="audio"],[data-audio-language]')) {
    language(audio.attributes['data-audio-language'] ?? audio.attributes['label'] ?? audio.attributes['srclang']);
  }
  final quality = label('.quality-value,.quality,[itemprop="videoQuality"]');
  if (quality.isNotEmpty) qualities.add(quality);
  void add(String? url,dom.Element? el) {
    final uri = _ghostUrl(page,url);
    if (uri==null || uri==page ||
        RegExp(r'(^|[/_.-])(trailer|sample|ads?|preroll)([/_.-]|$)',caseSensitive:false).hasMatch(uri.path)) return;
    final attrs = el?.attributes;
    final previous = servers[uri];
    final tag = _clean([attrs?['label'],attrs?['data-quality'],attrs?['res'],el?.text,previous?.name].whereType<String>().join(' '));
    final quality = RegExp(r'\b(?:\d{3,4}p?|4k|8k)\b',caseSensitive:false).firstMatch(tag)?.group(0);
    final resolution = quality==null ? '' : int.tryParse(quality)==null ? quality : quality+'p';
    if (resolution.isNotEmpty) qualities.add(resolution);
    final size = uri.path.toLowerCase().endsWith('.m3u8') ? null : RegExp(r'\b\d+(?:[.,]\d+)?\s*(?:MB|GB|MiB|GiB)\b',caseSensitive:false)
        .firstMatch(_clean([attrs?['data-size'], attrs?['data-filesize'], tag].whereType<String>().join(' ')))?.group(0);
    final name = [if(resolution.isNotEmpty)resolution,if(size!=null)size].join(' · ');
    final direct = previous?.direct == true || MayaCatalogProviders.direct(uri) || el?.localName=='source' || el?.localName=='video' || el?.localName=='meta';
    final display = name.isEmpty ? (previous?.name ?? 'Source '+(servers.length+1).toString()) : name;
    servers[uri]=MayaCatalogServer(previous?.index ?? servers.length,display,uri,direct:direct);
    if ((files.containsKey(uri) || MayaCatalogProviders.direct(uri) || el?.localName=='a') && !uri.path.toLowerCase().endsWith('.m3u8')) {
      files[uri]=MayaCatalogDownload(display,uri);
    }
  }
  for(final el in doc.querySelectorAll('video[src],video[data-src],video source[src],video source[data-src],a[download][href],a.download-button[href]')) {
    if (_ghostRestricted(el) || el.classes.contains('trailer')) continue;
    for (final key in const ['src','data-src','href']) {
      add(el.attributes[key],el);
    }
  }
  for(final el in doc.querySelectorAll('meta[property="og:video"],meta[property="og:video:url"],meta[property="og:video:secure_url"]')) {
    add(el.attributes['content'],el);
  }
  for (final el in doc.querySelectorAll('main a[href][data-quality],.download-links a[href],a[data-download][href]')) {
    if (_ghostRestricted(el) || el.classes.contains('trailer') ||
        el.attributes.containsKey('data-episode')) continue;
    final target = _ghostUrl(page,el.attributes['href']);
    if (target != null && MayaCatalogProviders.direct(target)) add(target.toString(),el);
  }
  for(final el in doc.querySelectorAll('a[href][data-episode],.episodes a[href],a.episode[href],a[href*="/episode/"]')) {
    final target = _ghostUrl(page,el.attributes['href']);
    if(target==null || target.host!=page.host || !MayaCatalogProviders.isTitle(target) ||
        _ghostRestricted(el)) continue;
    final match=RegExp(r'/season/(\d+)/episode/(\d+)').firstMatch(target.path);
    final season=int.tryParse(el.attributes['data-season'] ?? target.queryParameters['season'] ?? match?.group(1) ?? '1');
    final number=int.tryParse(el.attributes['data-episode'] ?? target.queryParameters['episode'] ?? match?.group(2) ?? '');
    if(season==null || season<1 || number==null || number<1) continue;
    episodes[target]=MayaCatalogEpisode(uri:target,season:season,number:number,title:_clean(el.text),poster:poster);
  }
  final seasons = episodes.values.map((e)=>e.season).toSet().toList()..sort();
  final languageText=languages.join(' · ');
  final tmdb = (doc.querySelector('[data-tmdb-id]')?.attributes['data-tmdb-id'] ??
      doc.querySelector('main[data-tmdbid],h1[data-tmdbid]')?.attributes['data-tmdbid'] ?? '').trim();
  final published = [meta('video:release_date'),schema['datePublished'],
    doc.querySelector('[itemprop="datePublished"]')?.attributes['content'],
    doc.querySelector('main[data-year],h1[data-year]')?.attributes['data-year'],
    doc.querySelector('time[datetime]')?.attributes['datetime']].join(' ');
  final play = doc.querySelector('video,.video-play-button,iframe[src]:not(#trailerIframeUnique),button[aria-label="Play"],button[title="Play Movie"],button[data-action="play"]');
  final controls = <MayaCatalogServer>[];
  final buttons = doc.querySelectorAll('main button[data-server],main button[data-server-id],main button[data-server-index],.server-list button,.server-selector button');
  for (var i = 0; i < buttons.length; i++) {
    final button = buttons[i];
    if (_ghostRestricted(button) || button.attributes.containsKey('disabled') ||
        button.attributes['aria-disabled'] == 'true' || button.classes.contains('trailer')) continue;
    final name = _clean(button.text);
    if (RegExp(r'trailer|download|advertisement',caseSensitive:false).hasMatch(name)) continue;
    controls.add(MayaCatalogServer(i,name.isEmpty ? 'Server ${i+1}' : name,page));
  }
  final watch = controls.isEmpty ? _ghostWatchLink(doc,page) : null;
  final canStart = watch != null || page.path.startsWith('/watch/') || controls.isNotEmpty || play != null || doc.querySelectorAll('main button').any((el) =>
      RegExp(r'^(play|play movie|watch now)$',caseSensitive:false).hasMatch(_clean(el.text)));
  return MayaCatalogDetail(title:MayaCatalogTitle(uri:page,title:title,poster:poster,
    year:RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(title+' '+label('.year,.release-date')+' '+published)?.group(0)??'',
    rating:label('.rating,[itemprop="ratingValue"]'),languages:MayaContentLanguage.detect(languageText),
    kind:episodes.isEmpty?MayaCatalogProviders.kind(page):MayaCatalogKind.series),
    backdrop:poster,overview:_clean(doc.querySelector('.overview,.description')?.text ?? meta('og:description')),
    genres:label('.genres'),runtime:label('.duration,.runtime,[itemprop="duration"]'),
    quality:qualities.join(' · '),language:languageText,downloads:files.values.toList(),
    servers:[...servers.values,...controls],seasons:seasons,episodes:episodes.values.toList(),
    selectedSeason:int.tryParse(page.queryParameters['season']??'') ?? (seasons.isEmpty?1:seasons.first),
    externalId:RegExp(r'^\d{1,10}$').hasMatch(tmdb)?tmdb:'',
    ghostWatchPage:watch, browserPlayback:canStart);
}
