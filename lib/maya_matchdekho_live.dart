import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'maya_cinema_media.dart';

class MayaMatchDekhoMatch {
  const MayaMatchDekhoMatch(this.page, this.title, this.poster, this.channels, {this.issue = ''});
  final String issue;

  final Uri page;
  final String title;
  final String poster;
  final List<MayaMatchDekhoChannel> channels;

  static String eventKey(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static List<MayaMatchDekhoMatch> withDirectory(
    List<MayaMatchDekhoMatch> fixtures,
    Map<String,List<MayaMatchDekhoChannel>> directory,
  ) {
    final counts = <String,int>{};
    for(final fixture in fixtures){
      counts.update(eventKey(fixture.title),(n)=>n+1,ifAbsent:()=>1);
    }
    return fixtures.map((fixture){
      final key=eventKey(fixture.title);
      final extra=directory[key];
      if(key.isEmpty||counts[key]!=1||extra==null||extra.isEmpty)return fixture;
      final seen=<Uri>{};
      final combined=[...fixture.channels,...extra].where((c)=>seen.add(c.url)).toList();
      return MayaMatchDekhoMatch(fixture.page,fixture.title,fixture.poster,List.unmodifiable(combined));
    }).toList();
  }

  static final home = Uri.https('matchdekho.in', '/');
  static final schedule = Uri.https('allrounderlive.live', '/api/cricket.json');
  static final _watchPath = RegExp(r'^/live/([a-z0-9]+(?:-[a-z0-9]+)*)/?$');
  static final _fixtureSlug = RegExp(
    r'^[a-z0-9]+(?:-[a-z0-9]+)*$',
    caseSensitive: false,
  );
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
        uri.host != home.host ||
        !MayaCinemaMedia.publicHttps(uri))
      return null;
    final path = _watchPath.firstMatch(uri.path);
    if (path != null) return home.resolve('/live/' + path.group(1)!);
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
          title.length > 120)
        continue;

      final fixture = row['event'];
      final groups = [
        row['dashStreams'],
        row['hlsStreams'],
        row['streams'],
        row['channels'],
        if (fixture is Map) ...[fixture['dashStreams'], fixture['hlsStreams'], fixture['streams'], fixture['channels']],
      ];
      if (!groups.whereType<List>().any((list) => list.isNotEmpty)) continue;
      final key = _fixtureAliases[slug.toLowerCase()] ?? slug.toLowerCase();
      final existing = matches[key];
      final channels = <Uri, MayaMatchDekhoChannel>{
        if (existing != null)
          for (final channel in existing.channels) channel.url: channel,
      };
      var protected = existing?.issue == 'Provider license required';
      for (final group in groups.whereType<List>()) {
        for (final item in group) {
          final Map option;
          if (item is String) {
            option = {'url':item};
          } else if (item is Map) {
            option = item;
          } else {
            continue;
          }
          if (MayaMatchDekhoChannel.restricted(option)) protected = true;
          final hint = identical(group,row['hlsStreams']) || (fixture is Map && identical(group,fixture['hlsStreams']))
              ? 'hls' : identical(group,row['dashStreams']) || (fixture is Map && identical(group,fixture['dashStreams']))
              ? 'dash' : '';
          final channel = MayaMatchDekhoChannel.fromListing(option, hint:hint);
          if (channel != null) channels.putIfAbsent(channel.url, () => channel);
        }
      }

      final page =
          key == _fixtureAliases['ind-vs-srl']
              ? home.resolve('/live/ind-vs-srl')
              : _fixturePage(slug);
      final logo =
          fixture is Map
              ? Uri.tryParse(fixture['logo']?.toString() ?? '')
              : null;
      final poster = MayaCinemaMedia.publicHttps(logo) ? logo.toString() : '';
      matches[key] = MayaMatchDekhoMatch(
          existing?.page ?? page,
          existing?.title ?? title,
          existing != null && existing.poster.isNotEmpty ? existing.poster : poster,
          List.unmodifiable(channels.values),
          issue: channels.isNotEmpty ? '' : protected ? 'Provider license required' : 'No direct video link',
      );
    }
    return List.unmodifiable(matches.values);
  }
}

