import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminate_restart/terminate_restart.dart';

const _green = Color(0xFF00E676);
const _mint = Color(0xFF69E6A6);
const _channel = MethodChannel('mayajaal/app_update');
const _releaseApi = 'https://api.github.com/repos/MayaJaal1/MayaJaal-Downloads/releases/latest';

class MayaUpdateRelease {
  const MayaUpdateRelease(this.version, this.build, this.bytes, this.url, this.sha256, this.notes,
      {this.equivalentBuild, this.equivalentPatch});
  final int? equivalentBuild, equivalentPatch;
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
      final equivalents = RegExp(r'^OTA-Equivalent: ([1-9][0-9]*):([1-9][0-9]*)[ \t]*\r?$', multiLine: true)
          .allMatches(json['body']?.toString() ?? '');
      int? base, patch;
      for (final entry in equivalents) {
        final candidate = int.tryParse(entry[1] ?? '');
        final number = int.tryParse(entry[2] ?? '');
        if (candidate != null && candidate == installed && candidate < build && number != null) {
          base = candidate;
          if (patch == null || number > patch) patch = number;
        }
      }
      return MayaUpdateRelease(match[1]!, build, size, expected, digest.substring(7).toLowerCase(), notes,
          equivalentBuild: base != null && base < build && patch != null ? base : null,
          equivalentPatch: base != null && base < build ? patch : null);
    }
    return null;
  }
}

