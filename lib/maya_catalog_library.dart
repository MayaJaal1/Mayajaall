part of 'maya_catalog_data.dart';

extension MayaCatalogLibrary on MayaCatalogRepository {
  static String name(String text)=>text.toLowerCase().replaceAll(RegExp(r'\b(?:19|20)\d{2}(?:\s*[–-]\s*)?\b'),'')
    .replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'),' ').trim();
  /// Resolve the same published title to a player catalog when an imported
  /// series only links season archives, or a source's embed is unavailable.
  Future<MayaCatalogDetail> libraryDetail(Uri source,{bool force=false,MayaCatalogTitle? knownTitle,String audioLanguage=''}) async {
    late final MayaCatalogDetail original;
    try {original=await detail(source,force:force);}
    catch(_) {
      // A real clicked catalog record can still identify the title when its
      // detail page fails. Reuse strict matching, never invent a media URL.
      if(knownTitle!=null && knownTitle.uri==source && knownTitle.title.trim().isNotEmpty &&
          MayaCatalogSource.isWatchUri(source) && !MayaCatalogReferral.isLink(source)) {
        final hint=MayaCatalogDetail(title:knownTitle,
          externalId:source.host=='7reels.cc'?source.pathSegments[1]:'',
          selectedSeason:int.tryParse(source.queryParameters['season']??source.queryParameters['s']??'')??1);
        final alternate=await matchingDetail(hint,source:source,
          requireEpisodes:knownTitle.kind==MayaCatalogKind.series&&!source.queryParameters.containsKey('episode')&&!source.queryParameters.containsKey('e'),
          audioLanguage:audioLanguage);
        if(alternate!=null)return alternate;
      }
      rethrow;
    }
    final primary=MayaCatalogSource.sameOrigin(source,origin);
    final needsEpisodes=original.title.kind==MayaCatalogKind.series && original.episodes.isEmpty;
    // This supplied CinemaLux title is the Hindi S20 season folder. Its
    // supplied 9xflix counterpart publishes individual episode records.
    if(source.host=='cinemalux.motorcycles' && needsEpisodes &&
        RegExp(r'^Bigg Boss\s*\[\s*Season\s+20\b',caseSensitive:false).hasMatch(original.title.title) &&
        (source.queryParameters['season']==null||source.queryParameters['season']=='20')){
      try{
        final published=Uri.parse('https://9xflix.review/m/bigg-boss-2026-s20/').replace(queryParameters:{
          'season':'20',if(source.queryParameters['episode']!=null)'episode':source.queryParameters['episode']!});
        final episodes=await detail(published,force:force);
        if(RegExp(r'^Bigg Boss\s+2026\s+S20\s+Hindi\b',caseSensitive:false).hasMatch(episodes.title.title) &&
            episodes.episodes.isNotEmpty && episodes.episodes.every((e)=>e.season==20))return episodes;
      }catch(_){}
    }
    if(primary || (!needsEpisodes && source.host!='cinegram.tv'))return original;
    return await matchingDetail(original,source:source,requireEpisodes:needsEpisodes)??original;
  }

  /// A failed provider can use another published record only when the title,
  /// content type and year/identifier establish the same movie or episode.
  Future<MayaCatalogDetail?> matchingDetail(MayaCatalogDetail original,{
    required Uri source,bool requireEpisodes=false,String audioLanguage='',
  }) async {
    if(MayaCatalogSource.sameOrigin(original.title.uri,origin))return null;
    final episode=int.tryParse(source.queryParameters['episode']??source.queryParameters['e']??'');
    final season=int.tryParse(source.queryParameters['season']??source.queryParameters['s']??'')??(episode!=null?original.selectedSeason:null);
    // An episode-only slug is not sufficient to identify its exact season/part.
    if(source.path.startsWith('/episodes/') && (season==null||episode==null))return null;
    try{
      final query=original.title.title.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'),'').trim();
      final address=MayaCatalogSource.catalogUri(kind:original.title.kind,query:query,origin:origin);
      final page=MayaCatalogParser.page(await _get(address),address);
      for(final candidate in page.items.where((t)=>name(t.title)==name(original.title.title)).take(3)){
        try{
        var alternative=await detail(candidate.uri);
        if(alternative.title.kind!=original.title.kind)continue;
        if(original.title.year.isNotEmpty && alternative.title.year.isNotEmpty && original.title.year!=alternative.title.year)continue;
        if(original.externalId.isNotEmpty && original.externalId!=alternative.externalId)continue;
        final sameYear=original.title.year.isNotEmpty && original.title.year==alternative.title.year;
        final sameId=original.externalId.isNotEmpty && original.externalId==alternative.externalId;
        if(!sameYear && !sameId)continue;
        final verifiedId=alternative.externalId;
        if(season!=null)alternative=await detail(MayaCatalogSource.seasonUri(candidate.uri,season));
        if(episode!=null){
          final row=_first(alternative.episodes.where((e)=>e.number==episode && (season==null||e.season==season) &&
            e.uri.origin==candidate.uri.origin && e.uri.pathSegments.take(2).join('/')==candidate.uri.pathSegments.take(2).join('/')));
          if(row==null)continue;
          alternative=await detail(row.uri);
          if(alternative.title.kind!=original.title.kind)continue;
        }
        if(verifiedId.isNotEmpty && alternative.externalId.isNotEmpty && verifiedId!=alternative.externalId)continue;
        final languages={...alternative.title.languages,...MayaContentLanguage.detect(alternative.language)};
        if(audioLanguage.isNotEmpty && languages.isNotEmpty && !languages.contains(audioLanguage))continue;
        if(requireEpisodes && alternative.episodes.isEmpty)continue;
        if(alternative.servers.isNotEmpty || alternative.downloads.isNotEmpty)return alternative;
        }catch(_){continue;}
      }
    }catch(_){}
    return null;
  }
}
