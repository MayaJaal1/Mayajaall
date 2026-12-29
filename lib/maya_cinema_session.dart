import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:better_player/better_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'maya_catalog_data.dart';
import 'maya_catalog_player_script.dart';
import 'maya_cinema_episodes.dart';
import 'maya_cinema_links.dart';
import 'maya_cinema_media.dart';
import 'maya_cinema_observer.dart';
import 'maya_playback_sources.dart';
import 'maya_media_tracks.dart';

/// One preparation job survives the countdown-to-player route change.
/// Android retains the source session and the player is buffered before handoff.
class MayaCinemaSession with WidgetsBindingObserver {
  static const bridge = MethodChannel('mayajaal/cinema');
  static const mediaHeader = 'X-Maya-Media-Context';
  static MayaCinemaSession warm(Uri source,MayaCinemaMedia media) {
    final cached=_sessions[source.toString()+'|audio='];
    if(cached!=null && !cached._disposed && !cached._claimed && !cached._failed && cached.resolved?.url==media.url)return cached;
    cached?.dispose();
    while (_sessions.length >= 3) { _sessions.remove(_sessions.keys.first)?.dispose(); }
    final session=MayaCinemaSession._(source,MayaCatalogRepository.shared,null,null);
    _sessions[source.toString()+'|audio=']=session;WidgetsBinding.instance.addObserver(session);
    unawaited(session.media.then<void>((_) {},onError:(Object _,StackTrace __){}));
    unawaited(session._resolved(media).catchError((Object error,StackTrace stack)=>session._fail(error,stack)));
    return session;
  }
  /// A route-owned, already authorized direct stream. Never share signed URLs
  /// through the global catalog cache, and never start playback here.
  static MayaCinemaSession prepareAuthorizedDirect(Uri source,MayaCinemaMedia media) {
    final session=MayaCinemaSession._(source,MayaCatalogRepository.shared,null,null);
    WidgetsBinding.instance.addObserver(session);
    unawaited(session.media.then<void>((_) {},onError:(Object _,StackTrace __){}));
    unawaited(session._resolved(media).catchError((Object error,StackTrace stack)=>session._fail(error,stack)));
    return session;
  }
  static final _sessions = <String, MayaCinemaSession>{};
  static final _workingServers=<String,String>{};
  static final _seriesServer = <String, ({String name, DateTime at})>{};
  static final _titleServers = <String, ({String name, DateTime at})>{};
  static final _serverTiming=<String,({int ms,DateTime at})>{};
  static String _timingKey(Uri source,MayaCatalogServer server)=>'${source.host}|${server.name}|${server.index}';
  static void _recordServer(Uri source,MayaCatalogServer server,int elapsed,{bool failed=false}) {
    final key=_timingKey(source,server), previous=_serverTiming[key];
    final sample=failed?30000:elapsed.clamp(1,30000).toInt();
    final ms=previous==null||DateTime.now().difference(previous.at)>const Duration(minutes:20)?sample:((previous.ms+sample*2)/3).round();
    _serverTiming[key]=(ms:ms,at:DateTime.now());
    while(_serverTiming.length>100){_serverTiming.remove(_serverTiming.keys.first);}
  }
  static int? _recentTiming(Uri source,MayaCatalogServer server){
    final timing=_serverTiming[_timingKey(source,server)];
    return timing!=null&&DateTime.now().difference(timing.at)<const Duration(minutes:20)?timing.ms:null;
  }
  static const _priority = ['cineverse', 'vidrift', 'vidout'];
  static bool _multi(Uri uri) => MayaCatalogSource.siteHost(uri.host) == 'm1.multimovies.living';
  static int _rank(String name) {
    final key = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    final i = _priority.indexOf(key);
    return i < 0 ? _priority.length : i;
  }

  /// Outside MultiMovies the last successful source is still preferred.
  /// Nightflix's third advertised server passed the public playback check;
  /// its first two returned explicit player and upstream errors.
  static List<MayaCatalogServer> orderedServers(Uri source,List<MayaCatalogServer> servers,{String? lastWorking, String? titleServer}) {
    bool preferred(MayaCatalogServer server)=>lastWorking!=null?server.name==lastWorking:
      source.host=='nightflix.st'&&server.index==2;
    final indexed=servers.asMap().entries.toList();
    indexed.sort((a,b){
      if (_multi(source)) {
        final byRank = _rank(a.value.name).compareTo(_rank(b.value.name));
        return byRank != 0 ? byRank : a.key.compareTo(b.key);
      }
      if ((a.value.name == titleServer) != (b.value.name == titleServer)) {
        return a.value.name == titleServer ? -1 : 1;
      }
      final x=_recentTiming(source,a.value),y=_recentTiming(source,b.value);
      if(x!=null&&y!=null&&x!=y)return x.compareTo(y);
      // Treat an unmeasured server as a possible fallback rather than
      // repeatedly waiting on a recently failed server.
      final xScore=x??(preferred(a.value)?9000:12000);
      final yScore=y??(preferred(b.value)?9000:12000);
      final cmp=xScore.compareTo(yScore);
      if(cmp!=0)return cmp;
      return a.key.compareTo(b.key);
    });
    return indexed.map((e)=>e.value).toList();
  }
  static MayaCinemaSession prepare(Uri source, {bool force = false, MayaCatalogRepository? repository,
      Map<String,String>? debugDocuments, double? debugMinimumDuration,String audioLanguage='', bool exclusive=false,
      Set<String> skipHosts=const {}, bool allowSlowerServers = false}) {
    if (exclusive || skipHosts.isNotEmpty || allowSlowerServers) {
      final session = MayaCinemaSession._(source, repository ?? MayaCatalogRepository.shared,
        debugDocuments, debugMinimumDuration, audioLanguage: audioLanguage, skipHosts: skipHosts,
        allowSlowerServers: allowSlowerServers);
      WidgetsBinding.instance.addObserver(session);
      unawaited(session._start());
      return session;
    }
    final key = source.toString()+'|audio='+audioLanguage;
    final cached = _sessions[key];
    if (!force && cached != null && !cached._disposed && !cached._claimed && !cached._failed && DateTime.now().difference(cached.created) < const Duration(minutes: 2)) return cached;
    cached?.dispose();
    while (_sessions.length >= 3) { _sessions.remove(_sessions.keys.first)?.dispose(); }
    final session = MayaCinemaSession._(source, repository ?? MayaCatalogRepository.shared, debugDocuments, debugMinimumDuration,audioLanguage:audioLanguage);
    _sessions[key] = session;
    WidgetsBinding.instance.addObserver(session);
    unawaited(session._start());
    return session;
  }
  MayaCinemaSession._(this.source, this.repository, this._debugDocuments, this._debugMinimum,
    {this.audioLanguage = '', this.skipHosts = const {}, this.allowSlowerServers = false});
  final String audioLanguage;
  List<String> audioLabels = const [];
  String activeAudio = '';
  String _requestedLabel = '';
  MayaCatalogServer? _audioServer;

