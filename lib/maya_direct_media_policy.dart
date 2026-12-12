/// Only for direct media addresses explicitly supplied by an authorized
/// publisher. Never apply this policy to authentication, WebView navigation,
/// intercepted requests or arbitrary HTTP redirects.
class MayaDirectMediaPolicy {
  // Add exact, operator-controlled public media-only hostnames here AND to
  // Android network_security_config.xml. No cleartext host is enabled by default.
  static const approvedCleartextHosts = <String>{};

  static List<Uri> candidates(String? input, {
    Set<String> cleartextHosts = approvedCleartextHosts,
  }) {
    final uri = Uri.tryParse(input ?? '');
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.hasFragment) return const [];
    final path = uri.path.toLowerCase();
    if (!path.endsWith('.mp4') && !path.endsWith('.m3u8')) return const [];
    if (uri.scheme == 'https') return [uri];
    if (uri.scheme != 'http' || uri.port != 80 || uri.hasQuery) return const [];
    final host = uri.host.toLowerCase();
    if (!host.contains('.') || host.endsWith('.local') ||
        host.endsWith('.localhost') || host.endsWith('.internal') ||
        host.contains(':') || RegExp(r'^[0-9.]+$').hasMatch(host)) {
      return const [];
    }
    // Construct a fresh HTTPS URI so an explicit HTTP port cannot survive.
    final secure = uri.replace(scheme: 'https', port: 443);
    return [
      secure,
      // Cleartext is limited to public MP4s on the exact configured host.
      // HLS must use HTTPS, including its segments.
      if (path.endsWith('.mp4') && cleartextHosts.contains(host)) uri,
    ];
  }
}
