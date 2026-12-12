import 'dart:io';
import 'maya_direct_media_policy.dart';

import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

/// Embedded playback and explicit, publisher-authorized MP4 downloads.
/// Supply approvedDownloadUrl only from trusted catalog metadata that
/// explicitly permits offline downloads. Never derive it from WebView traffic.
class UniversalPlayer extends StatefulWidget {
  final String embedUrl;
  final String movieTitle;
  final String? approvedDownloadUrl;
  /// Explicit direct playback URL from the publisher, not intercepted requests.
  final String? approvedPlaybackUrl;

  const UniversalPlayer({
    super.key,
    required this.embedUrl,
    required this.movieTitle,
    this.approvedDownloadUrl,
    this.approvedPlaybackUrl,
  });

  @override
  State<UniversalPlayer> createState() => _UniversalPlayerState();
}

class _UniversalPlayerState extends State<UniversalPlayer> with WidgetsBindingObserver {
  http.Client? _downloadClient;
  bool _cancelled = false;
  Future<WebViewController>? _webReady;
  bool _downloading = false;
  double? _progress;
  VideoPlayerController? _native;
  Future<bool>? _nativeReady;
  bool _useWeb = false;
  bool _backgroundPlayback = false;
  bool get _canBackgroundPlayback => Platform.isAndroid &&
      _httpsUrl(widget.approvedPlaybackUrl) != null && _nativeUri != null;

  List<Uri> get _nativeCandidates {
    final approved = widget.approvedPlaybackUrl;
    if (approved != null) return MayaDirectMediaPolicy.candidates(approved);
    final uri = _httpsUrl(widget.embedUrl);
    if (uri == null) return const [];
    final path = uri.path.toLowerCase();
    return path.endsWith('.mp4') || path.endsWith('.m3u8') ? [uri] : const [];
  }

  Uri? get _nativeUri {
    final candidates = _nativeCandidates;
    return candidates.isEmpty ? null : candidates.first;
  }

