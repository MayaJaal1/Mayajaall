import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html;
import 'maya_cinema_media.dart';
import 'maya_catalog_data.dart';

/// Follow public file/player links through normal GET responses. Forms,
/// authentication, CAPTCHA challenges and protected players are not submitted.
class MayaCinemaLinkResolver {
  static Future<MayaCinemaMedia?> resolve(Iterable<Uri> candidates, {
    required Uri source, bool downloadOnly = false, http.Client? client,
  }) async {
    final transport = client ?? http.Client();
    try {
      return await _resolve(transport, candidates, source, downloadOnly).timeout(const Duration(seconds: 22));
    } on TimeoutException { return null; }
    finally { if (client == null) transport.close(); }
  }
  static Future<MayaCinemaMedia?> _resolve(http.Client client, Iterable<Uri> candidates, Uri source, bool downloadOnly) async {
    final queue = candidates.take(8).map((u) => (u, source)).toList();
    final visited = <String>{};
    while (queue.isNotEmpty && visited.length < 12) {
      final (uri, referer) = queue.removeAt(0);
      if (!MayaCinemaMedia.publicHttps(uri) || !visited.add(uri.toString()) ||
          RegExp(r'(^|[/_.-])(ads?|vast|preroll)([/_.-]|$)', caseSensitive: false).hasMatch(uri.path)) continue;
      final headers = <String, String>{
        'Referer': referer.toString().split(RegExp(r'[?#]')).first,
        'Origin': referer.origin,
        'User-Agent': 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
        'Accept-Encoding': 'identity',
      };
      try {
        final response = await client.send(http.Request('GET', uri)
          ..followRedirects = false..headers.addAll(headers)).timeout(const Duration(seconds: 6));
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
          return MayaCinemaMedia(url: uri, headers: headers, format: format);
        }
        if (binary || format == 'hls') continue;
        final text = utf8.decode(bytes, allowMalformed: true);
        final document = html.parse(text);
        if (document.querySelector('input[name="g-recaptcha-response"],input[name="h-captcha-response"],form[action*="login"],#captcha') != null ||
            RegExp(r'verify you are human|access denied|password required', caseSensitive: false).hasMatch(document.querySelector('title')?.text ?? '')) continue;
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
}