/// Keep a scheduled fixture in the result during temporary media outages so
/// the player can distinguish an interruption from a confirmed end.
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

  Future<List<MayaMatchDekhoMatch>> load({bool refresh = false, void Function(MayaMatchDekhoMatch)? onChecked}) {
    final pending = _pending;
    if (pending != null) return pending;
    final updated = _updated;
    if (!refresh &&
        updated != null &&
        _clock().difference(updated) < const Duration(seconds: 45)) {
      return Future.value(_matches);
    }
    if (refresh) _listedAt = null;
    return _pending = _fetch(onChecked)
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

  List<MayaMatchDekhoMatch>? _listing;
  DateTime? _listedAt;
  Future<List<MayaMatchDekhoMatch>>? _listingPending;

  List<MayaMatchDekhoMatch>? get cachedListing {
    final at = _listedAt;
    if (at == null || _clock().difference(at) >= const Duration(seconds: 45)) return null;
    return _listing;
  }

  Future<List<MayaMatchDekhoMatch>> listing({bool refresh = false}) {
    final pending = _listingPending;
    if (pending != null) return pending;
    final cached = cachedListing;
    if (!refresh && cached != null) return Future.value(cached);
    return _listingPending = _readListing().whenComplete(() => _listingPending = null);
  }

  Future<List<MayaMatchDekhoMatch>> _readListing() async {
    final client = _client ?? http.Client();
    try {
      final (body, _) = await _read(
        client,
        MayaMatchDekhoMatch.schedule,
        accept: 'application/json',
        limit: 768 * 1024,
      ).timeout(const Duration(seconds: 9));
      final rows = MayaMatchDekhoMatch.parse(body);
      _listing = rows;
      _listedAt = _clock();
      _updated = null;
      return rows;
    } finally {
      if (_client == null) client.close();
    }
  }

  Future<List<MayaMatchDekhoMatch>> _fetch(void Function(MayaMatchDekhoMatch)? onChecked) async {
    final client = _client ?? http.Client();
    try {
      final fixtures = await listing();
      return await Future.wait(
        fixtures.map((match) async {
          final issues = <String>{};
          final checked = <MayaMatchDekhoChannel>[];
          for (var offset = 0; offset < match.channels.length; offset += 12) {
            final batch = match.channels.skip(offset).take(12);
            final results = await Future.wait(batch.map((channel) => _probe(client, channel, issues)));
            checked.addAll(results.whereType<MayaMatchDekhoChannel>());
          }
          final result = MayaMatchDekhoMatch(
            match.page,
            match.title,
            match.poster,
            List.unmodifiable(checked),
            issue: checked.isNotEmpty ? '' : issues.isEmpty ? match.issue : issues.join(' · '),
          );
          onChecked?.call(result);
          return result;
        }),
      );
    } finally {
      if (_client == null) client.close();
    }
  }

  static Future<(String, Uri)> _read(
    http.Client client,
    Uri uri, {
    String accept = '*/*',
    int limit = 512 * 1024,
    int redirects = 0,
  }) async {
    final response = await client.send(
      http.Request('GET', uri)
        ..followRedirects = false
        ..headers['Accept'] = accept,
    );
    final location = response.headers['location'];
    if (redirects > 0 &&
        location != null &&
        const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
      await response.stream.listen((_) {}).cancel();
      final target = uri.resolve(location);
      if (!MayaCinemaMedia.publicHttps(target))
        throw const FormatException('Live source unavailable');
      return _read(
        client,
        target,
        accept: accept,
        limit: limit,
        redirects: redirects - 1,
      );
    }
    if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
      await response.stream.listen((_) {}).cancel();
      throw FormatException(response.statusCode==200 ? 'Playlist too large' : 'HTTP ${response.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      bytes.add(chunk);
      if (bytes.length > limit)
        throw const FormatException('Live source unavailable');
    }
    return (utf8.decode(bytes.takeBytes(), allowMalformed: true).trim(), uri);
  }

  static Future<MayaMatchDekhoChannel?> _probe(
    http.Client client, MayaMatchDekhoChannel channel, Set<String> issues,
  ) async {
    void record(Object error) {
      issues.add(error is TimeoutException ? 'Timed out' :
        error is FormatException && error.message.startsWith('HTTP ') ?
        error.message : 'Connection failed');
    }
    void invalid(String body) {
      issues.add(RegExp(r'ContentProtection|#EXT-X-(?:SESSION-)?KEY:',caseSensitive:false).hasMatch(body)
          ? 'Provider license required' : body.contains('#EXT-X-ENDLIST') ?
          'Stream ended' : 'Invalid live playlist');
    }
    Future<MayaMatchDekhoChannel?> verify() async {
      final (manifest,address) = await _read(client,channel.url,redirects:2);
      if (!MayaMatchDekhoChannel.clearLiveManifest(manifest,channel.format)) {
        invalid(manifest);
        return null;
      }
      if (channel.format!='hls'||!manifest.contains('#EXT-X-STREAM-INF:')) return channel;
      final variants = RegExp(
        r'^#EXT-X-STREAM-INF:[^\r\n]+\r?\n(?:#[^\r\n]*\r?\n|\s*\r?\n)*([^#\r\n]+)',
        multiLine:true,
      ).allMatches(manifest).take(4);
      var failed=false;
      for(final variant in variants){
        try{
          final media=address.resolve(variant.group(1)!.trim());
          if(!MayaCinemaMedia.publicHttps(media)){failed=true;continue;}
          final (playlist,finalUri)=await _read(client,media,redirects:2)
              .timeout(const Duration(seconds:3));
          if(MayaMatchDekhoChannel.clearLiveManifest(playlist,'hls') &&
              playlist.contains('#EXTINF:')){
            if(!failed || manifest.contains('TYPE=AUDIO'))return channel;
            return MayaMatchDekhoChannel(finalUri,channel.name,channel.language,'hls');
          }
          invalid(playlist);
        }catch(e){record(e);}
        failed=true;
      }
      if(issues.isEmpty)issues.add('No playable quality');
      return null;
    }
    try{return await verify().timeout(const Duration(seconds:10));}
    catch(e){record(e);return null;}
  }
}

