import 'dart:async';
import 'dart:convert';
import 'maya_direct_media_policy.dart';
import 'package:http/http.dart' as http;

/// A stream observed during source preparation. No cookies,
/// access tokens or DRM keys are exported from the browser to the native player.
class MayaPreviewClock {
  int remaining = 10;
  bool get ready => remaining == 0;
  void reset() {
    remaining = 10;
  }

  void tick({required bool visible}) {
    if (visible && remaining > 0) remaining--;
  }
}

class MayaRewardWatchClock {
  int? _lastTickMs, _lastPositionMs;
  int _playedMs = 0;

  int get seconds => _playedMs ~/ 1000;

  void interrupt() {
    _lastTickMs = null;
    _lastPositionMs = null;
  }

  void reset() {
    interrupt();
    _playedMs = 0;
  }

  void sample(int tickMs, int positionMs, {required bool active, required double speed}) {
    if (!active || !speed.isFinite || speed <= 0) {
      interrupt();
      return;
    }
    final lastTick = _lastTickMs, lastPosition = _lastPositionMs;
    _lastTickMs = tickMs;
    _lastPositionMs = positionMs;
    if (lastTick == null || lastPosition == null) return;
    final elapsed = tickMs - lastTick;
    final advance = positionMs - lastPosition;
    if (elapsed <= 0 || elapsed > 2000 || advance <= 0) return;
    final played = (advance / speed).round();
    if (played > elapsed + 350) return;
    _playedMs += played.clamp(0, elapsed).toInt();
  }
}

class MayaCinemaMedia {
  final Uri url;
  final Map<String, String> headers;
  final Duration duration;
  final String format;
  final int fileSizeBytes;
  const MayaCinemaMedia({
    required this.url,
    this.headers = const {},
    this.duration = Duration.zero,
    this.format = '',
    this.fileSizeBytes = 0,
  });

  bool get downloadable => const {'mp4', 'webm', 'mkv'}.contains(format);

  static bool publicHttps(Uri? uri) {
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.host.isEmpty ||
        uri.host.length > 253 ||
        uri.port != 443)
      return false;
    final host = uri.host.toLowerCase();
    if (!host.contains('.') ||
        host.endsWith('.local') ||
        host.endsWith('.localhost') ||
        host.endsWith('.internal') ||
        host.contains(':') ||
        RegExp(r'^[\d.]+$').hasMatch(host))
      return false;
    return true;
  }

  /// Normalize only direct, publisher-authorized media addresses.
  /// An HTTP URL is never fetched here. The equivalent HTTPS endpoint must
  /// still pass TLS verification and the normal media byte probe.
  static Uri? secureDirectUri(Uri? uri) {
    if (publicHttps(uri)) return uri;
    if (uri == null || uri.scheme != 'http') return null;
    for (final candidate in MayaDirectMediaPolicy.candidates(uri.toString())) {
      if (publicHttps(candidate)) return candidate;
    }
    return null;
  }

  /// Accept a same-host legacy media redirect only by upgrading it back to
  /// HTTPS. Never send tokens or session headers to a cleartext endpoint.
  static Uri? secureMediaRedirect(Uri from, String location) {
    try {
      final target = from.resolve(location);
      if (publicHttps(target)) return target;
      if (target.scheme != 'http' || target.host != from.host) return null;
      return secureDirectUri(target);
    } on FormatException {
      return null;
    }
  }

  static MayaCinemaMedia? fromEvent(dynamic value, {double minimumDuration = 120}) {
    if (value is! Map || value['drm'] == true) return null;
    final raw = value['url']?.toString() ?? '';
    if (raw.length > 8192 || raw.contains(RegExp(r'[\r\n\x00]'))) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !publicHttps(uri) || uri.hasFragment) return null;
    final path = uri.path.toLowerCase();
    final format = value['format']?.toString() ?? '';
    if (!path.endsWith('.m3u8') &&
        !path.endsWith('.mp4') &&
        !path.endsWith('.webm') && !path.endsWith('.mkv') &&
        !const {'hls', 'mp4', 'webm', 'mkv'}.contains(format))
      return null;
    if (RegExp(
      r'(^|[/_.-])(ads?|vast|preroll|doubleclick)([/_.-]|$)',
    ).hasMatch(path))
      return null;
    final seconds = num.tryParse('${value['duration']}');
    if (seconds == null ||
        !seconds.isFinite ||
        seconds < minimumDuration ||
        seconds > 86400)
      return null;
    final headers = <String, String>{};
    final supplied = value['headers'];
    if (supplied is Map) {
      for (final entry in supplied.entries) {
        final name = entry.key.toString().toLowerCase();
        final text = entry.value.toString();
        if (text.length > 2048 || text.contains(RegExp(r'[\r\n\x00]')))
          continue;
        if (name == 'user-agent') {
          headers['User-Agent'] = text;
        }
        if (name == 'referer' || name == 'origin') {
          final origin = Uri.tryParse(text);
          if (!publicHttps(origin)) continue;
          // Preserve the embed path required by some CDNs, without query data.
          headers[name == 'referer' ? 'Referer' : 'Origin'] =
              name == 'referer'
                  ? origin!.toString().split(RegExp(r'[?#]')).first
                  : origin!.origin;
        }
      }
    }
    return MayaCinemaMedia(
      url: uri,
      headers: Map.unmodifiable(headers),
      format: format,
      duration: Duration(milliseconds: (seconds * 1000).round()),
    );
  }
}

