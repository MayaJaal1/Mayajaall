import 'dart:convert';
import 'dart:typed_data';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

class MayaMatchDekhoMatch {
  const MayaMatchDekhoMatch(this.page, this.title, this.poster);

  final Uri page;
  final String title;
  final String poster;

  static final home = Uri.https('matchdekho.in', '/');
  static final _watchPath = RegExp(r'^/live/([a-z0-9]+(?:-[a-z0-9]+)*)/?$');
  static const _eventNames = {
    'aus-vs-nz': 'Australia vs New Zealand',
    'sa-vs-ban': 'South Africa vs Bangladesh',
    'ind-vs-sa': 'India vs South Africa',
    'ind-vs-srl': 'India vs Sri Lanka',
  };

  static Uri? watchPage(Uri? uri) {
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != home.host ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty)
      return null;
    final path = _watchPath.firstMatch(uri.path);
    return path == null ? null : home.resolve('/live/${path.group(1)!}');
  }

  static List<MayaMatchDekhoMatch> parse(String source) {
    final cards = html.parse(source).querySelectorAll('article.slide[data-t]');
    if (cards.isEmpty)
      throw const FormatException('MatchDekho match list unavailable');
    final matches = <Uri, MayaMatchDekhoMatch>{};
    for (final card in cards) {
      if (card.attributes['data-t']?.trim().toLowerCase() != 'live') continue;
      final link = card.querySelector('a.watch[href]');
      final action =
          link?.text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
      if (action != 'watch now' && action != 'watch live') continue;
      final href = Uri.tryParse(link!.attributes['href']!);
      final page = href == null ? null : watchPage(home.resolveUri(href));
      if (page == null || matches.containsKey(page)) continue;

      final heading = card.querySelector('.teams')?.text ?? '';
      final title =
          _eventNames[page.pathSegments.last] ??
          heading
              .replaceAll(RegExp(r'\s*∨\s*'), ' vs ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
      if (title.isEmpty) continue;
      final src = Uri.tryParse(
        card.querySelector('img.poster')?.attributes['src'] ?? '',
      );
      final art = src == null ? null : home.resolveUri(src);
      final poster =
          art != null &&
                  art.scheme == 'https' &&
                  art.host.isNotEmpty &&
                  art.userInfo.isEmpty &&
                  art != home
              ? art.toString()
              : '';
      matches[page] = MayaMatchDekhoMatch(page, title, poster);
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
    return _pending = _fetch()
        .then((matches) {
          _matches = matches;
          _updated = _clock();
          return matches;
        })
        .onError((Object error, StackTrace stack) {
          _updated = null;
          Error.throwWithStackTrace(error, stack);
        })
        .whenComplete(() => _pending = null);
  }

  Future<List<MayaMatchDekhoMatch>> _fetch() async {
    final client = _client ?? http.Client();
    try {
      final request =
          http.Request('GET', MayaMatchDekhoMatch.home)
            ..followRedirects = false
            ..headers['Accept'] = 'text/html';
      final body = await client
          .send(request)
          .then((response) async {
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
          })
          .timeout(const Duration(seconds: 9));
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
            name.length > 80)
          continue;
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
}) => '''
(() => {
  const options = () => Array.from(document.querySelectorAll('#channelsGrid button[data-index]:not(:disabled)'));
  const name = button => (button.getAttribute('aria-label') || '').replace(/ channel(?:, currently selected)?\$/i, '').trim();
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
