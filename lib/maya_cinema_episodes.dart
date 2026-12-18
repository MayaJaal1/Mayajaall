import 'maya_catalog_data.dart';

/// Episode order comes from published episode records, including the next
/// season. Never manufacture missing episode numbers or media addresses.
class MayaCinemaEpisodes {
  final MayaCatalogRepository repository;
  MayaCinemaEpisodes({MayaCatalogRepository? repository}) : repository=repository??MayaCatalogRepository.shared;
  static List<MayaCatalogEpisode> ordered(Iterable<MayaCatalogEpisode> rows) {
    final unique=<String,MayaCatalogEpisode>{};
    for(final row in rows)unique.putIfAbsent(row.uri.toString(),()=>row);
    return unique.values.toList()..sort((a,b) {
      final season=a.season.compareTo(b.season);
      return season==0?a.number.compareTo(b.number):season;
    });
  }
  /// Completed or invalid positions restart from the beginning.
  static Duration resumePosition(Duration position, Duration duration) {
    if (position < const Duration(seconds: 3) || duration <= Duration.zero ||
        position >= duration - const Duration(seconds: 3)) return Duration.zero;
    return position;
  }
  static bool isEpisode(Uri source) => source.queryParameters.containsKey('episode') || source.host=='7reels.cc'&&source.queryParameters.containsKey('e') ||
      source.pathSegments.length==6 && source.pathSegments[4]=='episode' || source.path.startsWith('/episodes/');
  static String identity(Uri source) {
    source = MayaCatalogSource.canonicalUri(source);
    final query={for(final name in source.host=='7reels.cc'?['s','e']:['season','episode'])if(source.queryParameters.containsKey(name))name:source.queryParameters[name]!};
    if(source.pathSegments.length==6)query.clear();
    return '${source.origin}${source.path}?${query.entries.map((e)=>'${e.key}=${e.value}').join('&')}';
  }
  static Uri start(Uri source,MayaCatalogDetail? detail) => isEpisode(source) || detail==null || detail.episodes.isEmpty
      ?source:ordered(detail.episodes).first.uri;
  Future<MayaCatalogEpisode?> next(Uri source) async {
    final detail=await repository.completeSeason(await repository.detail(source));
    final rows=ordered(detail.episodes);
    var index=rows.indexWhere((e)=>identity(e.uri)==identity(source));
    if(index<0 && source.queryParameters.containsKey('episode') && !source.queryParameters.containsKey('season')) {
      final number=int.tryParse(source.queryParameters['episode']!);
      index=rows.indexWhere((e)=>e.number==number && e.season==detail.selectedSeason);
    }
    if(index>=0 && index+1<rows.length) {
      if (detail.incompleteRanges && rows[index+1].number != rows[index].number+1) return null;
      return rows[index+1];
    }
    if(index<0 && !isEpisode(source) && rows.isNotEmpty)return rows.first;
    if (detail.incompleteRanges) return null;
    final current=index>=0?rows[index].season:detail.selectedSeason;
    final later=detail.seasons.where((s)=>s>current).toList()..sort();
    for(final season in later) {
      final page=await repository.completeSeason(
          await repository.detail(MayaCatalogSource.seasonUri(source,season)));
      if (page.incompleteRanges && (page.episodes.isEmpty || page.episodes.first.number != 1)) return null;
      final episodes=ordered(page.episodes.where((e)=>e.season==season));
      if(episodes.isNotEmpty)return episodes.first;
    }
    return null;
  }
}
