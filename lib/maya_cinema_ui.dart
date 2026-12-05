part of 'main.dart';

class _MayaFileFactsLabel extends StatelessWidget {
  final Uri url;
  const _MayaFileFactsLabel({required this.url});
  @override Widget build(BuildContext context)=>FutureBuilder<MayaMediaFileFacts>(
    future:MayaMediaFileFacts.load(url),builder:(context,snapshot) {
      final info=snapshot.data;
      if(info==null || info.bytes<=0)return const SizedBox.shrink();
      return Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(children:[
        const Icon(Icons.description_outlined,size:16,color:Colors.white60),const SizedBox(width:7),
        Text(info.label,style:const TextStyle(fontSize:13,color:Colors.white70)),
      ]));
    });
}

final ValueNotifier<String> mayaCinemaContentLanguage = ValueNotifier('');
mixin MayaCinemaLocaleState<T extends StatefulWidget> on State<T> {
  void _localeChanged() { if (mounted) setState(() {}); }
  @override void initState() { super.initState(); languageNotifier.addListener(_localeChanged); }
  @override void dispose() { languageNotifier.removeListener(_localeChanged); super.dispose(); }
}
String cinemaText(String key) {
  const english = <String,String>{'all':'All languages','content':'Content language','audio':'Audio language','subtitles':'Subtitles','app':'App language','original':'Original audio','no_audio':'This video has no additional audio tracks.','no_subtitles':'No subtitles are available for this video.','off':'Off','download':'Download','checking':'Checking file availability…','none':'No downloadable file is available right now.','retry':'Retry','latest':'New arrivals','search':'Search movies and web series','movies':'Movies','series':'Web Series','play':'Play'};
  const hindi = <String,String>{'all':'सभी भाषाएँ','content':'वीडियो की भाषा','audio':'आवाज़ की भाषा','subtitles':'सबटाइटल','app':'ऐप की भाषा','original':'मूल आवाज़','no_audio':'इस वीडियो में दूसरी भाषा की आवाज़ उपलब्ध नहीं है।','no_subtitles':'इस वीडियो के सबटाइटल उपलब्ध नहीं हैं।','off':'बंद','download':'डाउनलोड','checking':'फ़ाइल की उपलब्धता जाँची जा रही है…','none':'अभी डाउनलोड करने योग्य फ़ाइल उपलब्ध नहीं है।','retry':'फिर कोशिश करें','latest':'नए जोड़े गए','search':'फ़िल्में और वेब सीरीज़ खोजें','movies':'फ़िल्में','series':'वेब सीरीज़','play':'चलाएँ'};
  if (const {'download', 'play'}.contains(key)) return tr(key);
  return (languageNotifier.value == 'Hindi' ? hindi[key] : null) ?? english[key] ?? key;
}

Future<void> mayaShowAppLanguage(BuildContext context) => showModalBottomSheet<void>(
  context: context, isScrollControlled: true, backgroundColor: AppThemes.kCardBg,
  builder: (sheet) => SafeArea(child: SizedBox(height: MediaQuery.of(sheet).size.height * .72,
    child: ValueListenableBuilder<String>(valueListenable: languageNotifier, builder: (_, current, __) => ListView(children: [
      ListTile(title: Text(cinemaText('app'), style: const TextStyle(fontWeight: FontWeight.w700))),
      for (final name in mayaLanguageNames.keys) RadioListTile<String>(value: name, groupValue: current,
        title: Text(mayaLanguageNames[name] ?? name), subtitle: Text(name),
        onChanged: (value) async {
          if (value == null) return;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('language', value);
          languageNotifier.value = value;
          if (sheet.mounted) Navigator.pop(sheet);
        }),
    ])),
  )),
);

