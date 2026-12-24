import 'dart:convert';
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

  static Future<List<String>> sevenPlatforms({required bool series}) async {
    final uri=Uri.https('7reels.cc',series?'/series':'/movies');
    const script=r'''(()=>{
      if(location.origin!=='https://7reels.cc'||document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha,input[name=cf-turnstile-response]'))return '';
      const label=b=>(b.textContent||b.getAttribute('aria-label')||'').trim().replace(/\s+/g,' ');
      const buttons=Array.from(document.querySelectorAll('button:not([disabled]):not([aria-disabled="true"])'));
      const menu=buttons.find(b=>label(b).toLowerCase()==='source');
      if(!window.__mayaPlatformOpened&&menu){window.__mayaPlatformOpened=true;menu.click();return '';}
      const all=buttons.find(b=>label(b).toLowerCase()==='all sources');
      if(!all)return '';
      let container=all.parentElement;
      for(let depth=0;depth<4&&container&&container!==document.body;depth++,container=container.parentElement){
        if(container.contains(menu)||container.querySelector('[data-movie-card]'))break;
        const names=buttons.filter(b=>container.contains(b)&&b!==all).map(label).filter(n=>n&&n.length<=90);
        if(names.length)return JSON.stringify({names:[...new Set(names)],padding:' '.repeat(120)});
      }
      return '';
    })()''';
    final result=await _bridge.invokeMethod<String>('readDocument',{
      'source':uri.toString(),'documentMode':true,'titlePage':false,
      'documentGroup':'platforms:${uri.path}','catalogScript':script,
    }).timeout(const Duration(seconds:22));
    final names=jsonDecode(result??'{}')['names'];
    if(names is! List || names.isEmpty)throw const MayaCatalogException('No platforms found.');
    return names.whereType<String>().toList();
  }

  static Future<String> sevenFilter(String name, {required bool series}) async {
    if (name.length>90 || name.trim().isEmpty) throw const MayaCatalogException('Invalid platform.');
    final uri=Uri.https('7reels.cc',series?'/series':'/movies');
    final script=r'''(()=>{
      if(location.origin!=='https://7reels.cc'||document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha,input[name=cf-turnstile-response]'))return '';
      const text=b=>(b.textContent||b.getAttribute('aria-label')||'').trim().replace(/\s+/g,' ');
      const buttons=Array.from(document.querySelectorAll('button:not([disabled]):not([aria-disabled="true"])'));
      const find=name=>buttons.find(b=>text(b).toLowerCase()===name.toLowerCase());
      const state=window.__mayaProvider ||= {};
      if(!state.opened){
        const menu=find('Source');
        if(!menu)return '';
        state.opened=true;menu.click();return '';
      }
      if(!state.selected){
        if(!find('All sources'))return '';
        const wanted=__NAME__;
        const option=find(wanted);
        if(!option)return '';
        state.selected=Date.now();option.click();return '';
      }
      const id=new URL(location.href).searchParams.get('provider');
      if(!/^[1-9]\d*$/.test(id||'')||Date.now()-state.selected<650)return '';
      return JSON.stringify({provider:id,padding:' '.repeat(120)});
    })()'''.replaceFirst('__NAME__',jsonEncode(name));
    final result=await _bridge.invokeMethod<String>('readDocument',{
      'source':uri.toString(),'documentMode':true,'titlePage':false,
      'documentGroup':'filter:${uri.path}','catalogScript':script,
    }).timeout(const Duration(seconds:22));
    final id=jsonDecode(result??'{}')['provider'];
    if(id is! String||!RegExp(r'^[1-9]\d*$').hasMatch(id))throw const MayaCatalogException('Platform unavailable.');
    return id;
  }
  static Future<String> load(Uri uri) => _documents.load(uri, _load);
  static Future<String> _load(Uri uri) async {
    final source = MayaCatalogProviders.forUri(uri);
    if (!Platform.isAndroid || source == null) throw const MayaCatalogException('This library is unavailable on this device.');
    final provider=uri.queryParameters['provider'];
    final filter=uri.host=='7reels.cc' && provider!=null && RegExp(r'^[1-9]\d*.invokeMethod<String>('readDocument', {
      'source':uri.toString(),'documentMode':true,'titlePage':MayaCatalogProviders.isTitle(uri),
      'documentGroup':MayaCatalogProviders.isTitle(uri)?'detail:${uri.host}:${uri.path}:${['season','episode','s','e'].map((key)=>uri.queryParameters[key]??'').join(':')}':uri.host=='7reels.cc'?'catalog:${uri.host}:${uri.path}':'catalog:${uri.host}',
      if(const {'nightflix.st','7reels.cc'}.contains(uri.host)) ...{
        if(MayaCatalogProviders.isTitle(uri)) 'prepareScript':mayaCinemaPlayerScript(uri,null)
        else 'catalogScript':guard.isEmpty?mayaCatalogCardScript:mayaCatalogCardScript.replaceFirst('  const blocked=',guard+'  const blocked='),
      },
    }).timeout(const Duration(seconds:22));
    if (document==null || document.length<100) throw const MayaCatalogException('This library did not return readable titles.');
    return document;
  }
}

