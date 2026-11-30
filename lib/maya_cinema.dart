part of 'main.dart';

/// Visible source preparation, followed by the existing MayaJaal native player.
/// A failed or protected source is reported; an embed URL is never passed as video.
class MayaCinemaResolveScreen extends StatefulWidget {
  final Uri source;
  final String title;
  const MayaCinemaResolveScreen({super.key, required this.source, required this.title});
  @override State<MayaCinemaResolveScreen> createState() => _MayaCinemaResolveScreenState();
}

class _MayaCinemaResolveScreenState extends State<MayaCinemaResolveScreen>
    with WidgetsBindingObserver {
  MethodChannel? _channel;
  Timer? _timeout;
  List<MayaCatalogServer> _servers = const [];
  int? _selected;
  int _generation = 0;
  bool _loading = true, _opening = false, _active = true;
  String _error = '', _status = 'Connecting to the video source…';

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }
  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final detail = await MayaCatalogRepository.shared.detail(widget.source);
      if (!mounted || generation != _generation) return;
      _servers = detail.servers;
      if (_servers.isNotEmpty) {
        _selected = _servers.firstWhere((s) => s.name.toLowerCase() == 'vidrift',
          orElse: () => _servers.first).index;
      }
      setState(() => _loading = false);
      _armTimeout();
    } catch (_) {
      if (mounted && generation == _generation) setState(() {
        _loading = false;
        _error = 'The source is unavailable. Check your connection and retry.';
      });
    }
  }
  void _armTimeout() {
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 45), () async {
      if (!mounted || _opening || !_active) return;
      await _stop();
      if (mounted) setState(() => _error =
        'This server has not provided a video for the MayaJaal player. Choose another server or retry.');
    });
  }
  Future<void> _onView(int id) async {
    _channel?.setMethodCallHandler(null);
    _channel = MethodChannel('mayajaal/cinema_source/$id');
    _channel!.setMethodCallHandler((call) async {
      if (!mounted || !_active || _opening) return;
      if (call.method == 'media') {
        final media = MayaCinemaMedia.fromEvent(call.arguments);
        if (media == null) return;
        _opening = true;
        _timeout?.cancel();
        await _stop();
        if (mounted) Navigator.of(context).pop(media);
      } else if (call.method == 'error') {
        _timeout?.cancel();
        await _stop();
        if (mounted) setState(() => _error = call.arguments == 'protected'
          ? 'This source requires a protected player and cannot be opened in the native player.'
          : call.arguments == 'webview'
            ? 'Update Android System WebView to prepare this source in the native player.'
            : 'The video source could not connect. Choose another server or retry.');
      } else if (call.method == 'ready') {
        setState(() => _status = 'Preparing MayaJaal player · tap source Play if needed');
      }
    });
    await _channel!.invokeMethod<void>('start');
  }
  Future<void> _stop() async {
    try { await _channel?.invokeMethod<void>('stop'); } catch (_) {}
  }
  Future<void> _retry([int? index]) async {
    _timeout?.cancel();
    await _stop();
    _channel?.setMethodCallHandler(null);
    _channel = null;
    if (!mounted) return;
    setState(() {
      _error = ''; _status = 'Connecting to the video source…';
      if (index != null) _selected = index;
      _generation++;
    });
    if (_servers.isEmpty) { setState(() => _loading = true); await _load(); }
    else _armTimeout();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) { _timeout?.cancel(); }
    else if (_error.isEmpty && !_loading && !_opening) _armTimeout();
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timeout?.cancel();
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }
  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppThemes.kBg,
    appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
    body: Column(children: [
      if (_servers.isNotEmpty) SizedBox(height: 52, child: ListView(
        scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12),
        children: _servers.map((s) => Padding(padding: const EdgeInsets.symmetric(horizontal: 4),
          child: ChoiceChip(label: Text(s.name), selected: _selected == s.index,
            onSelected: _opening ? null : (_) => _retry(s.index), showCheckmark: false),
        )).toList(),
      )),
      if (_loading) const Expanded(child: Center(child: CircularProgressIndicator()))
      else if (_error.isNotEmpty) Expanded(child: Center(child: _CinemaMessage(
        message: _error, onRetry: _retry,
      )))
      else if (!Platform.isAndroid) const Expanded(child: Center(child: Text('Android player required.')))
      else Expanded(child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 14), child: Text(_status,
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12))),
        Expanded(child: AndroidView(
          key: ValueKey('cinema-source-$_generation'),
          viewType: 'mayajaal/cinema_source',
          creationParamsCodec: const StandardMessageCodec(),
          creationParams: {
            'source': widget.source.toString(),
            'prepareScript': mayaCinemaPlayerScript(widget.source, _selected),
            'observerScript': mayaCinemaObserverScript,
            'serverOrigins': _servers.map((s) => s.uri.origin).toSet().toList(),
          },
          onPlatformViewCreated: _onView,
        )),
      ])),
    ]),
  );
}
