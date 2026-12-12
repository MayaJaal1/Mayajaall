part of 'main.dart';

class MayaCatalogDetailScreen extends StatefulWidget {
  final Uri source;
  final MayaCatalogTitle? initialTitle;
  final MayaCatalogRepository? repository;
  const MayaCatalogDetailScreen({
    super.key, required this.source, this.initialTitle, this.repository,
  });
  @override
  State<MayaCatalogDetailScreen> createState() => _MayaCatalogDetailScreenState();
}

class _MayaCatalogDetailScreenState extends State<MayaCatalogDetailScreen> with MayaCinemaLocaleState<MayaCatalogDetailScreen>, MayaResumeRoute<MayaCatalogDetailScreen> {
  @override Map<String,dynamic> get resumePlace=>{'type':'title','source':widget.source.toString(),'title':_title.title,'poster':_title.poster,'tab':mayaResumeObserver.tab};
  MayaCatalogRepository get _repo => widget.repository ?? MayaCatalogRepository.shared;
  MayaCatalogDetail? _detail;
  bool _loading = true, _opening = false, _saved = false, _saving = false;
  int _generation = 0;
  late int _season = int.tryParse(widget.source.queryParameters['season'] ?? widget.source.queryParameters['s'] ?? '') ??
      (widget.source.pathSegments.length == 6
          ? (int.tryParse(widget.source.pathSegments[3]) ?? 1) : 1);
  String _error = '';
  Uri? _resolvedRoot;
  String _audio='';
  MayaCinemaSession? _earlyPlayback;
  bool _handingOffPlayback = false;
  String _preparedSize = '', _preparedQuality = '', _preparedDuration = '';
  bool _preparedFactsReady = false, _preparedFactsFailed = false;

  Uri _playTarget([MayaCatalogEpisode? episode]) {
    final detail = _detail;
    if (episode != null) return episode.uri;
    if (_continue != null && !_continue!.completed) return _continue!.source;
    return MayaCinemaEpisodes.start(detail?.title.uri ?? _root, detail);
  }

  void _prepareEarly(Uri target) {
    if (!mounted || widget.repository != null || !MayaCatalogSource.isWatchUri(target)) return;
    final previous = _earlyPlayback;
    if (previous != null && !previous.isClaimed &&
        (previous.source != target || previous.audioLanguage != _audio)) {
      previous.dispose();
    }
    final session = MayaCinemaSession.prepare(target, audioLanguage: _audio);
    if (identical(previous, session)) return;
    _earlyPlayback = session;
    setState(() {
      _preparedSize = ''; _preparedQuality = ''; _preparedDuration = '';
      _preparedFactsReady = false; _preparedFactsFailed = false;
    });
    unawaited(_readPreparedFacts(session));
  }

  Future<void> _readPreparedFacts(MayaCinemaSession session) async {
    try {
      final media = await session.media;
      if (!mounted || !identical(session, _earlyPlayback) || session.isDisposed) return;
      final video = session.previewController?.videoPlayerController?.value;
      final size = video?.size;
      final decoderDuration = video?.duration ?? Duration.zero;
      final duration = decoderDuration > Duration.zero ? decoderDuration : media.duration;
      setState(() {
        _preparedFactsReady = true;
        _preparedSize = media.fileSizeBytes > 0
          ? VideoMetaResolver.formatSize(media.fileSizeBytes)
          : media.format == 'hls' ? 'Adaptive stream' : 'Not reported';
        if (size != null && size.isFinite && !size.isEmpty) {
          _preparedQuality = '${math.min(size.width,size.height).round()}p';
        }
        if (duration > Duration.zero) _preparedDuration = _formatCinemaTime(duration);
      });
    } catch (_) {
      if (mounted && identical(session, _earlyPlayback)) {
        setState(() => _preparedFactsFailed = true);
      }
    }
  }

