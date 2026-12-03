/// Only first-party referral identities enter the authenticated resolver.
class MayaCatalogReferral {
  static final _id = RegExp(r'^[a-f0-9]{36}$');
  static String? storedAlias(Map row, String id) {
    final uri=Uri.tryParse('${row['url']??''}');
    return isAlias(uri)&&uri!.path=='/v/$id'?uri.toString():null;
  }
  static bool isAlias(Uri? uri) => uri != null && uri.scheme == 'https' &&
    uri.port == 443 && uri.userInfo.isEmpty && !uri.hasFragment &&
    const {'mayajaal.online','www.mayajaal.online'}.contains(uri.host) &&
    RegExp(r'^/v/[a-f0-9]{8}$').hasMatch(uri.path) && uri.queryParameters.length == 1 && uri.queryParametersAll['t']?.length == 1 &&
    RegExp(r'^\d{9,12}\.[a-f0-9]{6,64}$').hasMatch(uri.queryParameters['t'] ?? '');
  static String? id(Uri? uri) {
    if (uri == null || uri.userInfo.isNotEmpty || uri.hasFragment) return null;
    if (uri.scheme == 'mayajaall' && uri.host == 'open' && uri.path.isEmpty &&
        uri.queryParameters.length == 1) {
      final value = uri.queryParameters['catalogReferral'];
      return value != null && _id.hasMatch(value) ? value : null;
    }
    if (uri.scheme != 'https' || uri.port != 443 || uri.hasQuery ||
        !const {'mayajaal.online', 'www.mayajaal.online'}.contains(uri.host) ||
        uri.pathSegments.length != 2 || uri.pathSegments.first != 'cinema-share') return null;
    final value = uri.pathSegments.last;
    return _id.hasMatch(value) && uri.path == '/cinema-share/$value' ? value : null;
  }
  static bool isLink(Uri? uri) => id(uri) != null;
  /// Payable catalog links use the same signed /v/ format as the bots.
  static String? issuedId(Uri? uri) {
    final direct=id(uri);
    if(direct!=null)return direct;
    if(uri==null)return null;
    final value=uri.queryParameters['ref'];
    if(value==null)return null;
    return playback({'success':true,'earningsEnabled':true,'playbackUrl':uri.toString()},value)!=null?value:null;
  }
  static Uri? playback(Map<String, dynamic> data, String referral) {
    if (!_id.hasMatch(referral) || data['success'] != true || data['earningsEnabled'] is! bool) return null;
    final uri = Uri.tryParse(data['playbackUrl'] is String ? data['playbackUrl'] as String : '');
    if (uri == null || uri.scheme != 'https' || uri.port != 443 || uri.userInfo.isNotEmpty || uri.hasFragment) return null;
    if (data['earningsEnabled'] == true && data['rewardMode'] == 'catalog-watch') {
      if (data['source'] != uri.toString() || isLink(uri)) return null;
    } else if (data['earningsEnabled'] == true) {
      if (uri.host != 'www.mayajaal.online' || !RegExp(r'^/v/[a-f0-9]{8}$').hasMatch(uri.path) ||
          uri.queryParameters['ref'] != referral || uri.queryParameters.length != 2 ||
          !RegExp(r'^\d{9,12}\.[a-f0-9]{6,64}$').hasMatch(uri.queryParameters['t'] ?? '')) return null;
    } else if (data['source'] != uri.toString() || isLink(uri)) {
      return null;
    }
    return uri;
  }
}
