import 'maya_cinema_media.dart';

/// The caller must implement a documented publisher API and configure its
/// permitted media origins. This class does not discover private endpoints,
/// manufacture tokens, copy browser credentials or bypass access controls.
class MayaAuthorizedProvider {
  final Set<String> mediaHosts;
  final Future<Map<String, dynamic>> Function(String assetId) fetchPlayback;
  final DateTime Function() now;
  MayaAuthorizedProvider({
    required Set<String> mediaHosts,
    required this.fetchPlayback,
    DateTime Function()? clock,
  }) : mediaHosts = Set.unmodifiable(mediaHosts.map((h) => h.toLowerCase())),
       now = clock ?? DateTime.now;

  Future<MayaCinemaMedia> resolve(String assetId) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(assetId)) {
      throw const MayaCinemaSourceException('Invalid provider asset identifier.');
    }
    final data = await fetchPlayback(assetId).timeout(const Duration(seconds: 12));
    return validate(data);
  }

  /// Internal normalized contract; not a claim about any external API schema.
  MayaCinemaMedia validate(Map<String, dynamic> data) {
    final uri = Uri.tryParse(data['url'] is String ? data['url'] as String : '');
    final format = data['format'];
    final expires = data['expiresAt'];
    if (data['authorized'] != true || data['drm'] != false ||
        uri == null || !MayaCinemaMedia.publicHttps(uri) || uri.hasFragment ||
        !mediaHosts.contains(uri.host.toLowerCase()) ||
        !const {'hls', 'mp4', 'webm', 'mkv'}.contains(format) ||
        expires is! String) {
      throw const MayaCinemaSourceException('Provider did not return an approved direct stream.');
    }
    final expiration = DateTime.tryParse(expires);
    if (expiration == null || !expiration.isAfter(now().add(const Duration(seconds: 30)))) {
      throw const MayaCinemaSourceException('Provider playback authorization has expired.');
    }
    return MayaCinemaMedia(url: uri, format: format as String);
  }
}