Future<void> _deferApkReminder(int build) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('maya_apk_later_$build',
        DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch);
  } catch (_) {
    // Dismissal still works if local storage is unavailable.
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

  Future<void> check(GlobalKey<NavigatorState> navigator, {bool fromNotification = false}) async {
    if ((_loadRelease == null && !Platform.isAndroid) || _disposed || _checking) return;
    _checking = true;
    try {
      if (!fromNotification) await Future<void>.delayed(_checkDelay);
      if (_disposed || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      // Check for a compatible code patch without waiting on the full APK catalog.
      // Capture errors immediately so an optional release lookup cannot block OTA.
      final releaseFuture = (_loadRelease?.call() ?? _fetchRelease())
          .timeout(const Duration(seconds: 15))
          .catchError((Object _, StackTrace __) => null);
      final context = navigator.currentState?.overlay?.context;
      if (_disposed || context == null || !context.mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      if (_loadRelease == null) {
        final installed = await _channel.invokeMethod<int>('installedBuild')
            .timeout(const Duration(seconds: 5));
        if (_disposed || !context.mounted) return;
        final handled = await _checkSmartPatch(context,
            releaseFuture: releaseFuture, installedBuild: installed);
        if (handled != false || _disposed || !context.mounted) return;
      }
      final release = await releaseFuture;
      // Keep the optional native 1495 upgrade accessible from notifications.
      if (_loadRelease == null && !fromNotification && release?.build == 1495 &&
          const int.fromEnvironment('MAYA_APP_BUILD_NUMBER') == 1461) return;
      // The verified Dart backport already includes the 1465 app changes.
      // The 1462 native notification is optional on 1461.
      if (_loadRelease == null && release?.build == 1465 &&
          const int.fromEnvironment('MAYA_APP_BUILD_NUMBER') == 1461) return;
      if (release == null || _disposed || !context.mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
      if (_loadRelease == null && !fromNotification) {
        try {
          final prefs = await SharedPreferences.getInstance();
          final until = prefs.getInt('maya_apk_later_${release.build}') ?? 0;
          if (until > DateTime.now().millisecondsSinceEpoch) return;
        } catch (_) {
          // Storage failure must not prevent access to an upgrade.
        }
      }
      if (_disposed || !context.mounted ||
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

  Future<bool?> _checkSmartPatch(BuildContext context, {
    required Future<MayaUpdateRelease?> releaseFuture, required int? installedBuild,
  }) async {
    try {
      final updater = ShorebirdUpdater();
      if (!updater.isAvailable) {
        final release = await releaseFuture;
        return installedBuild != null && release?.equivalentBuild == installedBuild;
      }
      final current = (await updater.readCurrentPatch()
          .timeout(const Duration(seconds: 5)))?.number ?? 0;
      final next = (await updater.readNextPatch()
          .timeout(const Duration(seconds: 5)))?.number ?? 0;
      // A verified pending patch can be applied without another network request.
      final pending = next > 0 && next != current;
      final status = pending ? UpdateStatus.restartRequired
          : await updater.checkForUpdate().timeout(const Duration(seconds: 12));
      if (_disposed || !context.mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return null;
      if (status == UpdateStatus.restartRequired || status == UpdateStatus.outdated) {
        await showDialog<void>(
          context: context, barrierDismissible: false,
          barrierColor: Colors.black.withOpacity(.65),
          builder: (_) => _MayaSmartPatchDialog(updater: updater,
              downloaded: status == UpdateStatus.restartRequired),
        );
        return true;
      }
      final release = await releaseFuture;
      final equivalent = release?.equivalentBuild == installedBuild
          ? release?.equivalentPatch : null;
      // Covered bases retry OTA rather than downloading an equivalent full APK.
      return equivalent != null;
    } catch (error) {
      debugPrint('MayaJaal smart patch check unavailable: $error');
      // A network or Shorebird error alone is not evidence of a required APK.
      // But independently validated, newer official releases must remain visible.
      // If the APK is known to be equivalent to a patch for this installed base,
      // defer the full download until the patch status can be established.
      if (_disposed || !context.mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return null;
      final release = await releaseFuture;
      if (release == null || installedBuild == null ||
          release.build <= installedBuild ||
          release.equivalentBuild == installedBuild) return null;
      return false;
    }
  }

  Future<MayaUpdateRelease?> _fetchRelease() async {
      final build = await _channel.invokeMethod<int>('installedBuild');
      if (build == null) return null;
      // Cache housekeeping is optional and must not suppress release discovery.
      unawaited(_cleanOldDownloads(build));
      final response = await http.get(Uri.parse(_releaseApi), headers: {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      }).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return null;
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) return null;
      return MayaUpdateRelease.parse(json, build);
  }

  Future<void> _cleanOldDownloads(int build) async {
    try {
      final cache = await mayaUpdateDirectory();
      if (!await cache.exists()) return;
      await for (final file in cache.list()) {
        final m = RegExp(r'^maya-(\d+)\.apk(?:\.part)?$').firstMatch(file.uri.pathSegments.last);
        if (file is File && m != null && int.parse(m[1]!) <= build) {
          try { await file.delete(); } catch (_) {}
        }
      }
    } catch (_) {}
  }

}

Future<Directory> mayaUpdateDirectory() async {
  final path = await _channel.invokeMethod<String>('updateDirectory');
  if (path == null || path.isEmpty) throw StateError('Update storage unavailable');
  return Directory(path);
}

class MayaUpdateDownload {
  MayaUpdateDownload(this.release, this.directory, {http.Client? client})
      : client = client ?? http.Client();
  final MayaUpdateRelease release;
  final Directory directory;
  final http.Client client;
  File get apk => File('${directory.path}/maya-${release.build}.apk');
  File get partial => File('${apk.path}.part');

  Future<bool> verified(File file) async {
    if (!await file.exists() || await file.length() != release.bytes) return false;
    return (await crypto.sha256.bind(file.openRead()).first).toString() == release.sha256;
  }

  Future<File> obtain(void Function(int, String) progress) async {
    await directory.create(recursive: true);
    if (await verified(apk)) {
      progress(release.bytes, 'Ready to install');
      return apk;
    }
    if (await apk.exists()) await apk.delete();
    var offset = await partial.exists() ? await partial.length() : 0;
    if (offset == release.bytes && await verified(partial)) return partial.rename(apk.path);
    if (offset >= release.bytes) { await partial.delete(); offset = 0; }
    final request = http.Request('GET', Uri.parse(release.url))..maxRedirects = 5;
    if (offset > 0) request.headers['Range'] = 'bytes=$offset-';
    final response = await client.send(request).timeout(const Duration(seconds: 30));
    if (response.statusCode == 200) {
      offset = 0;
    } else if (response.statusCode == 206 && offset > 0) {
      if (response.headers['content-range'] != 'bytes $offset-${release.bytes - 1}/${release.bytes}') {
        await response.stream.listen((_) {}).cancel();
        throw const FormatException('Invalid download range');
      }
    } else {
      await response.stream.listen((_) {}).cancel();
      throw HttpException('Download server returned HTTP ${response.statusCode}');
    }
    if (response.contentLength != null && response.contentLength != release.bytes - offset) {
      await response.stream.listen((_) {}).cancel();
      throw const FormatException('Unexpected download size');
    }
    final sink = partial.openWrite(mode: offset == 0 ? FileMode.write : FileMode.append);
    var count = offset;
    final clock = Stopwatch()..start();
    var lastPaint = -200;
    try {
      progress(count, 'Downloading update');
      await for (final chunk in response.stream.timeout(const Duration(seconds: 40))) {
        if (count + chunk.length > release.bytes) throw const FormatException('Unexpected APK size');
        sink.add(chunk);
        count += chunk.length;
        if (clock.elapsedMilliseconds - lastPaint >= 150 || count == release.bytes) {
          lastPaint = clock.elapsedMilliseconds;
          progress(count, 'Downloading update');
        }
      }
      await sink.flush();
    } finally { await sink.close(); }
    if (count != release.bytes) throw const FormatException('Download interrupted; retry to resume');
    progress(count, 'Verifying download');
    if (!await verified(partial)) {
      await partial.delete();
      throw const FormatException('APK integrity check failed');
    }
    return partial.rename(apk.path);
  }
  void close() => client.close();
}

class _MayaUpdateDialog extends StatefulWidget {
  const _MayaUpdateDialog({required this.release});
  final MayaUpdateRelease release;
  @override
  State<_MayaUpdateDialog> createState() => _MayaUpdateDialogState();
}

class _MayaUpdateDialogState extends State<_MayaUpdateDialog> with WidgetsBindingObserver {
  bool busy = false, ready = false, waitingPermission = false, restoring = true;
  int received = 0;
  String? status, error;
  MayaUpdateDownload? _download;
  File? _verifiedApk;
  MayaUpdateRelease get release => widget.release;
  String get size => '${(release.bytes / 1000000).toStringAsFixed(1)} MB';
  String get progress => '${(100 * received / release.bytes).clamp(0, 100).toStringAsFixed(0)}%';
  String get got => '${(received / 1000000).toStringAsFixed(1)} MB';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      if (!Platform.isAndroid) return;
      final dir = await mayaUpdateDirectory();
      final download = MayaUpdateDownload(release, dir);
      try {
        final legacy = File('${(await getTemporaryDirectory()).path}/maya_updates/maya-${release.build}.apk');
        if (!await download.apk.exists() && await download.verified(legacy)) {
          try { await legacy.rename(download.apk.path); } catch (_) {}
        }
        if (await download.verified(download.apk) && mounted) {
          setState(() { ready = true; received = release.bytes; _verifiedApk = download.apk; });
        } else if (await download.partial.exists() && mounted) {
          final bytes = await download.partial.length();
          if (mounted) setState(() => received = bytes.clamp(0, release.bytes).toInt());
        }
      } finally { download.close(); }
    } catch (_) {} finally {
      if (mounted) setState(() => restoring = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_onReturn());
  }

  Future<void> _onReturn() async {
    try {
      final installed = await _channel.invokeMethod<int>('installedBuild');
      if (!mounted) return;
      if (installed != null && installed >= release.build) {
        Navigator.of(context).pop();
        return;
      }
      if (!waitingPermission || busy) return;
      if (await _channel.invokeMethod<bool>('canInstall') != true || !mounted || busy) return;
      setState(() => waitingPermission = false);
      await _update();
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _download?.close();
    super.dispose();
  }

  Future<void> _update() async {
    if (busy || restoring) return;
    setState(() { busy = true; error = null; status = ready ? 'Preparing installation' : 'Preparing download'; });
    try {
      final installed = await _channel.invokeMethod<int>('installedBuild');
      if (!mounted) return;
      if (installed != null && installed >= release.build) {
        setState(() => busy = false);
        Navigator.of(context).pop();
        return;
      }
      var apk = _verifiedApk;
      if (apk == null || !await apk.exists()) {
        final download = MayaUpdateDownload(release, await mayaUpdateDirectory());
        _download = download;
        apk = await download.obtain((bytes, message) {
          if (mounted) setState(() { received = bytes; status = message; });
        });
        _verifiedApk = apk;
      }
      if (!mounted) return;
      setState(() { ready = true; received = release.bytes; status = 'Preparing installation'; });
      final result = await _channel.invokeMethod<String>('install', {'path': apk.path, 'build': release.build});
      if (!mounted) return;
      if (result == 'permission') {
        setState(() {
          waitingPermission = true;
          status = 'Allow installation from MayaJaal in Android settings, then return.';
        });
      } else if (result == 'installer') {
        setState(() { waitingPermission = false; status = 'Confirm Install in Android. Your download is saved if you cancel.'; });
      } else {
        throw StateError('Android installer did not open');
      }
    } catch (e) {
      if (mounted) setState(() {
        status = null;
        error = e is PlatformException
            ? (e.code == 'VERIFY' ? 'Android rejected this APK: ${e.message ?? "verification failed"}' : 'Installation unavailable: ${e.message ?? "try again"}')
            : ready ? 'Installation could not start. Tap Install update to retry.' : 'Download interrupted. Tap Resume download to continue.';
      });
    } finally {
      _download?.close();
      _download = null;
      if (mounted) setState(() => busy = false);
    }
  }

  TextStyle _style(double size, FontWeight weight, [Color color = Colors.white]) =>
      TextStyle(fontFamily: 'Roboto', fontSize: size, fontWeight: weight, color: color, height: 1.35);

  Widget _metric(String label, String value) => Expanded(child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: _style(11, FontWeight.w500, const Color(0xFFA5B5AE))),
      const SizedBox(height: 4),
      Text(value, style: _style(15, FontWeight.w700)),
    ]));

  @override
  Widget build(BuildContext context) {
    final accent = const Color(0xFF83E9B5);
    return PopScope(canPop: !busy, child: Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 400),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: const Color(0xFF111815), borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFF365448)),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 36, offset: Offset(0, 12))],
        ),
        child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(height: 3, decoration: const BoxDecoration(gradient: LinearGradient(
              colors: [Color(0xFF17382A), Color(0xFF83E9B5), Color(0xFF17382A)]))),
            Padding(padding: const EdgeInsets.fromLTRB(20, 16, 12, 0), child: Row(children: [
              ClipRRect(borderRadius: BorderRadius.circular(12),
                child: Image.asset('assets/icon/logo.png', width: 42, height: 42, fit: BoxFit.cover)),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(style: _style(20, FontWeight.w800), children: const [
                  TextSpan(text: 'Maya'), TextSpan(text: 'Jaal', style: TextStyle(color: _green)),
                ])),
                Text('OFFICIAL RELEASE', style: _style(10, FontWeight.w600, accent).copyWith(letterSpacing: 1.4)),
              ])),
              IconButton(tooltip: 'Close', onPressed: busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, size: 22, color: Colors.white60)),
            ])),
            Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 20), child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(width: 52, height: 52, decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                      colors: [Color(0xFF265A41), Color(0xFF102C20)]),
                    border: Border.all(color: const Color(0xFF45775D))),
                    child: Icon(ready ? Icons.check_rounded : Icons.system_update_rounded, color: accent, size: 28)),
                  const SizedBox(width: 13),
                  Expanded(child: Text(ready ? 'Ready to install' : 'A new update\nis available',
                    style: _style(23, FontWeight.w800).copyWith(height: 1.12, letterSpacing: -.65))),
                ]),
                const SizedBox(height: 12),
                Text(ready ? 'Your download is complete. Install to finish updating MayaJaal.'
                    : 'This is a full Android app upgrade, not a smart patch. Android installation is required.',
                    style: _style(13, FontWeight.w400, const Color(0xFFB0C0B7))),
                const SizedBox(height: 17),
                Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(
                  color: const Color(0xFF19241E), borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF2D4035))),
                  child: Row(children: [
                    _metric('Version', 'v${release.version}'),
                    Container(width: 1, height: 35, color: const Color(0xFF35463D), margin: const EdgeInsets.symmetric(horizontal: 10)),
                    _metric('Full APK size', size),
                  ])),
                const SizedBox(height: 9),
                Row(children: [
                  Icon(Icons.verified_user_outlined, size: 14, color: accent),
                  const SizedBox(width: 5),
                  Expanded(child: Text('Official release  ·  Build ${release.build}',
                    style: _style(11, FontWeight.w500, accent))),
                ]),
                const SizedBox(height: 18),
                Text('What’s new', style: _style(16, FontWeight.w700)),
                const SizedBox(height: 8),
                if (release.notes.isEmpty)
                  Text('A new official release is ready.', style: _style(13, FontWeight.w400, Colors.white70))
                else
                  ...release.notes.map((note) => Padding(padding: const EdgeInsets.only(bottom: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.check_circle_outline_rounded, size: 15, color: accent)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(note, style: _style(13, FontWeight.w400, const Color(0xFFD3DDD7)))),
                    ]))),
                if (busy || ready || received > 0) ...[
                  const SizedBox(height: 10),
                  ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(
                    minHeight: 6, value: received / release.bytes, color: accent, backgroundColor: Colors.white12)),
                  const SizedBox(height: 7),
                  Text('$got / $size  ·  $progress', style: _style(11, FontWeight.w600, accent)),
                ],
                if (status != null) Padding(padding: const EdgeInsets.only(top: 8),
                  child: Text(status!, style: _style(12, FontWeight.w500, Colors.white70))),
                if (error != null) Padding(padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: _style(12, FontWeight.w500, const Color(0xFFFFB7A8)))),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: busy || restoring ? null : _update,
                  icon: Icon(ready ? Icons.install_mobile_rounded : Icons.download_rounded, size: 21),
                  label: Text(busy ? (ready ? 'Preparing…' : 'Downloading…') : ready ? 'Install update' : received > 0 ? 'Resume download' : 'Update now'),
                  style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: const Color(0xFF092217),
                    minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    textStyle: _style(15, FontWeight.w700)),
                ),
                const SizedBox(height: 4),
                TextButton(onPressed: busy ? null : () {
                  unawaited(_deferApkReminder(release.build));
                  Navigator.pop(context);
                },
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFFB9C8BF), minimumSize: const Size.fromHeight(43),
                    textStyle: _style(13, FontWeight.w600)),
                  child: const Text('Remind Me Later')),
              ],
            )),
          ],
        )),
      ),
    ));
  }
}