  VideoPlayerController _newNativeController(Uri uri) =>
      VideoPlayerController.networkUrl(uri,
        videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: _canBackgroundPlayback));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final candidates = _nativeCandidates;
    if (candidates.isNotEmpty) {
      final controller = _newNativeController(candidates.first);
      _native = controller;
      _nativeReady = _prepareCandidates(candidates, controller);
    } else if (_httpsUrl(widget.embedUrl) != null) {
      _webReady = _prepareWeb();
    }
  }

  Future<WebViewController> _prepareWeb() async {
    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: (request) => _httpsUrl(request.url) != null
          ? NavigationDecision.navigate : NavigationDecision.prevent,
    ));
    await controller.loadRequest(_httpsUrl(widget.embedUrl)!);
    return controller;
  }

  Widget _webPlayer() => FutureBuilder<WebViewController>(
    future: _webReady,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Center(child: Text('Web player unavailable'));
      final controller = snapshot.data;
      if (controller == null) return const Center(child: CircularProgressIndicator());
      return WebViewWidget(controller: controller);
    },
  );

  Future<bool> _prepareCandidates(List<Uri> candidates, VideoPlayerController first) async {
    var controller = first;
    for (var index = 0; index < candidates.length; index++) {
      if (await _prepareNative(controller)) return true;
      if (!mounted || !identical(_native, controller) || _useWeb ||
          index + 1 >= candidates.length) return false;
      // Dispose the failed HTTPS decoder before attempting an explicitly
      // allowlisted public MP4. Never reuse credentials or request headers.
      _native = null;
      try { await controller.dispose(); } catch (_) {}
      if (!mounted || _useWeb) return false;
      controller = _newNativeController(candidates[index + 1]);
      _native = controller;
    }
    return false;
  }

  Future<bool> _prepareNative(VideoPlayerController controller) async {
    try {
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || !identical(_native, controller)) return false;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (!_canBackgroundPlayback || _backgroundPlayback ||
          lifecycle == null || lifecycle == AppLifecycleState.resumed) {
        await controller.play();
      }
      return mounted && identical(_native, controller);
    } catch (_) {
      return false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_canBackgroundPlayback || (state != AppLifecycleState.paused && state != AppLifecycleState.hidden)) return;
    if (_backgroundPlayback && _canBackgroundPlayback && !_useWeb) return;
    final controller = _native;
    if (controller != null && controller.value.isInitialized && controller.value.isPlaying) {
      controller.pause().catchError((Object _) {});
    }
  }

  Future<void> _openWebFallback() async {
    final controller = _native;
    if (controller != null && controller.value.isInitialized) {
      try { await controller.pause(); } catch (_) {}
    }
    if (mounted && !_useWeb) setState(() {
      _useWeb = true;
      _backgroundPlayback = false;
      if (_httpsUrl(widget.embedUrl) != null) _webReady ??= _prepareWeb();
    });
  }

  Widget _nativePlayer() {
    return FutureBuilder<bool>(
      future: _nativeReady,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data != true || _native == null) {
          if (_httpsUrl(widget.embedUrl) == null) {
            return const Center(child: Text('Secure video unavailable. Ask the publisher for an approved HTTPS media link.'));
          }
          return Center(child: TextButton.icon(
            onPressed: _openWebFallback,
            icon: const Icon(Icons.refresh),
            label: const Text('Open web player'),
          ));
        }
        final controller = _native!;
        return ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: controller,
          builder: (context, value, child) {
            if (value.hasError) {
              return Center(child: TextButton(
                onPressed: _openWebFallback,
                child: const Text('Playback interrupted · Open web player'),
              ));
            }
            return Column(children: [
              Expanded(child: Center(child: AspectRatio(
                aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                child: VideoPlayer(controller),
              ))),
              if (value.isBuffering) const LinearProgressIndicator(),
              VideoProgressIndicator(controller, allowScrubbing: true),
              SafeArea(top: false, child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: value.isPlaying ? 'Pause' : 'Play',
                    onPressed: () async {
                      try {
                        if (value.isPlaying) { await controller.pause(); }
                        else { await controller.play(); }
                      } catch (_) { _message('Playback could not continue.'); }
                    },
                    icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                  ),
                  TextButton(onPressed: _openWebFallback, child: const Text('Web player')),
                ],
              )),
            ]);
          },
        );
      },
    );
  }

  Uri? _httpsUrl(String? value) {
    final uri = Uri.tryParse(value ?? '');
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  Uri? get _downloadUri {
    final uri = _httpsUrl(widget.approvedDownloadUrl);
    return uri != null && uri.path.toLowerCase().endsWith('.mp4')
        ? uri
        : null;
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _downloadVideo() async {
    final uri = _downloadUri;
    if (uri == null || _downloading) return;
    final client = http.Client();
    _downloadClient = client;
    _cancelled = false;
    setState(() {
      _downloading = true;
      _progress = null;
    });
    File? partial;
    try {
      final root = await getApplicationDocumentsDirectory();
      final directory = Directory('${root.path}/MayaJaalDownloads');
      await directory.create(recursive: true);
      var name = widget.movieTitle
          .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '_')
          .trim();
      if (name.isEmpty || name == '.' || name == '..') name = 'video';
      if (name.length > 60) name = name.substring(0, 60);
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final destination = File('${directory.path}/${name}_$stamp.mp4');
      final temp = File('${destination.path}.part');
      partial = temp;
      final request = http.Request('GET', uri)..followRedirects = false;
      final response = await client.send(request).timeout(const Duration(seconds: 45));
      final type = response.headers['content-type']?.split(';').first.trim().toLowerCase();
      if (response.statusCode != 200 ||
          (type != 'video/mp4' && type != 'application/octet-stream')) {
        throw const FormatException('Expected an MP4 file');
      }
      final total = response.contentLength;
      const maxBytes = 2 * 1024 * 1024 * 1024;
      if (total != null && total > maxBytes) throw const FormatException('File too large');
      var received = 0;
      final sink = await temp.open(mode: FileMode.write);
      try {
        await for (final chunk in response.stream.timeout(const Duration(seconds: 45))) {
          if (_cancelled || !mounted) throw StateError('Cancelled');
          received += chunk.length;
          if (received > maxBytes) throw const FormatException('File too large');
          await sink.writeFrom(chunk);
          if (mounted && total != null && total > 0) {
            final progress = (received / total).clamp(0.0, 1.0).toDouble();
            if (_progress == null || progress - _progress! >= .01 || progress == 1) {
              setState(() => _progress = progress);
            }
          }
        }
      } finally {
        await sink.close();
      }
      if (total != null && received != total) throw const FormatException('Incomplete file');
      if (await temp.length() < 12) {
        throw const FormatException('Empty or incomplete video');
      }
      final input = await temp.open();
      try {
        final header = await input.read(12);
        if (header.length != 12 ||
            String.fromCharCodes(header.sublist(4, 8)) != 'ftyp') {
          throw const FormatException('Invalid MP4 header');
        }
      } finally {
        await input.close();
      }
      if (_cancelled || !mounted) return;
      await temp.rename(destination.path);
      partial = null;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Video saved in MayaJaal app storage'),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () async {
            try {
              await OpenFilex.open(destination.path);
            } catch (_) {
              _message('Could not open the saved video.');
            }
          },
        ),
      ));
    } catch (_) {
      _message(_cancelled
          ? 'Download cancelled.'
          : 'Download failed. Check the approved MP4 source and try again.');
    } finally {
      if (partial != null) {
        try {
          if (await partial.exists()) await partial.delete();
        } catch (_) {
          // Avoid masking the original download error.
        }
      }
      client.close();
      _downloadClient = null;
      if (mounted) {
        setState(() {
          _downloading = false;
          _progress = null;
        });
      }
    }
  }

  void _cancelDownload() {
    _cancelled = true;
    _downloadClient?.close();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelDownload();
    final controller = _native;
    _native = null;
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final embed = _httpsUrl(widget.embedUrl);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.movieTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_canBackgroundPlayback && !_useWeb)
            IconButton(
              tooltip: _backgroundPlayback ? 'Disable background playback' : 'Enable background playback',
              icon: Icon(_backgroundPlayback ? Icons.headphones : Icons.headphones_outlined,
                color: _backgroundPlayback ? Colors.greenAccent : null),
              onPressed: () {
                setState(() => _backgroundPlayback = !_backgroundPlayback);
                _message(_backgroundPlayback
                    ? 'Background playback enabled for this video.'
                    : 'Playback pauses when you leave the app.');
              },
            ),
          if (_downloadUri != null)
            IconButton(
              tooltip: 'Download approved video',
              icon: const Icon(Icons.download, color: Colors.greenAccent),
              onPressed: _downloading ? null : _downloadVideo,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _nativeReady != null && !_useWeb
                ? _nativePlayer()
                : embed == null
                ? const Center(child: Text('Invalid HTTPS player URL'))
                : _webPlayer(),
          ),
          if (_downloading)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    LinearProgressIndicator(value: _progress),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_progress == null
                            ? 'Downloading…'
                            : 'Downloading: ${(_progress! * 100).toStringAsFixed(1)}%'),
                        TextButton(
                          onPressed: _cancelDownload,
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
