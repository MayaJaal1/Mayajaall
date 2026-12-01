import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'maya_catalog_data.dart';
import 'maya_catalog_player_script.dart';
import 'maya_catalog_card_script.dart';
import 'maya_document_cache.dart';

/// Read the public rendered catalog for sources whose normal frontend is a SPA.
/// Credentials, cookies and API keys stay inside the WebView and are not exported.
class MayaCatalogBrowser {
  static const _bridge = MethodChannel('mayajaal/cinema');
  static final _documents = MayaDocumentCache();
  static Future<String> load(Uri uri) => _documents.load(uri, _load);
  static Future<String> catalog(Uri uri, int offset) => _documents.load(
    uri.replace(fragment:'maya-catalog-$offset'), (_) => _load(uri, offset:offset));
  static Future<String> _load(Uri uri, {int offset=0}) async {
    final source = MayaCatalogProviders.forUri(uri);
    if (!Platform.isAndroid || source == null) throw const MayaCatalogException('This library is unavailable on this device.');
    final document = await _bridge.invokeMethod<String>('readDocument', {
      'source':uri.toString(),'documentMode':true,'titlePage':MayaCatalogProviders.isTitle(uri),
      // Keep movie/series readers independent, while replacing an obsolete
      // search instead of accumulating a hidden WebView for every query.
      'documentGroup':MayaCatalogProviders.isTitle(uri)?'detail:${uri.host}:${uri.path}:${['season','episode','s','e'].map((key)=>uri.queryParameters[key]??'').join(':')}':'catalog:${uri.host}:${uri.path}',
      if(const {'nightflix.st','7reels.cc'}.contains(uri.host)) ...{
        if(MayaCatalogProviders.isTitle(uri)) 'prepareScript':mayaCinemaPlayerScript(uri,null)
        else 'catalogScript':mayaCatalogCardsAt(offset),
      },
    }).timeout(const Duration(seconds:22));
    if (document==null || document.length<100) throw const MayaCatalogException('This library did not return readable titles.');
    return document;
  }
}
