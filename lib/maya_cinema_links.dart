import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html;
import 'maya_cinema_media.dart';
import 'maya_catalog_data.dart';

/// Follow public file/player links and the known file host's ordinary Download
/// button. Authentication, CAPTCHA challenges and protected players stop here.
class MayaCinemaLinkResolver {
  static const _browserAgent = 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';
  static Future<MayaCinemaMedia?> resolve(Iterable<Uri> candidates, {
    required Uri source, bool downloadOnly = false, http.Client? client,
    Set<String> rejectedMedia = const {},
  }) async {
    final transport = client ?? http.Client();
    try {
      // Race at most three independent mirror chains. A stalled first mirror
      // must not delay a healthy alternate; each lane retains its own session.
      final rejected = Set<String>.of(rejectedMedia);
      final urls = candidates.toSet().take(8).toList();
      if (urls.isEmpty) return null;
      final result = Completer<MayaCinemaMedia?>();
      var next = 0, finished = 0;
      final workers = urls.length < 3 ? urls.length : 3;
      Future<void> lane() async {
        try {
          while (!result.isCompleted && next < urls.length) {
            final uri = urls[next++];
            final media = await _resolve(transport, [uri], source, downloadOnly, rejected);
            if (media != null && !result.isCompleted) result.complete(media);
          }
        } catch (_) {
          // Transport may close after a different lane has won.
        } finally {
          finished++;
          if (finished == workers && !result.isCompleted) result.complete(null);
        }
      }
      for (var i = 0; i < workers; i++) { unawaited(lane()); }
      return await result.future.timeout(const Duration(seconds: 22));
    } on TimeoutException { return null; }
    finally { if (client == null) transport.close(); }
  }
  static Future<MayaCinemaMedia?> _resolve(http.Client client, Iterable<Uri> candidates, Uri source, bool downloadOnly, Set<String> rejectedMedia) async {
    final queue = candidates.take(8).map((u) => (u, source)).toList();
    final visited = <String>{};
    final session = <String, String>{};
    while (queue.isNotEmpty && visited.length < 12) {
      final (uri, referer) = queue.removeAt(0);
      if (!MayaCinemaMedia.publicHttps(uri) || rejectedMedia.contains(uri.toString()) || !visited.add(uri.toString()) ||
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
          return MayaCinemaMedia(url: uri, headers: {...headers}..remove('Cookie'), format: format);
        }
        if (binary || format == 'hls') continue;
        final text = utf8.decode(bytes, allowMalformed: true);
        final document = html.parse(text);
        if (document.querySelector('input[name="g-recaptcha-response"],input[name="h-captcha-response"],form[action*="login"],#captcha,.cf-turnstile,.g-recaptcha,.h-captcha,[data-sitekey]') != null ||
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
    return null;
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