class _MayaSmartPatchDialog extends StatefulWidget {
  const _MayaSmartPatchDialog({required this.updater, required this.downloaded});
  final ShorebirdUpdater updater;
  final bool downloaded;
  @override State<_MayaSmartPatchDialog> createState() => _MayaSmartPatchDialogState();
}
/// Persist restart identity across launches; never clear user storage.
String mayaPatchRestartKey(int build, int current, int next) =>
    'maya.ota.restart.$build.$current.$next';

class _MayaSmartPatchDialogState extends State<_MayaSmartPatchDialog> {
  late bool _ready = widget.downloaded;
  bool _busy = false, _applying = false, _manual = false;
  String? _error;

  Future<void> _restart() async {
    final current = (await widget.updater.readCurrentPatch())?.number ?? 0;
    final next = (await widget.updater.readNextPatch())?.number ?? 0;
    if (!mounted) return;
    if (next == current) { Navigator.of(context).pop(); return; }
    final build = await _channel.invokeMethod<int>('installedBuild');
    if (build == null) throw StateError('Installed build unavailable');
    final prefs = await SharedPreferences.getInstance();
    final key = mayaPatchRestartKey(build, current, next);
    if (!mounted) return;
    if (prefs.getBool(key) == true) {
      setState(() { _manual = true; _error = 'The update is saved. If your phone did not reopen the app, open MayaJaal again to finish.'; });
      return;
    }
    if (!await prefs.setBool(key, true)) throw StateError('Could not save update restart state');
    if (!mounted) return;
    setState(() { _applying = true; _error = null; });
    // Let the UI paint and existing route/preferences writes complete.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      await prefs.remove(key);
      setState(() { _applying = false; _error = 'Update saved. Return to MayaJaal and tap Apply update.'; });
      return;
    }
    bool restarted;
    try {
      TerminateRestart.instance.initialize();
      restarted = await TerminateRestart.instance.restartApp(
        options: const TerminateRestartOptions(terminate: true, clearData: false));
    } catch (_) {
      await prefs.remove(key);
      rethrow;
    }
    if (!mounted) return;
    if (!restarted) {
      await prefs.remove(key);
      if (mounted) setState(() { _applying = false; _error = 'Automatic restart was blocked. Tap Apply update to retry.'; });
      return;
    }
    // A successful process restart normally never returns here. If a vendor
    // keeps this activity alive, do not start an automatic restart loop.
    await Future<void>.delayed(const Duration(seconds: 3));
    if (mounted) setState(() { _applying = false; _manual = true; _error = 'Update saved. Open MayaJaal again if automatic restart was blocked.'; });
  }

  Future<void> _apply() async {
    if (_busy || _manual) return;
    setState(() { _busy = true; _error = null; });
    try {
      if (!_ready) {
        await widget.updater.update();
        final current = (await widget.updater.readCurrentPatch())?.number ?? 0;
        final next = (await widget.updater.readNextPatch())?.number ?? 0;
        if (!mounted) return;
        if (next <= 0 || next == current) {
          final state = await widget.updater.checkForUpdate()
              .timeout(const Duration(seconds: 12));
          if (!mounted) return;
          if (state == UpdateStatus.upToDate) { Navigator.of(context).pop(); return; }
          if (state != UpdateStatus.restartRequired) throw StateError('Patch is not ready');
        }
        setState(() => _ready = true);
      }
      await _restart();
    } catch (_) {
      if (mounted) setState(() { _applying = false; _error = _ready
          ? 'Update saved. Automatic restart could not finish; tap Apply update to retry.'
          : 'Could not download the update. Please try again.'; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  @override Widget build(BuildContext context) {
    return PopScope(canPop: !_busy, child: Dialog(
      backgroundColor: const Color(0xFF111815),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: Color(0xFF365448))),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 400), child:
        SingleChildScrollView(padding: const EdgeInsets.all(22), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset('assets/icon/logo.png', width: 42, height: 42)),
              const SizedBox(width: 11),
              const Expanded(child: Text('MayaJaal', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white))),
              IconButton(tooltip: 'Close', onPressed: _busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: Colors.white70)),
            ]),
            const SizedBox(height: 18),
            const Text('SMART UPDATE', style: TextStyle(color: _mint, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.5)),
            const SizedBox(height: 7),
            Text(_applying ? 'Applying update…' : _ready ? 'Ready to apply' : 'A new update is available',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: Colors.white, height: 1.15)),
            const SizedBox(height: 10),
            Text(_ready ? 'MayaJaal will reopen automatically to activate the update.'
              : 'Download only the changed app code. MayaJaal will reopen automatically when ready.',
              style: const TextStyle(fontSize: 14, color: Color(0xFFB0C0B7), height: 1.4)),
            if (_busy) ...[const SizedBox(height: 18), const LinearProgressIndicator(color: _mint)],
            if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: const TextStyle(color: Color(0xFFFFB7A8)))],
            const SizedBox(height: 22),
            FilledButton(onPressed: _busy ? null : _manual ? () => Navigator.pop(context) : _apply,
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF83E9B5), foregroundColor: const Color(0xFF092217),
                minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text(_applying ? 'Applying…' : _busy ? 'Downloading…' : _manual ? 'Continue' : _ready ? 'Apply update' : 'Update now',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Remind Me Later', style: TextStyle(color: Colors.white70))),
          ],
        )),
      ),
    ));
  }
}