class MayaMatchDekhoChannel {
  const MayaMatchDekhoChannel(this.url, this.name, this.language, this.format);

  final Uri url;
  final String name;
  final String language;
  final String format;

  static bool restricted(Map option) {
    const accessFields = [
      'key',
      'clearKey',
      'clearkey',
      'keys',
      'drm',
      'license',
      'licenseUrl',
      'authorization',
    ];
    return accessFields.any((field) => _specified(option[field]));
  }

  static MayaMatchDekhoChannel? fromListing(Map option, {String hint=''}) {
    if (restricted(option)) return null;
    final url = Uri.tryParse(
      (option['url'] ?? option['streamUrl'] ?? option['src'] ?? option['stream_url'] ?? option['manifestUrl'] ?? option['file'] ?? option['link'] ?? '')
          .toString()
          .trim(),
    );
    if (url == null || !MayaCinemaMedia.publicHttps(url) || url.hasFragment)
      return null;
    final path = url.path.toLowerCase();
    final type = (option['type'] ?? option['format'] ?? '').toString().trim().toLowerCase();
    final format =
        path.endsWith('.m3u8')
            ? 'hls'
            : path.endsWith('.mpd')
            ? 'dash'
            : switch (type) {
              'hls' || 'm3u8' || 'application/vnd.apple.mpegurl' || 'application/x-mpegurl' => 'hls',
              'dash' || 'mpd' || 'application/dash+xml' => 'dash',
              '' => hint,
              _ => '',
            };
    if (format.isEmpty) return null;
    final label = (option['title'] ?? option['name'] ?? option['label'] ?? option['language'] ?? option['lang'] ?? '').toString().trim();
    final name = label.isEmpty || label.length > 80 ? 'Live channel' : label;
    final rawLanguage =
        (option['language'] ?? option['lang'] ?? '').toString().trim();
    final language = rawLanguage.isEmpty
        ? (RegExp(r'\b(Hindi|English|Tamil|Telugu|Bengali|Kannada|Malayalam|Marathi|Gujarati|Punjabi|Urdu|Sinhala)\b', caseSensitive: false).firstMatch(name)?.group(0) ?? '')
        : rawLanguage.length <= 40 ? rawLanguage : '';
    return MayaMatchDekhoChannel(url, name, language, format);
  }

  static bool _specified(Object? value) => switch (value) {
    null || false => false,
    String value => value.trim().isNotEmpty,
    List value => value.isNotEmpty,
    Map value => value.isNotEmpty,
    _ => true,
  };

  static bool clearLiveManifest(String manifest, String format) {
    if (format == 'hls') {
      return manifest.startsWith('#EXTM3U') &&
          (manifest.contains('#EXT-X-STREAM-INF:') ||
              manifest.contains('#EXTINF:')) &&
          !manifest.contains('#EXT-X-ENDLIST') &&
          !manifest.contains('#EXT-X-PLAYLIST-TYPE:VOD') &&
          !RegExp(
            r'^#EXT-X-(?:SESSION-)?KEY:(?![^\r\n]*\bMETHOD=NONE(?:[, \r\n]|$))',
            multiLine: true,
          ).hasMatch(manifest);
    }
    return format == 'dash' &&
        RegExp(
          r'''<MPD\b[^>]*\btype\s*=\s*["']dynamic["']''',
          caseSensitive: false,
        ).hasMatch(manifest) &&
        !RegExp(
          r'ContentProtection|<[^>]*:pssh',
          caseSensitive: false,
        ).hasMatch(manifest);
  }
}
