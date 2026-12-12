import 'dart:async';
import 'dart:convert';
import 'package:better_player/better_player.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'maya_catalog_data.dart';
import 'maya_catalog_player_script.dart';
import 'maya_cinema_links.dart';
import 'maya_cinema_media.dart';
import 'maya_authorized_provider.dart';
import 'maya_cinema_observer.dart';
import 'maya_playback_sources.dart';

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
    unawaited(() async {
      try {
        // Only the explicitly authorized direct route may normalize a legacy
        // address. Observed browser sessions keep their existing policy.
        final checked = media.url.scheme == 'http'
            ? await MayaCinemaProbe.verify(media)
            : media;
        if (!session._disposed) await session._resolved(checked);
      } catch (error, stack) {
        if (!session._disposed) session._fail(error, stack);
      }
    }());
    return session;
  }
  /// Used by licensed provider integrations once their documented API is
  /// configured. The provider returns a fresh, authorized playback URL.
  static Future<MayaCinemaSession> prepareAuthorizedProvider(
    Uri source, MayaAuthorizedProvider provider, String assetId,
  ) async {
    final media = await provider.resolveVerified(assetId);
    return prepareAuthorizedDirect(source, media);
  }

  static final _sessions = <String, MayaCinemaSession>{};
  static final _workingServers=<String,String>{};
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
  /// Keep the normal fallback order, trying the last successful source first.
  /// Nightflix's third advertised server passed the public playback check;
  /// its first two returned explicit player and upstream errors.
  static List<MayaCatalogServer> orderedServers(Uri source,List<MayaCatalogServer> servers,{String? lastWorking}) {
    bool preferred(MayaCatalogServer server)=>lastWorking!=null?server.name==lastWorking:
      source.host=='nightflix.st'&&server.index==2;
    final indexed=servers.asMap().entries.toList();
    indexed.sort((a,b){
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
      Map<String,String>? debugDocuments, double? debugMinimumDuration,String audioLanguage='', bool exclusive=false, Set<String> skipHosts=const {}}) {
    if (exclusive || skipHosts.isNotEmpty) {
      final session=MayaCinemaSession._(source,repository ?? MayaCatalogRepository.shared,debugDocuments,debugMinimumDuration,audioLanguage:audioLanguage,skipHosts:skipHosts,refreshDetails:force);
      WidgetsBinding.instance.addObserver(session);
      unawaited(session._start());
      return session;
    }
    final key = source.toString()+'|audio='+audioLanguage;
    final cached = _sessions[key];
    if (!force && cached != null && !cached._disposed && !cached._claimed && !cached._failed && DateTime.now().difference(cached.created) < const Duration(minutes: 2)) return cached;
    cached?.dispose();
    while (_sessions.length >= 3) { _sessions.remove(_sessions.keys.first)?.dispose(); }
    final session = MayaCinemaSession._(source, repository ?? MayaCatalogRepository.shared, debugDocuments, debugMinimumDuration,audioLanguage:audioLanguage,refreshDetails:force);
    _sessions[key] = session;
    WidgetsBinding.instance.addObserver(session);
    unawaited(session._start());
    return session;
  }
  MayaCinemaSession._(this.source, this.repository, this._debugDocuments, this._debugMinimum,{this.audioLanguage='', this.skipHosts=const {},this.refreshDetails=false});
  final bool refreshDetails;
  final String audioLanguage;
  final Set<String> skipHosts;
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
  final status = ValueNotifier('Preparing your video…');
  final _media = Completer<MayaCinemaMedia>();
  Future<MayaCinemaMedia> get media => _media.future;
  BetterPlayerController? _controller;
  Future<void>? _buffered;
  MayaCinemaMedia? resolved;
  MayaCatalogDetail? detail;
  bool _disposed = false, _claimed = false;
  bool _failed = false;
  int? _nativeId;
  MethodChannel? _channel;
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
        original = await repository.libraryDetail(source,force:refreshDetails);
      } catch (_) {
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
          if (!_disposed) MayaCatalogRepository.diagnostics?.call(host,
              error is TimeoutException ? 'playback timeout' : 'playback source unavailable');
          if (!_disposed && _canUpdateVerification) {
            MayaPlaybackSources.markUnavailable(MayaCatalogDisplay.playbackKey(candidate.title.uri));
          }
          return false;
        }
      }

      final primary = MayaPlaybackSources.primary(repository.playbackHosts);
      if (primary != null && primary != MayaCatalogSource.siteHost(original.title.uri.host) &&
          !tried.contains(primary) && !MayaPlaybackSources.isPlayable(MayaCatalogDisplay.playbackKey(original.title.uri))) {
        MayaCatalogDetail? preferred;
        try {
          preferred = await repository.matchingDetails(original, source: source,
              audioLanguage: audioLanguage, onlyHost: primary).first.timeout(const Duration(seconds: 5));
        } catch (_) {}
        if (preferred != null && await trySource(preferred)) return;
      }
      if (hasOriginal && await trySource(original)) return;
      if (_disposed) return;

      status.value = 'Checking another source for this title…';
      final hosts = MayaPlaybackSources.preferred(repository.playbackHosts)
          .where((host) => !tried.contains(host) &&
              host != MayaCatalogSource.siteHost(original.title.uri.host));
      // Discover matches together, then open decoders in preference order.
      // A slow listing can no longer delay every other provider's lookup.
      final alternatives = hosts.map((host) async {
        try {
          return await repository.matchingDetails(original,
            source: source, audioLanguage: audioLanguage, onlyHost: host)
              .first.timeout(const Duration(seconds: 16));
        } catch (_) {
          return null;
        }
      }).toList();
      for (final lookup in alternatives) {
        final alternate = await lookup;
        if (_disposed || (alternate != null && await trySource(alternate))) return;
      }
      if (failure is MayaCinemaSourceException) throw failure!;
      if (failure is TimeoutException) throw const MayaCinemaSourceException('Video source timed out. Please retry.');
      throw const MayaCinemaSourceException('No authorized playable stream is available for this title. Please retry or contact the source provider.');
    } catch (error, stack) {
      if (!_disposed) _fail(error, stack);
    } finally {
      await _closeNative();
    }
  }
  Future<void> _attempt(MayaCatalogDetail data) async {
      final choices = orderedServers(data.title.uri,data.servers,lastWorking:_workingServers[data.title.uri.host]);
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
        if (!data.browserPlayback) {
          throw rejectedFile ?? const MayaCinemaSourceException('A playable file is not available for this title right now.');
        }
      }
      Object? failure;
      final attempts = choices.isEmpty ? <MayaCatalogServer?>[null] : choices.cast<MayaCatalogServer?>();
      for (final choice in attempts) {
        if (_disposed) return;
        final clock=Stopwatch()..start();
        try {
          final found = await _observe(choice, data);
          if (_disposed) return;
          await _resolved(found);
          if(choice!=null&&!_disposed){_recordServer(data.title.uri,choice,clock.elapsedMilliseconds);_workingServers[data.title.uri.host]=choice.name;}
          return;
        } catch (error) {
          if(_disposed)return;
          failure = error;
          if(choice!=null)_recordServer(data.title.uri,choice,clock.elapsedMilliseconds,failed:true);
          if(kDebugMode)debugPrint('Cinema source ${source.host}: ${error is MayaCinemaSourceException?error.message:error.runtimeType}');
        }
      }
      throw failure ?? const MayaCinemaSourceException('No playable stream was returned by this title.');
  }
  Future<MayaCinemaMedia> _observe(MayaCatalogServer? server, MayaCatalogDetail data) async {
    await _closeNative();
    if(_disposed)throw const MayaCinemaSourceException('Video preparation was closed.');
    status.value='Connecting to ${server?.name??'video source'}…';
    final found = Completer<MayaCinemaMedia>();
    bool checking = false;
    final page = MayaCatalogProviders.playbackPage(data.title.uri);
    final minimum = kDebugMode && _debugMinimum != null ? _debugMinimum! : 120.0;
    final id = await bridge.invokeMethod<int>('open', {
      'source': page.toString(), 'prepareScript': mayaCinemaPlayerScript(page, server?.index),
      'observerScript': mayaCinemaObserverScript.replaceFirst('const minimumDuration = 120;', 'const minimumDuration = $minimum;')
        .replaceFirst('const diagnostics = false;', 'const diagnostics = $kDebugMode;')
        .replaceFirst("const preferredAudio = '';",'const preferredAudio = ${jsonEncode(audioLanguage)};') +
        (MayaCatalogSource.sameOrigin(page) ? '\n${mayaCinemaBootstrapScript(page, server?.index)}' : ''),
      'minimumDuration': minimum,
      'serverOrigins': data.servers.map((s) => s.uri.origin).toSet().toList(),
      if (kDebugMode && _debugDocuments != null) 'debugDocuments': _debugDocuments,
    });
    if (id == null || _disposed) {
      if (id != null) await bridge.invokeMethod<void>('close', {'id': id});
      throw const MayaCinemaSourceException('Video preparation was closed.');
    }
    _nativeId = id;
    final channel = MethodChannel('mayajaal/cinema_source/$id');_channel = channel;
    channel.setMethodCallHandler((call) async {
      if (_disposed || found.isCompleted) return;
      if (call.method == 'status') { status.value = '${call.arguments}'; return; }
      if(call.method=='diagnostic'){if(kDebugMode)debugPrint('Cinema: ${call.arguments}');return;}
      if(call.method=='sourceFailed'){
        found.completeError(const MayaCinemaSourceException('This server is unavailable. Trying another source.'));
      } else if (call.method == 'error') {
        found.completeError(MayaCinemaSourceException(call.arguments == 'protected'
          ? 'This source requires protected playback.' : 'The video source could not connect.'));
      } else if (call.method == 'media' && !checking) {
        final candidate = MayaCinemaMedia.fromEvent(call.arguments, minimumDuration: minimum);
        if (candidate == null) return;
        checking = true;
        try {
          status.value = 'Checking video and audio…';
          final context = '${(call.arguments as Map)['context'] ?? ''}';
          MayaCinemaMedia checked;
          if (context.isNotEmpty) {
            final raw = await bridge.invokeMapMethod<String,dynamic>('probe', {'context':context,'url':candidate.url.toString()}).timeout(const Duration(seconds:12));
            final address = Uri.tryParse('${raw?['url'] ?? ''}');
            if (!MayaCinemaMedia.publicHttps(address)) throw const MayaCinemaSourceException('Invalid video response.');
            _context = context;
            checked = MayaCinemaMedia(url:address!,headers:Map<String,String>.from(raw?['headers'] ?? {}),
              format:'${raw?['format'] ?? ''}',duration:candidate.duration,
              fileSizeBytes: (raw?['fileSizeBytes'] as num?)?.toInt() ?? 0);
          } else { checked = await MayaCinemaProbe.verify(candidate); }
          if (!found.isCompleted && !_disposed) found.complete(checked);
        } catch (error) {
          if(kDebugMode)debugPrint('Cinema probe ${candidate.url.host}: ${error.runtimeType}');
          if (!found.isCompleted) await channel.invokeMethod<void>('rejectMedia', candidate.url.toString());
        } finally { checking = false; }
      }
    });
    await channel.invokeMethod<void>('start');
    var activeTicks = 0;
    final deadline = Timer.periodic(const Duration(milliseconds:250), (timer) {
      if (found.isCompleted) { timer.cancel(); return; }
      final lifecycle=WidgetsBinding.instance.lifecycleState;
      if (_disposed || ((lifecycle == null || lifecycle == AppLifecycleState.resumed) && ++activeTicks >= 72)) {
        timer.cancel();found.completeError(const MayaCinemaSourceException('The video source is taking too long. Please retry.'));
      }
    });
    return found.future.whenComplete(deadline.cancel);
  }
  Future<void> _resolved(MayaCinemaMedia value) async {
    if (_disposed) return;
    resolved = value;
    status.value = 'Buffering your video…';
    await _closeNative();
    if(_disposed)return;
    _buffered = _prebuffer(value);
    try { await _buffered; }
    catch (_) {
      _controller?.dispose(forceDispose:true);
      _controller=null;
      resolved=null;
      _buffered=null;
      final context = _context;
      _context = '';
      if (context.isNotEmpty) {
        unawaited(bridge.invokeMethod<void>('forget', {'context': context}).catchError((Object _) {}));
      }
      rethrow;
    }
    if (!_disposed && !_media.isCompleted) {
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
  Future<void> _prebuffer(MayaCinemaMedia value) async {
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
      if (event.betterPlayerEventType == BetterPlayerEventType.exception) ready.completeError(const MayaCinemaSourceException('The selected source could not be buffered.'));
    });
    unawaited(ready.future.catchError((Object _) {}));
    // One shared initialization deadline; do not wait twice for the same decoder.
    await Future.wait<void>([
      controller.setupDataSource(BetterPlayerDataSource(BetterPlayerDataSourceType.network,value.url.toString(),
        headers:value.headers,useAsmsAudioTracks:!value.headers.containsKey(mediaHeader),videoFormat:value.format=='hls'?BetterPlayerVideoFormat.hls:null,
        bufferingConfiguration:const BetterPlayerBufferingConfiguration(
          minBufferMs:15000,maxBufferMs:50000,bufferForPlaybackMs:1000,bufferForPlaybackAfterRebufferMs:2500,
        ))),
      ready.future,
    ],eagerError:true).timeout(const Duration(seconds:20));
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
  Future<void> _closeNative() async {
    final id = _nativeId;_nativeId=null;
    _channel?.setMethodCallHandler(null);_channel=null;
    if (id != null) { try { await bridge.invokeMethod<void>('close',{'id':id}); } catch (_) {} }
  }
  void dispose() {
    if (_disposed) return;_disposed=true;
    WidgetsBinding.instance.removeObserver(this);
    _fail(const MayaCinemaSourceException('Video preparation closed.'));
    _controller?.dispose(forceDispose:true);_controller=null;
    unawaited(_closeNative());
    if (_context.isNotEmpty) unawaited(bridge.invokeMethod<void>('forget',{'context':_context}).catchError((Object _) {}));
    if (identical(_sessions[cacheKey],this)) _sessions.remove(cacheKey);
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
