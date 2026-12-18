import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html;
import 'package:webview_flutter/webview_flutter.dart';
import 'maya_cinema_media.dart';
import 'maya_catalog_data.dart';

/// Follow public file/player links and the known file host's ordinary Download
/// button. Authentication, CAPTCHA challenges and protected players stop here.
class MayaCinemaLinkResolver {
  static const _browserAgent = 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
  static Future<MayaCinemaMedia?> resolve(Iterable<Uri> candidates, {
    required Uri source, bool downloadOnly = false, http.Client? client,
  }) async {
    await for (final media in playableFiles(candidates,
        source: source, downloadOnly: downloadOnly, client: client)) {
      return media;
    }
    return null;
  }

  static Stream<MayaCinemaMedia> playableFiles(Iterable<Uri> candidates, {
    required Uri source, bool downloadOnly = false, http.Client? client,
  }) async* {
    final transport = client ?? http.Client();
    try {
      yield* _resolve(transport, candidates, source, downloadOnly).timeout(
        const Duration(seconds: 22), onTimeout: (sink) => sink.close());
    } finally {
      if (client == null) transport.close();
    }
  }
  static Stream<MayaCinemaMedia> _resolve(http.Client client, Iterable<Uri> candidates, Uri source, bool downloadOnly) async* {
    final queue = candidates.take(8).map((u) => (u, source)).toList();
    final visited = <String>{};
    final session = <String, String>{};
    while (queue.isNotEmpty && visited.length < 12) {
      final (uri, referer) = queue.removeAt(0);
      if (!MayaCinemaMedia.publicHttps(uri) || !visited.add(uri.toString()) ||
          RegExp(r'(^|[/_.-])(ads?|vast|preroll)([/_.-]|$)', caseSensitive: false).hasMatch(uri.path)) continue;
      final headers = <String, String>{
        'Referer': referer.toString().split(RegExp(r'[?#]')).first,
        'Origin': referer.origin,
        'User-Agent': _browserAgent,
        'Accept-Encoding': 'identity',
        if (uri.host == 'files.indi-share.com' && session.isNotEmpty) 'Cookie': _cookieHeader(session),
      };
      try {
        final response = await client.send(http.Request('GET', uri)
          ..followRedirects = false..headers.addAll(headers)).timeout(const Duration(seconds: 6));
        _rememberPublicSession(uri, response, session);
        if (const {301,302,303,307,308}.contains(response.statusCode)) {
          final location = response.headers['location'];
          await response.stream.listen((_) {}).cancel();
          if (location != null) queue.insert(0, (uri.resolve(location), referer));
          continue;
        }
        if (response.statusCode != 200 && response.statusCode != 206) {
          await response.stream.listen((_) {}).cancel(); continue;
        }
        final type = (response.headers['content-type'] ?? '').toLowerCase();
        final binary = type.startsWith('video/') || type.contains('mpegurl') ||
          type.contains('octet-stream') || MayaCatalogProviders.direct(uri);
        final limit = binary ? 4096 : 768 * 1024;
        final bytes = <int>[];
        await for (final chunk in response.stream.timeout(const Duration(seconds: 6))) {
          bytes.addAll(chunk.take(limit - bytes.length));
          if (bytes.length >= limit) break;
        }
        final format = MayaCinemaProbe.formatForBytes(bytes, uri: uri);
        if (format.isNotEmpty && (!downloadOnly || format != 'hls')) {
          yield MayaCinemaMedia(url: uri, headers: {...headers}..remove('Cookie'), format: format,
            fileSizeBytes: MayaCinemaProbe.fileSize(response, format));
          continue;
        }
        if (binary || format == 'hls') continue;
        final text = utf8.decode(bytes, allowMalformed: true);
        final document = html.parse(text);
        if (document.querySelector('input[type="password"],input[name="g-recaptcha-response"],input[name="h-captcha-response"],form[action*="login"],#captcha,.cf-turnstile,.g-recaptcha,.h-captcha,[data-sitekey]') != null ||
            RegExp(r'verify you are human|access denied|password required', caseSensitive: false).hasMatch(document.querySelector('title')?.text ?? '')) continue;
        if (uri.host == 'files.indi-share.com') {
          for (final form in document.querySelectorAll('form[action]')) {
            final action = MayaCatalogProviders.publicMediaUri(form.attributes['action'], uri);
            if ((form.attributes['method'] ?? '').toLowerCase() != 'post' ||
                form.querySelector('input,textarea,select') != null || action == null || action.origin != uri.origin ||
                !RegExp(r'^/[A-Za-z0-9]{8,32}/token$').hasMatch(action.path) || action.hasQuery) continue;
            final next = await _publicFileButton(client, action, uri, session);
            if (next != null && queue.length < 20) queue.add((next, uri));
          }
          if (document.querySelector('button[onclick="fetchR2Url(this)"]:not([disabled])') != null) {
            final next = await _publicCloudButton(client, text, uri, session);
            if (next != null && queue.length < 20) queue.add((next, uri));
          }
        }
        final links = <String?>[
          if (source.host == '9xflix.review' && !downloadOnly) ...[
            ...document.querySelectorAll('video[data-src],video source[data-src],iframe[data-src],iframe[src]').where((node) {
              final label = ['id','class','title','name'].map((key) => node.attributes[key] ?? '').join(' ');
              return node.localName != 'iframe' || RegExp(r'\b(?:player|video|stream|embed)\b', caseSensitive:false).hasMatch(label);
            }).map((node) => node.attributes['data-src'] ?? node.attributes['src']),
            ...document.querySelectorAll('a[href]').where((node) =>
                RegExp(r'^(?:watch(?: online| now)?|play(?: video| now)?|stream(?: online)?|mirror|server|fast download|instant download|cloud download)\b',caseSensitive:false).hasMatch(node.text.trim()) &&
                !RegExp(r'trailer|sample|advert|\.apk',caseSensitive:false).hasMatch(node.text + (node.attributes['href'] ?? '')))
              .map((node) => node.attributes['href']),
          ],
          ...document.querySelectorAll('video[src],video source[src]').map((n) => n.attributes['src']),
          ...document.querySelectorAll('meta[property="og:video"],meta[property="og:video:url"]').map((n) => n.attributes['content']),
          ...document.querySelectorAll('a[download][href],a#downloadbtn[href],a.download-button[href],#download a[href]').map((n) => n.attributes['href']),
          ...document.querySelectorAll('a[href]').where((a) =>
            RegExp(r'^(?:download|direct|original|\d{3,4}p)',caseSensitive:false).hasMatch(a.text.trim()) ||
            RegExp(r'\.(?:mp4|mkv|webm|m4v)(?:\?|$)',caseSensitive:false).hasMatch(a.attributes['href'] ?? '')).map((n) => n.attributes['href']),
        ];
        for (final raw in links) {
          final next = MayaCatalogProviders.publicMediaUri(raw, uri);
          if (next != null && !visited.contains(next.toString()) && queue.length < 20) queue.add((next, uri));
        }
      } catch (_) { continue; }
    }
  }
  static String _cookieHeader(Map<String, String> session) => session.entries.map((e) => '${e.key}=${e.value}').join('; ');
  static void _rememberPublicSession(Uri uri, http.StreamedResponse response, Map<String, String> session) {
    if (uri.host != 'files.indi-share.com') return;
    for (final cookie in RegExp(r'(?:^|,)\s*([A-Za-z0-9_-]+)=([^;,\s]*)').allMatches(response.headers['set-cookie'] ?? '')) {
      if (session.length < 12) session[cookie[1]!] = cookie[2]!;
    }
  }
  static Future<Uri?> _publicFileButton(http.Client client, Uri action, Uri page, Map<String, String> session) async {
    final request = http.Request('POST', action)..followRedirects = false..headers.addAll({
      'Content-Type': 'application/x-www-form-urlencoded', 'X-Requested-With': 'XMLHttpRequest',
      'Referer': page.toString().split(RegExp(r'[?#]')).first, 'Origin': page.origin,
      'User-Agent': _browserAgent,
      if (session.isNotEmpty) 'Cookie': _cookieHeader(session),
    });
    final response = await client.send(request).timeout(const Duration(seconds: 6));
    _rememberPublicSession(action, response, session);
    if (const {301,302,303}.contains(response.statusCode)) {
      await response.stream.listen((_) {}).cancel();
      return MayaCatalogProviders.publicMediaUri(response.headers['location'], page);
    }
    if (response.statusCode != 200 || !(response.headers['content-type'] ?? '').contains('json')) {
      await response.stream.listen((_) {}).cancel(); return null;
    }
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(const Duration(seconds: 6))) {
      bytes.addAll(chunk.take(32768 - bytes.length)); if (bytes.length >= 32768) return null;
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map || data['status'] != 'success' || data['url'] is! String) return null;
    return MayaCatalogProviders.publicMediaUri(data['url'] as String, page);
  }
  static Future<Uri?> _publicCloudButton(http.Client client, String document, Uri page, Map<String, String> session) async {
    // These two values are issued on the normal public download page. Keep the
    // short-lived session here; neither cookies nor page tokens reach the player.
    String value(String name) => RegExp('(?:const|let|var)\\s+$name\\s*=\\s*[\\\"\\\']([A-Za-z0-9._-]{8,512})[\\\"\\\']').firstMatch(document)?.group(1) ?? '';
    final code = value('_r2Code'), token = value('_r2Token');
    if (code.isEmpty || token.isEmpty) return null;
    final action = page.resolve('/api/r2link');
    final request = http.Request('POST', action)..followRedirects = false..headers.addAll({
      'Content-Type': 'application/json', 'Referer': page.toString().split(RegExp(r'[?#]')).first,
      'Origin': page.origin, 'User-Agent': _browserAgent,
      if (session.isNotEmpty) 'Cookie': _cookieHeader(session),
    })..body = jsonEncode({'code': code, 'token': token});
    final response = await client.send(request).timeout(const Duration(seconds: 6));
    _rememberPublicSession(action, response, session);
    if (response.statusCode != 200 || !(response.headers['content-type'] ?? '').contains('json')) {
      await response.stream.listen((_) {}).cancel(); return null;
    }
    final bytes = <int>[];
    await for (final chunk in response.stream.timeout(const Duration(seconds: 6))) {
      bytes.addAll(chunk.take(32768 - bytes.length)); if (bytes.length >= 32768) return null;
    }
    final data = jsonDecode(utf8.decode(bytes));
    return data is Map && data['status'] == 'success' && data['url'] is String
      ? MayaCatalogProviders.publicMediaUri(data['url'] as String, page) : null;
  }
}