class MayaCinemaLanguageFilter extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const MayaCinemaLanguageFilter({super.key, required this.value, required this.onChanged});
  @override Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
    child: Row(children: [
      const Icon(Icons.language_rounded, size: 19), const SizedBox(width: 10),
      Expanded(child: DropdownButtonHideUnderline(child: DropdownButton<String>(
        value: MayaContentLanguage.names.containsKey(value) ? value : '', isExpanded: true,
        dropdownColor: AppThemes.kCardBg,
        items: [DropdownMenuItem(value: '', child: Text(cinemaText('all'))),
          ...MayaContentLanguage.names.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))],
        onChanged: (code) {
          if (code == null) return;
          mayaCinemaContentLanguage.value = code;
          unawaited(SharedPreferences.getInstance().then((p) => p.setString('maya_content_lang', code)));
          onChanged(code);
        },
      ))),
    ]),
  );
}

String _mayaAudioCode(String language,String label){
  final code=MayaContentLanguage.code(language);
  if(code.isNotEmpty)return code;
  final labelCode=MayaContentLanguage.code(label);
  if(labelCode.isNotEmpty)return labelCode;
  // Some containers omit the language tag and put the full language in the label.
  final longAliases=MayaContentLanguage.aliases.entries.where((entry)=>entry.value.any((name)=>
    name.length>=3&&RegExp('(^|[^a-z])'+RegExp.escape(name)+'([^a-z]|\\$)',caseSensitive:false).hasMatch(label))).map((e)=>e.key).toList();
  return longAliases.length==1?longAliases.first:'';
}
Future<void> mayaRestorePlaybackLanguages(BetterPlayerController controller,{String? preferred}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final selected = MayaContentLanguage.code((preferred?.trim().isNotEmpty==true?preferred:prefs.getString('maya_preferred_audio'))??'');
    var nativeSelected = false;
    if (selected.isNotEmpty) {
      for(var attempt=0;attempt<3&&!nativeSelected;attempt++){
        final tracks=await MayaNativeMediaTracks.audio(controller.videoPlayerController?.textureId);
        for(final track in tracks){
          if(_mayaAudioCode(track.language,track.label)==selected){
            try{nativeSelected=await MayaNativeMediaTracks.select(controller.videoPlayerController?.textureId,track);}catch(_){}
            if(nativeSelected)break;
          }
        }
        if(!nativeSelected&&attempt<2)await Future<void>.delayed(const Duration(milliseconds:180));
      }
    }
    if (selected.isNotEmpty && !nativeSelected) {
      for (final track in controller.betterPlayerAsmsAudioTracks ?? <BetterPlayerAsmsAudioTrack>[]) {
        if (_mayaAudioCode(track.language??'',track.label??'') == selected) { controller.setAudioTrack(track); break; }
      }
    }
    final subtitles = prefs.getString('maya_preferred_subtitles');
    if (subtitles != null) {
      for (final source in controller.betterPlayerSubtitlesSourceList) {
        if (source.name == subtitles) { await controller.setupSubtitleSource(source); break; }
      }
    }
  } catch (_) {}
}

