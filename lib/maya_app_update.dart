import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const _green = Color(0xFF00E676);
const _mint = Color(0xFF69E6A6);
const _channel = MethodChannel('mayajaal/app_update');
const _releaseApi = 'https://api.github.com/repos/MayaJaal1/MayaJaal-Downloads/releases/latest';

class MayaUpdateRelease {
  const MayaUpdateRelease(this.version, this.build, this.bytes, this.url, this.sha256, this.notes);
  final String version, url, sha256;
  final int build, bytes;
  final List<String> notes;

  static MayaUpdateRelease? parse(Map<String, dynamic> json, int installed) {
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final tag = json['tag_name']?.toString() ?? '';
    final match = RegExp(r'^v(\d+\.\d+\.\d+)-(\d+)$').firstMatch(tag);
    if (match == null) return null;
    final build = int.tryParse(match[2]!) ?? 0;
    if (build <= installed || build > 2100000000) return null;
    final assets = json['assets'];
    if (assets is! List) return null;
    for (final raw in assets) {
      if (raw is! Map || raw['name'] != 'MayaJaal.apk') continue;
      final expected = 'https://github.com/MayaJaal1/MayaJaal-Downloads/releases/download/$tag/MayaJaal.apk';
      final size = raw['size'];
      final digest = raw['digest']?.toString() ?? '';
      if (raw['browser_download_url'] != expected || size is! int ||
          size <= 0 || size > 1073741824 ||
          !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(digest)) return null;
      final notes = (json['body']?.toString() ?? '').split('\n')
          .map((line) => line.trim())
          .where((line) => RegExp(r'^[-*•]\s+').hasMatch(line))
          .map((line) => line.replaceFirst(RegExp(r'^[-*•]\s+'), '').trim())
          .where((line) => line.isNotEmpty).take(8).toList();
      return MayaUpdateRelease(match[1]!, build, size, expected, digest.substring(7).toLowerCase(), notes);
    }
    return null;
  }
}

class MayaAppUpdate {
  MayaAppUpdate({Future<MayaUpdateRelease?> Function()? loadRelease,
      Duration checkDelay = const Duration(seconds: 2)})
      : _loadRelease = loadRelease, _checkDelay = checkDelay;

  final Future<MayaUpdateRelease?> Function()? _loadRelease;
  final Duration _checkDelay;
  bool _checking = false, _disposed = false;
  void dispose() => _disposed = true;

  Future<void> check(GlobalKey<NavigatorState> navigator) async {
    if ((_loadRelease == null && !Platform.isAndroid) || _disposed || _checking) return;
    _checking = true;
    try {
      await Future<void>.delayed(_checkDelay);
      if (_disposed || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      final release = await (_loadRelease?.call() ?? _fetchRelease());
      final context = navigator.currentState?.overlay?.context;
      if (release == null || _disposed || context == null || !context.mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withOpacity(.65),
        builder: (_) => _MayaUpdateDialog(release: release),
      );
    } catch (e) {
      debugPrint('MayaJaal update check unavailable: $e');
    } finally {
      _checking = false;
    }
  }

  Future<MayaUpdateRelease?> _fetchRelease() async {
      final build = await _channel.invokeMethod<int>('installedBuild');
      if (build == null) return null;
      final cache = Directory('${(await getTemporaryDirectory()).path}/maya_updates');
      if (await cache.exists()) {
        await for (final file in cache.list()) {
          final m = RegExp(r'^maya-(\d+)\.apk(?:\.part)?$').firstMatch(file.uri.pathSegments.last);
          if (file is File && m != null && int.parse(m[1]!) <= build) {
            try { await file.delete(); } catch (_) {}
          }
        }
      }
      final response = await http.get(Uri.parse(_releaseApi), headers: {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      }).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return null;
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) return null;
      return MayaUpdateRelease.parse(json, build);
  }
}

class _MayaUpdateDialog extends StatefulWidget {
  const _MayaUpdateDialog({required this.release});
  final MayaUpdateRelease release;
  @override
  State<_MayaUpdateDialog> createState() => _MayaUpdateDialogState();
}

