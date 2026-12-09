import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// Embedded playback and explicit, publisher-authorized MP4 downloads.
/// Supply approvedDownloadUrl only from trusted catalog metadata that
/// explicitly permits offline downloads. Never derive it from WebView traffic.
class UniversalPlayer extends StatefulWidget {
  final String embedUrl;
  final String movieTitle;
  final String? approvedDownloadUrl;

  const UniversalPlayer({
    super.key,
    required this.embedUrl,
    required this.movieTitle,
    this.approvedDownloadUrl,
  });

  @override
  State<UniversalPlayer> createState() => _UniversalPlayerState();
}

class _UniversalPlayerState extends State<UniversalPlayer> {
  final Dio _dio = Dio();
  CancelToken? _cancel;
  bool _downloading = false;
  double? _progress;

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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final embed = _httpsUrl(widget.embedUrl);
    return Scaffold(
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
            child: embed == null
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
