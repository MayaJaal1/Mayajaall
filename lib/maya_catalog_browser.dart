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
      if(menu&&!buttons.some(b=>label(b).toLowerCase()==='all sources')&&
          menu.getAttribute('aria-expanded')!=='true'&&Date.now()-(window.__mayaPlatformOpened||0)>1800){
        window.__mayaPlatformOpened=Date.now();menu.click();return '';
      }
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
    // Stable IDs observed on the public provider routes.
    if(name=='Netflix' && series)return '8';
    if(name=='Amazon Prime Video' && !series)return '9';
    final uri=Uri.https('7reels.cc',series?'/series':'/movies');
    final script=r'''(()=>{
      if(location.origin!=='https://7reels.cc'||document.querySelector('.cf-turnstile,.g-recaptcha,.h-captcha,input[name=cf-turnstile-response]'))return '';
      const text=b=>(b.textContent||b.getAttribute('aria-label')||'').trim().replace(/\s+/g,' ');
      const buttons=Array.from(document.querySelectorAll('button:not([disabled]):not([aria-disabled="true"])'));
      const find=name=>buttons.find(b=>text(b).toLowerCase()===name.toLowerCase());
      const key=value=>value.toLowerCase().replace(/[^a-z0-9]/g,'');
      const state=window.__mayaProvider ||= {};
      if(!state.selected&&!find('All sources')){
        if(state.opened&&Date.now()-state.opened<1800)return '';
        const menu=find('Source');
        if(!menu)return '';
        if(menu.getAttribute('aria-expanded')==='true')return '';
        state.opened=Date.now();menu.click();return '';
      }
      if(!state.selected){
        if(!find('All sources'))return '';
        const wanted=__NAME__;
        const all=find('All sources');
        let box=all.parentElement, choices=[];
        for(let depth=0;depth<4&&box&&box!==document.body;depth++,box=box.parentElement){
          const menu=find('Source');
          if((menu&&box.contains(menu))||box.querySelector('[data-movie-card]'))break;
          choices=buttons.filter(b=>b!==all&&box.contains(b)&&text(b));
          if(choices.length)break;
        }
        const option=choices.find(b=>key(text(b))===key(wanted));
        if(!option){
          if(!state.waiting)state.waiting=Date.now();
          if(choices.length&&Date.now()-state.waiting>4000)
            return JSON.stringify({unavailable:true,padding:' '.repeat(120)});
          return '';
        }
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
    final data=jsonDecode(result??'{}');
    if(data['unavailable']==true)throw const MayaCatalogException('Platform not listed in the current Source menu.');
    final id=data['provider'];
    if(id is! String||!RegExp(r'^[1-9]\d*$').hasMatch(id))throw const MayaCatalogException('Platform unavailable.');
    return id;
  }
  static Future<String> load(Uri uri) => _documents.load(uri, (url)async{
    try{return await _load(url);}
    on PlatformException catch(e){
      if(e.code!='CATALOG_TIMEOUT'||url.host!='7reels.cc'||!const {'/movies','/series'}.contains(url.path)||
          !RegExp(r'^[1-9]\d*
  static Future<String> _load(Uri uri) async {
    final source = MayaCatalogProviders.forUri(uri);
    if (!Platform.isAndroid || source == null) throw const MayaCatalogException('This library is unavailable on this device.');
    final provider=uri.queryParameters['provider'];
    final filter=uri.host=='7reels.cc' && provider!=null && RegExp(r'^[1-9]\d*$').hasMatch(provider);
    final guard=filter ? """
      if(location.origin!=='https://7reels.cc'||location.pathname!=='${uri.path}'||new URL(location.href).searchParams.get('provider')!=='$provider')return '';
    """ : '';
    final document = await _bridge.invokeMethod<String>('readDocument', {
      'source':uri.toString(),'documentMode':true,'titlePage':MayaCatalogProviders.isTitle(uri),
      'documentGroup':MayaCatalogProviders.isTitle(uri)?'detail:${uri.host}:${uri.path}:${['season','episode','s','e'].map((key)=>uri.queryParameters[key]??'').join(':')}':uri.host=='7reels.cc'?'catalog:${uri.host}:${uri.path}:${provider??''}:${uri.queryParameters['page']??'1'}':'catalog:${uri.host}',
      if(const {'nightflix.st','7reels.cc'}.contains(uri.host)) ...{
        if(MayaCatalogProviders.isTitle(uri)) 'prepareScript':mayaCinemaPlayerScript(uri,null)
        else 'catalogScript':filter?mayaCatalogCardScript.replaceFirst('(()=>{','(()=>{'+guard):mayaCatalogCardScript,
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
).hasMatch(url.queryParameters['provider']??''))rethrow;
      await Future<void>.delayed(const Duration(milliseconds:600));
      return _load(url);
    }
  });
  static Future<String> _load(Uri uri) async {
    final source = MayaCatalogProviders.forUri(uri);
    if (!Platform.isAndroid || source == null) throw const MayaCatalogException('This library is unavailable on this device.');
    final provider=uri.queryParameters['provider'];
    final filter=uri.host=='7reels.cc' && provider!=null && RegExp(r'^[1-9]\d*$').hasMatch(provider);
    final guard=filter ? """
      if(location.origin!=='https://7reels.cc'||location.pathname!=='${uri.path}'||new URL(location.href).searchParams.get('provider')!=='$provider')return '';
    """ : '';
    final document = await _bridge.invokeMethod<String>('readDocument', {
      'source':uri.toString(),'documentMode':true,'titlePage':MayaCatalogProviders.isTitle(uri),
      'documentGroup':MayaCatalogProviders.isTitle(uri)?'detail:${uri.host}:${uri.path}:${['season','episode','s','e'].map((key)=>uri.queryParameters[key]??'').join(':')}':uri.host=='7reels.cc'?'catalog:${uri.host}:${uri.path}:${provider??''}:${uri.queryParameters['page']??'1'}':'catalog:${uri.host}',
      if(const {'nightflix.st','7reels.cc'}.contains(uri.host)) ...{
        if(MayaCatalogProviders.isTitle(uri)) 'prepareScript':mayaCinemaPlayerScript(uri,null)
        else 'catalogScript':filter?mayaCatalogCardScript.replaceFirst('(()=>{','(()=>{'+guard):mayaCatalogCardScript,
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
