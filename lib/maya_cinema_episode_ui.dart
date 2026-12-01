part of 'main.dart';

class _MayaEpisodeSheet extends StatefulWidget {
  final Uri source;
  final MayaCatalogDetail detail;
  final ValueChanged<MayaCatalogEpisode> onSelected;
  const _MayaEpisodeSheet({required this.source,required this.detail,required this.onSelected});
  @override State<_MayaEpisodeSheet> createState()=>_MayaEpisodeSheetState();
}
class _MayaEpisodeSheetState extends State<_MayaEpisodeSheet> {
  late MayaCatalogDetail _detail=widget.detail;
  bool _loading=false;
  String _error='';
  int _generation=0;
  Future<void> _season(int season) async {
    final generation=++_generation;
    setState(() {_loading=true;_error='';});
    try {
      final page=await MayaCatalogRepository.shared.detail(MayaCatalogSource.seasonUri(widget.source,season));
      if(mounted && generation==_generation)setState(()=>_detail=page);
    }catch(_) {if(mounted && generation==_generation)setState(()=>_error='This season could not load. Please retry.');}
    finally {if(mounted && generation==_generation)setState(()=>_loading=false);}
  }
  List<int> get _availableSeasons => <int>{
    ..._detail.seasons.where((s)=>s>0),
    ..._detail.episodes.map((e)=>e.season).where((s)=>s>0),
  }.toList()..sort();
  int? get _visibleSeason {
    final seasons=_availableSeasons;
    if(seasons.contains(_detail.selectedSeason))return _detail.selectedSeason;
    return seasons.isEmpty?null:seasons.first;
  }
  @override Widget build(BuildContext context) => SafeArea(child:SizedBox(
    height:MediaQuery.of(context).size.height*.75,
    child:Column(children:[
      ListTile(leading:const Icon(Icons.playlist_play_rounded),title:const Text('Episodes'),
        trailing:_availableSeasons.isEmpty?null:DropdownButton<int>(
          value:_visibleSeason,dropdownColor:AppThemes.kCardBg,
          items:_availableSeasons.map((s)=>DropdownMenuItem(value:s,child:Text('Season $s'))).toList(),
          onChanged:_loading?null:(s){if(s!=null)_season(s);},
        )),
      if(_loading)const LinearProgressIndicator(),
      if(_error.isNotEmpty)ListTile(title:Text(_error),trailing:IconButton(icon:const Icon(Icons.refresh),onPressed:()=>_season(_detail.selectedSeason))),
      Expanded(child:ListView(children:[
        for(final episode in MayaCinemaEpisodes.ordered(_detail.episodes)) ListTile(
          selected:episode.uri==widget.source,
          leading:SizedBox(width:72,height:44,child:_CinemaImage(url:episode.poster)),
          title:Text('S${episode.season} · E${episode.number}  ${episode.title}',maxLines:2,overflow:TextOverflow.ellipsis),
          trailing:const Icon(Icons.play_circle_outline_rounded),
          onTap:_loading?null:()=>widget.onSelected(episode),
        ),
        if(!_loading && _detail.episodes.isEmpty)const ListTile(title:Text('No episode list is available for this title.')),
      ])),
    ]),
  ));
}
