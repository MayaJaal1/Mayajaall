import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class MayaMatchDekhoMatch {
  const MayaMatchDekhoMatch(this.page, this.title, this.poster);

  final Uri page;
  final String title;
  final String poster;

  static final home = Uri.https('matchdekho.in', '/');
  static final schedule = Uri.https('allrounderlive.live', '/api/cricket.json');
  static final _watchPath = RegExp(r'^/live/([a-z0-9]+(?:-[a-z0-9]+)*)/?$');
  static final _fixtureSlug =
      RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$', caseSensitive: false);
  static const _fixtureAliases = {
    'aus-vs-nz': 'australia-vs-new-zealand',
    'sa-vs-ban': 'south-africa-vs-bangladesh',
    'ilt': 'ilt-international-league-t20',
    'bbl': 'bbl',
    'ind-vs-sa': 'india-vs-south-africa',
    'ind-vs-srl': 'india-vs-sri-lanka',
  };

  static Uri _fixturePage(String slug) =>
      Uri.https(home.host, '/cricket/', {'slug': slug});

  static Uri? watchPage(Uri? uri) {
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != home.host ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty) return null;
    final path = _watchPath.firstMatch(uri.path);
    if (path != null) return home.resolve('/live/${path.group(1)!}');
    if (uri.path != '/cricket' && uri.path != '/cricket/') return null;
    final slug = uri.queryParameters['slug'];
    return slug == null || !_fixtureSlug.hasMatch(slug)
        ? null
        : _fixturePage(slug);
  }

  static String? fixtureKey(Uri? uri) {
    final page = watchPage(uri);
    if (page == null) return null;
    return page.queryParameters['slug']?.toLowerCase() ??
        _fixtureAliases[page.pathSegments.last];
  }

  static List<MayaMatchDekhoMatch> parse(String source) {
    final rows = jsonDecode(source);
    if (rows is! List)
      throw const FormatException('MatchDekho match list unavailable');
    final matches = <String, MayaMatchDekhoMatch>{};
    for (final row in rows.whereType<Map>()) {
      if (row['status']?.toString().trim().toLowerCase() != 'live') continue;
      final slug = row['slug'];
      final title = row['title']?.toString().trim() ?? '';
      if (slug is! String ||
          slug.length > 120 ||
          !_fixtureSlug.hasMatch(slug) ||
          title.isEmpty ||
          title.length > 120) continue;
      final fixture = row['event'];
      final channels = [
        row['dashStreams'],
        row['hlsStreams'],
        row['streams'],
        if (fixture is Map) ...[fixture['dashStreams'], fixture['hlsStreams']],
      ];
      if (!channels.whereType<List>().any((list) => list.isNotEmpty)) continue;
      final key = slug.toLowerCase();
      final page = key == _fixtureAliases['ind-vs-srl']
          ? home.resolve('/live/ind-vs-srl')
          : _fixturePage(slug);
      final logo = fixture is Map
          ? Uri.tryParse(fixture['logo']?.toString() ?? '')
          : null;
      final poster = logo != null &&
              logo.scheme == 'https' &&
              logo.host.isNotEmpty &&
              logo.port == 443 &&
              logo.userInfo.isEmpty
          ? logo.toString()
          : '';
      matches.putIfAbsent(key, () => MayaMatchDekhoMatch(page, title, poster));
    }
    return List.unmodifiable(matches.values);
  }
}

/// The source's public schedule is shared by the directory and active player.
/// A short cache keeps polling the live tab from reloading the page each time.
class MayaMatchDekhoFeed {
  MayaMatchDekhoFeed({http.Client? client, DateTime Function()? clock})
      : _client = client,
        _clock = clock ?? DateTime.now;

  static final shared = MayaMatchDekhoFeed();
  final http.Client? _client;
  final DateTime Function() _clock;
  DateTime? _updated;
  List<MayaMatchDekhoMatch> _matches = const [];
  Future<List<MayaMatchDekhoMatch>>? _pending;

  Future<List<MayaMatchDekhoMatch>> load({bool refresh = false}) {
    final pending = _pending;
    if (pending != null) return pending;
    final updated = _updated;
    if (!refresh &&
        updated != null &&
        _clock().difference(updated) < const Duration(seconds: 45)) {
      return Future.value(_matches);
    }
    return _pending = _fetch().then((matches) {
      _matches = matches;
      _updated = _clock();
      return matches;
    }).onError((Object error, StackTrace stack) {
      _updated = null;
      Error.throwWithStackTrace(error, stack);
    }).whenComplete(() => _pending = null);
  }

  Future<List<MayaMatchDekhoMatch>> _fetch() async {
    final client = _client ?? http.Client();
    try {
      final request = http.Request('GET', MayaMatchDekhoMatch.schedule)
        ..followRedirects = false
        ..headers['Accept'] = 'application/json';
      final body = await client.send(request).then((response) async {
        const limit = 768 * 1024;
        if (response.statusCode != 200 ||
            (response.contentLength ?? 0) > limit) {
          throw const FormatException('MatchDekho match list unavailable');
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.stream) {
          bytes.add(chunk);
          if (bytes.length > limit)
            throw const FormatException(
              'MatchDekho match list unavailable',
            );
        }
        return bytes.takeBytes();
      }).timeout(const Duration(seconds: 9));
      return MayaMatchDekhoMatch.parse(utf8.decode(body, allowMalformed: true));
    } finally {
      if (_client == null) client.close();
    }
  }
}

class MayaMatchDekhoChannel {
  const MayaMatchDekhoChannel(this.index, this.name, this.selected);

  final int index;
  final String name;
  final bool selected;

  static List<MayaMatchDekhoChannel> read(Object result) {
    try {
      var data = jsonDecode(result.toString());
      if (data is String) data = jsonDecode(data);
      if (data is! List) return const [];
      final channels = <MayaMatchDekhoChannel>[];
      for (final row in data.take(40).whereType<Map>()) {
        final index = int.tryParse(row['index'].toString());
        final name = row['name'];
        if (index == null ||
            index < 0 ||
            index >= 40 ||
            name is! String ||
            name.trim().isEmpty ||
            name.length > 80) continue;
        channels.add(
          MayaMatchDekhoChannel(index, name.trim(), row['selected'] == true),
        );
      }
      return channels;
    } on FormatException {
      return const [];
    }
  }
}

// Use the channel buttons the match page renders for viewers. Indexes are
// read again on each selection because the provider replaces the buttons.
String mayaMatchDekhoChannelsScript({
  int? select,
  bool chooseDefault = false,
}) =>
    '''
(() => {
  const options = () => Array.from(document.querySelectorAll('#channelsGrid button[data-index]:not(:disabled)'));
  const name = button => (button.getAttribute('aria-label') || '').replace(/, currently selected\$/i, '').replace(/ channel\$/i, '').trim();
  const index = ${select ?? -1};
  if (index >= 0) {
    options().find(button => Number(button.dataset.index) === index)?.click();
  } else if ($chooseDefault) {
    options().find(button => /^all device\$/i.test(name(button)))?.click();
  }
  return JSON.stringify(options().map(button => ({
    index: button.dataset.index,
    name: name(button),
    selected: button.getAttribute('aria-pressed') === 'true'
  })));
})()
''';
