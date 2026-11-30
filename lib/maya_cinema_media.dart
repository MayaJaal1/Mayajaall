/// A stream observed during the source's normal, visible playback. No cookies,
/// access tokens or DRM keys are exported from the browser to the native player.
class MayaPreviewClock {
  int remaining = 10;
  bool get ready => remaining == 0;
  void reset() { remaining = 10; }
  void tick({required bool visible}) {
    if (visible && remaining > 0) remaining--;
  }
}

class MayaCinemaMedia {
  final Uri url;
  final Map<String, String> headers;
  final Duration duration;
  final String format;
  const MayaCinemaMedia({required this.url, this.headers = const {}, this.duration = Duration.zero, this.format = ''});

  static bool publicHttps(Uri? uri) {
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
        uri.host.isEmpty || uri.host.length > 253 || uri.port != 443) return false;
    final host = uri.host.toLowerCase();
    if (!host.contains('.') || host.endsWith('.local') || host.endsWith('.localhost') ||
        host.endsWith('.internal') || host.contains(':') ||
        RegExp(r'^[\d.]+$').hasMatch(host)) return false;
    return true;
  }

  static MayaCinemaMedia? fromEvent(dynamic value) {
    if (value is! Map || value['drm'] == true) return null;
    final raw = value['url']?.toString() ?? '';
    if (raw.length > 8192 || raw.contains(RegExp(r'[\r\n\x00]'))) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || !publicHttps(uri) || uri.hasFragment) return null;
    final path = uri.path.toLowerCase();
    final format = value['format']?.toString() ?? '';
    if (!path.endsWith('.m3u8') && !path.endsWith('.mp4') &&
        !path.endsWith('.webm') && !const {'hls', 'mp4', 'webm'}.contains(format)) return null;
    if (RegExp(r'(^|[/_.-])(ads?|vast|preroll|doubleclick)([/_.-]|$)').hasMatch(path)) return null;
    final seconds = num.tryParse('${value['duration']}');
    if (seconds == null || !seconds.isFinite || seconds < 120 || seconds > 86400) return null;
    final headers = <String, String>{};
    final supplied = value['headers'];
    if (supplied is Map) {
      for (final entry in supplied.entries) {
        final name = entry.key.toString().toLowerCase();
        final text = entry.value.toString();
        if (text.length > 2048 || text.contains(RegExp(r'[\r\n\x00]'))) continue;
        if (name == 'user-agent') { headers['User-Agent'] = text; }
        if (name == 'referer' || name == 'origin') {
          final origin = Uri.tryParse(text);
          if (!publicHttps(origin)) continue;
          // Keep only an origin; never export source query parameters or user data.
          headers[name == 'referer' ? 'Referer' : 'Origin'] = origin!.origin + (name == 'referer' ? '/' : '');
        }
      }
    }
    return MayaCinemaMedia(url: uri, headers: Map.unmodifiable(headers), format: format,
      duration: Duration(milliseconds: (seconds * 1000).round()));
  }
}
