import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'maya_catalog_data.dart';
import 'maya_catalog_player_script.dart';
import 'maya_catalog_card_script.dart';
import 'maya_document_cache.dart';

export 'universal_player.dart' show UniversalPlayer;

/// Read the public rendered catalog for sources whose normal frontend is a SPA.
/// Credentials, cookies and API keys stay inside the WebView and are not exported.
class MayaCatalogBrowser {
  static const _bridge = MethodChannel('mayajaal/cinema');
  static final _documents = MayaDocumentCache();
  static Future<String> load(Uri uri) => _documents.load(uri, _load);
  static Future<String> _load(Uri uri) async {
    final source = MayaCatalogProviders.forUri(uri);
    if (!Platform.isAndroid || source == null) throw const MayaCatalogException('This library is unavailable on this device.');
    final document = await _bridge.invokeMethod<String>('readDocument', {
      'source':uri.toString(),'documentMode':true,'titlePage':MayaCatalogProviders.isTitle(uri),
      'documentGroup':MayaCatalogProviders.isTitle(uri)?'detail:${uri.host}:${uri.path}:${['season','episode','s','e'].map((key)=>uri.queryParameters[key]??'').join(':')}':uri.host=='7reels.cc'?'catalog:${uri.host}:${uri.path}':'catalog:${uri.host}',
      if(const {'nightflix.st','7reels.cc'}.contains(uri.host)) ...{
        if(MayaCatalogProviders.isTitle(uri)) 'prepareScript':mayaCinemaPlayerScript(uri,null)
        else 'catalogScript':mayaCatalogCardScript,
      },
    }).timeout(const Duration(seconds:22));
    if (document==null || document.length<100) throw const MayaCatalogException('This library did not return readable titles.');
    return document;
  }
}