  MayaCinemaSession? _sevenProbe;
  bool explicitSevenAudio = false;
  bool _audioProbeOnly = false;
  int _scanRevision = 0;
  bool get canScanSeven => !_disposed && source.host == '7reels.cc' &&
      detail?.title.uri.host == '7reels.cc' && _audioServer != null;

  void stopSevenScan() {
    _scanRevision++;
    _sevenProbe?.dispose();
    _sevenProbe = null;
  }

  MayaCinemaSession openSevenAudio(MayaCatalogServer server, String code,
      {String siteLabel = '', bool probe = false}) {
    final data = detail;
    if (!canScanSeven || data == null || !data.servers.contains(server) || server.direct) {
      throw StateError('Stale episode or server');
    }
    final next = MayaCinemaSession._(source, repository, _debugDocuments, _debugMinimum,
        audioLanguage: code);
    next.detail = data;
    next._audioProbeOnly = probe;
    next._requestedLabel = siteLabel;
    WidgetsBinding.instance.addObserver(next);
    unawaited(next._prepareAudio(data, [server]));
    return next;
  }

  final _sevenFound = <MayaCatalogServer, (List<MayaNativeAudioTrack>, List<String>)>{};
  int _sevenOffset = 0;

  Future<void> scanSevenAudio(bool Function() alive,
      void Function(MayaCatalogServer, List<MayaNativeAudioTrack>, List<String>) report) async {
    stopSevenScan();
    final revision = _scanRevision;
    final data = detail;
    if (!canScanSeven || data == null) return;
    bool current() => revision == _scanRevision && !_disposed && alive() &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final seen = <int>{_audioServer!.index};
    for (final item in _sevenFound.entries) {
      if (!current()) return;
      if (data.servers.contains(item.key)) report(item.key, item.value.$1, item.value.$2);
    }
    final candidates = data.servers.where((s) => !s.direct && seen.add(s.index)).toList();
    if (candidates.isEmpty) return;
    final start = _sevenOffset % candidates.length;
    for (var i = 0; i < candidates.length; i++) {
      if (!current()) return;
      final index = (start + i) % candidates.length;
      _sevenOffset = index + 1;
      final server = candidates[index];
      final probe = openSevenAudio(server, 'hi', probe: true);
      _sevenProbe = probe;
      try {
        await probe.media.timeout(const Duration(seconds: 25));
        if (!current()) return;
        final tracks = await MayaNativeMediaTracks.audio(probe.previewController?.videoPlayerController?.textureId);
        if (!current()) return;
        final merged = <String, MayaNativeAudioTrack>{};
        for (final t in [...probe.preparedTracks, ...tracks]) {
          merged['${t.key}|${t.language}|${t.label}'] = t;
        }
        final found = merged.values.toList();
        _sevenFound[server] = (found, probe.audioLabels);
        report(server, found, probe.audioLabels);
      } catch (_) {
        // A missing mirror must not interrupt the current stream or later checks.
      } finally {
        if (identical(probe, _sevenProbe)) _sevenProbe = null;
        probe.dispose();
      }
    }
  }

  MayaCinemaSession? nextServer(String language) {
    final data = detail;
    final current = _audioServer;
    if (_disposed || data == null || current == null || !_multi(data.title.uri)) return null;
    final order = orderedServers(data.title.uri, data.servers).where((s) => !s.direct).toList();
    final excluded = {..._failedIndices, current.index};
    final remaining = order.where((s) => !excluded.contains(s.index)).toList();
    if (current.name.toLowerCase() == 'gd mirror' && audioLabels.length > 1 &&
        !_refreshedServer && language == audioLanguage) {
      // On a transport interruption, refresh this known multilingual
      // session once before falling back to unnamed alternatives.
      remaining.insert(0,current);
    }
    if (remaining.isEmpty && _refreshedServer) return null;
    final next = MayaCinemaSession._(source, repository, _debugDocuments, _debugMinimum,
        audioLanguage: language);
    next.detail = data;
    WidgetsBinding.instance.addObserver(next);
    next._failedIndices.addAll(excluded);
    next._refreshedServer = _refreshedServer || remaining.contains(current);
    unawaited(next._prepareAudio(data, remaining, refresh: next._refreshedServer ? null : current));
    return next;
  }

  // Reopen only the server that supplied these options. Never substitute
  // a different title or a different player during an explicit switch.
  MayaCinemaSession withAudio(String label, String code) {
    final data = detail;
    if (_disposed || data == null || !audioLabels.contains(label)) {
      throw const MayaCinemaSourceException('This audio track is no longer available.');
    }
    final next = MayaCinemaSession._(source, repository, _debugDocuments, _debugMinimum,
        audioLanguage: code, allowSlowerServers: true);
    next.detail = data;
    next._requestedLabel = label;
    WidgetsBinding.instance.addObserver(next);
    unawaited(next._prepareAudio(data, [_audioServer]));
    return next;
  }

