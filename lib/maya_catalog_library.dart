part of 'maya_catalog_data.dart';

extension MayaCatalogLibrary on MayaCatalogRepository {
  static String name(String text)=>text.toLowerCase().replaceAll(RegExp(r'\b(?:19|20)\d{2}(?:\s*[–-]\s*)?\b'),'')
    .replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'),' ').trim();
  /// Resolve the same published title to a player catalog when an imported
  /// series only links season archives, or a source's embed is unavailable.
  Future<MayaCatalogDetail> libraryDetail(Uri source,{bool force=false}) async {
    final original=await detail(source,force:force);
    final primary=MayaCatalogSource.sameOrigin(source,origin);
    final needsEpisodes=original.title.kind==MayaCatalogKind.series && original.episodes.isEmpty;
    if(primary || (!needsEpisodes && !const {'cinegram.tv','7reels.cc'}.contains(source.host)))return original;
    try{
      final query=original.title.title.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'),'').trim();
      final address=MayaCatalogSource.catalogUri(kind:original.title.kind,query:query,origin:origin);
      final page=MayaCatalogParser.page(await _get(address),address);
      for(final candidate in page.items.where((t)=>name(t.title)==name(original.title.title)).take(3)){
        var alternative=await detail(candidate.uri);
        if(original.title.year.isNotEmpty && alternative.title.year.isNotEmpty && original.title.year!=alternative.title.year)continue;
        if(original.externalId.isNotEmpty && original.externalId!=alternative.externalId)continue;
        final season=int.tryParse(source.queryParameters['season']??source.queryParameters['s']??'');
        final episode=int.tryParse(source.queryParameters['episode']??source.queryParameters['e']??'');
        if(season!=null)alternative=await detail(MayaCatalogSource.seasonUri(candidate.uri,season));
        if(episode!=null){
          final row=_first(alternative.episodes.where((e)=>e.number==episode && (season==null||e.season==season)));
          if(row==null)continue;
          alternative=await detail(row.uri);
        }
        if(needsEpisodes && alternative.episodes.isEmpty)continue;
        if(alternative.servers.isNotEmpty || alternative.downloads.isNotEmpty)return alternative;
      }
    }catch(_){}
    return original;
  }
}