class SevenPlatformRepository extends MayaCatalogRepository {
  final String platform;
  final bool series;
  final Future<String> Function(String,{required bool series}) resolve;
  final Future<String> Function(Uri) document;
  String? _providerId;
  SevenPlatformRepository(this.platform,{required this.series,
    this.resolve=MayaCatalogBrowser.sevenFilter,this.document=MayaCatalogBrowser.load})
      :super(persist:false,includeAdditionalSources:false,origin:Uri.https('7reels.cc'));

  @override
  Stream<MayaCatalogPage> watchPage({MayaCatalogKind kind=MayaCatalogKind.all,
      String query='',int page=1,bool force=false,String language=''}) =>
    this.page(kind:kind,query:query,page:page,force:force,language:language).asStream();

  @override
  Future<MayaCatalogPage> page({MayaCatalogKind kind=MayaCatalogKind.all,
      String query='',int page=1,bool force=false,String language=''}) async {
    if(force)_providerId=null;
    final id=_providerId??=await resolve(platform,series:series);
    if(!RegExp(r'^[1-9]\d*$').hasMatch(id))throw const MayaCatalogException('Platform unavailable.');
    final uri=Uri.https('7reels.cc',series?'/series':'/movies',{
      'genre':'0','sort':'popular','country':'ALL','lang':'ALL','provider':id,'page':'$page',
    });
    final html=await document(uri);
    return MayaCatalogProviders.parsePage(html,uri,page:page,
      kind:series?MayaCatalogKind.series:MayaCatalogKind.movies);
  }
}
).hasMatch(provider);
    final guard=filter ? """
      if(!window.__mayaPublicCards && new URL(location.href).searchParams.get('provider')!=='$provider')return '';
    """ : '';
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

class SevenPlatformRepository extends MayaCatalogRepository {
  final String platform;
  final bool series;
  final Future<String> Function(String,{required bool series}) resolve;
  final Future<String> Function(Uri) document;
  String? _providerId;
  SevenPlatformRepository(this.platform,{required this.series,
    this.resolve=MayaCatalogBrowser.sevenFilter,this.document=MayaCatalogBrowser.load})
      :super(persist:false,includeAdditionalSources:false,origin:Uri.https('7reels.cc'));

  @override
  Stream<MayaCatalogPage> watchPage({MayaCatalogKind kind=MayaCatalogKind.all,
      String query='',int page=1,bool force=false,String language=''}) =>
    this.page(kind:kind,query:query,page:page,force:force,language:language).asStream();

  @override
  Future<MayaCatalogPage> page({MayaCatalogKind kind=MayaCatalogKind.all,
      String query='',int page=1,bool force=false,String language=''}) async {
    if(force)_providerId=null;
    final id=_providerId??=await resolve(platform,series:series);
    if(!RegExp(r'^[1-9]\d*$').hasMatch(id))throw const MayaCatalogException('Platform unavailable.');
    final uri=Uri.https('7reels.cc',series?'/series':'/movies',{
      'genre':'0','sort':'popular','country':'ALL','lang':'ALL','provider':id,'page':'$page',
    });
    final html=await document(uri);
    return MayaCatalogProviders.parsePage(html,uri,page:page,
      kind:series?MayaCatalogKind.series:MayaCatalogKind.movies);
  }
}
