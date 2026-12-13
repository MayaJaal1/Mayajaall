import 'dart:async';
import 'dart:convert';
import 'package:better_player/better_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'maya_matchdekho_live.dart';

const _mint=Color(0xff00e676);
const _bg=Color(0xff070a08);
const _card=Color(0xff0e1511);
const _languages=['Hindi','English','Tamil','Telugu','Bengali','Kannada','Malayalam','Marathi','Gujarati','Punjabi','Other','Unspecified'];
const _adminEmail='mayajaalsupport@gmail.com';
const _base='https://www.mayajaal.online/api/maya-live';
bool _admin(User? u)=>u!=null&&u.emailVerified&&
    u.email?.toLowerCase()==_adminEmail&&u.providerData.any((p)=>p.providerId=='google.com');
bool _publicUrl(String raw,{bool stream=false}){
  final u=Uri.tryParse(raw.trim());
  if(u==null||u.scheme!='https'||u.host.isEmpty||u.userInfo.isNotEmpty||u.port!=443||u.hasFragment)return false;
  if(!stream)return true;
  final p=u.path.toLowerCase();
  return p.endsWith('.m3u8')||p.endsWith('.mpd');
}
Future<Map<String,dynamic>> _request(String method,{String id='',Map<String,dynamic>? body})async{
  final user=FirebaseAuth.instance.currentUser;
  if(user==null)throw StateError('Sign in first');
  final token=await user.getIdToken();
  if(token==null)throw StateError('Sign in again');
  final url=Uri.parse('$_base/streams'+(id.isEmpty?'':'/${Uri.encodeComponent(id)}'));
  final headers={'Authorization':'Bearer $token','Content-Type':'application/json'};
  final client=http.Client();
  try{
    final req=http.Request(method,url)..headers.addAll(headers)..followRedirects=false;
    if(body!=null)req.body=jsonEncode(body);
    final response=await http.Response.fromStream(await client.send(req).timeout(const Duration(seconds:12))).timeout(const Duration(seconds:12));
    if(FirebaseAuth.instance.currentUser?.uid!=user.uid)throw StateError('Account changed');
    final data=jsonDecode(response.body);
    if(data is! Map)throw StateError('Live directory unavailable');
    if(response.statusCode!=200)throw StateError(data['error']?.toString()??'Live service unavailable');
    return Map<String,dynamic>.from(data);
  }finally{client.close();}
}
class _LiveStream{
  const _LiveStream(this.id,this.title,this.url,this.poster,this.kind,this.language,this.event,{this.channels=const []});
  factory _LiveStream.matchDekho(MayaMatchDekhoMatch match) => _LiveStream(
    match.page.toString(),match.title,match.page.toString(),match.poster,'matchdekho','',match.title,
    channels:match.channels,
  );
  final String id,title,url,poster,kind,language,event;
  final List<MayaMatchDekhoChannel> channels;
  String get groupKey=>isMatchDekho||event.isEmpty?id:event.toLowerCase();
  bool get isMatchDekho=>kind=='matchdekho';
  bool get isEmbed=>kind=='embed';
  bool get isMatchDekhoEmbed=>isEmbed&&Uri.tryParse(url)?.host==MayaMatchDekhoMatch.home.host;
  List<MayaMatchDekhoChannel> get nativeChannels{
    if(isMatchDekho)return channels;
    final address=Uri.parse(url);
    return [MayaMatchDekhoChannel(address,title,language,address.path.toLowerCase().endsWith('.m3u8')?'hls':'dash')];
  }
  static List<_LiveStream> read(Map<String,dynamic> data){
    final rows=data['streams'];
    if(rows is! List)return [];
    return rows.whereType<Map>().map((r)=>_LiveStream(
      r['id']?.toString()??'',r['title']?.toString()??'Live',r['url']?.toString()??'',r['poster']?.toString()??'',r['kind']?.toString()??'stream',r['language']?.toString()??'Unspecified',r['event']?.toString()??''))
      .where((r)=>!r.isMatchDekho&&r.id.isNotEmpty&&_publicUrl(r.url,stream:!r.isEmbed)).toList();
  }
}
class _LiveBrand extends StatelessWidget{
  const _LiveBrand();
  @override Widget build(BuildContext context)=>Row(mainAxisSize:MainAxisSize.min,children:[
    ClipRRect(borderRadius:BorderRadius.circular(9),child:Image.asset('assets/icon/logo.png',width:34,height:34,fit:BoxFit.cover,
      errorBuilder:(_,__,___)=>const Icon(Icons.play_arrow_rounded,color:_mint))),
    const SizedBox(width:9),
    const Text('Maya',style:TextStyle(fontSize:22,fontWeight:FontWeight.w900,color:Colors.white)),
    const Text('Jaal',style:TextStyle(fontSize:22,fontWeight:FontWeight.w900,color:_mint)),
    const SizedBox(width:8),const Text('Live',style:TextStyle(fontSize:17,fontWeight:FontWeight.w700,color:Colors.white)),
  ]);
}
class _LivePoster extends StatelessWidget{
  const _LivePoster(this.stream);
  final _LiveStream stream;
  Widget fallback()=>Container(color:_card,child:Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
    const Icon(Icons.play_arrow_rounded,color:_mint,size:44),
    Padding(padding:const EdgeInsets.symmetric(horizontal:8),child:Text(stream.title,maxLines:2,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center)),
  ])));
  @override Widget build(BuildContext context)=>Stack(fit:StackFit.expand,children:[
    if(_publicUrl(stream.poster))Image.network(stream.poster,fit:stream.isMatchDekho?BoxFit.contain:BoxFit.cover,
      frameBuilder:(_,child,frame,sync)=>frame==null&&!sync?fallback():child,errorBuilder:(_,__,___)=>fallback())
    else fallback(),
    const Positioned(top:8,left:8,child:DecoratedBox(decoration:BoxDecoration(color:Colors.red,borderRadius:BorderRadius.all(Radius.circular(5))),
      child:Padding(padding:EdgeInsets.symmetric(horizontal:7,vertical:4),child:Text('LIVE',style:TextStyle(fontSize:11,fontWeight:FontWeight.bold,color:Colors.white))))),
  ]);
}
bool isMayaLivePageLink(Uri uri)=>_publicUrl(uri.toString())&&uri.pathSegments.isNotEmpty&&uri.pathSegments.first.toLowerCase()=='live';
class LiveAdventuresScreen extends StatefulWidget{
  const LiveAdventuresScreen({super.key,this.initialLink=''});
  final String initialLink;
  @override State<LiveAdventuresScreen> createState()=>_LiveAdventuresState();
}
class _LiveAdventuresState extends State<LiveAdventuresScreen> with WidgetsBindingObserver{
  List<_LiveStream> _streams=[];
  List<_LiveStream> _matches=[];
  bool _loading=true,_busy=false,_serverAdmin=false;
  String? _error,_matchError;
  Timer? _timer;
  String? _uid;
  bool _initialOpened=false;
  String _language='All';
  List<String> get _availableLanguages=>['All',..._streams.map((s)=>s.language).toSet()];
  List<_LiveStream> get _visibleStreams {
    final groups= <String,_LiveStream>{if(_language=='All')for(final match in _matches)match.groupKey:match};
    final fixtureKeys={for(final match in groups.values)MayaMatchDekhoMatch.fixtureKey(Uri.parse(match.url))};
    for(final s in _streams){
      if(_language!='All'&&s.language!=_language)continue;
      final key=MayaMatchDekhoMatch.fixtureKey(Uri.tryParse(s.url));
      if(key!=null&&fixtureKeys.contains(key))continue;
      groups.putIfAbsent(s.groupKey,()=>s);
    }
    return groups.values.toList();
  }
  Future<void> _watch(_LiveStream item) async {
    final variants=_streams.where((s)=>s.groupKey==item.groupKey).toList();
    _LiveStream? selected=item;
    if(variants.length>1){
      selected=await showModalBottomSheet<_LiveStream>(context:context,builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,children:[
        const ListTile(title:Text('Choose commentary language / channel',style:TextStyle(fontWeight:FontWeight.bold))),
        for(final s in variants)ListTile(leading:const Icon(Icons.language,color:_mint),title:Text(s.language),subtitle:Text(s.title),trailing:const Icon(Icons.play_arrow),onTap:()=>Navigator.pop(ctx,s)),
      ])));
    }
    if(!mounted||selected==null)return;
    final chosen=selected;
    final route=chosen.isEmbed
      ?_LiveWebPlayer(chosen)
      :MayaLivePlayer(
        title:chosen.title,
        sourceName:Uri.parse(chosen.url).host,
        channels:chosen.nativeChannels,
        checkLive:()async{
          if(chosen.isMatchDekho){
            final matches=await MayaMatchDekhoFeed.shared.load();
            return matches.any((match)=>match.page.toString()==chosen.url);
          }
          return _LiveStream.read(await _request('GET')).any((stream)=>stream.id==chosen.id);
        },
      );
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>route));
  }
  _LiveStream? get _initialMatch{
    final target=Uri.tryParse(widget.initialLink);
    if(target==null||widget.initialLink.isEmpty)return null;
    final fixture=MayaMatchDekhoMatch.fixtureKey(target);
    if(fixture!=null){
      for(final item in _matches){if(MayaMatchDekhoMatch.fixtureKey(Uri.parse(item.url))==fixture)return item;}
    }
    for(final item in _streams){if(Uri.tryParse(item.url)==target)return item;}
    return null;
  }
  bool get _canAdmin=>_serverAdmin&&_admin(FirebaseAuth.instance.currentUser);
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);
    _uid=FirebaseAuth.instance.currentUser?.uid;
    unawaited(_refresh());
    _timer=Timer.periodic(const Duration(seconds:15),(_){
      if(mounted&&WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed&&ModalRoute.of(context)?.isCurrent==true)unawaited(_refresh());
    });
  }
  @override void dispose(){_timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed)unawaited(_refresh());}
  Future<void> _refresh({bool forceMatches=false})async{
    if(_busy)return;_busy=true;
    try{
      await Future.wait([_refreshDirectory(),_refreshMatches(forceMatches)]);
    }finally{_busy=false;if(mounted)setState(()=>_loading=false);}
  }
  void _openInitialMatch(){
    final match=_initialMatch;
    if(!_initialOpened&&match!=null&&ModalRoute.of(context)?.isCurrent==true){
      _initialOpened=true;
      unawaited(_watch(match));
    }
  }
  Future<void> _refreshDirectory()async{
    try{
      final data=await _request('GET');
      if(mounted&&FirebaseAuth.instance.currentUser?.uid==_uid){
        setState((){_streams=_LiveStream.read(data).where((stream)=>!stream.isMatchDekhoEmbed).toList();if(!_availableLanguages.contains(_language))_language='All';_serverAdmin=data['admin']==true;_error=null;});
        _openInitialMatch();
      }
    }catch(_){if(mounted)setState(()=>_error='Live service unavailable. Pull down to retry.');}
  }
  Future<void> _refreshMatches(bool force)async{
    try{
      final matches=await MayaMatchDekhoFeed.shared.load(refresh:force);
      if(!mounted)return;
      setState((){_matches=matches.where((match)=>match.channels.isNotEmpty).map(_LiveStream.matchDekho).toList();_matchError=null;});
      _openInitialMatch();
    }catch(_){
      if(mounted)setState((){_matches=[];_matchError='MatchDekho could not refresh. Pull down to retry.';});
    }
  }
  Future<void> _manage()async{
    if(!_canAdmin)return;
    await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>_LiveAdminScreen(initialLink:_initialMatch==null?widget.initialLink:'')));
    if(mounted)await _refresh();
  }
  @override Widget build(BuildContext context){
    final visible=_visibleStreams;
    return Scaffold(backgroundColor:_bg,
    appBar:AppBar(backgroundColor:_bg,title:const _LiveBrand(),actions:[
      if(_canAdmin)IconButton(tooltip:'Live admin panel',onPressed:_manage,icon:const Icon(Icons.admin_panel_settings_outlined,color:_mint)),
      IconButton(tooltip:'Refresh',onPressed:()=>_refresh(forceMatches:true),icon:const Icon(Icons.refresh)),
    ]),
    body:RefreshIndicator(onRefresh:()=>_refresh(forceMatches:true),color:_mint,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(14),children:[
      Text('${visible.length} live ${visible.length==1?'event':'events'}',style:const TextStyle(color:_mint,fontWeight:FontWeight.w700,fontSize:17)),
      if(_streams.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        for(final lang in _availableLanguages)Padding(padding:const EdgeInsets.only(right:7),child:ChoiceChip(label:Text(lang),selected:_language==lang,onSelected:(_)=>setState(()=>_language=lang))),
      ]))),
      if(_canAdmin)Padding(padding:const EdgeInsets.symmetric(vertical:8),child:OutlinedButton.icon(onPressed:_manage,icon:const Icon(Icons.add),label:const Text('Admin Panel • Add live link'))),
      if(widget.initialLink.isNotEmpty&&!_loading&&_error==null&&_initialMatch==null)Padding(padding:const EdgeInsets.symmetric(vertical:12),child:Text(_canAdmin?'This live link is not published. Open Admin Panel to review and publish an authorized player link.':'This live link has not been published by MayaJaal admin.',style:const TextStyle(color:Colors.white70))),
      if(_loading&&visible.isEmpty)const Padding(padding:EdgeInsets.all(32),child:Center(child:CircularProgressIndicator(color:_mint))),
      if(_error!=null&&_matches.isEmpty)Padding(padding:const EdgeInsets.all(16),child:Text(_error!)),
      if(_matchError!=null)Padding(padding:const EdgeInsets.all(16),child:Text(_matchError!)),
      if(!_loading&&visible.isEmpty&&_error==null&&_matchError==null)const Padding(padding:EdgeInsets.all(32),child:Center(child:Text('No live streams right now.'))),
      LayoutBuilder(builder:(context,box)=>GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
        gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:box.maxWidth>=650?3:2,crossAxisSpacing:10,mainAxisSpacing:12,childAspectRatio:1.05),
        itemCount:visible.length,itemBuilder:(context,i){final item=visible[i];return InkWell(
          key:ValueKey(item.id),onTap:()=>_watch(item),
          borderRadius:BorderRadius.circular(12),child:Container(decoration:BoxDecoration(color:_card,borderRadius:BorderRadius.circular(12)),
          clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Expanded(child:_LivePoster(item)),
            Padding(padding:const EdgeInsets.all(9),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
              Text(item.event.isEmpty?item.title:item.event,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700)),
              Text(item.isMatchDekho
                  ? (item.channels.length==1?'Watch live':'${item.channels.length} channels')
                  :_streams.where((s)=>s.groupKey==item.groupKey).map((s)=>s.language).toSet().join(' • '),
                maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:_mint,fontSize:11)),
              Text(Uri.parse(item.url).host,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white54,fontSize:11)),
            ])),
          ])));})),
    ])));
  }
}
class _LiveAdminScreen extends StatefulWidget{
  const _LiveAdminScreen({this.initialLink=''});
  final String initialLink;
  @override State<_LiveAdminScreen> createState()=>_LiveAdminScreenState();
}
class _LiveAdminScreenState extends State<_LiveAdminScreen>{
  final _title=TextEditingController(),_url=TextEditingController(),_poster=TextEditingController(),_event=TextEditingController();
  String _language='Unspecified';
  List<_LiveStream> _rows=[];bool _busy=false,_authorized=false,_allowed=false;String? _error;
  @override void initState(){super.initState();_url.text=widget.initialLink;unawaited(_load());}
  @override void dispose(){_title.dispose();_url.dispose();_poster.dispose();_event.dispose();super.dispose();}
  Future<void> _load()async{
    if(!_admin(FirebaseAuth.instance.currentUser)||_busy)return;
    setState(()=>_busy=true);
    try{final data=await _request('GET');if(mounted)setState((){_allowed=data['admin']==true;_rows=_LiveStream.read(data);_error=null;});}
    catch(_){if(mounted)setState(()=>_error='Could not load admin panel.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _paste()async{
    final data=await Clipboard.getData(Clipboard.kTextPlain);
    if(!mounted||data?.text==null)return;
    final value=data!.text!.trim();
    _url.text=value;
    setState(()=>_error=_publicUrl(value)?null:'Paste an HTTPS live stream or approved web player URL.');
  }
  Future<void> _add()async{
    if(_busy||!_allowed||!_admin(FirebaseAuth.instance.currentUser)||!_authorized)return;
    if(!_publicUrl(_url.text)||(_poster.text.trim().isNotEmpty&&!_publicUrl(_poster.text))){setState(()=>_error='Paste a public HTTPS live or approved web player link.');return;}
    setState(()=>_busy=true);
    try{
      final data=await _request('POST',body:{'url':_url.text.trim(),'title':_title.text.trim(),'poster':_poster.text.trim(),'event':_event.text.trim(),'language':_language,'authorized':true});
      if(mounted){
        setState((){_rows=_LiveStream.read(data);_title.clear();_url.clear();_poster.clear();_authorized=false;_error=null;});
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Live published. Viewers can play directly without a countdown.')));
        Navigator.of(context).pop();
      }
    }catch(e){if(mounted)setState(()=>_error=e is StateError?e.message.toString():'Could not publish.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _bulk() async {
    if(_busy||!_allowed||!_admin(FirebaseAuth.instance.currentUser)||!_authorized)return;
    final clipboard=await Clipboard.getData(Clipboard.kTextPlain);
    if(!mounted)return;
    final raw=clipboard?.text?.trim()??'';
    List<dynamic> entries;
    try{
      final decoded=jsonDecode(raw);
      final list=decoded is Map?decoded['channels']:decoded;
      if(list is! List||list.isEmpty||list.length>30)throw const FormatException();
      entries=list;
      for(final row in entries){
        if(row is! Map||!_publicUrl(row['url']?.toString()??''))throw const FormatException();
      }
    }catch(_){
      setState(()=>_error='Copy an authorized channel JSON list (1–30 entries), each with url, title, event and language.');
      return;
    }
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Publish authorized channels?'),
      content:Text('${entries.length} channel entries will be checked before publication. Existing links are skipped.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Import'))],
    ));
    if(!mounted||yes!=true)return;
    setState(()=>_busy=true);
    try{
      final data=await _request('POST',body:{'channels':entries,'authorized':true});
      if(mounted){
        setState((){_rows=_LiveStream.read(data);_error=null;});
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Imported ${data['imported']??0} • skipped ${data['skipped']??0}')));
      }
    }catch(e){if(mounted)setState(()=>_error=e is StateError?e.message.toString():'Could not import channels.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _remove(_LiveStream item)async{
    if(_busy||!_allowed||!_admin(FirebaseAuth.instance.currentUser))return;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Remove live stream?'),content:Text(item.title),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
      TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remove')),
    ]));
    if(!mounted||yes!=true)return;
    setState(()=>_busy=true);
    try{final data=await _request('DELETE',id:item.id);if(mounted)setState(()=>_rows=_LiveStream.read(data));}
    catch(_){if(mounted)setState(()=>_error='Could not remove stream.');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(backgroundColor:_bg,appBar:AppBar(title:const Text('MayaJaal Live • Admin'),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
    body:!_admin(FirebaseAuth.instance.currentUser)?const Center(child:Text('Admin only')):ListView(padding:const EdgeInsets.all(18),children:[
      if(_busy)const LinearProgressIndicator(color:_mint),
      if(_error!=null)Padding(padding:const EdgeInsets.all(8),child:Text(_error!,style:const TextStyle(color:Colors.redAccent))),
      if(_allowed)...[
        const Text('Publish a live stream',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:_mint)),
        const SizedBox(height:12),const Text('Published links appear in MayaJaal Live for signed-in users. Live playback opens directly, without the 10-second page.',style:TextStyle(color:Colors.white70)),
        const SizedBox(height:12),TextField(controller:_title,maxLength:120,decoration:const InputDecoration(labelText:'Live title')),
        TextField(controller:_url,keyboardType:TextInputType.url,decoration:InputDecoration(labelText:'Live link (HLS / DASH / approved web player)',suffixIcon:IconButton(onPressed:_paste,icon:const Icon(Icons.content_paste),tooltip:'Paste'))),
        TextField(controller:_poster,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Poster URL (optional)')),
        TextField(controller:_event,maxLength:120,decoration:const InputDecoration(labelText:'Event / match name (optional)',helperText:'Use the same event name for alternate languages.')),
        DropdownButtonFormField<String>(value:_language,decoration:const InputDecoration(labelText:'Commentary language'),items:_languages.map((l)=>DropdownMenuItem(value:l,child:Text(l))).toList(),onChanged:_busy?null:(v)=>setState(()=>_language=v??'Unspecified')),
        CheckboxListTile(value:_authorized,onChanged:_busy?null:(v)=>setState(()=>_authorized=v==true),title:const Text('I have permission to broadcast this stream to MayaJaal users.'),subtitle:const Text('Use public playback or provider-approved embed URLs, not private credentials.')),
        FilledButton(onPressed:_busy||!_authorized?null:_add,child:const Text('Publish live')),
        OutlinedButton.icon(onPressed:_busy||!_authorized?null:_bulk,icon:const Icon(Icons.playlist_add),label:const Text('Import channel list from clipboard')),
        const Text('Supports authorized JSON channel lists with url, title, event and language.',style:TextStyle(color:Colors.white70,fontSize:12)),
        const SizedBox(height:20),Text('Published streams (${_rows.length})',style:const TextStyle(fontWeight:FontWeight.bold)),
        for(final row in _rows)ListTile(title:Text(row.title),subtitle:Text(row.language),leading:const Icon(Icons.play_arrow_rounded,color:_mint),trailing:IconButton(tooltip:'Remove live',onPressed:_busy?null:()=>_remove(row),icon:const Icon(Icons.delete_outline))),
      ]else if(!_busy)const Text('Admin access is unavailable.'),
    ]));
}
class MayaLivePlayer extends StatefulWidget {
  const MayaLivePlayer({
    super.key,
    required this.title,
    required this.sourceName,
    required this.channels,
    this.checkLive,
  });

  final String title;
  final String sourceName;
  final List<MayaMatchDekhoChannel> channels;
  final Future<bool> Function()? checkLive;

  @override
  State<MayaLivePlayer> createState() => _MayaLivePlayerState();
}

class _MayaLivePlayerState extends State<MayaLivePlayer> with WidgetsBindingObserver {
  BetterPlayerController? _player;
  Timer? _timer;
  String? _error;
  bool _loading = true, _ended = false, _checking = false;
  int _generation = 0, _selected = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
    if (widget.checkLive != null) {
      _timer = Timer.periodic(const Duration(seconds: 20), (_) => unawaited(_check()));
    }
  }

  bool _current(int generation) => mounted && generation == _generation;

  void _releasePlayer() {
    final current = _player;
    _player = null;
    current?.dispose(forceDispose: true);
  }

  Future<void> _check() async {
    final check = widget.checkLive;
    if (check == null || _checking || _ended || !mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    _checking = true;
    try {
      if (await check() || !mounted) return;
      _generation++;
      _releasePlayer();
      setState(() {
        _ended = true;
        _loading = false;
        _error = 'This live event has ended.';
      });
    } catch (_) {
      // A temporary catalog outage does not interrupt a playing stream.
    } finally {
      _checking = false;
    }
  }

  Future<void> _start({int? channel}) async {
    if (!mounted || _ended) return;
    final g = ++_generation;
    final choices = widget.channels;
    _releasePlayer();
    if (choices.isEmpty) {
      setState(() {
        _loading = false;
        _error = 'A playable live channel is unavailable.';
      });
      return;
    }
    final first = channel ?? _selected;
    setState(() {
      _selected = first;
      _loading = true;
      _error = null;
    });
    final order = [first, if (channel == null) ...choices.asMap().keys.where((index) => index != first)];
    for (final index in order) {
      if (!_current(g)) return;
      final choice = choices[index];
      final player = BetterPlayerController(const BetterPlayerConfiguration(
        autoDispose: false,
        autoPlay: false,
        allowedScreenSleep: false,
        aspectRatio: 16 / 9,
        fit: BoxFit.contain,
        controlsConfiguration: BetterPlayerControlsConfiguration(
          loadingColor: _mint,
          enableProgressBar: false,
          enableProgressText: false,
          enableSkips: false,
          enablePlaybackSpeed: false,
          enableSubtitles: false,
          enableRetry: false,
        ),
      ));
      _player = player;
      final ready = Completer<void>();
      unawaited(ready.future.catchError((Object _) {}));
      player.addEventsListener((event) {
        if (!_current(g) || !identical(_player, player)) return;
        if (event.betterPlayerEventType == BetterPlayerEventType.initialized && !ready.isCompleted) {
          ready.complete();
        }
        if (event.betterPlayerEventType == BetterPlayerEventType.exception) {
          if (!ready.isCompleted) {
            ready.completeError(StateError('Live channel could not initialize'));
          } else if (!_loading && _error == null) {
            setState(() => _error = 'Live playback was interrupted.');
          }
        }
      });
      try {
        await Future.wait<void>([
          player.setupDataSource(BetterPlayerDataSource(
            BetterPlayerDataSourceType.network,
            choice.url.toString(),
            liveStream: true,
            videoFormat: switch (choice.format) {
              'hls' => BetterPlayerVideoFormat.hls,
              'dash' => BetterPlayerVideoFormat.dash,
              _ => null,
            },
            bufferingConfiguration: const BetterPlayerBufferingConfiguration(
              minBufferMs: 5000, maxBufferMs: 18000,
              bufferForPlaybackMs: 750, bufferForPlaybackAfterRebufferMs: 1500,
            ),
          )),
          ready.future,
        ], eagerError: true).timeout(Duration(seconds: choices.length == 1 ? 18 : 8));
        if (!_current(g)) return;
        final video = player.videoPlayerController?.value;
        if (video?.hasError == true) throw StateError('Live channel could not initialize');
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (lifecycle == null || lifecycle == AppLifecycleState.resumed) await player.play();
        if (_current(g)) setState(() { _selected = index; _loading = false; });
        return;
      } catch (_) {
        if (!_current(g)) return;
        _releasePlayer();
      }
    }
    if (_current(g)) setState(() {
      _loading = false;
      _error = 'Live playback is unavailable. Try reconnecting.';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _releasePlayer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const _LiveBrand(),
        actions: [
          if (!_ended) IconButton(icon: const Icon(Icons.refresh), tooltip: 'Reconnect', onPressed: _loading ? null : _start),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(child: Center(child: _error != null
            ? Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_error!, textAlign: TextAlign.center),
                if (!_ended) TextButton(onPressed: _start, child: const Text('Retry')),
              ]))
            : _loading || player == null
              ? const CircularProgressIndicator(color: _mint)
              : AspectRatio(aspectRatio: 16 / 9, child: BetterPlayer(key: ObjectKey(player), controller: player)),
          )),
          if (!_ended && widget.channels.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                for (final option in widget.channels.indexed)
                  Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
                    label: Text(option.$2.language.isEmpty || option.$2.language == 'Unspecified'
                        ? option.$2.name : option.$2.language + ' · ' + option.$2.name),
                    selected: _selected == option.$1,
                    onSelected: (selected) { if (selected) unawaited(_start(channel: option.$1)); },
                  )),
              ]),
            ),
          Padding(padding: const EdgeInsets.all(16), child: Row(children: [
            if (!_ended) const Padding(padding: EdgeInsets.only(right: 10), child: Text(
              'LIVE', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
            )),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
              Text(widget.sourceName, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ])),
          ])),
        ]),
      ),
    );
  }
}

 // Provider-approved web players retain the provider's own playback controls.
 // No stream extraction, injected JS, credentials, or proxying.
