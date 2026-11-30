import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:webview_flutter/webview_flutter.dart';
import 'maya_catalog_data.dart';

/// Read the public rendered catalog for sources whose normal frontend is a SPA.
/// Credentials, cookies and API keys stay inside the WebView and are not exported.
class MayaCatalogBrowser {
  static WebViewController? _controller;
  static Future<void> _queue = Future.value();
  static Future<String> load(Uri uri) {
    final result = Completer<String>();
    final previous = _queue;
    _queue = () async {
      try { await previous; } catch (_) {}
      try { result.complete(await _load(uri)); }
      catch (error, stack) { result.completeError(error, stack); }
    }();
    return result.future;
  }
  static Future<String> _load(Uri uri) async {
    final source = MayaCatalogProviders.forUri(uri);
    if (!Platform.isAndroid || source == null) throw const MayaCatalogException('This library is unavailable on this device.');
    final controller = _controller ??= WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(NavigationDelegate(onNavigationRequest: (request) {
      final target = Uri.tryParse(request.url);
      return target != null && (request.url == 'about:blank' ||
        target.scheme == 'https' && target.port == 443 && target.userInfo.isEmpty &&
          (target.host == uri.host || !request.isMainFrame && MayaCatalogProviders.publicMediaUri(request.url, uri) != null))
        ? NavigationDecision.navigate : NavigationDecision.prevent;
    }));
    try {
      await controller.loadRequest(uri);
      for (var attempt = 0; attempt < 24; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final current = Uri.tryParse(await controller.currentUrl() ?? '');
        if (current?.host != uri.host) continue;
        final raw = await controller.runJavaScriptReturningResult('''
(() => {
  const titlePage = ${MayaCatalogProviders.isTitle(uri)};
  if (titlePage && location.hostname === 'cinegram.tv' && !window.__mayaCatalogPlay) {
    const play = document.querySelector('.video-play-button');
    if (play) { window.__mayaCatalogPlay = true; play.click(); }
  }
  const cinegram = titlePage && location.hostname === 'cinegram.tv';
  const ready = document.querySelector(cinegram ? '.loader iframe[src^="https:"],.loader video[src],.loader video source[src]' :
    titlePage ? 'main h1,iframe[src^="https:"],video[src],h1.entry-title' : 'a[href*="/movie/"] img,a[href*="/tv/"] img');
  if (!ready) return '';
  const title = document.title || '';
  if (/just a moment|verify.*human|attention required/i.test(title)) return '';
  return document.documentElement.outerHTML.slice(0, 2000000);
})()
''');
        var document = raw.toString();
        if (document.startsWith('"')) { try { document = jsonDecode(document) as String; } catch (_) {} }
        if (document.length > 100) return document;
      }
      throw const MayaCatalogException('This part of the library is taking too long. Please retry.');
    } finally {
      await controller.loadRequest(Uri.parse('about:blank')).catchError((Object _) {});
    }
  }
}
