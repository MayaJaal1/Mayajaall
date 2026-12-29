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
    name.length>=3&&RegExp(r'(^|[^a-z])'+RegExp.escape(name)+r'([^a-z]|$)',caseSensitive:false).hasMatch(label))).map((e)=>e.key).toList();
  return longAliases.length==1?longAliases.first:'';
}
Future<void> mayaRestorePlaybackLanguages(BetterPlayerController controller,{String? preferred, bool fastStart = false}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final savedAudio = prefs.getString('maya_preferred_audio');
    final requestedAudio = preferred?.trim().isNotEmpty == true ? preferred! : savedAudio;
    // Use Hindi only as a fallback; never override a user's saved choice.
    final selected = MayaContentLanguage.code(requestedAudio ?? 'hi');
    var nativeSelected = false;
    if (selected.isNotEmpty) {
      var hasPlayableAudio = false;
      for(var attempt=0;attempt<2&&!nativeSelected;attempt++){
        final tracks=await MayaNativeMediaTracks.audio(controller.videoPlayerController?.textureId, quick: attempt == 0 || (fastStart && hasPlayableAudio));
        hasPlayableAudio = tracks.any((t) => t.selected);
        for(final track in tracks){
          if(_mayaAudioCode(track.language,track.label)==selected){
            try{nativeSelected=track.selected || await MayaNativeMediaTracks.selectVerified(controller.videoPlayerController?.textureId,track);}catch(_){}
            if(nativeSelected)break;
          }
        }
        if(!nativeSelected && (attempt == 0 || !fastStart))await Future<void>.delayed(const Duration(milliseconds:180));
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
// Prefer actual language metadata; never infer a language from a track number.
String _mayaPlaybackAudioTitle(String language, String label, int index, int count) {
  final name = MayaContentLanguage.names[_mayaAudioCode(language, label)];
  final clean = label.trim();
  if (name != null) {
    final alias = MayaContentLanguage.code(clean);
    if (clean.isNotEmpty && alias.isEmpty &&
        !RegExp(r'^(?:audio|track|und|unknown|default|original)(?:\s*(?:track)?\s*\d+)?$', caseSensitive:false).hasMatch(clean)) {
      return '$name · $clean';
    }
    return name;
  }
  final generic = clean.isEmpty || RegExp(r'^(?:audio|track|und|unknown|default|original)(?:\s*(?:track)?\s*\d+)?$', caseSensitive: false).hasMatch(clean);
  if (!generic) return clean;
  final tag = language.trim();
  if (RegExp(r'^[a-z]{2,3}([-_][a-z0-9]{2,8})*$', caseSensitive:false).hasMatch(tag) &&
      !const {'und','zxx','mul','mis'}.contains(tag.toLowerCase())) return tag;
  final hi = languageNotifier.value == 'Hindi';
  return count == 1 ? (hi ? 'मूल आवाज़' : 'Default audio') : (hi ? 'ऑडियो ' : 'Audio track ') + (index + 1).toString();
}

Widget _mayaPlaybackChoice({required String title, String? subtitle, required bool selected,
  required IconData icon, VoidCallback? onTap}) => Padding(
  padding: const EdgeInsets.only(bottom: 7),
  child: Material(
    color: selected ? const Color(0xFF142A20) : const Color(0xFF101813),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: selected ? AppThemes.kDimGreen.withOpacity(.65) : const Color(0xFF26352C))),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Icon(icon, size: 21, color: selected ? AppThemes.kDimGreen : const Color(0xFFA0B0A7)),
      title: Text(title, style: TextStyle(color: selected ? Colors.white : const Color(0xFFE1E9E4),
        fontSize: 15, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
      subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFFA0B0A7))),
      trailing: selected ? const Icon(Icons.check_circle_rounded, color: AppThemes.kDimGreen, size: 22)
        : onTap != null ? const Icon(Icons.radio_button_unchecked, color: Colors.white38, size: 21) : null,
      onTap: onTap,
    ),
  ),
);

typedef _SevenChoice = ({MayaCatalogServer server, String code, String label, MayaNativeAudioTrack? native});