  Future<void> _prepareAudio(MayaCatalogDetail data, List<MayaCatalogServer?> servers, {MayaCatalogServer? refresh}) async {
    unawaited(media.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
    try {
      final key = '${MayaCinemaEpisodes.identity(data.title.uri)}|audio=$audioLanguage';
      try {
        await _attemptBrowser(data, servers, key);
      } catch (_) {
        if (refresh == null || _disposed || _refreshedServer) rethrow;
        _refreshedServer = true;
        if (kDebugMode) debugPrint('MULTI_REFRESH ${refresh.name}');
        await _attemptBrowser(data, [refresh], key);
      }
    } catch (error, stack) {
      if (!_disposed && source.host == 'ghostflix.st' && error is! MayaCinemaSourceException &&
          error is! MayaCatalogException) {
        _fail(MayaCinemaSourceException(ghostLoadMessage(error,playback:true)),stack);
      } else if (!_disposed) {
        _fail(error, stack);
      }
    } finally {
      await _cancelServerAttempts();
    }
  }
  final Set<String> skipHosts;
  final bool allowSlowerServers;
  String get cacheKey=>source.toString()+'|audio='+audioLanguage;
  final Uri source;
  final MayaCatalogRepository repository;
  final Map<String,String>? _debugDocuments;
  final double? _debugMinimum;
  final created = DateTime.now();
  final _verificationGeneration = MayaPlaybackSources.verificationGeneration;
  bool get _canUpdateVerification => repository == MayaCatalogRepository.shared &&
      MayaPlaybackSources.verificationGeneration == _verificationGeneration;
  bool get isDisposed=>_disposed;
  bool get isClaimed=>_claimed;
  /// Reuse a prepared decoder only for the same title and requested audio.
  bool isReusableFor(Uri target, String audio) =>
      !_disposed && !_claimed && !_failed && source == target &&
      audioLanguage == audio &&
      DateTime.now().difference(created) < const Duration(minutes: 2);
  BetterPlayerController? get previewController=>_disposed||_claimed?null:_controller;
  final cinegramVerification = ValueNotifier(false);
  bool _cinegramBackupReady = false;
  final status = ValueNotifier('Preparing your video…');
  final _media = Completer<MayaCinemaMedia>();
  Future<MayaCinemaMedia> get media => _media.future;
  BetterPlayerController? _controller;
  Future<void>? _buffered;
  MayaCinemaMedia? resolved;
  MayaCatalogDetail? detail;
  bool _disposed = false, _claimed = false;
  bool _failed = false;
  final _serverAttempts = <_MayaCinemaServerAttempt>{};
  String _context = '';
  // Consume errors even if a user leaves the countdown before opening playback.
  void _fail(Object error, [StackTrace? stack]) {
    _failed = true;
    if (!_media.isCompleted) _media.completeError(error, stack);
  }
  Future<void> _start() async {
    unawaited(media.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
    try {
      status.value = 'Loading title details…';
      MayaCatalogDetail original;
      var hasOriginal = true;
      try {
        final refreshCinegram = source.host == 'cinegram.tv' && allowSlowerServers;
        final card = !refreshCinegram && source.host=='cinegram.tv' && source.path.startsWith('/movie/')
            ? await repository.rememberedDetail(source) : null;
        if(source.host=='7reels.cc'){
          original=await repository.detail(source,force:allowSlowerServers);
        } else if (card != null) {
          // Load the normal player directly from the selected listing. Preview
          // fetches richer metadata separately, without blocking playback.
          original = card;
        } else {
          original = await repository.libraryDetail(source,
              force: refreshCinegram || (source.host == 'ghostflix.st' && allowSlowerServers) ||
                  (source.host == '9xflix.review' && allowSlowerServers));
        }
      } catch (_) {
        if (source.host == 'ghostflix.st' || source.host == '7reels.cc') rethrow;
        final remembered = await repository.rememberedDetail(source);
        if (remembered == null) rethrow;
        original = remembered;
        hasOriginal = false;
      }
      if (_disposed) return;
      final tried = {...skipHosts};
      Object? failure;
      Future<bool> trySource(MayaCatalogDetail candidate) async {
        if (_disposed) return false;
        final host = MayaCatalogSource.siteHost(candidate.title.uri.host);
        if (!tried.add(host)) return false;
        detail = candidate;
        status.value = 'Connecting to $host…';
        try {
          await _attempt(candidate);
          return !_disposed;
        } catch (error) {
          failure = error;
          if (!_disposed && _canUpdateVerification) {
            MayaPlaybackSources.markUnavailable(MayaCatalogDisplay.playbackKey(candidate.title.uri));
          }
          return false;
        }
      }

      // Only metadata may overlap the original player. A successful primary
      // never waits for a lookup and never starts a second decoder.
      final cinegram = original.title.uri.host == 'cinegram.tv';
      final primaryHost = MayaCatalogSource.siteHost(original.title.uri.host);
      List<String> backupHosts() => MayaPlaybackSources.preferred({
        ...repository.discoveryHosts,
        if (cinegram && original.externalId.isNotEmpty && repository.additionalSources)
          'nightflix.st',
      }).where((host) => host != primaryHost && !tried.contains(host)).toList();

      Future<MayaCatalogDetail?> lookup(String host, MayaCatalogDetail card) async {
        if (_disposed) return null;
        try {
          final match = await repository.matchingDetails(card, source: source,
              audioLanguage: cinegram && audioLanguage == 'hi' ? '' : audioLanguage,
              onlyHost: host).first.timeout(Duration(seconds:
                  cinegram && host == 'm1.multimovies.living' ? 28 : 16));
          if (cinegram && !_disposed && match.title.uri.host != 'cinegram.tv') {
            _cinegramBackupReady = true;
          }
          return match;
        } catch (_) {
          return null;
        }
      }

      Future<MayaCatalogDetail> completeCard(MayaCatalogDetail card) async {
        if (!cinegram || card.externalId.isNotEmpty) return card;
        try {
          final full = await repository.detail(source).timeout(const Duration(seconds: 5));
          if (full.externalId.isNotEmpty && full.title.kind == card.title.kind &&
              MayaCatalogLibrary.name(full.title.title) == MayaCatalogLibrary.name(card.title.title) &&
              full.title.year == card.title.year) return full;
        } catch (_) { /* Keep the validated listing. */ }
        return card;
      }

      if(source.host=='7reels.cc'){
        if(await trySource(original) || _disposed)return;
        throw failure ?? const MayaCinemaSourceException('7Reels did not return playable media.');
      }
      if (source.host == 'ghostflix.st' && original.title.uri.host == source.host) {
        if (await trySource(original) || _disposed) return;
        throw failure ?? const MayaCinemaSourceException('GhostFlix did not provide a playable video.');
      }
      final primary = hasOriginal ? trySource(original) : Future.value(false);
      final card = completeCard(original);
      final prepared = <String, Future<MayaCatalogDetail?>>{};
      final preload = backupHosts();
      if (cinegram && preload.remove('m1.multimovies.living')) {
        preload.insert(0, 'm1.multimovies.living');
      }
      for (final host in preload.take(2)) {
        prepared[host] = card.then((value) => lookup(host, value));
      }
      if (await primary || _disposed) return;
      status.value = 'Checking another source for this title…';
      original = await card;
      if (_disposed) return;
      // An instant metadata response from a slower mirror must not monopolize
      // the only decoder while a matching native source is almost ready.
      if (cinegram && prepared.containsKey('m1.multimovies.living')) {
        final preferred = await prepared['m1.multimovies.living']!;
        if (_disposed) return;
        if (preferred != null && await trySource(preferred)) return;
        if (_disposed) return;
      }
      // Reuse the pending requests. Only expand the search on failure.
      final alternatives = Stream.fromFutures(backupHosts().map(
          (host) => prepared[host] ?? lookup(host, original)));
      await for (final alternate in alternatives) {
        if (_disposed || (alternate != null && await trySource(alternate))) return;
      }
      throw failure ?? const MayaCinemaSourceException('No playable source is available for this title.');
    } catch (error, stack) {
      if (!_disposed) _fail(error, stack);
    } finally {
      await _cancelServerAttempts();
    }
  }
  final _nineClients = <http.Client>{};
  Future<void> _tryNineFiles(MayaCatalogDetail data) async {
    final queue = data.downloads.map((file) => file.uri).toSet().iterator;
    final pending = <Uri,Future<(Uri,MayaCinemaMedia?)>>{};
    final seen = <Uri>{};
    final streams = <Uri,StreamIterator<MayaCinemaMedia>>{};
    final clients = <Uri,http.Client>{};
    Future<(Uri,MayaCinemaMedia?)> check(Uri link) async {
      final iterator = streams.putIfAbsent(link, () {
        final client = clients[link] = http.Client();
        _nineClients.add(client);
        return StreamIterator<MayaCinemaMedia>(MayaCinemaLinkResolver.playableFiles(
            [link], source: data.title.uri, client: client));
      });
      try {
        if (await iterator.moveNext().timeout(const Duration(seconds: 22))) {
          return (link, iterator.current);
        }
      } catch (_) { /* Exhaust this mirror only. */ }
      unawaited(iterator.cancel());
      final client = clients.remove(link);
      if (client != null && _nineClients.remove(client)) client.close();
      return (link,null);
    }
    void fill() {
      while (!_disposed && pending.length < 3 && queue.moveNext()) {
        final url = queue.current;
        pending[url] = check(url);
      }
    }
    try {
      status.value = 'Checking available video files…';
      fill();
      while (!_disposed && pending.isNotEmpty) {
        final (link,media) = await Future.any(pending.values);
        pending.remove(link);
        if (_disposed) return;
        if (media != null && seen.add(media.url)) {
          try {
            await _resolved(media);
            return;
          } catch (_) {
            if (_disposed) return;
            status.value = 'Trying another quality…';
          }
        }
        // Resume this quality after a duplicate or a failed native prepare.
        if (media != null && !_disposed) pending[link] = check(link);
        fill();
      }
      if (!_disposed) throw const MayaCinemaSourceException('No playable file was found for this title.');
    } finally {
      _closeNineFiles();
      for (final iterator in streams.values) { unawaited(iterator.cancel()); }
    }
  }
  void _closeNineFiles() {
    for (final client in _nineClients) { client.close(); }
    _nineClients.clear();
  }
  List<MayaNativeAudioTrack> preparedTracks = const [];
  final _ghostClients = <http.Client>{};
  void _stopGhostChecks() {
    for (final client in _ghostClients) { client.close(); }
    _ghostClients.clear();
  }
  Future<bool> _ghostFiles(MayaCatalogDetail data) async {
    final links = <Uri>{
      for (final server in data.servers) if (server.direct) server.uri,
      for (final file in data.downloads) file.uri,
    }.iterator;
    final pending = <Uri,Future<(Uri,MayaCinemaMedia?)>>{};
    Future<(Uri,MayaCinemaMedia?)> check(Uri uri) async {
      final client = http.Client();
      _ghostClients.add(client);
      try {
        final media = await MayaCinemaLinkResolver.resolve([uri],source:data.ghostWatchPage ?? data.title.uri,client:client)
            .timeout(const Duration(seconds:9));
        return (uri,media);
      } catch (_) {
        return (uri,null);
      } finally {
        if (_ghostClients.remove(client)) client.close();
      }
    }
    try {
      final seen = <Uri>{};
      while (!_disposed) {
        while (pending.length<3 && links.moveNext()) {
          pending[links.current] = check(links.current);
        }
        if (pending.isEmpty) break;
        final (link,media) = await Future.any(pending.values);
        pending.remove(link);
        if (_disposed || media == null || !seen.add(media.url)) continue;
        try {
          await _resolved(media);
          return true;
        } catch (_) {
          if (!_disposed) status.value = 'Checking another quality…';
        }
      }
      return false;
    } finally { _stopGhostChecks(); }
  }
  Future<void> _attempt(MayaCatalogDetail data) async {
      if (data.title.uri.host == 'ghostflix.st') {
        if (await _ghostFiles(data) || _disposed) return;
        if (!data.browserPlayback) {
          throw const MayaCinemaSourceException('No playable file is available for this title.');
        }
        final controls = data.servers.where((s) => !s.direct && s.uri == (data.ghostWatchPage ?? data.title.uri)).toList();
        return _attemptBrowser(data, controls.isEmpty ? <MayaCatalogServer?>[null] : controls,
            MayaCinemaEpisodes.identity(data.title.uri));
      }
      if (data.title.uri.host == '9xflix.review' && !data.browserPlayback && data.downloads.isNotEmpty) {
        return _tryNineFiles(data);
      }
      final titleKey = '${MayaCinemaEpisodes.identity(data.title.uri)}|audio=$audioLanguage';
      final remembered = _titleServers[titleKey];
      final choices = orderedServers(data.title.uri, data.servers,
        lastWorking: _workingServers[data.title.uri.host],
        titleServer: remembered != null && DateTime.now().difference(remembered.at) < const Duration(hours: 2)
            ? remembered.name : null);
      // The episode provider offers named language renditions that are
      // often missing on the other mirrors for this catalog.
      if (_multi(data.title.uri) && (MayaCinemaEpisodes.isEpisode(source) ||
          MayaCinemaEpisodes.isEpisode(data.title.uri) || data.episodes.isNotEmpty)) {
        final prior = _seriesServer[data.title.uri.host];
        final name = prior != null && DateTime.now().difference(prior.at) < const Duration(minutes:20)
            ? prior.name.toLowerCase() : 'gd mirror';
        final i = choices.indexWhere((s)=>s.name.toLowerCase()==name);
        if (i>0) choices.insert(0,choices.removeAt(i));
      }
      // Remember only a successful server name for this exact title/audio.
      // Resolve a fresh URL every time, preserving all other fallbacks.
      if (_multi(data.title.uri) && remembered != null &&
          DateTime.now().difference(remembered.at) < const Duration(minutes:20)) {
        final i = choices.indexWhere((s)=>s.name==remembered.name);
        if (i>0) choices.insert(0,choices.removeAt(i));
      }
      final ordered = _multi(data.title.uri) && data.browserPlayback &&
          choices.any((server) => _rank(server.name) < _priority.length);
      if (ordered) {
        final pages = choices.where((server) => !server.direct).toList();
        if (pages.isNotEmpty) {
          try {
            await _attemptBrowser(data, pages, titleKey);
            return;
          } catch (_) {
            if (_disposed) return;
            if (!choices.any((server) => server.direct)) {
              // Refresh the two primary video hosts once after a cold-start
              // failure. Keep this bounded by the route preparation deadline.
              if (DateTime.now().difference(created).inSeconds >= 65) rethrow;
              var retry = pages.where((s) => _rank(s.name)==0 || _rank(s.name)==2).toList();
              var retryData = data;
              if (MayaCinemaEpisodes.isEpisode(data.title.uri) || data.episodes.isNotEmpty) {
                status.value = 'Refreshing episode sources…';
                try {
                  final fresh = await repository.libraryDetail(data.title.uri, force: true)
                      .timeout(const Duration(seconds: 5));
                  if (_disposed) return;
                  if (fresh.title.uri == data.title.uri && fresh.browserPlayback) {
                    final updated = orderedServers(fresh.title.uri, fresh.servers)
                        .where((s) => !s.direct).toList();
                    if (updated.isNotEmpty) {
                      retryData = fresh;
                      detail = fresh;
                      retry = updated.take(3).toList();
                    }
                  }
                } catch (_) {
                  // Keep the original retry list when metadata is unavailable.
                }
                if (_disposed || DateTime.now().difference(created).inSeconds >= 65) rethrow;
              }
              if (retry.isEmpty) rethrow;
              status.value = 'Refreshing video sources…';
              await _attemptBrowser(retryData, retry, titleKey);
              return;
            }
          }
        }
      }
      if (!data.browserPlayback || data.servers.any((s) => s.direct)) {
        Object? rejectedFile;
        final files = MayaCinemaLinkResolver.playableFiles([
          ...choices.where((s) => s.direct).map((s) => s.uri), ...data.downloads.take(4).map((d) => d.uri),
        ], source: data.title.uri);
        await for (final file in files.take(3)) {
          if (_disposed) return;
          try {
            await _resolved(file);
            return;
          } catch (error) {
            rejectedFile = error;
          }
        }
        if (_disposed) return;
        if (!data.browserPlayback || ordered) {
          throw rejectedFile ?? const MayaCinemaSourceException('A playable file is not available for this title right now.');
        }
      }
      if (source.host=='cinegram.tv' && data.title.uri.host=='7reels.cc') {
        // Use advertised controls only and try one decoder at a time.
        const priority=[3,1,4,5,0,2];
        choices.sort((a,b)=>priority.indexOf(a.index).compareTo(priority.indexOf(b.index)));
      }
      final attempts = choices.isEmpty ? <MayaCatalogServer?>[null] : choices.cast<MayaCatalogServer?>();
      await _attemptBrowser(data, attempts, titleKey);
  }

  final _failedIndices = <int>{};
  bool _refreshedServer = false;
  String get selectedServerName => _audioServer?.name ?? "";

  Future<bool> confirmsLanguage(String code) async {
    final tracks = await MayaNativeMediaTracks.audio(_controller?.videoPlayerController?.textureId);
    return !_disposed && code.isNotEmpty && tracks.any((t) => t.selected &&
        (MayaContentLanguage.code(t.language) == code || MayaContentLanguage.code(t.label)==code ||
        (tracks.length==1 && MayaContentLanguage.code(t.language).isEmpty &&
         MayaContentLanguage.code(activeAudio)==code)));
  }
  // Limit discovery only. Player preparation remains serialized.
  static int initialProbeCount(Uri source, Uri title, int available, {required bool selectingAudio}) {
    if (available <= 0) return 0;
    if (selectingAudio || source.host == 'cinegram.tv') return 1;
    final limit = _multi(title) ? (_multi(source) ? 4 : 2)
        : title.host == '7reels.cc' && source.host == title.host ? 4 : 1;
    return available < limit ? available : limit;
  }

  Future<void> _attemptBrowser(MayaCatalogDetail data, List<MayaCatalogServer?> servers, String titleKey) async {
    final multi = _multi(data.title.uri);
    final seven = data.title.uri.host == '7reels.cc';
    final sevenWindow = seven && source.host == '7reels.cc' &&
        servers.length > 1 && _requestedLabel.isEmpty;
    final probeCount = initialProbeCount(source, data.title.uri, servers.length,
        selectingAudio: _requestedLabel.isNotEmpty);
    final paired = probeCount > 1;
    final staggered = !sevenWindow && !multi && !(seven && data.title.uri.path.startsWith('/tv/')) && source.host != 'cinegram.tv' && servers.length > 1 &&
        (seven || MayaCatalogSource.sameOrigin(data.title.uri));
    final overlap = paired || staggered;
    final remaining = servers.iterator;
    final running = <_MayaCinemaServerAttempt, Future<_MayaCinemaAttemptResult>>{};
    Object? failure;

    void startNext() {
      if (_disposed || (paired && _serverAttempts.length >= probeCount) || !remaining.moveNext()) return;
      final attempt = _MayaCinemaServerAttempt(remaining.current);
      _serverAttempts.add(attempt);
      running[attempt] = _observe(attempt, data, quick: overlap).then(
        (media) => (attempt: attempt, media: media, error: null),
        onError: (Object error, StackTrace _) => (attempt: attempt, media: null, error: error),
      );
    }

    final backup = Completer<_MayaCinemaAttemptResult?>();
    final timer = staggered ? Timer.periodic(Duration(milliseconds: seven ? 400 : 750), (timer) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
      timer.cancel();
      backup.complete(null);
    }) : null;
    var canStartBackup = staggered;

    void recordFailure(_MayaCinemaServerAttempt attempt, Object error) {
      failure = error;
      if (_audioProbeOnly) return;
      final server = attempt.server;
      if (server != null) {
        // Only exclude a server that actually failed during playback.
        // A transient startup timeout may recover on the next playback request.
        _recordServer(data.title.uri, server, attempt.clock.elapsedMilliseconds, failed: true);
        if (_multi(data.title.uri) && _seriesServer[data.title.uri.host]?.name == server.name) {
          _seriesServer.remove(data.title.uri.host);
        }
        if (_titleServers[titleKey]?.name == server.name) _titleServers.remove(titleKey);
      }
      if (kDebugMode) debugPrint('Cinema source ${source.host}: ${error is MayaCinemaSourceException ? error.message : error.runtimeType}');
    }

    Future<void> finishAttempt(_MayaCinemaServerAttempt attempt) async {
      running.remove(attempt);
      _serverAttempts.remove(attempt);
      await attempt.close();
    }

    Future<void> prepareBackup(
      Completer<_MayaCinemaAttemptResult?> decoderDone,
      Completer<void> backupReady,
      Stopwatch decoderClock,
    ) async {
      if (canStartBackup) await Future.any([backup.future, decoderDone.future]);
      while (!_disposed && !decoderDone.isCompleted) {
        canStartBackup = false;
        // The active decoder still owns one slot until it finishes.
        if (!sevenWindow && running.isEmpty) startNext();
        if (running.isEmpty) return;
        final outcome = await Future.any<_MayaCinemaAttemptResult?>([
          ...running.values, decoderDone.future,
        ]);
        if (outcome == null || _disposed || decoderDone.isCompleted) return;
        if (outcome.media != null) {
          // Give the active decoder time to finish. Cut its wait short only
          // when a second server has already supplied a verified stream.
          final grace = Duration(seconds: seven ? 5 : 7) - decoderClock.elapsed;
          if (grace > Duration.zero) {
            await Future.any<void>([
              Future<void>.delayed(grace),
              decoderDone.future.then<void>((_) {}),
            ]);
          }
          if (!_disposed && !decoderDone.isCompleted) backupReady.complete();
          return;
        }
        recordFailure(outcome.attempt, outcome.error!);
        await finishAttempt(outcome.attempt);
        if (sevenWindow && !decoderDone.isCompleted) startNext();
      }
    }

    if (overlap) status.value = 'Finding a working video server…';
    startNext();
    // Race discovery only. The loop owns a single decoder and its audio.
    for (var i = 1; i < probeCount; i++) { startNext(); }
    try {
      while (!_disposed && running.isNotEmpty) {
        final ready = await Future.any<_MayaCinemaAttemptResult?>([
          ...running.values,
          if (canStartBackup) backup.future,
        ]);
        if (_disposed) return;
        if (ready == null) {
          canStartBackup = false;
          startNext();
          continue;
        }

        final outcome = ready;
        final attempt = outcome.attempt;
        running.remove(attempt);
        final server = attempt.server;
        final decoderDone = Completer<_MayaCinemaAttemptResult?>();
        final backupReady = Completer<void>();
        Future<void>? preparingBackup;
        var switchedToBackup = false;
        try {
          final media = outcome.media;
          if (media == null) throw outcome.error!;
          _context = attempt.takeContext();
          _audioServer = server;
          audioLabels = attempt.audioLabels;
          activeAudio = attempt.activeAudio;
          if (overlap) preparingBackup = prepareBackup(decoderDone, backupReady, Stopwatch()..start());
          await _resolved(media, backupReady: overlap && !allowSlowerServers ? backupReady.future : null, onPrepared: () {
            if (server != null) {
              if (multi || source.host == 'cinegram.tv') {
                _failedIndices.remove(server.index);
                if (data.episodes.isNotEmpty && audioLabels.length > 1) {
                  _seriesServer[data.title.uri.host] = (name:server.name,at:DateTime.now());
                }
                if (kDebugMode) debugPrint('MULTI_SELECTED ${server.name} ms=${DateTime.now().difference(created).inMilliseconds} format=${media.format} bytes=${media.fileSizeBytes}');
              }
              if (_audioProbeOnly) { unawaited(_cancelServerAttempts()); return; }
              _recordServer(data.title.uri, server, attempt.clock.elapsedMilliseconds);
              _workingServers[data.title.uri.host] = server.name;
              _titleServers.remove(titleKey);
              _titleServers[titleKey] = (name: server.name, at: DateTime.now());
              if (_titleServers.length > 128) _titleServers.remove(_titleServers.keys.first);
            }
            unawaited(_cancelServerAttempts());
          });
          return;
        } on _MayaCinemaBackupReady {
          switchedToBackup = true;
          if (kDebugMode) debugPrint('Cinema source ${source.host}: switching from a stalled decoder to a verified backup.');
        } catch (error) {
          if (_disposed) return;
          recordFailure(attempt, error);
        } finally {
          decoderDone.complete(null);
          await preparingBackup;
          await finishAttempt(attempt);
        }
        // Refill one freed slot without waiting for slow peers.
        if (!switchedToBackup) {
          startNext();
        }
      }
      if (!_disposed) throw failure ?? const MayaCinemaSourceException('No playable stream was returned by this title.');
    } finally {
      timer?.cancel();
      await _cancelServerAttempts();
    }
  }

  Future<MayaCinemaMedia> _observe(_MayaCinemaServerAttempt attempt, MayaCatalogDetail data, {required bool quick}) async {
    if (_disposed) throw const MayaCinemaSourceException('Video preparation was closed.');
    final server = attempt.server;
    if (kDebugMode) debugPrint('AUDIO_SERVER ${server?.index} ${server?.name} ${server?.uri.host}');
    if (!quick) status.value = 'Connecting to ${server?.name ?? 'video source'}…';
    final found = attempt.result;
    // The user can leave before Android finishes opening the WebView.
    unawaited(found.future.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
    bool checking = false;
    final page = data.ghostWatchPage ?? MayaCatalogProviders.playbackPage(data.title.uri);
    // Keep other providers' timing even when reached as a fallback.
    final cinegramPage = source.host == 'cinegram.tv' && page.host == 'cinegram.tv';
    final minimum = kDebugMode && _debugMinimum != null ? _debugMinimum! : 120.0;
    final observer = cinegramPage
        ? mayaCinemaObserverScript.replaceFirst('const playerHost=', r"""
      if (!window.__mayaCinegramNotice && document.body &&
          (/rotate the circle to match the background|slide to rotate|verify you are human/i.test(document.body.innerText.slice(0,4096)) ||
           document.querySelector('.g-recaptcha,.h-captcha,.cf-turnstile'))) {
        window.__mayaCinegramNotice = true;
        emit({type:'cinegramVerification'});
      }
      const playerHost=""")
        : mayaCinemaObserverScript;
    final id = await bridge.invokeMethod<int>('open', {
      'source': page.toString(), 'prepareScript': mayaCinemaPlayerScript(page, server?.index),
      'observerScript': observer
        .replaceFirst('const sevenAudio = false;', "const sevenAudio = ${data.title.uri.host == '7reels.cc'};")
        .replaceFirst('const minimumDuration = 120;', 'const minimumDuration = $minimum;')
        .replaceFirst("const mirrorOrigin = '';", "const mirrorOrigin = ${jsonEncode(_multi(page) && server != null && !server.direct ? server.uri.origin : '')};")
        .replaceFirst('const diagnostics = false;', 'const diagnostics = $kDebugMode;')
        .replaceFirst("const requestedLabel = '';",'const requestedLabel = ${jsonEncode(_requestedLabel)};')
        .replaceFirst("const preferredAudio = '';",'const preferredAudio = ${jsonEncode(audioLanguage.isEmpty && (_multi(data.title.uri) || const {'7reels.cc','cinegram.tv'}.contains(page.host)) ? 'hi' : audioLanguage)};') +
        ((MayaCatalogSource.sameOrigin(page) || const {'7reels.cc','cinegram.tv'}.contains(page.host)) ? '\n${mayaCinemaBootstrapScript(page, server?.index)}' : ''),
      'minimumDuration': minimum,
      'serverOrigins': data.servers.map((s) => s.uri.origin).toSet().toList(),
      if (kDebugMode && _debugDocuments != null) 'debugDocuments': _debugDocuments,
    });
    attempt.nativeId = id;
    if (id == null || attempt.closed) {
      await attempt.closeBrowser();
      throw const MayaCinemaSourceException('Video preparation was closed.');
    }
    final channel = MethodChannel('mayajaal/cinema_source/$id');
    attempt.channel = channel;
    channel.setMethodCallHandler((call) async {
      if (attempt.closed || found.isCompleted) return;
      if (cinegramPage && call.method == 'cinegramVerification') {
        if (!_disposed) cinegramVerification.value = true;
        return;
      }
      if (call.method == 'status') { if (!quick) status.value = '${call.arguments}'; return; }
      if(call.method=='diagnostic'){if(kDebugMode)debugPrint('Cinema: ${call.arguments}');return;}
      if(call.method=='sourceFailed'){
        found.completeError(const MayaCinemaSourceException('This server is unavailable. Trying another source.'));
      } else if (call.method == 'error') {
        found.completeError(MayaCinemaSourceException(call.arguments == 'protected'
          ? 'This source requires protected playback.' : 'The video source could not connect.'));
      } else if (call.method == 'media' && !checking) {
        final event = call.arguments;
        final context = event is Map ? (event['context']?.toString() ?? '') : '';
        attempt.context = context;
        final candidate = MayaCinemaMedia.fromEvent(call.arguments, minimumDuration: minimum);
        if (candidate == null) return;
        checking = true;
        try {
          if (!quick) status.value = 'Checking video and audio…';
          MayaCinemaMedia checked;
          if (context.isNotEmpty) {
            final raw = await bridge.invokeMapMethod<String,dynamic>('probe', {'context':context,'url':candidate.url.toString()}).timeout(Duration(seconds: cinegramPage ? 18 : 12));
            final address = Uri.tryParse('${raw?['url'] ?? ''}');
            if (!MayaCinemaMedia.publicHttps(address)) throw const MayaCinemaSourceException('Invalid video response.');
            checked = MayaCinemaMedia(url:address!,headers:Map<String,String>.from(raw?['headers'] ?? {}),
              format:'${raw?['format'] ?? ''}',duration:candidate.duration,
              fileSizeBytes: (raw?['fileSizeBytes'] as num?)?.toInt() ?? 0);
          } else {
            try {
              checked = await MayaCinemaProbe.verify(candidate);
            } on MayaCinemaSourceException catch (error) {
              // Retry only a timed-out prefix read, never an HTTP refusal.
              if (!cinegramPage || _disposed || attempt.closed || found.isCompleted ||
                  error.message != 'The video source is taking too long. Please retry.') {
                rethrow;
              }
              checked = await MayaCinemaProbe.verify(candidate);
            }
          }
          if (!found.isCompleted && !attempt.closed) {
            final rawLabels = event is Map ? event['audioLabels'] : null;
            final labels = rawLabels is List ? rawLabels.whereType<String>()
                .where((s) => s.isNotEmpty && s.length <= 64 &&
                    !RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(s))
                .take(data.title.uri.host == '7reels.cc' ? rawLabels.length : 32).toSet().toList() : <String>[];
            final active = event is Map ? event['activeAudio'] : null;
            attempt.audioLabels = List<String>.unmodifiable(labels);
            attempt.activeAudio = active is String && labels.contains(active) ? active : '';
            if (_requestedLabel.isNotEmpty && attempt.activeAudio != _requestedLabel) {
              found.completeError(const MayaCinemaSourceException('Audio change was not confirmed.'));
            } else {
              found.complete(checked);
            }
          }
        } catch (error) {
          if(kDebugMode)debugPrint('Cinema probe ${candidate.url.host}: ${error.runtimeType}');
          if (!found.isCompleted && !attempt.closed) {
            await channel.invokeMethod<void>('rejectMedia', candidate.url.toString()).catchError((Object _) {});
          }
        } finally { checking = false; }
      }
    });
    var activeTicks = 0;
    final deadline = Timer.periodic(const Duration(milliseconds:250), (timer) {
      if (found.isCompleted) { timer.cancel(); return; }
      final lifecycle=WidgetsBinding.instance.lifecycleState;
      final rank = _rank(server?.name ?? '');
      // 250 ms ticks. Allow a late probe to finish before moving on.
      // Let the native player start a matched alternative during preview.
      // Keep the original timeout when no matching title is available.
      final earlyBackup = cinegramPage && !checking && !allowSlowerServers &&
          _cinegramBackupReady && _requestedLabel.isEmpty;
      final cinegramTicks = (allowSlowerServers ? 30 : earlyBackup
          ? (cinegramVerification.value ? 4 : 9) : 20) * 4;
      final limit = cinegramPage
          ? cinegramTicks + (checking ? 76 : 0)
          : source.host=='cinegram.tv' && page.host!='cinegram.tv' && !checking && !allowSlowerServers
          ? 32 : page.host=='cinegram.tv' ? (checking || allowSlowerServers ? 104 : 52) : _multi(data.title.uri) && _requestedLabel.isEmpty
          ? (checking || allowSlowerServers ? 80 : (rank == 3 && server?.name.toLowerCase() == 'gd mirror'
              ? 88 : const [88, 20, 64, 36][rank]))
          : page.host=='7reels.cc' && page.path.startsWith('/tv/') ? (allowSlowerServers ? 104 : checking ? 84 : 52)
          : (quick && !allowSlowerServers && !checking ? 44 : 72);
      if (attempt.closed || ((lifecycle == null || lifecycle == AppLifecycleState.resumed) && ++activeTicks >= limit)) {
        timer.cancel();found.completeError(const MayaCinemaSourceException('The video source is taking too long. Please retry.'));
      }
    });
    try {
      await channel.invokeMethod<void>('start');
      return await found.future;
    } finally {
      deadline.cancel();
      await attempt.closeBrowser();
    }
  }
  Future<void> _resolved(MayaCinemaMedia value, {VoidCallback? onPrepared, Future<void>? backupReady}) async {
    if (_disposed) return;
    resolved = value;
    status.value = 'Buffering your video…';
    _buffered = _prebuffer(value, backupReady: backupReady);
    try { await _buffered; }
    catch (_) {
      _controller?.dispose(forceDispose:true);
      _controller=null;
      resolved=null;
      _buffered=null;
      final context = _context;
      _context = '';
      unawaited(_forgetContext(context));
      rethrow;
    }
    if (!_disposed && !_media.isCompleted) {
      onPrepared?.call();
      final source = detail?.title.uri;
      final video = _controller?.videoPlayerController?.value;
      final size = video?.size;
      if (_canUpdateVerification && source != null &&
          size != null && size.width > 0 && size.height > 0 &&
          (video?.duration ?? Duration.zero) > Duration.zero) {
        MayaPlaybackSources.markPlayable(MayaCatalogDisplay.playbackKey(source));
      }
      _media.complete(value);
    }
  }
  Future<void> _prebuffer(MayaCinemaMedia value, {Future<void>? backupReady}) async {
    final controller = BetterPlayerController(const BetterPlayerConfiguration(
      autoPlay:false, autoDispose:false, handleLifecycle:false, allowedScreenSleep:false,
      aspectRatio:null, fit:BoxFit.contain,
      controlsConfiguration:BetterPlayerControlsConfiguration(showControls:false),
    ));
    _controller = controller;
    final ready = Completer<void>();
    controller.addEventsListener((event) {
      if (ready.isCompleted) return;
      if (event.betterPlayerEventType == BetterPlayerEventType.initialized) ready.complete();
      if (event.betterPlayerEventType == BetterPlayerEventType.exception) {
        if (kDebugMode) debugPrint('MULTI_DECODER $selectedServerName ${event.parameters?['exception']?.toString().split('https:').first}');
        ready.completeError(const MayaCinemaSourceException('The selected source could not be buffered.'));
      }
    });
    unawaited(ready.future.catchError((Object _) {}));
    // One shared initialization deadline; do not wait twice for the same decoder.
    final initialized = Future.wait<void>([
      controller.setupDataSource(BetterPlayerDataSource(BetterPlayerDataSourceType.network,value.url.toString(),
        headers:value.headers,
        useAsmsAudioTracks:detail?.title.uri.host == '7reels.cc' || !value.headers.containsKey(mediaHeader),
        useAsmsTracks:true,
        videoFormat:value.format=='hls'?BetterPlayerVideoFormat.hls:null,
        bufferingConfiguration:const BetterPlayerBufferingConfiguration(
          minBufferMs:10000,maxBufferMs:20000,bufferForPlaybackMs:750,bufferForPlaybackAfterRebufferMs:2500,
        ))),
      ready.future,
    ], eagerError: true).then<void>((_) {});
    final preparing = backupReady == null ? initialized : Future.any<void>([
      initialized,
      backupReady.then<void>((_) => throw const _MayaCinemaBackupReady()),
    ]);
    final data = detail;
    final fast = data != null && _multi(data.title.uri) && !allowSlowerServers && _requestedLabel.isEmpty;
    final hasNamedAudio = audioLabels.length > 1;
    final timeoutSeconds = !fast ? 20 : hasNamedAudio ? 30 :
        data!.servers.any((s)=>_rank(s.name)<3) ? 16 : 9;
    await preparing.timeout(Duration(seconds:timeoutSeconds));
    if (_disposed || !identical(controller, _controller)) return;
    // The player restores the user's volume after it claims this decoder.
    await controller.setVolume(0);
    if (!_disposed && data != null && (source.host=='ghostflix.st' || source.host=='cinegram.tv' || data.title.uri.host == 'cinegram.tv' || data.title.uri.host == '7reels.cc' || data.title.uri.host == '9xflix.review' || data.title.uri.host == 'ghostflix.st' ||
        (_multi(data.title.uri) && data.servers.any((s) => _rank(s.name) < _priority.length)))) {
      status.value = 'Checking audio…';
      final id = controller.videoPlayerController?.textureId;
      final valid = await MayaNativeMediaTracks.ensureSelected(id, audioLanguage,
          alive: () => !_disposed && identical(controller, _controller));
      if (_disposed) return;
      if (!valid) throw const MayaCinemaSourceException('No playable audio on this server.');
      final wanted = MayaContentLanguage.code(audioLanguage.isEmpty ? 'hi' : audioLanguage);
      final tracks = await MayaNativeMediaTracks.audio(id,quick:true);
      if (_disposed) return;
      if (source.host=='ghostflix.st' || source.host=='cinegram.tv' || const {'ghostflix.st','7reels.cc','cinegram.tv'}.contains(data.title.uri.host)) preparedTracks = List.unmodifiable(tracks);
      for (final track in tracks) {
        if (wanted.isEmpty || (MayaContentLanguage.code(track.language) != wanted &&
            MayaContentLanguage.code(track.label) != wanted)) continue;
        if (track.selected || await MayaNativeMediaTracks.selectVerified(id,track)) break;
        if (_disposed) return;
      }
    }
    if (!_disposed && source.host == 'cinegram.tv') cinegramVerification.value = false;
    if (!_disposed) status.value = 'Ready to play';
  }
  Future<BetterPlayerController?> takeController() async {
    await media;
    try { await _buffered; } catch (_) { _controller?.dispose(forceDispose:true);_controller=null; }
    if (_disposed || _claimed) return null;
    _claimed = true;
    if(identical(_sessions[cacheKey],this))_sessions.remove(cacheKey);
    final controller = _controller;_controller=null;
    return controller;
  }
  static Future<void> _forgetContext(String context) async {
    if (context.isEmpty) return;
    try { await bridge.invokeMethod<void>('forget', {'context': context}); } catch (_) {}
  }
  Future<void> _cancelServerAttempts() async {
    final attempts = _serverAttempts.toList();
    _serverAttempts.clear();
    await Future.wait(attempts.map((attempt) => attempt.close()));
  }
  void dispose() {
    if (_disposed) return;_disposed=true;
    WidgetsBinding.instance.removeObserver(this);
    stopSevenScan();
    _closeNineFiles();
    _stopGhostChecks();
    _fail(const MayaCinemaSourceException('Video preparation closed.'));
    _controller?.dispose(forceDispose:true);_controller=null;
    unawaited(_cancelServerAttempts());
    unawaited(_forgetContext(_context));
    _context = '';
    if (identical(_sessions[cacheKey],this)) _sessions.remove(cacheKey);
  }
}

class _MayaCinemaBackupReady implements Exception {
  const _MayaCinemaBackupReady();
}

typedef _MayaCinemaAttemptResult = ({
  _MayaCinemaServerAttempt attempt, MayaCinemaMedia? media, Object? error,
});

class _MayaCinemaServerAttempt {
  _MayaCinemaServerAttempt(this.server);

  final MayaCatalogServer? server;
  List<String> audioLabels = const [];
  String activeAudio = '';
  final clock = Stopwatch()..start();
  final result = Completer<MayaCinemaMedia>();
  MethodChannel? channel;
  int? nativeId;
  String context = '';
  bool closed = false;

  String takeContext() {
    final value = context;
    context = '';
    return value;
  }

  Future<void> closeBrowser() async {
    final id = nativeId;
    nativeId = null;
    channel?.setMethodCallHandler(null);
    channel = null;
    if (id == null) return;
    try { await MayaCinemaSession.bridge.invokeMethod<void>('close', {'id': id}); } catch (_) {}
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (!result.isCompleted) {
      result.completeError(const MayaCinemaSourceException('Video preparation closed.'));
    }
    await closeBrowser();
    await MayaCinemaSession._forgetContext(takeContext());
  }
}

class MayaCinemaTransfer {
  static Future<void> cancel(String job) async {
    try {
      await MayaCinemaSession.bridge.invokeMethod<void>('cancelDownload', {'job': job});
    } catch (_) {}
  }

  static Future<Map<String,dynamic>> download(String context,Uri url,String destination,String job,ValueChanged<double> progress) async {
    final events = MethodChannel('mayajaal/cinema_transfer/$job');
    events.setMethodCallHandler((call) async { if(call.method=='progress' && call.arguments is num) progress((call.arguments as num).toDouble()); });
    try { return await MayaCinemaSession.bridge.invokeMapMethod<String,dynamic>('download',{
      'context':context,'url':url.toString(),'destination':destination,'job':job,
    }) ?? {}; } finally { events.setMethodCallHandler(null); }
  }
}