bool _mayaLanguageSheetOpen = false;
void _mayaTrackFailure(BuildContext context) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(languageNotifier.value == 'Hindi'
    ? 'यह ट्रैक नहीं बदल पाया। फिर कोशिश करें।' : 'This track could not be selected. Please retry.')));
}
Future<void> mayaShowPlaybackLanguages(BuildContext context, BetterPlayerController? controller,{ValueChanged<String>? onAudioChanged}) async {
  if (_mayaLanguageSheetOpen) return;
  _mayaLanguageSheetOpen = true;
  try {
  final texture = controller?.videoPlayerController?.textureId;
  final nativeAudio = await MayaNativeMediaTracks.audio(texture);
  if (!context.mounted) return;
  String? nativeSelected;
  for (final track in nativeAudio) { if (track.selected) { nativeSelected = track.key; break; } }
  await showModalBottomSheet<void>(
  context: context, isScrollControlled: true, backgroundColor: AppThemes.kCardBg,
  builder: (sheet) => StatefulBuilder(builder: (sheet, update) {
    final audio = controller?.betterPlayerAsmsAudioTracks ?? <BetterPlayerAsmsAudioTrack>[];
    final subtitles = [...?controller?.betterPlayerSubtitlesSourceList];
    if (!subtitles.any((s) => s.type == BetterPlayerSubtitlesSourceType.none)) {
      subtitles.add(BetterPlayerSubtitlesSource(type: BetterPlayerSubtitlesSourceType.none, name: 'Off'));
    }
    return SafeArea(child: SizedBox(height: MediaQuery.of(sheet).size.height * .76,
      child: ListView(padding: const EdgeInsets.only(bottom: 20), children: [
        ListTile(leading: const Icon(Icons.language), title: Text(cinemaText('app')),
          subtitle: Text(mayaLanguageNames[languageNotifier.value] ?? languageNotifier.value),
          trailing: const Icon(Icons.chevron_right), onTap: () async {
            await mayaShowAppLanguage(sheet); if (sheet.mounted) update(() {});
          }),
        const Divider(), ListTile(title: Text(cinemaText('audio'), style: const TextStyle(fontWeight: FontWeight.w700))),
        if (audio.isEmpty && nativeAudio.isEmpty) ListTile(title: Text(cinemaText('original')), subtitle: Text(cinemaText('no_audio'))),
        for (final track in nativeAudio) RadioListTile<String>(value: track.key, groupValue: nativeSelected,
          title: Text(MayaContentLanguage.names[_mayaAudioCode(track.language,track.label)] ?? track.label),
          subtitle: Text(track.label), onChanged: (value) async {
            if (value == null) return;
            try {
              final changed = await MayaNativeMediaTracks.select(texture, track);
              if (!changed) { _mayaTrackFailure(sheet); return; }
              if (!sheet.mounted) return;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('maya_preferred_audio', _mayaAudioCode(track.language,track.label));
              onAudioChanged?.call(_mayaAudioCode(track.language,track.label));
              if (sheet.mounted) update(() => nativeSelected = track.key);
            } catch (_) { _mayaTrackFailure(sheet); }
          }),
        for (final track in nativeAudio.isEmpty ? audio : <BetterPlayerAsmsAudioTrack>[]) RadioListTile<BetterPlayerAsmsAudioTrack>(value: track,
          groupValue: controller?.betterPlayerAsmsAudioTrack,
          title: Text(track.label?.isNotEmpty == true ? track.label! : MayaContentLanguage.names[MayaContentLanguage.code(track.language ?? '')] ?? cinemaText('original')),
          subtitle: track.language == null ? null : Text(track.language!), onChanged: (value) async {
            if (value == null || controller == null) return;
            try {
              controller.setAudioTrack(value);
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('maya_preferred_audio', _mayaAudioCode(value.language??'',value.label??''));
              onAudioChanged?.call(_mayaAudioCode(value.language??'',value.label??''));
              if (sheet.mounted) update(() {});
            } catch (_) { _mayaTrackFailure(sheet); }
          }),
        const Divider(), ListTile(title: Text(cinemaText('subtitles'), style: const TextStyle(fontWeight: FontWeight.w700))),
        if (subtitles.every((s) => s.type == BetterPlayerSubtitlesSourceType.none)) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4), child: Text(cinemaText('no_subtitles'), style: const TextStyle(color: Colors.white54))),
        for (final source in subtitles) RadioListTile<BetterPlayerSubtitlesSource>(value: source,
          groupValue: controller?.betterPlayerSubtitlesSource,
          title: Text(source.type == BetterPlayerSubtitlesSourceType.none ? cinemaText('off') : source.name ?? cinemaText('subtitles')),
          onChanged: controller == null ? null : (value) async {
            if (value == null) return;
            try {
              await controller.setupSubtitleSource(value);
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('maya_preferred_subtitles', value.name ?? 'Off');
              if (sheet.mounted) update(() {});
            } catch (_) { _mayaTrackFailure(sheet); }
          }),
      ]),
    ));
  }),
);
  } finally { _mayaLanguageSheetOpen = false; }
}