class _MayaUpdateDialogState extends State<_MayaUpdateDialog> {
  bool busy = false, ready = false;
  int received = 0;
  String? status;
  http.Client? _client;
  MayaUpdateRelease get release => widget.release;
  String get size => '${(release.bytes / 1000000).toStringAsFixed(1)} MB';
  String get progress => '${(100 * received / release.bytes).clamp(0, 100).toStringAsFixed(0)}%';
  String get got => '${(received / 1000000).toStringAsFixed(1)} MB';

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Future<bool> _verify(File file) async {
    if (!await file.exists() || await file.length() != release.bytes) return false;
    final digest = await crypto.sha256.bind(file.openRead()).first;
    return digest.toString() == release.sha256;
  }

  Future<void> _update() async {
    if (busy) return;
    setState(() { busy = true; status = null; });
    File? partial;
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/maya_updates');
      await dir.create(recursive: true);
      final apk = File('${dir.path}/maya-${release.build}.apk');
      partial = File('${apk.path}.part');
      if (!await _verify(apk)) {
        if (await apk.exists()) await apk.delete();
        if (await partial.exists()) await partial.delete();
        final client = http.Client();
        _client = client;
        final request = http.Request('GET', Uri.parse(release.url))..maxRedirects = 5;
        final response = await client.send(request).timeout(const Duration(seconds: 30));
        if (response.statusCode != 200 ||
            (response.contentLength != null && response.contentLength != release.bytes)) {
          throw const FormatException('Download response did not match the release');
        }
        final sink = partial.openWrite();
        int count = 0;
        int lastPaint = 0;
        final clock = Stopwatch()..start();
        try {
          await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
            if (!mounted) throw const FormatException('Download closed');
            count += chunk.length;
            if (count > release.bytes) throw const FormatException('Unexpected APK size');
            sink.add(chunk);
            if (clock.elapsedMilliseconds - lastPaint > 120 || count == release.bytes) {
              lastPaint = clock.elapsedMilliseconds;
              setState(() => received = count);
            }
          }
          await sink.flush();
        } finally { await sink.close(); }
        if (!mounted) return;
        setState(() { status = 'Verifying official APK…'; received = count; });
        if (!await _verify(partial)) throw const FormatException('APK integrity check failed');
        await partial.rename(apk.path);
      }
      if (!mounted) return;
      setState(() { ready = true; received = release.bytes; status = 'Checking package and signing certificate…'; });
      final result = await _channel.invokeMethod<String>('install', {'path': apk.path, 'build': release.build});
      if (!mounted) return;
      setState(() => status = result == 'permission'
          ? 'Allow MayaJaal to install updates in Android settings, then return and tap Install update.'
          : 'Confirm the update in Android’s installer. If you cancel, you can retry here.');
    } catch (e) {
      if (partial != null) {
        try { if (await partial.exists()) await partial.delete(); } catch (_) {}
      }
      if (mounted) setState(() {
        ready = false;
        status = e is PlatformException && e.code == 'VERIFY'
            ? 'Security verification failed. This update cannot be installed.'
            : 'Update could not finish. Check your connection and try again.';
        received = 0;
      });
    } finally {
      _client?.close();
      _client = null;
      if (mounted) setState(() => busy = false);
    }
  }

  TextStyle _style(double size, FontWeight weight, [Color color = Colors.white]) =>
      TextStyle(fontFamily: 'Roboto', fontSize: size, fontWeight: weight, color: color, height: 1.24);

  Widget _detail(IconData icon, String label, String value) => Expanded(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: _mint, size: 23),
      const SizedBox(height: 6),
      Text(label, style: _style(11, FontWeight.w500, Colors.white70), textAlign: TextAlign.center),
      const SizedBox(height: 3),
      Text(value, style: _style(16, FontWeight.w800), textAlign: TextAlign.center),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 440),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: [Color(0xFF10241B), Color(0xFF070A08), Color(0xFF071B10)]),
            border: Border.all(color: _green, width: 1.5),
            boxShadow: [BoxShadow(color: _green.withOpacity(.30), blurRadius: 25, spreadRadius: 1)],
          ),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(width: 50, height: 50, decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14), border: Border.all(color: _green)),
                  child: ClipRRect(borderRadius: BorderRadius.circular(13),
                    child: Image.asset('assets/icon/logo.png', fit: BoxFit.cover))),
                const SizedBox(width: 11),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(style: _style(26, FontWeight.w900), children: const [
                    TextSpan(text: 'Maya'), TextSpan(text: 'Jaal', style: TextStyle(color: _green)),
                  ])),
                  const SizedBox(height: 3),
                  Text('O F F I C I A L  U P D A T E', style: _style(10, FontWeight.w700, _mint)),
                ])),
                IconButton(tooltip: 'Close', onPressed: busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70)),
              ]),
              const SizedBox(height: 23),
              Row(children: [
                Container(padding: const EdgeInsets.all(9), decoration: BoxDecoration(
                  color: _green.withOpacity(.13), shape: BoxShape.circle,
                  border: Border.all(color: _green.withOpacity(.6))),
                  child: const Icon(Icons.system_update_rounded, color: _green, size: 29)),
                const SizedBox(width: 11),
                Expanded(child: Text.rich(TextSpan(style: _style(24, FontWeight.w900), children: const [
                  TextSpan(text: 'New Update '), TextSpan(text: 'Available', style: TextStyle(color: _green)),
                ]))),
              ]),
              const SizedBox(height: 10),
              Text('A new version of MayaJaal is ready. Download and install without leaving the app for a website.',
                  style: _style(14, FontWeight.w400, Colors.white70)),
              const SizedBox(height: 18),
              Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                decoration: BoxDecoration(color: _green.withOpacity(.065), borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _mint.withOpacity(.30))),
                child: Row(children: [
                  _detail(Icons.layers_outlined, 'New version', 'v${release.version}'),
                  _detail(Icons.download_rounded, 'Update size', size),
                  _detail(Icons.verified_user_outlined, 'Release', 'Official'),
                ])),
              const SizedBox(height: 8),
              Text('BUILD ${release.build}  •  OPTIONAL UPDATE', textAlign: TextAlign.center,
                style: _style(10, FontWeight.w700, _mint)),
              const SizedBox(height: 21),
              Text('What’s new', style: _style(20, FontWeight.w800)),
              const SizedBox(height: 9),
              if (release.notes.isEmpty)
                Text('The latest official release is available. Detailed release notes were not provided.',
                  style: _style(13, FontWeight.w400, Colors.white70))
              else
                ...release.notes.map((note) => Padding(padding: const EdgeInsets.only(bottom: 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.auto_awesome_outlined, color: _mint, size: 19),
                    const SizedBox(width: 9),
                    Expanded(child: Text(note, style: _style(14, FontWeight.w600))),
                  ]))),
              if (busy || ready) ...[
                const SizedBox(height: 18),
                ClipRRect(borderRadius: BorderRadius.circular(7), child: LinearProgressIndicator(
                  minHeight: 7, value: received / release.bytes, color: _green, backgroundColor: Colors.white12)),
                const SizedBox(height: 7),
                Text('$got / $size  •  $progress', style: _style(12, FontWeight.w700, _mint)),
              ],
              if (status != null) Padding(padding: const EdgeInsets.only(top: 10),
                child: Text(status!, style: _style(13, FontWeight.w500, Colors.white70))),
              const SizedBox(height: 20),
              DecoratedBox(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(28),
                  gradient: const LinearGradient(colors: [Color(0xFF69F0AE), _green, Color(0xFF00B85B)]),
                  boxShadow: [BoxShadow(color: _green.withOpacity(.25), blurRadius: 14)]),
                child: FilledButton.icon(
                  onPressed: busy ? null : _update,
                  style: FilledButton.styleFrom(backgroundColor: Colors.transparent,
                    foregroundColor: const Color(0xFF052012), disabledBackgroundColor: Colors.black26,
                    disabledForegroundColor: Colors.white70, minimumSize: const Size.fromHeight(54),
                    shape: const StadiumBorder(), textStyle: _style(17, FontWeight.w900)),
                  icon: Icon(ready ? Icons.install_mobile_rounded : Icons.download_rounded),
                  label: Text(busy ? 'Updating…' : ready ? 'Install update' : 'Update Now  ($size)'),
                )),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: busy ? null : () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                  side: BorderSide(color: _mint.withOpacity(.65)), minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(), textStyle: _style(15, FontWeight.w700)),
                icon: const Icon(Icons.schedule_rounded),
                label: const Text('Remind Me Later'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