/// Public OpenFile share pages, not login pages or unrelated lookalike hosts.
/// Resolve only the media or download URLs advertised by the public page.
class MayaOpenFileResolver {
  static bool isShareUri(Uri? uri) =>
      uri != null && MayaCinemaMedia.publicHttps(uri) &&
      const {'openfile.one', 'www.openfile.one'}.contains(uri.host) &&
      !uri.hasFragment && RegExp(r'^/s/[A-Za-z0-9_-]{8,128}/?$').hasMatch(uri.path);

  static Future<MayaCinemaMedia?> resolve(Uri uri, {
    http.Client? client, Future<List<String>> Function(Uri)? renderedLinks,
  }) async {
    if (!isShareUri(uri)) return null;
    final direct = await MayaCinemaLinkResolver.resolve([uri], source: uri, client: client);
    if (direct != null) return direct;
    if (client != null && renderedLinks == null) return null;
    List<String> links;
    try { links = await (renderedLinks ?? _readPublicPlayer)(uri); }
    catch (_) { return null; }
    final candidates = links.take(12).map((raw) => MayaCatalogProviders.publicMediaUri(raw, uri))
      .whereType<Uri>().where((u) => u != uri);
    if (candidates.isEmpty) return null;
    return MayaCinemaLinkResolver.resolve(candidates, source: uri, client: client);
  }