Future<void> mayaDownloadCinema(BuildContext context, Uri source, String title, String thumbnail, {
  MayaCinemaMedia? current, Future<void> Function()? beforeAd,
}) async {
  final media = await showModalBottomSheet<MayaCinemaMedia>(context: context, isScrollControlled: true,
    backgroundColor: AppThemes.kCardBg, builder: (_) => _MayaCinemaDownloadSheet(source: source, current: current));
  if (media == null || !context.mounted) return;
  await MayaAds.videoTransition(context, placement: 'cinema download', beforeDisplay: beforeAd);
  if (!context.mounted) return;
  unawaited(MayaDownloads.start(FirebaseAuth.instance.currentUser?.uid ?? 'guest', media.url, title,
    thumbnail: thumbnail, headers: media.headers, verifiedFormat: media.format));
  await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const MayaDownloadsScreen()));
}

class _MayaCinemaDownloadSheet extends StatefulWidget {
  final Uri source;
  final MayaCinemaMedia? current;
  const _MayaCinemaDownloadSheet({required this.source, this.current});
  @override State<_MayaCinemaDownloadSheet> createState() => _MayaCinemaDownloadSheetState();
}
class _MayaCinemaDownloadSheetState extends State<_MayaCinemaDownloadSheet> {
  List<MayaCatalogDownload> _choices = [];
  bool _loading = true, _busy = false;
  String _message = '';
  @override void initState() {
    super.initState();
    if (widget.current?.downloadable == true) {
      _choices = [MayaCatalogDownload('Original video', widget.current!.url)];
    }
    unawaited(_load());
  }
  Future<void> _load({bool force = false}) async {
    if (force && (_loading || _busy)) return;
    if (force) setState(() { _loading = true; _message = ''; });
    try {
      final details = await MayaCatalogRepository.shared.detail(widget.source, force: force)
          .timeout(const Duration(seconds: 20));
      final choices = <MayaCatalogDownload>[
        if (widget.current?.downloadable == true) MayaCatalogDownload('Original video', widget.current!.url),
        ...details.downloads,
      ];
      final seen = <String>{};
      if (mounted) setState(() => _choices = choices.where((c) => seen.add(c.uri.toString())).toList());
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not refresh available download options. Please retry.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
  Future<void> _choose(MayaCatalogDownload choice) async {
    if (_busy) return;
    setState(() { _busy = true; _message = cinemaText('checking'); });
    try {
      final candidate = choice.uri == widget.current?.url && widget.current?.downloadable == true
        ? widget.current : await MayaCinemaLinkResolver.resolve([choice.uri], source: widget.source, downloadOnly: true);
      if (candidate == null || !candidate.downloadable) {
        if (mounted) setState(() => _message = 'This download is unavailable. Try another available quality or refresh.');
        return;
      }
      final media = await MayaCinemaProbe.verify(candidate);
      if (!mounted) return;
      if (!media.downloadable) {
        setState(() => _message = 'This source is streaming-only; no downloadable file is available.');
        return;
      }
      Navigator.pop(context, media);
    } catch (_) {
      if (mounted) setState(() => _message = 'Could not verify this video file. Try again or choose another available quality.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  @override Widget build(BuildContext context) => SafeArea(child: SizedBox(
    height: MediaQuery.of(context).size.height * .65,
    child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 20), children: [
      ListTile(leading: const Icon(Icons.download_rounded), title: Text(cinemaText('download')),
        trailing: IconButton(tooltip: 'Refresh download options', icon: const Icon(Icons.refresh_rounded),
          onPressed: _loading || _busy ? null : () => unawaited(_load(force: true)))),
      if (_loading || _busy) const LinearProgressIndicator(),
      if (!_loading && _choices.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(cinemaText('none'))),
      if (_message.isNotEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(_message)),
      for (var i = 0; i < _choices.length; i++) ListTile(enabled: !_busy,
        leading: const Icon(Icons.video_file_outlined), title: Text(_choices[i].label),
        trailing: const Icon(Icons.download_outlined), onTap: () => _choose(_choices[i])),
      const MayaAdSlot(key: ValueKey('cinema_download_banner')),
    ]),
  ));
}