class MayaCinemaSourceException implements Exception {
  final String message;
  const MayaCinemaSourceException(this.message);
  @override
  String toString() => message;
}

/// Check the bytes returned to the native client, rather than trusting a URL
/// extension or a browser event. Cancel the response after a small prefix.
class MayaCinemaProbe {
  static int fileSize(http.StreamedResponse response, String format) {
    if (format == 'hls') return 0;
    if (response.statusCode == 200) return response.contentLength ?? 0;
    final range = response.headers['content-range'] ?? '';
    final total = RegExp(r'^bytes \d+-\d+/(\d+)$').firstMatch(range);
    return int.tryParse(total?.group(1) ?? '') ?? 0;
  }

  static String formatForBytes(List<int> bytes, {Uri? uri}) {
    final prefix = utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', '').trimLeft();
    if (prefix.startsWith('#EXTM3U') && RegExp(r'#EXT(?:INF:|-X-(?:STREAM-INF|TARGETDURATION|MEDIA):)').hasMatch(prefix)) return 'hls';
    if (bytes.length >= 12 && ascii.decode(bytes.sublist(4, 8), allowInvalid: true) == 'ftyp') return 'mp4';
    if (bytes.length >= 4 && bytes[0] == 0x1a && bytes[1] == 0x45 && bytes[2] == 0xdf && bytes[3] == 0xa3) {
      final header = ascii.decode(bytes.take(512).toList(), allowInvalid: true);
      if (header.contains('matroska')) return 'mkv';
      if (header.contains('webm')) return 'webm';
      return uri?.path.toLowerCase().endsWith('.mkv') == true ? 'mkv' : 'webm';
    }
    return '';
  }
  static Future<MayaCinemaMedia> verify(
    MayaCinemaMedia media, {
    http.Client? client,
    Set<String>? allowedHosts,
  }) async {
    final transport = client ?? http.Client();
    try {
      return await _verify(
        media,
        transport,
        allowedHosts: allowedHosts,
      ).timeout(const Duration(seconds: 8));
    } on TimeoutException {
      throw const MayaCinemaSourceException(
        'The video source is taking too long. Please retry.',
      );
    } finally {
      if (client == null) transport.close();
    }
  }

  static Future<MayaCinemaMedia> _verify(
    MayaCinemaMedia media,
    http.Client client, {
    Set<String>? allowedHosts,
  }) async {
    final secure = MayaCinemaMedia.secureDirectUri(media.url);
    if (secure == null ||
        (media.url.scheme == 'http' && media.headers.isNotEmpty)) {
      throw const MayaCinemaSourceException(
        'The video requires a secure publisher media address.',
      );
    }
    var uri = secure;
    final visited = <Uri>{};
    for (var redirect = 0; redirect < 5; redirect++) {
      if (!MayaCinemaMedia.publicHttps(uri) || !visited.add(uri) ||
          (allowedHosts != null && !allowedHosts.contains(uri.host.toLowerCase()))) {
        throw const MayaCinemaSourceException(
          'This source did not provide a supported video address.',
        );
      }
      Future<http.StreamedResponse> requestPrefix({required bool ranged}) {
        final request = http.Request('GET', uri)
          ..followRedirects = false
          ..headers.addAll(media.headers)
          ..headers.addAll({
            'Accept': '*/*',
            'Accept-Encoding': 'identity',
          });
        request.headers.removeWhere((key, _) => key.toLowerCase() == 'range');
        if (ranged) request.headers['Range'] = 'bytes=0-4095';
        return client.send(request);
      }
      var response = await requestPrefix(ranged: true);
      // Some authorized origins do not implement HTTP byte ranges. Try a
      // normal GET once, still inspecting only a bounded prefix below.
      // Never retry an authentication or access denial this way.
      if (response.statusCode == 416 ||
          response.statusCode == 501) {
        await response.stream.listen((_) {}).cancel();
        response = await requestPrefix(ranged: false);
      }
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        final location = response.headers['location'];
        await response.stream.listen((_) {}).cancel();
        if (location == null) break;
        final target = MayaCinemaMedia.secureMediaRedirect(uri, location);
        if (target == null) {
          throw const MayaCinemaSourceException('The publisher redirected to an unsupported media address.');
        }
        uri = target;
        continue;
      }
      if (response.statusCode != 200 && response.statusCode != 206) {
        await response.stream.listen((_) {}).cancel();
        throw MayaCinemaSourceException(
          'The video source returned HTTP ${response.statusCode}. Please retry.',
        );
      }
      final bytes = <int>[];
      await for (final chunk in response.stream) {
        bytes.addAll(chunk.take(4096 - bytes.length));
        if (bytes.length >= 4096) break;
      }
      final format = formatForBytes(bytes, uri: uri);
      if (format.isEmpty) {
        throw const MayaCinemaSourceException(
          'This source returned a page or an invalid stream instead of video.',
        );
      }
      return MayaCinemaMedia(
        url: uri,
        headers: media.headers,
        duration: media.duration,
        format: format,
        fileSizeBytes: fileSize(response, format),
      );
    }
    throw const MayaCinemaSourceException(
      'The video source redirected too many times. Please retry.',
    );
  }
}
