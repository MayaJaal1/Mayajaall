part of 'main.dart';

/// Prepares a checked stream inside the MayaJaal player surface.
class MayaCinemaPreparation extends StatefulWidget {
  final Uri source;
  final ValueChanged<MayaCinemaMedia> onResolved;
  final ValueChanged<String> onFailed;
  const MayaCinemaPreparation({
    super.key,
    required this.source,
    required this.onResolved,
    required this.onFailed,
  });
  @override
  State<MayaCinemaPreparation> createState() => _MayaCinemaPreparationState();
}

class _MayaCinemaPreparationState extends State<MayaCinemaPreparation>
    with WidgetsBindingObserver {
  MethodChannel? _channel;
  Timer? _timeout;
  List<MayaCatalogServer> _servers = const [];
  int _server = 0, _generation = 0;
  bool _loading = true,
      _finished = false,
      _active = true,
      _probing = false,
      _switching = false;
  String _lastFailure =
      'No playable stream is available for this title. Please retry later.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final detail = await MayaCatalogRepository.shared.detail(widget.source,
        renderPlayback: MayaCatalogProviders.forUri(widget.source) != null);
      if (!mounted || generation != _generation) return;
      if (detail.downloads.isNotEmpty || detail.servers.any((s) => s.direct)) {
        final media = await MayaCinemaLinkResolver.resolve([
          ...detail.servers.where((s) => s.direct).map((s) => s.uri),
          ...detail.downloads.take(4).map((s) => s.uri),
        ], source: widget.source);
        if (!mounted || generation != _generation) return;
        if (media != null) { _finished = true; widget.onResolved(media); return; }
      }
      if (!detail.browserPlayback) {
        _fail('A playable video is not available for this title right now.');
        return;
      }
      final preferred = detail.servers.where(
        (s) => s.name.toLowerCase() == 'vidrift',
      );
      _servers = [
        ...preferred,
        ...detail.servers.where((s) => s.name.toLowerCase() != 'vidrift'),
      ];
      setState(() => _loading = false);
      _armTimeout();
    } catch (_) {
      _fail('The video source could not connect. Please retry.');
    }
  }

  void _armTimeout() {
    _timeout?.cancel();
    if (!_active || _finished) return;
    _timeout = Timer(const Duration(seconds: 20), () => unawaited(_next()));
  }

  void _fail(String message) {
    if (!mounted || _finished) return;
    _finished = true;
    _timeout?.cancel();
    widget.onFailed(message);
  }

  Future<void> _onView(int id) async {
    if (!mounted || _finished) return;
    final generation = _generation;
    final channel = MethodChannel('mayajaal/cinema_source/$id');
    _channel = channel;
    channel.setMethodCallHandler((call) async {
      if (!mounted ||
          !_active ||
          _finished ||
          _switching ||
          generation != _generation)
        return;
      if (call.method == 'media' && !_probing) {
        final media = MayaCinemaMedia.fromEvent(call.arguments);
        if (media == null) {
          await _reject(
            channel,
            call.arguments is Map ? '${call.arguments['url'] ?? ''}' : '',
          );
          return;
        }
        _probing = true;
        try {
          final checked = await MayaCinemaProbe.verify(media);
          if (!mounted || _finished || generation != _generation) return;
          _finished = true;
          _timeout?.cancel();
          await _stop(channel);
          if (mounted) widget.onResolved(checked);
        } catch (error) {
          if (!mounted || _finished || generation != _generation) return;
          _lastFailure =
              error is MayaCinemaSourceException ? error.message : _lastFailure;
          unawaited(_reject(channel, media.url.toString()));
        } finally {
          if (generation == _generation) _probing = false;
        }
      } else if (call.method == 'error') {
        if (call.arguments == 'webview') {
          await _stop(channel);
          _fail('Update Android System WebView, then retry this video.');
        } else {
          _lastFailure =
              call.arguments == 'protected'
                  ? 'This source requires protected playback and cannot provide a stream for this player.'
                  : 'The video source could not connect. Please retry.';
          await _next();
        }
      }
    });
    try {
      await channel.invokeMethod<void>('start');
    } catch (_) {
      if (mounted && generation == _generation) await _next();
    }
  }

  Future<void> _stop(MethodChannel? channel) async {
    try {
      await channel?.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Future<void> _reject(MethodChannel channel, String url) async {
    try {
      await channel.invokeMethod<void>('rejectMedia', url);
    } catch (_) {}
  }

  Future<void> _next() async {
    if (!mounted || _finished || _switching) return;
    _switching = true;
    _timeout?.cancel();
    final channel = _channel;
    _channel = null;
    _generation++;
    channel?.setMethodCallHandler(null);
    await _stop(channel);
    if (!mounted || _finished) return;
    _switching = false;
    if (_servers.isEmpty || _server + 1 >= _servers.length) {
      _fail(_lastFailure);
      return;
    }
    setState(() {
      _server++;
      _probing = false;
    });
    _armTimeout();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active)
      _timeout?.cancel();
    else if (!_loading)
      _armTimeout();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    _finished = true;
    _timeout?.cancel();
    _channel?.setMethodCallHandler(null);
    unawaited(_stop(_channel));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (!_loading && Platform.isAndroid)
        ExcludeSemantics(
          child: IgnorePointer(
            child: AndroidView(
              key: ValueKey('cinema-source-$_generation'),
              viewType: 'mayajaal/cinema_source',
              creationParamsCodec: const StandardMessageCodec(),
              creationParams: {
            'source': MayaCatalogProviders.playbackPage(widget.source).toString(),
            'prepareScript': mayaCinemaPlayerScript(
              MayaCatalogProviders.playbackPage(widget.source),
                  _servers.isEmpty ? null : _servers[_server].index,
                ),
                'observerScript': mayaCinemaObserverScript,
                'serverOrigins': {
                  ..._servers.map((s) => s.uri.origin),
                  if (widget.source.host == 'nightflix.st') ...{
                    'https://vidcore.net', 'https://player-4aq.pages.dev', 'https://vidzen.fun', 'https://ythd.org',
                  },
                }.toList(),
              },
              onPlatformViewCreated: _onView,
            ),
          ),
        ),
      // Opaque from the first frame: the source website is never a visible screen.
      const ColoredBox(
        color: AppThemes.kBg,
        child: ProfessionalLoader(message: 'Preparing your video…'),
      ),
    ],
  );
}
