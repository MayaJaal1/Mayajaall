import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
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

class _UniversalPlayerState extends State<UniversalPlayer> {
  final Dio _dio = Dio();
  CancelToken? _cancel;
  bool _downloading = false;
  double? _progress;
  VideoPlayerController? _native;
  Future<bool>? _nativeReady;
  bool _useWeb = false;

  Uri? get _nativeUri {
    final uri = _httpsUrl(widget.approvedPlaybackUrl ?? widget.embedUrl);
    if (uri == null) return null;
    final path = uri.path.toLowerCase();
    return path.endsWith('.mp4') || path.endsWith('.m3u8') ? uri : null;
  }

  @override
  void initState() {
    super.initState();
    final uri = _nativeUri;
    if (uri != null) {
      final controller = VideoPlayerController.networkUrl(uri);
      _native = controller;
      _nativeReady = _prepareNative(controller);
    }
  }

  Future<bool> _prepareNative(VideoPlayerController controller) async {
    try {
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || !identical(_native, controller)) return false;
      await controller.play();
      return mounted && identical(_native, controller);
    } catch (_) {
      return false;
    }
  }

  Future<void> _openWebFallback() async {
    final controller = _native;
    if (controller != null && controller.value.isInitialized) {
      try { await controller.pause(); } catch (_) {}
    }
    if (mounted) setState(() => _useWeb = true);
  }

  Widget _nativePlayer() {
    final controller = _native!;
    return FutureBuilder<bool>(
      future: _nativeReady,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data != true) {
          return Center(child: TextButton.icon(
            onPressed: _openWebFallback,
            icon: const Icon(Icons.refresh),
            label: const Text('Open web player'),
          ));
        }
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
    final token = CancelToken();
    _cancel = token;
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
      final result = await _dio.download(
        uri.toString(),
        temp.path,
        cancelToken: token,
        deleteOnError: true,
        options: Options(
          followRedirects: false,
          receiveTimeout: const Duration(seconds: 45),
          validateStatus: (status) => status == 200,
        ),
        onReceiveProgress: (received, total) {
          if (mounted && total > 0) {
            setState(() => _progress = (received / total).clamp(0.0, 1.0).toDouble());
          }
        },
      );
      final type = result.headers.value('content-type')?.split(';').first.trim().toLowerCase();
      if (type != 'video/mp4' && type != 'application/octet-stream') {
        throw const FormatException('Expected an MP4 file');
      }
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
      if (token.isCancelled) return;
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
      _message(token.isCancelled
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
      _cancel = null;
      if (mounted) {
        setState(() {
          _downloading = false;
          _progress = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _cancel?.cancel('Player closed');
    _dio.close(force: true);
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
            child: _native != null && !_useWeb
                ? _nativePlayer()
                : embed == null
                ? const Center(child: Text('Invalid HTTPS player URL'))
                : InAppWebView(
                    initialUrlRequest: URLRequest(url: WebUri(embed.toString())),
                    initialSettings: InAppWebViewSettings(
                      mediaPlaybackRequiresUserGesture: false,
                      allowsInlineMediaPlayback: true,
                      javaScriptEnabled: true,
                      useShouldOverrideUrlLoading: true,
                    ),
                    shouldOverrideUrlLoading: (controller, action) async {
                      final url = action.request.url;
                      return url != null && _httpsUrl(url.toString()) != null
                          ? NavigationActionPolicy.ALLOW
                          : NavigationActionPolicy.CANCEL;
                    },
                  ),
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
                          onPressed: () => _cancel?.cancel('Cancelled by user'),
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