class _LiveWebPlayer extends StatefulWidget {
  const _LiveWebPlayer(this.stream);
  final _LiveStream stream;
  @override
  State<_LiveWebPlayer> createState()=>_LiveWebPlayerState();
}
class _LiveWebPlayerState extends State<_LiveWebPlayer> with WidgetsBindingObserver {
  WebViewController? _controller;
  Timer? _timer;
  String? _error;
  bool _loading=true,_removed=false,_checking=false;
  int _generation=0;
  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
    _timer=Timer.periodic(const Duration(seconds:15),(_)=>unawaited(_check()));
  }
  Future<void> _check() async {
    if(_checking||_removed||!mounted)return;
    _checking=true;
    try {
      final data=await _request('GET');
      if(mounted&&!_LiveStream.read(data).any((s)=>s.id==widget.stream.id&&s.url==widget.stream.url)){
        _generation++;
        setState((){_removed=true;_controller=null;_loading=false;_error='This live stream has ended or was removed.';});
      }
    }catch(_){ }finally{_checking=false;}
  }
  Future<void> _open() async {
    if(!mounted||_removed)return;
    final g=++_generation;
    final uri=Uri.parse(widget.stream.url);
    setState((){_controller=null;_loading=true;_error=null;});
    try {
      final controller=WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(Colors.black);
      if(controller.platform is AndroidWebViewController){
        await (controller.platform as AndroidWebViewController).setMediaPlaybackRequiresUserGesture(false);
      }
      await controller.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest:(request){
          final target=Uri.tryParse(request.url);
          if(!request.isMainFrame)return NavigationDecision.navigate;
          return target!=null&&target.scheme=='https'&&target.origin==uri.origin&&target.userInfo.isEmpty
              ?NavigationDecision.navigate:NavigationDecision.prevent;
        },
        onPageFinished:(_){if(mounted&&g==_generation)setState(()=>_loading=false);},
        onWebResourceError:(error){
          if(mounted&&g==_generation&&error.isForMainFrame==true)setState((){_loading=false;_error='The provider page could not load. Retry.';});
        },
      ));
      if(!mounted||g!=_generation)return;
      setState(()=>_controller=controller);
      await controller.loadRequest(uri).timeout(const Duration(seconds:20));
    }catch(_){
      if(mounted&&g==_generation)setState((){_loading=false;_error='Could not open this live player. Retry.';});
    }
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state){
    if(!mounted||_removed)return;
    if(state==AppLifecycleState.paused||state==AppLifecycleState.detached){
      _generation++;
      setState((){_controller=null;_loading=true;});
    }else if(state==AppLifecycleState.resumed&&_controller==null){
      unawaited(_check());
      unawaited(_open());
    }
  }
  @override
  void dispose(){
    _generation++;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    backgroundColor:Colors.black,
    appBar:AppBar(title:const _LiveBrand(),actions:[
      if(!_removed)IconButton(onPressed:_open,icon:const Icon(Icons.refresh),tooltip:'Reload provider player'),
    ]),
    body:Column(children:[
      Expanded(child:_error!=null?Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Padding(padding:const EdgeInsets.all(18),child:Text(_error!,textAlign:TextAlign.center)),
        if(!_removed)TextButton(onPressed:_open,child:const Text('Retry')),
      ])):Stack(fit:StackFit.expand,children:[
        if(_controller!=null)WebViewWidget(controller:_controller!),
        if(_loading)const IgnorePointer(child:Align(alignment:Alignment.topCenter,child:LinearProgressIndicator(color:_mint))),
      ])),
      Padding(padding:const EdgeInsets.all(12),child:Row(children:[
        const Text('LIVE',style:TextStyle(color:Colors.redAccent,fontWeight:FontWeight.bold)),
        const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(widget.stream.title,maxLines:2,overflow:TextOverflow.ellipsis),
          Text(Uri.parse(widget.stream.url).host,style:const TextStyle(color:Colors.white54,fontSize:12)),
        ])),
      ])),
    ]),
  );
}