Future<void> mayaShowPlaybackLanguages(BuildContext context, BetterPlayerController? controller,{ValueChanged<String>? onAudioChanged,
    MayaCinemaSession? sevenSession, ValueChanged<_SevenChoice>? onSevenChoice,
    List<String> siteLabels = const [], String activeSiteLabel = '',
    ValueChanged<String>? onBackupAudio, ValueChanged<String>? onSiteAudio, VoidCallback? onOriginalPlayer}) async {
  if (_mayaLanguageSheetOpen) return;
  _mayaLanguageSheetOpen = true;
  try {
    final texture = controller?.videoPlayerController?.textureId;
    final extra = <_SevenChoice>[];
    var scanning = sevenSession?.canScanSeven == true;
    var nativeAudio = await MayaNativeMediaTracks.audio(texture, quick: true);
    // Display the first snapshot immediately and keep listening for late renditions.
    bool discoveryStarted = false;
    int selectionRevision = 0;
    if (!context.mounted || controller?.videoPlayerController?.textureId != texture ||
        ModalRoute.of(context)?.isCurrent != true) return;
    String? nativeSelected;
    for (final track in nativeAudio) {
      if (track.selected) { nativeSelected = track.key; break; }
    }
    bool changing = false;
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: const Color(0xFF0B120E), showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (sheet) => StatefulBuilder(builder: (sheet, update) {
        if (!discoveryStarted && texture != null) {
          discoveryStarted = true;
          if (scanning && sevenSession != null) {
            bool alive() => sheet.mounted && !changing &&
                controller?.videoPlayerController?.textureId == texture &&
                ModalRoute.of(sheet)?.isCurrent == true;
            unawaited(() async {
              await Future<void>.delayed(Duration.zero);
              try {
                await sevenSession.scanSevenAudio(alive, (server, tracks, labels) {
                  if (!alive()) return;
                  update(() {
                    extra.removeWhere((item) => item.server == server);
                    for (final t in tracks) {
                      final code = _mayaAudioCode(t.language, t.label);
                      final name = t.label.trim().isNotEmpty ? t.label : t.language;
                      final display = name.trim().isEmpty || name == 'und' ? 'Audio ${t.group + 1}.${t.track + 1}' : name;
                      extra.add((server: server, code: code, label: display, native: t));
                    }
                    for (final label in labels) {
                      extra.add((server: server, code: _mayaAudioCode('', label), label: label, native: null));
                    }
                  });
                });
              } finally {
                if (sheet.mounted) update(() => scanning = false);
              }
            }());
          }
          unawaited(() async {
            for (var poll = 0; poll < 8; poll++) {
              await Future<void>.delayed(const Duration(milliseconds: 500));
              if (!sheet.mounted || controller?.videoPlayerController?.textureId != texture) return;
              if (changing) continue;
              final revision = selectionRevision;
              final latest = await MayaNativeMediaTracks.audio(texture, quick: true);
              if (!sheet.mounted || controller?.videoPlayerController?.textureId != texture) return;
              if (changing || selectionRevision != revision || latest.length < nativeAudio.length) continue;
              final selected = latest.where((t) => t.selected).firstOrNull?.key;
              update(() {
                nativeAudio = latest;
                nativeSelected = selected;
              });
            }
          }());
        }
        final hi = languageNotifier.value == 'Hindi';
        final audio = controller?.betterPlayerAsmsAudioTracks ?? <BetterPlayerAsmsAudioTrack>[];
        final subtitles = [...?controller?.betterPlayerSubtitlesSourceList];
        final availableSubs = subtitles.where((s) => s.type != BetterPlayerSubtitlesSourceType.none).toList();
        final off = subtitles.firstWhere((s) => s.type == BetterPlayerSubtitlesSourceType.none,
          orElse: () => BetterPlayerSubtitlesSource(type: BetterPlayerSubtitlesSourceType.none, name: 'Off'));
        final activeSub = controller?.betterPlayerSubtitlesSource;
        // Native tracks are authoritative; keep distinct manifest languages visible
        // even when the native engine has not exposed those tracks yet.
        // Match an identical native rendition by language AND label, not just
        // language. Different commentary/descriptive tracks may share a code.
        String renditionKey(String language, String label) =>
            '${_mayaAudioCode(language,label).isEmpty ? language.trim().toLowerCase() : _mayaAudioCode(language,label)}|${label.trim().toLowerCase()}';
        final nativeRenditions = nativeAudio.map((t) =>
            renditionKey(t.language, t.label)).toSet();
        final manifestAudio = nativeAudio.isEmpty ? audio : audio.where((t) {
          final language = t.language ?? '';
          final label = t.label ?? '';
          return (language.trim().isNotEmpty || label.trim().isNotEmpty) &&
              !nativeRenditions.contains(renditionKey(language, label));
        }).toList();
        final known = <String>{
          for (final t in nativeAudio) _mayaAudioCode(t.language, t.label),
          for (final t in manifestAudio) _mayaAudioCode(t.language ?? '', t.label ?? ''),
        }..remove('');
        final siteOnly = siteLabels.where((label) {
          if (sevenSession != null) return !nativeRenditions.contains(renditionKey('', label)) &&
              !manifestAudio.any((t) => t.label == label);
          final code = _mayaAudioCode('', label);
          if (siteLabels.where((l) => _mayaAudioCode('', l) == code).length > 1) {
            return !nativeAudio.any((t) => t.label == label) &&
                !manifestAudio.any((t) => t.label == label);
          }
          return !known.contains(code);
        }).toList();
        final hasNamedSelection = nativeAudio.any((t) => t.key == nativeSelected &&
            _mayaAudioCode(t.language, t.label).isNotEmpty);
        final unnamedSingle = nativeAudio.length == 1 && known.isEmpty &&
            manifestAudio.isEmpty && siteOnly.contains(activeSiteLabel);
        final keys = <String>{...nativeRenditions,
          for (final t in manifestAudio) renditionKey(t.language ?? '', t.label ?? ''),
          for (final label in siteLabels) renditionKey('', label),
        };
        final others = extra.where((t) => keys.add(renditionKey(t.code, t.label))).toList();
        final count = (unnamedSingle ? 0 : nativeAudio.length) + manifestAudio.length + siteOnly.length + others.length;
        Future<void> change(Future<void> Function() action) async {
          if (changing) return;
          selectionRevision++;
          update(() => changing = true);
          try { await action(); }
          catch (_) { _mayaTrackFailure(sheet); }
          finally { if (sheet.mounted) update(() => changing = false); }
        }
        Widget heading(IconData icon, String title) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 13, 2, 9),
          child: Row(children: [
            Icon(icon, color: AppThemes.kDimGreen, size: 19),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700))),
          ]),
        );
        return SafeArea(top: false, child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .78),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(hi ? 'ऑडियो और सबटाइटल' : 'Audio & subtitles',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                  const SizedBox(height: 4),
                  Text(hi ? 'वीडियो की उपलब्ध भाषा चुनें' : 'Choose from the languages in this video',
                    style: const TextStyle(fontSize: 13, color: Color(0xFFA0B0A7))),
                ])),
                IconButton(tooltip: hi ? 'बंद करें' : 'Close', onPressed: () => Navigator.pop(sheet),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70)),
              ]),
              if (changing) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 2)),
              Flexible(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: heading(Icons.headphones_rounded, cinemaText('audio'))),
                  IconButton(tooltip: hi ? 'ऑडियो ट्रैक फिर जाँचें' : 'Refresh audio tracks',
                    onPressed: changing || texture == null ? null : () => unawaited(change(() async {
                      if (controller?.videoPlayerController?.textureId != texture) throw StateError('Video changed');
                      final refreshed = await MayaNativeMediaTracks.audio(texture);
                      if (!sheet.mounted) return;
                      update(() {
                        nativeAudio = refreshed;
                        nativeSelected = null;
                        for (final track in nativeAudio) {
                          if (track.selected) { nativeSelected = track.key; break; }
                        }
                      });
                    })), icon: const Icon(Icons.refresh_rounded, color: Colors.white70)),
                ]),
                if (count == 0 && !scanning)
                  _mayaPlaybackChoice(title: cinemaText('original'), selected: false, icon: Icons.music_note_outlined,
                    subtitle: hi ? 'अभी कोई अलग ऑडियो ट्रैक नहीं मिला।' : 'No separate audio tracks detected.'),
                for (final label in siteOnly)
                  _mayaPlaybackChoice(
                    title: label, selected: !hasNamedSelection && label == activeSiteLabel,
                    subtitle: hi ? 'वेबसाइट का ऑडियो' : 'Website audio',
                    icon: Icons.music_note_outlined,
                    onTap: changing || onSiteAudio == null || (!hasNamedSelection && label == activeSiteLabel) ? null : () {
                      if (controller?.videoPlayerController?.textureId != texture) return;
                      Navigator.of(sheet).pop();
                      onSiteAudio(label);
                    }),
                if (!unnamedSingle)
                for (var i = 0; i < nativeAudio.length; i++)
                  _mayaPlaybackChoice(
                    title: _mayaPlaybackAudioTitle(nativeAudio[i].language, nativeAudio[i].label, i, count),
                    subtitle: count == 1 && !scanning ? (hi ? 'एक उपलब्ध ट्रैक' : 'Only available track') : null,
                    selected: nativeSelected == nativeAudio[i].key,
                    icon: Icons.music_note_outlined,
                    onTap: changing ? null : () {
                      final track = nativeAudio[i];
                      unawaited(change(() async {
                        if (controller?.videoPlayerController?.textureId != texture) throw StateError('Video changed');
                        if (!await MayaNativeMediaTracks.selectVerified(texture, track)) {
                          final requested = _mayaAudioCode(track.language,track.label);
                          final alternatives = siteLabels.where((l) =>
                              requested.isNotEmpty && _mayaAudioCode('',l)==requested).toList();
                          if (!sheet.mounted || controller?.videoPlayerController?.textureId != texture) return;
                          if (alternatives.length != 1 || onSiteAudio == null ||
                              alternatives.single == activeSiteLabel) {
                            if (requested.isEmpty || onBackupAudio == null) throw StateError('Selection failed');
                            Navigator.of(sheet).pop();
                            onBackupAudio(requested);
                            return;
                          }
                          Navigator.of(sheet).pop();
                          onSiteAudio(alternatives.single);
                          return;
                        }
                        if (controller?.videoPlayerController?.textureId != texture) return;
                        if (sheet.mounted) update(() => nativeSelected = track.key);
                        final code = _mayaAudioCode(track.language, track.label);
                        if (code.isNotEmpty) {
                          onAudioChanged?.call(code);
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setString('maya_preferred_audio', code);
                        }
                      }));
                    }),
                for (var i = 0; i < manifestAudio.length; i++)
                    _mayaPlaybackChoice(
                      title: _mayaPlaybackAudioTitle(manifestAudio[i].language ?? '', manifestAudio[i].label ?? '', nativeAudio.length + i, count),
                      subtitle: count == 1 && !scanning ? (hi ? 'एक उपलब्ध ट्रैक' : 'Only available track') : null,
                      selected: nativeSelected == null && controller?.betterPlayerAsmsAudioTrack == manifestAudio[i],
                      icon: Icons.music_note_outlined,
                      onTap: changing || controller == null ? null : () {
                        final track = manifestAudio[i];
                        unawaited(change(() async {
                          if (controller!.videoPlayerController?.textureId != texture) throw StateError('Video changed');
                          final code = _mayaAudioCode(track.language ?? '', track.label ?? '');
                          controller.setAudioTrack(track);
                          if (texture == null || !await MayaNativeMediaTracks.confirm(texture, (candidate) {
                            final label = (track.label ?? '').trim().toLowerCase();
                            if (code.isEmpty) return label.isNotEmpty && candidate.label.trim().toLowerCase() == label;
                            return _mayaAudioCode(candidate.language, candidate.label) == code &&
                                (label.isEmpty || candidate.label.trim().toLowerCase() == label ||
                                 audio.where((t) => _mayaAudioCode(t.language ?? '', t.label ?? '') == code).length == 1);
                          })) throw StateError('Unconfirmed audio track');
                          if (controller!.videoPlayerController?.textureId != texture) return;
                          if (sheet.mounted) update(() => nativeSelected = null);
                          if (code.isNotEmpty) {
                            onAudioChanged?.call(code);
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.setString('maya_preferred_audio', code);
                          }
                        }));
                      }),
                for (final choice in others)
                  _mayaPlaybackChoice(
                    title: MayaContentLanguage.names[choice.code] ?? choice.label,
                    subtitle: choice.label == MayaContentLanguage.names[choice.code]
                        ? choice.server.name : '${choice.label} · ${choice.server.name}',
                    selected: false, icon: Icons.audiotrack_rounded,
                    onTap: changing || onSevenChoice == null ? null : () {
                      if (controller?.videoPlayerController?.textureId != texture) return;
                      sevenSession?.stopSevenScan();
                      Navigator.pop(sheet);
                      onSevenChoice(choice);
                    }),
                if (scanning)
                  ListTile(leading: const SizedBox.square(dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                    title: Text(hi ? 'बाकी सर्वरों पर ऑडियो खोज रहे हैं…' : 'Checking other audio tracks…')),
                if (onOriginalPlayer != null)
                  ListTile(
                    key: const ValueKey('original_movie_audio'),
                    leading: const Icon(Icons.language, color: AppThemes.kGreen),
                    title: Text(hi ? 'वेबसाइट प्लेयर खोलें' : 'Open website player',
                        style: const TextStyle(color: Colors.white)),
                    subtitle: Text(hi ? 'Play दबाएँ और Audio से भाषा चुनें। वीडियो शुरू से चल सकता है।'
                        : 'Tap Play, then Audio to choose a language. Playback may restart.',
                        style: const TextStyle(color: Colors.white70)),
                    onTap: changing ? null : () {
                      Navigator.of(sheet).pop();
                      onOriginalPlayer();
                    },
                  ),
                heading(Icons.closed_caption_outlined, cinemaText('subtitles')),
                if (availableSubs.isEmpty)
                  _mayaPlaybackChoice(title: hi ? 'उपलब्ध नहीं' : 'Not available',
                    subtitle: cinemaText('no_subtitles'), selected: false, icon: Icons.subtitles_off_outlined)
                else
                  for (final source in [off, ...availableSubs])
                    _mayaPlaybackChoice(
                      title: source.type == BetterPlayerSubtitlesSourceType.none ? cinemaText('off') : source.name ?? cinemaText('subtitles'),
                      selected: source.type == BetterPlayerSubtitlesSourceType.none
                        ? activeSub == null || activeSub.type == BetterPlayerSubtitlesSourceType.none
                        : activeSub == source,
                      icon: source.type == BetterPlayerSubtitlesSourceType.none ? Icons.subtitles_off_outlined : Icons.closed_caption_outlined,
                      onTap: controller == null || changing ? null : () => unawaited(change(() async {
                        if (controller!.videoPlayerController?.textureId != texture) throw StateError('Video changed');
                        await controller.setupSubtitleSource(source);
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.setString('maya_preferred_subtitles', source.name ?? 'Off');
                      }))),
                const SizedBox(height: 8),
                const Divider(color: AppThemes.kBorder),
                ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: const Icon(Icons.language_rounded, color: Colors.white60, size: 22),
                  title: Text(cinemaText('app'), style: const TextStyle(fontSize: 14, color: Colors.white70)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(mayaLanguageNames[languageNotifier.value] ?? languageNotifier.value,
                      style: const TextStyle(color: AppThemes.kDimGreen, fontSize: 13)),
                    const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                  ]),
                  onTap: changing ? null : () async {
                    await mayaShowAppLanguage(sheet);
                    if (sheet.mounted) update(() {});
                  }),
              ]))),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, height: 46, child: FilledButton(
                onPressed: () => Navigator.pop(sheet), child: Text(hi ? 'हो गया' : 'Done',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)))),
            ]),
          ),
        ));
      }),
    );
  } finally { sevenSession?.stopSevenScan(); _mayaLanguageSheetOpen = false; }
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
    thumbnail: thumbnail, headers: media.headers, verifiedFormat: media.format,
    allowCompleteRange: MayaCatalogProviders.downloadPreview(source)));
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
      if (mounted) setState(() {
        _choices = choices.where((c) => seen.add(c.uri.toString())).toList();
        _message = _choices.isEmpty ? 'No downloadable video files were provided for this title.' : '';
      });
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
      // The resolver already checked the file signature. Avoid a second
      // probe of short-lived CinemaLux URLs before the transfer.
      final media = widget.current == null && MayaCatalogProviders.downloadPreview(widget.source)
          ? candidate : await MayaCinemaProbe.verify(candidate);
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
      for (var i = 0; i < _choices.length; i++) ListTile(enabled: !_busy && !_loading,
        leading: const Icon(Icons.video_file_outlined), title: Text(_choices[i].label),
        trailing: const Icon(Icons.download_outlined), onTap: () => _choose(_choices[i])),
      const MayaAdSlot(key: ValueKey('cinema_download_banner')),
    ]),
  ));
}