  // Read the ordinary rendered page; never export cookies or bypass login.
  static Future<List<String>> _readPublicPlayer(Uri source) async {
    final controller = WebViewController();
    var failed = false;
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          if (!request.isMainFrame) return NavigationDecision.navigate;
          final next = Uri.tryParse(request.url);
          return isShareUri(next) && next!.pathSegments[1] == source.pathSegments[1]
              ? NavigationDecision.navigate : NavigationDecision.prevent;
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) failed = true;
        },
      ));
      await controller.loadRequest(source);
      final deadline = DateTime.now().add(const Duration(seconds: 18));
      while (!failed && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        try {
          final raw = await controller.runJavaScriptReturningResult(_publicVideoScript)
            .timeout(const Duration(seconds: 2));
          dynamic decoded = jsonDecode(raw.toString());
          if (decoded is String) decoded = jsonDecode(decoded);
          if (decoded is! Map) continue;
          if (decoded['blocked'] == true) return const [];
          final links = decoded['links'];
          if (links is List && links.isNotEmpty) return links.whereType<String>().toList();
        } catch (_) {}
      }
      return const [];
    } finally {
      try { await controller.loadHtmlString('<html></html>').timeout(const Duration(seconds: 2)); } catch (_) {}
    }
  }

  static const _publicVideoScript = r'''
(() => {
  const result = {blocked:false, links:[]};
  if (!['openfile.one','www.openfile.one'].includes(location.hostname) ||
      !location.pathname.startsWith('/s/')) return JSON.stringify(result);
  if (document.querySelector('input[type="password"],form[action*="login"],.cf-turnstile,.g-recaptcha,.h-captcha,[data-sitekey]') ||
      /verify you are human|access denied|password required/i.test(document.title)) {
    result.blocked=true; return JSON.stringify(result);
  }
  const add = raw => {
    try {
      const url = new URL(raw, location.href);
      if (url.protocol !== 'https:' || url.username || url.password || url.hash ||
          /(^|[/_.-])(ads?|vast|preroll)([/_.-]|$)/i.test(url.pathname)) return;
      if (!result.links.includes(url.href)) result.links.push(url.href);
    } catch (_) {}
  };
  for (const v of document.querySelectorAll('video')) {
    if (v.mediaKeys) { result.blocked=true; result.links=[]; return JSON.stringify(result); }
    if (v.closest('.video-ads,.ima-ad-container,.vjs-ad-playing,.jw-flag-ads,.plyr--ads')) continue;
    if (v.currentSrc) add(v.currentSrc);
    if (v.getAttribute('src')) add(v.getAttribute('src'));
    for (const s of v.querySelectorAll('source[src]')) add(s.getAttribute('src'));
  }
  for (const a of document.querySelectorAll('a[download][href],a#downloadbtn[href],a.download-button[href]')) add(a.href);
  for (const meta of document.querySelectorAll('meta[property="og:video"],meta[property="og:video:url"]')) add(meta.content);
  return JSON.stringify(result);
})()
''';
}