  void _cancelEarly() {
    final session = _earlyPlayback;
    _earlyPlayback = null;
    _preparedSize = ''; _preparedQuality = ''; _preparedDuration = '';
    _preparedFactsReady = false; _preparedFactsFailed = false;
    if (!_handingOffPlayback && session != null && !session.isClaimed) session.dispose();
  }
  MayaWatchPoint? _continue;
  Map<String,MayaWatchPoint> _progress={};
  String get _owner=>MayaJaalAccount.cachedUid??'guest';
  List<String> get _languages {
    // Only current title metadata contributes to the available language count.
    // A remembered preference or the Original audio placeholder is not a language.
    final values=<String>{...?_detail?.title.languages,...MayaContentLanguage.detect(_detail?.language??'')};
    return values.where(MayaContentLanguage.names.containsKey).toList();
  }
  Uri get _root=>_resolvedRoot??widget.source;
  Future<void> _readProgress() async {
    final audio=await MayaWatchProgress.audio(_owner,_root);
    var last=await MayaWatchProgress.last(_owner,_root);
    final sources=_detail?.episodes.map((e)=>e.uri).toList()??<Uri>[];
    final progress=await MayaWatchProgress.episodes(_owner,sources);
    // Preserve playback positions saved by earlier app versions.
    if(progress.length<sources.length){
      final prefs=await SharedPreferences.getInstance();
      for(final source in sources){
        final identity=MayaWatchProgress.identity(source);
        final saved=prefs.getInt(_mayaCinemaProgressKey(source))??0;
        if(!progress.containsKey(identity)&&saved>0){
          final point=MayaWatchPoint(source:source,position:Duration(milliseconds:saved),updated:prefs.getInt('${_mayaCinemaProgressKey(source)}_updated')??0);
          progress[identity]=point;
          if(last==null||point.updated>last.updated)last=point;
        }
      }
    }
    if(mounted)setState((){_audio=_languages.contains(audio)?audio:'';_continue=last;_progress=progress;});
  }
  Future<void> _chooseAudio(String audio) async {
    if(audio.isNotEmpty&&!_languages.contains(audio))return;
    setState(()=>_audio=audio);
    if (!_loading && !_opening && _detail != null) _prepareEarly(_playTarget());
    await MayaWatchProgress.setAudio(_owner,_root,audio);
    final prefs=await SharedPreferences.getInstance();
    if(audio.isEmpty){await prefs.remove('maya_preferred_audio');}else{await prefs.setString('maya_preferred_audio',audio);}
  }
  MayaCatalogTitle get _title => _detail?.title ?? widget.initialTitle ??
      MayaCatalogTitle(uri: widget.source, title: 'Cinema');
  @override
  void initState() {
    super.initState();
    _load();
    _readSaved();
  }
  Future<void> _readSaved() async {
    final uid = MayaJaalAccount.cachedUid ?? 'guest';
    final prefs = await SharedPreferences.getInstance();
    final record = _cinemaRecord(_title);
    final records = WatchHistory.localRecords(prefs, 'saved_videos_v1_$uid');
    if (mounted) setState(() => _saved = records.any((e) => e['id'] == record['id']));
  }
  Future<void> _load({bool force = false, bool changingSeason = false}) async {
    final generation = ++_generation;
    _cancelEarly();
    setState(() { _loading = true; _error = ''; });
    try {
      final uri = changingSeason?MayaCatalogSource.seasonUri(_root,_season):widget.source;
      final detail = await _repo.libraryDetail(uri, force: force);
      if (!mounted || generation != _generation) return;
      setState(() { _detail = detail;_resolvedRoot=Uri.parse(MayaWatchProgress.family(detail.title.uri)); _season = detail.selectedSeason; });
      rememberPlace();
      await _readProgress();
      if (mounted && generation == _generation && !_opening) _prepareEarly(_playTarget());
      await _readSaved();
    } catch (e) {
      if (mounted && generation == _generation) setState(() =>
        _error = e is MayaCatalogException ? e.message : 'Could not load this title. Please retry.');
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }
  Future<void> _bookmark() async {
    if (_saving) return;
    setState(() => _saving = true);
    final uid = MayaJaalAccount.cachedUid ?? 'guest';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || (MayaJaalAccount.cachedUid ?? 'guest') != uid) return;
      final record = _cinemaRecord(_title);
      final key = 'saved_videos_v1_$uid';
      final records = WatchHistory.localRecords(prefs, key)
          .where((e) => e['id'] != record['id']).toList();
      final saving = !_saved;
      if (saving) records.insert(0, record);
      await prefs.setString(key, jsonEncode(records));
      await prefs.setBool('saved_' + uid + '_' + record['id'].toString(), saving);
      if (!mounted || (MayaJaalAccount.cachedUid ?? 'guest') != uid) return;
      setState(() => _saved = saving);
      await WatchHistory.syncSavedRecordCloud(record, saving);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
  Future<void> _play([MayaCatalogEpisode? episode]) async {
    if (_opening) return;
    setState(() => _opening = true);
    final target = _playTarget(episode);
    _prepareEarly(target);
    _handingOffPlayback = true;
    final name = episode == null ? _title.title :
        _title.title + ' · S' + episode.season.toString() +
        ' E' + episode.number.toString() + ' · ' + episode.title;
    try {
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => StreamPreviewScreen(
          targetUrl: target.toString(), initialTitle: name, initialThumbnail: _title.poster,preferredAudio:_audio,
        ),
      ));
      if (mounted){unawaited(_readProgress());unawaited(MayaAds.afterVideo(context));}
    } finally {
      _handingOffPlayback = false;
      _cancelEarly();
      if (mounted) setState(() => _opening = false);
    }
  }
  Widget _episodeTile(MayaCatalogEpisode episode){
    final point=_progress[MayaWatchProgress.identity(episode.uri)];
    final watched=point!=null&&point.duration>Duration.zero?(point.position.inMilliseconds/point.duration.inMilliseconds).clamp(0.0,1.0).toDouble():0.0;
    return Padding(padding:const EdgeInsets.symmetric(horizontal:20,vertical:6),child:Material(color:AppThemes.kCardBg,
      borderRadius:BorderRadius.circular(15),child:InkWell(borderRadius:BorderRadius.circular(15),
        onTap:_opening||_loading?null:()=>_play(episode),child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
          SizedBox(width:102,height:62,child:ClipRRect(borderRadius:BorderRadius.circular(10),child:Stack(fit:StackFit.expand,children:[
            _CinemaImage(url:episode.poster.isEmpty?_title.poster:episode.poster),
            if(watched>0)Align(alignment:Alignment.bottomCenter,child:LinearProgressIndicator(value:watched,minHeight:3,backgroundColor:Colors.black54,color:AppThemes.kGreen)),
          ]))),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('EPISODE ${episode.number}',style:const TextStyle(fontSize:10,letterSpacing:1.1,fontWeight:FontWeight.w800,color:AppThemes.kGreen)),
            const SizedBox(height:4),Text(episode.title,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),
            if(point!=null)Padding(padding:const EdgeInsets.only(top:4),child:Text(point.completed?'Watched':'Continue · ${_formatCinemaTime(point.resume)}',style:const TextStyle(fontSize:11,color:Colors.white54))),
          ])),const SizedBox(width:8),const Icon(Icons.play_circle_outline_rounded,color:Colors.white70,size:24),
        ]))),
    ));
  }
  @override
  void dispose() { _generation++; _cancelEarly(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final data = _detail;
    final title = _title;
    final poster = widget.initialTitle?.poster.isNotEmpty == true
        ? widget.initialTitle!.poster : title.poster;
    return Scaffold(
      backgroundColor: AppThemes.kBg,
      appBar: AppBar(
        title:Row(children:[const Icon(Icons.movie_filter_rounded,size:18,color:AppThemes.kGreen),const SizedBox(width:9),Expanded(child:Text(title.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700,letterSpacing:.2)))]),
        actions: [
          IconButton(
            tooltip: 'Share title',
            onPressed: () => _mayaCatalogShareSheet(context, widget.source, title.title),
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(top:false,child:Container(
        padding:const EdgeInsets.fromLTRB(20,12,20,16),
        decoration:const BoxDecoration(color:AppThemes.kBg,border:Border(top:BorderSide(color:AppThemes.kBorder))),
        child:Row(children:[Expanded(child:Semantics(button:true,label:'Play selected video',child:InkWell(
          key:const ValueKey('cinema_title_play'),borderRadius:BorderRadius.circular(18),
          onTap:_opening||_loading?null:()=>_play(),
          child:Container(height:62,decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),
            gradient:const LinearGradient(colors:[Color(0xFF80F0B6),Color(0xFF38D992)]),
            boxShadow:[BoxShadow(color:AppThemes.kGreen.withOpacity(.13),blurRadius:18,offset:const Offset(0,5))]),
            padding:const EdgeInsets.symmetric(horizontal:18),child:Row(children:[
              Container(width:34,height:34,decoration:const BoxDecoration(color:Color(0xFF082D1C),shape:BoxShape.circle),
                child:_opening?const Padding(padding:EdgeInsets.all(8),child:CircularProgressIndicator(strokeWidth:2,color:Colors.white)):const Icon(Icons.play_arrow_rounded,color:Colors.white,size:26)),
              const SizedBox(width:12),Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(_continue!=null&&!_continue!.completed?'Continue watching':cinemaText('play'),style:const TextStyle(color:Color(0xFF062B1B),fontSize:16,fontWeight:FontWeight.w800)),
                if(_continue!=null&&!_continue!.completed)Text(_formatCinemaTime(_continue!.resume),style:const TextStyle(color:Color(0xFF19563B),fontSize:12)),
              ])),const Icon(Icons.arrow_forward_rounded,color:Color(0xFF082D1C),size:21),
            ])),
        ))),const SizedBox(width:12),SizedBox(width:54,height:54,child:IconButton.filledTonal(
          tooltip:_saved?'Remove from saved':'Save title',onPressed:_saving?null:_bookmark,
          icon:Icon(_saved?Icons.bookmark_rounded:Icons.bookmark_border_rounded))),
      ]))),
      body: RefreshIndicator(
        onRefresh: () => _load(force: true, changingSeason: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 20),
          children: [
            SizedBox(height: 310, child: Stack(fit: StackFit.expand, children: [
              _CinemaImage(url: data?.backdrop.isNotEmpty == true ? data!.backdrop : poster),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Color(0x22000000), AppThemes.kBg],
              ))),
              Positioned(left: 20, right: 20, bottom: 4, child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title.kind == MayaCatalogKind.series ? 'WEB SERIES' : 'MOVIE',
                    style: TextStyle(color: _cinemaAccent(context),
                      fontSize: 11, letterSpacing: 2.2, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(title.title, style: const TextStyle(
                    fontSize: 32, fontWeight: FontWeight.w800, height: 1.08, letterSpacing: -.7)),
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    title.year, data?.quality ?? '', data?.runtime ?? '',
                    if (title.rating.isNotEmpty) '★ ' + title.rating,
                  ].where((e) => e.isNotEmpty).map((label) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppThemes.kCardBg, borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: AppThemes.kBorder),
                    ),
                    child: Text(label, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                  )).toList()),
                ],
              )),
            ])),
            if (MayaCinemaMedia.publicHttps(title.uri))
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                child: Row(children: [
                  const Icon(Icons.language, size: 17, color: Colors.white54),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    'Catalog source: ${title.uri.host}',
                    key: const ValueKey('cinema_catalog_source'),
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  )),
                ]),
              ),
            if (_earlyPlayback != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppThemes.kCardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppThemes.kBorder)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_preparedFactsReady ? 'Video prepared' :
                      _preparedFactsFailed ? 'Video preparation unsuccessful' : 'Checking video details…',
                      key: const ValueKey('title_prepared_facts_status'),
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    if (_preparedFactsReady) ...[
                      const SizedBox(height: 8),
                      Wrap(spacing: 14, runSpacing: 6, children: [
                        Text('Size: $_preparedSize'),
                        if (_preparedQuality.isNotEmpty) Text('Quality: $_preparedQuality'),
                        if (_preparedDuration.isNotEmpty) Text('Duration: $_preparedDuration'),
                      ]),
                    ],
                  ]),
                ),
              ),
            if (_loading) const Padding(
              padding: EdgeInsets.all(20), child: LinearProgressIndicator(minHeight: 2)),
            if (_error.isNotEmpty) _CinemaMessage(
              message: _error, onRetry: () => _load(force: true, changingSeason: true)),
            if (data != null) ...[
              if (!_loading && _languages.length > 1)
              Padding(padding:const EdgeInsets.fromLTRB(20,22,20,12),child:Container(
                padding:const EdgeInsets.fromLTRB(16,14,16,10),decoration:BoxDecoration(color:AppThemes.kCardBg,
                  borderRadius:BorderRadius.circular(18),border:Border.all(color:AppThemes.kBorder)),
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  const Row(children:[Icon(Icons.spatial_audio_off_rounded,size:19,color:AppThemes.kGreen),SizedBox(width:9),Text('Watch in your language',style:TextStyle(fontSize:15,fontWeight:FontWeight.w700))]),
                  const SizedBox(height:5),Text(title.kind==MayaCatalogKind.series?'Your choice continues across episodes.':'Choose an available audio language.',style:const TextStyle(color:Colors.white54,fontSize:12)),
                  const SizedBox(height:8),DropdownButtonHideUnderline(child:DropdownButton<String>(
                    key:const ValueKey('cinema_title_audio'),value:_languages.contains(_audio)?_audio:'',isExpanded:true,dropdownColor:AppThemes.kCardBg,
                    items:[const DropdownMenuItem(value:'',child:Text('Original audio')),
                      for(final code in _languages)DropdownMenuItem(value:code,child:Text(MayaContentLanguage.names[code]??code))],
                    onChanged:(value){if(value!=null)unawaited(_chooseAudio(value));},
                  )),
                ]),
              )),

              if (data.genres.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: Text(data.genres, style: TextStyle(color: _cinemaAccent(context), fontSize: 12)),
              ),
              if (data.overview.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Text(data.overview, style: const TextStyle(
                  color: Colors.white70, fontSize: 14, height: 1.6)),
              ),
              if (title.kind == MayaCatalogKind.series) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Row(children: [
                    const Expanded(child: Text('Episodes',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
                    if (data.seasons.isNotEmpty) DropdownButton<int>(
                      value: data.seasons.contains(_season) ? _season : data.seasons.first,
                      dropdownColor: AppThemes.kCardBg,
                      items: data.seasons.map((s) => DropdownMenuItem(
                        value: s, child: Text('Season $s'),
                      )).toList(),
                      onChanged: _loading ? null : (season) {
                        if (season != null && season != _season) {
                          _season = season;
                          _load(changingSeason: true);
                        }
                      },
                    ),
                  ]),
                ),
                if (data.episodes.isEmpty) const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('Episodes are not listed for this season yet.',
                    style: TextStyle(color: Colors.white54)),
                ),
                ...MayaCinemaEpisodes.ordered(data.episodes).map((episode) => _episodeTile(episode)),
              ],
              const MayaAdSlot(),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatCinemaTime(Duration value)=>value.inHours>0?'${value.inHours}:${(value.inMinutes%60).toString().padLeft(2,'0')}:${(value.inSeconds%60).toString().padLeft(2,'0')}':'${value.inMinutes}:${(value.inSeconds%60).toString().padLeft(2,'0')}';