String mayaPatchLabel(int current, int next) {
  final active = current > 0 ? 'Active patch #$current' : 'Base app · No active patch';
  return next > 0 && next != current ? '$active\nPatch #$next ready to apply' : active;
}

class MayaPatchStatus extends StatefulWidget {
  const MayaPatchStatus({super.key});
  @override
  State<MayaPatchStatus> createState() => _MayaPatchStatusState();
}

class _MayaPatchStatusState extends State<MayaPatchStatus> {
  String label = '', message = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(refresh(false));
  }

  Future<void> refresh(bool online) async {
    if (busy) return;
    setState(() { busy = true; message = ''; });
    try {
      final updater = ShorebirdUpdater();
      if (!updater.isAvailable) {
        message = 'Smart updates unavailable on this installation.';
        return;
      }
      Future<bool> readLocal() async {
        const limit = Duration(seconds: 5);
        final active = (await updater.readCurrentPatch().timeout(limit))?.number ?? 0;
        final next = (await updater.readNextPatch().timeout(limit))?.number ?? 0;
        label = mayaPatchLabel(active, next);
        return next > 0 && next != active;
      }
      final pending = await readLocal();
      if (!online || !mounted) return;
      final status = pending ? UpdateStatus.restartRequired :
          await updater.checkForUpdate().timeout(const Duration(seconds: 15));
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (status == UpdateStatus.outdated || status == UpdateStatus.restartRequired) {
        await showDialog<void>(context: context, barrierDismissible: false,
          builder: (_) => _MayaSmartPatchDialog(updater: updater,
            downloaded: status == UpdateStatus.restartRequired));
        if (mounted) await readLocal();
      } else {
        message = status == UpdateStatus.upToDate
            ? 'No new patch for this build.' : 'Smart updates unavailable.';
      }
    } catch (_) {
      message = 'Could not check updates. Please retry.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
    if (label.isNotEmpty) Text(label, textAlign: TextAlign.center,
      style: const TextStyle(color: _mint)),
    if (message.isNotEmpty) Text(message, textAlign: TextAlign.center,
      style: const TextStyle(color: Colors.white70)),
    TextButton(onPressed: busy ? null : () => refresh(true),
      child: Text(busy ? 'Checking…' : 'Check for updates')),
  ]);
}
