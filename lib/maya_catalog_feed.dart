part of 'maya_catalog_data.dart';

class _MayaFeedEvent {
  final String key;
  final MayaCatalogPage? page;
  final Object? error;
  final bool done;
  const _MayaFeedEvent(this.key,{this.page,this.error,this.done=false});
}

extension _MayaFastCatalog on MayaCatalogRepository {
  Future<void> _hydrateLocalFeed() => _hydrateFeed ??= () async {
    if (!persist) return;
    final inputs = <String>[];
    try{final raw=(await SharedPreferences.getInstance()).getString('maya_catalog_seen_v2');if(raw!=null){final data=jsonDecode(raw);if(data is Map)for(final entry in data.entries)if(entry.value is num)_firstSeen['${entry.key}']=(entry.value as num).toInt();}}catch(_){}
    _seenLoaded=true;
    if (additionalSources) {
      try { inputs.add(await rootBundle.loadString('assets/catalog_seed.json')); } catch (_) {}
    }
    try { inputs.add((await SharedPreferences.getInstance()).getString('maya_catalog_index_v3') ?? '[]'); } catch (_) {}
    for (final raw in inputs) {
      try {
        final rows = jsonDecode(raw);
        if (rows is! List) continue;
        var count = 0;
        for (final row in rows.whereType<Map>()) {
          if (++count % 500 == 0) await Future<void>.delayed(Duration.zero);
          final title = MayaCatalogTitle.fromJson(row,origin);
          if (title!=null){_localTitles[title.uri.toString()] = title.fillMissing(_localTitles[title.uri.toString()]);_firstSeen.putIfAbsent(title.uri.toString(),()=>0);}
        }
      } catch (_) {}
    }
  }();
  bool _matches(MayaCatalogTitle title,MayaCatalogKind kind,String query,String language) {
    if (kind == MayaCatalogKind.anime && !title.isAnime) return false;
    if (kind != MayaCatalogKind.all && kind != MayaCatalogKind.anime && title.kind != kind) return false;
    if (language.isNotEmpty && !title.languages.contains(language)) return false;
    if (query.isEmpty) return true;
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w)=>w.isNotEmpty);
    final haystack = '${title.title} ${title.year} ${title.languages.join(' ')} ${title.languages.map((l)=>MayaContentLanguage.aliases[l]?.join(' ')??'').join(' ')}'.toLowerCase();
    return words.every(haystack.contains);
  }
  List<MayaCatalogTitle> _localSearch(MayaCatalogKind kind,String query,String language) {
    final hosts = discoveryHosts;
    final matches = _localTitles.values.where((title) =>
        (!requirePlaybackEvidence || hosts.contains(MayaCatalogSource.siteHost(title.uri.host))) &&
        _matches(title,kind,query,language));
    return (query.isEmpty ? matches.take(60) : matches).toList();
  }
  void _rememberFeed(List<MayaCatalogTitle> items,{bool latest=false}) {
    final previous=latest?Map<String,MayaCatalogTitle>.of(_localTitles):null;
    if(latest)_localTitles.clear();
    for (final title in items) {
      final key = title.uri.toString();
      final cached = (previous ?? _localTitles)[key];
      _localTitles[key] = title.fillMissing(cached);
      if (_seenLoaded) _firstSeen.putIfAbsent(key, () => now().millisecondsSinceEpoch);
    }
    if(previous!=null)for(final row in previous.entries)_localTitles.putIfAbsent(row.key,()=>row.value);
    const maxCachedTitles = 100000;
    if (_localTitles.length > maxCachedTitles) {
      final incoming = items.map((t) => t.uri.toString()).toSet();
      final older = _localTitles.keys.where((key) => !incoming.contains(key)).toList().reversed;
      for (final key in older) {
        if (_localTitles.length <= maxCachedTitles) break;
        _localTitles.remove(key);
      }
      while (_localTitles.length > maxCachedTitles) _localTitles.remove(_localTitles.keys.last);
    }
    if(!persist)return;
    _saveFeed?.cancel();
    _saveFeed=Timer(const Duration(seconds:2),() async {
      try { final prefs=await SharedPreferences.getInstance();// Keep a small first screen separate from the full search index.
        await prefs.setString('maya_home_preview_v1', jsonEncode(
          _localTitles.values.take(60).map((t) => t.toJson()).toList()));
        await prefs.setString('maya_catalog_index_v3',jsonEncode(_localTitles.values.map((t)=>t.toJson()).toList()));_firstSeen.removeWhere((key,_)=>!_localTitles.containsKey(key));await prefs.setString('maya_catalog_seen_v2',jsonEncode(_firstSeen)); } catch (_) {}
    });
  }
  Stream<MayaCatalogPage> _watchFeed(MayaCatalogKind kind,String query,int page,bool force,String language) async* {
    // Only show a public, unfiltered preview on cold start. Refresh below.
    var displayed = false;
    if (persist && additionalSources && _hydrateFeed == null && page == 1 &&
        kind == MayaCatalogKind.all && query.isEmpty && language.isEmpty && !force) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('maya_home_preview_v1');
        if (raw != null && raw.length < 512 * 1024) {
          final rows = jsonDecode(raw) as List;
          final hosts = discoveryHosts;
          final items = rows.whereType<Map>().take(60)
              .map((m) => MayaCatalogTitle.fromJson(m, origin))
              .whereType<MayaCatalogTitle>()
              .where((t) => !requirePlaybackEvidence || hosts.contains(MayaCatalogSource.siteHost(t.uri.host)))
              .toList();
          if (items.isNotEmpty) {
            displayed = true;
            yield MayaCatalogPage(items: items, page: 1, stale: true);
            await Future<void>.delayed(const Duration(milliseconds: 16));
          }
        }
      } catch (_) {}
    }
    await _hydrateLocalFeed();
    final uri=MayaCatalogSource.catalogUri(kind:kind,query:query,page:page,origin:origin);
    final key='${uri.toString()}|$language${_discoveryCacheKey}';
    final cached=_pages[key];
    if(cached!=null) { displayed=true;yield cached.$2; }
    else if(page==1) {
      final local=_localSearch(kind,query,language);
      if(local.isNotEmpty) {displayed=true;yield MayaCatalogPage(items:local,page:1,stale:true);}
    }
    if(!force && cached!=null && now().difference(cached.$1)<const Duration(seconds:60))return;
    final stream=StreamController<MayaCatalogPage>();
    final subscription=_feedEvents.stream.where((e)=>e.key==key).listen((event){
      if(event.page!=null){displayed=true;stream.add(event.page!);}
      if(event.error!=null && !displayed)stream.addError(event.error!);
      if(event.done)unawaited(stream.close());
    });
    _liveFeeds.putIfAbsent(key,()=>_runFeed(key,uri,kind,query,page,language).whenComplete((){_liveFeeds.remove(key);}));
    try {yield* stream.stream;} finally {await subscription.cancel();if(!stream.isClosed)unawaited(stream.close());}
  }
  Future<void> _runFeed(String key,Uri uri,MayaCatalogKind kind,String query,int page,String language) async {
    final received=<int,MayaCatalogPage>{};
    final sources=<Future<MayaCatalogPage> Function()>[
      ()=>_readPrimaryPage(uri),
      if(twoSiteFeed&&additionalSources&&persist)()=>_sevenArchive(kind,query,page),
      if(twoSiteFeed&&additionalSources&&kind==MayaCatalogKind.anime&&MayaCatalogRepository.renderDocument!=null)
        for(final p in discoveryProviders.where((p)=>p.host=='7reels.cc'))
          ()=>_providerPage(p,kind,query.isEmpty?'anime':query,page),
      if (kind != MayaCatalogKind.anime) ...discoveryProviders.where((p)=>page==1 || !p.rendered)
        .map((provider)=>()=>_providerPage(provider,kind,query,page)),
      if (twoSiteFeed && additionalSources && page==1 && kind==MayaCatalogKind.all &&
          query.isEmpty && MayaCatalogRepository.renderDocument!=null)
        for (final section in [MayaCatalogKind.movies,MayaCatalogKind.series])
          for (final provider in discoveryProviders.where((p)=>p.host=='7reels.cc'))
            ()=>_providerPage(provider,section,'',1),
    ];
    List<MayaCatalogTitle> merge() {
      final result=<MayaCatalogTitle>[];final seen=<String>{};
      final pages=received.keys.toList()..sort();
      for(var i=0;pages.any((p)=>i<received[p]!.items.length);i++) {
        for(final p in pages) {
          final rows=received[p]!.items;
          if(i<rows.length && seen.add(rows[i].uri.toString()))result.add(rows[i]);
        }
      }
      if (page == 1 && (query.isNotEmpty || language.isNotEmpty || !received.containsKey(0))) {
        for (final cached in _localSearch(kind, query, language)) {
          if (seen.add(cached.uri.toString())) result.add(cached);
        }
      }
      for(final title in result)_firstSeen.putIfAbsent(title.uri.toString(),()=>now().millisecondsSinceEpoch);
      final positions={for(var i=0;i<result.length;i++)result[i].uri.toString():i};
      result.sort((a,b){final newer=(_firstSeen[b.uri.toString()]??0).compareTo(_firstSeen[a.uri.toString()]??0);return newer==0?positions[a.uri.toString()]!.compareTo(positions[b.uri.toString()]!):newer;});
      return result;
    }
    int? nextPage() => received[0]?.nextPage ??
        (received.values.any((result) => result.nextPage != null) ? page + 1 : null);
    MayaCatalogPage current(List<MayaCatalogTitle> all) {
      final hosts = discoveryHosts;
      final matches=all.where((t)=>
          (!requirePlaybackEvidence || hosts.contains(MayaCatalogSource.siteHost(t.uri.host))) &&
          _matches(t,kind,query,language)).toList();
      final remote = received.values.expand((p) => p.items);
      final remoteIds = remote.map((t) => t.uri.toString()).toSet();
      final stale=page==1 && query.isNotEmpty &&
        matches.any((t)=>!remoteIds.contains(t.uri.toString()));
      return MayaCatalogPage(items:matches,page:page,
        nextPage:nextPage(),total: discoveryProviders.isEmpty ? received[0]?.total : null,stale:stale,
        refreshedHosts: {for (final title in remote) MayaCatalogSource.siteHost(title.uri.host)});
    }
    await Future.wait(List.generate(sources.length,(i) async {
      try {
        received[i]=await sources[i]().timeout(Duration(seconds:twoSiteFeed && i>0 ? 23 : 11));
        final rows=merge();_rememberFeed(rows,latest:query.isEmpty && page==1);
        final snapshot=current(rows);
        if(snapshot.items.isNotEmpty){
          _pages[key]=(now(),snapshot);
          _feedEvents.add(_MayaFeedEvent(key,page:snapshot));
          if(page==1 && query.isEmpty && kind==MayaCatalogKind.all && language.isEmpty) updates.add(snapshot);
        }
      }catch(_){}
    }));
    if(received.isEmpty) {
      _feedEvents.add(_MayaFeedEvent(key,error:const MayaCatalogException('The library could not connect. Saved results are still available.')));
    }else {
      final finalPage=current(merge());
      if(finalPage.items.isNotEmpty || finalPage.nextPage!=null || _localSearch(kind,query,language).isEmpty) {
        _pages[key]=(now(),finalPage);_feedEvents.add(_MayaFeedEvent(key,page:finalPage));
      }
    }
    if(received.isNotEmpty && language.isNotEmpty) {
      final all=MayaCatalogPage(items:merge(),page:page,nextPage:nextPage());
      try {
        final enriched=await _languagePage(all,language).timeout(const Duration(seconds:10));
        _rememberFeed(enriched.items);
        final filtered=current(enriched.items);
        _pages[key]=(now(),filtered);_feedEvents.add(_MayaFeedEvent(key,page:filtered));
      }catch(_){}
    }
    _feedEvents.add(_MayaFeedEvent(key,done:true));
  }
}
