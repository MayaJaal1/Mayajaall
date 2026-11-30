part of 'main.dart';

DateTime? mayaPostTime(Map<String, dynamic> post) {
  final raw = num.tryParse('${post['created'] ?? ''}');
  if (raw == null || !raw.isFinite || raw <= 0) return null;
  final milliseconds = raw < 100000000000 ? (raw * 1000).round() : raw.round();
  if (milliseconds > 8640000000000000) return null;
  return DateTime.fromMillisecondsSinceEpoch(milliseconds).toLocal();
}
bool mayaSamePostDay(Map<String, dynamic> a, Map<String, dynamic> b) {
  final first = mayaPostTime(a), second = mayaPostTime(b);
  return first != null && second != null && first.year == second.year &&
      first.month == second.month && first.day == second.day;
}

class MayaChannelDate extends StatelessWidget {
  final Map<String, dynamic> post;
  const MayaChannelDate({super.key, required this.post});
  @override Widget build(BuildContext context) {
    final time = mayaPostTime(post);
    if (time == null) return const SizedBox.shrink();
    return Center(child: Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
      decoration: BoxDecoration(color: AppThemes.kCardBg.withOpacity(.92), borderRadius: BorderRadius.circular(16)),
      child: Text(MaterialLocalizations.of(context).formatMediumDate(time),
        style: const TextStyle(fontFamily: 'Roboto', color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w500)),
    ));
  }
}

class MayaChannelPost extends StatefulWidget {
  const MayaChannelPost({super.key, required this.post, required this.canDelete,
    required this.sharing, required this.translate, required this.onVisible,
    required this.onMedia, required this.onLink, required this.onAction,
    this.channelName = '', this.onOpenUrl});
  final Map<String, dynamic> post;
  final bool canDelete, sharing, translate;
  final String channelName;
  final VoidCallback onVisible, onMedia, onLink;
  final void Function(String)? onOpenUrl;
  final void Function(String, int?) onAction;
  @override State<MayaChannelPost> createState() => _MayaChannelPostState();
}

class _MayaChannelPostState extends State<MayaChannelPost> {
  Timer? _timer;
  bool _sent = false;
  final List<TapGestureRecognizer> _links = [];
  List<InlineSpan> _textSpans = [];
  ImageStream? _image;
  ImageStreamListener? _imageListener;
  Size? _imageSize;
  String get _kind => '${widget.post['kind'] ?? 'text'}';
  String get _text => '${widget.post['text'] ?? ''}';
  String get _poster => _kind == 'image' && '${widget.post['media'] ?? ''}'.isNotEmpty
      ? '${widget.post['media']}' : '${widget.post['thumbnail'] ?? ''}';

  @override void initState() {
    super.initState();
    _prepareText(); _resolveSize();
    _timer = Timer.periodic(const Duration(milliseconds: 600), (_) => _visible());
  }
  @override void didUpdateWidget(covariant MayaChannelPost old) {
    super.didUpdateWidget(old);
    if ('${old.post['text'] ?? ''}' != _text) _prepareText();
    if (old.post['media'] != widget.post['media'] || old.post['thumbnail'] != widget.post['thumbnail']) {
      _imageSize = null; _resolveSize();
    }
  }
  void _prepareText() {
    for (final link in _links) { link.dispose(); }
    _links.clear();
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in RegExp(r'https://[^\s<>]+').allMatches(_text)) {
      var url = match.group(0)!.replaceFirst(RegExp(r'[.,!?;:]+$'), '');
      if (url.endsWith(')') && '('.allMatches(url).length < ')'.allMatches(url).length) {
        url = url.substring(0, url.length - 1);
      }
      if (match.start > cursor) spans.add(TextSpan(text: _text.substring(cursor, match.start)));
      final recognizer = TapGestureRecognizer()..onTap = () {
        if (widget.onOpenUrl != null) widget.onOpenUrl!(url); else widget.onLink();
      };
      _links.add(recognizer);
      spans.add(TextSpan(text: url, recognizer: recognizer,
        style: const TextStyle(color: _mayaMint, decoration: TextDecoration.underline,
          decorationColor: Color(0x5569F0AE))));
      cursor = match.start + url.length;
    }
    if (cursor < _text.length) spans.add(TextSpan(text: _text.substring(cursor)));
    _textSpans = spans;
  }
  void _resolveSize() {
    if (_image != null && _imageListener != null) _image!.removeListener(_imageListener!);
    _image = null; _imageListener = null;
    if (_poster.isEmpty || ((widget.post['width'] as num?) ?? 0) > 0) return;
    _image = NetworkImage(_poster).resolve(const ImageConfiguration());
    _imageListener = ImageStreamListener((info, _) {
      final size = Size(info.image.width.toDouble(), info.image.height.toDouble());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _imageSize != size) setState(() => _imageSize = size);
      });
    }, onError: (Object _, StackTrace? __) {});
    _image!.addListener(_imageListener!);
  }
  void _visible() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted || _sent || !(ModalRoute.of(context)?.isCurrent ?? true) ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final clip = Offset.zero & MediaQuery.sizeOf(context);
    final overlap = rect.intersect(clip);
    if (overlap.width > 0 && overlap.height > 0 && overlap.width * overlap.height >=
        math.min(rect.width * rect.height, clip.width * clip.height) * .6) {
      _sent = true; _timer?.cancel(); widget.onVisible();
    }
  }
  Future<void> _menu() async {
    final choice = await showModalBottomSheet<String>(context: context,
      backgroundColor: AppThemes.kCardBg, showDragHandle: true, isScrollControlled: true,
      builder: (sheet) => SafeArea(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_text.isNotEmpty) ListTile(leading: const Icon(Icons.copy_outlined), title: const Text('Copy text'),
          onTap: () => Navigator.pop(sheet, 'copy')),
        ListTile(leading: Icon(widget.post['saved'] == true ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
          title: Text(widget.post['saved'] == true ? 'Remove from saved' : 'Save message'),
          onTap: () => Navigator.pop(sheet, 'save')),
        if (widget.sharing) ...[
          ListTile(leading: const Icon(Icons.forward_rounded), title: const Text('Forward'), onTap: () => Navigator.pop(sheet, 'forward')),
          ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Share'), onTap: () => Navigator.pop(sheet, 'share')),
        ],
        if (widget.translate && _text.isNotEmpty) ListTile(leading: const Icon(Icons.translate), title: const Text('Translate'),
          onTap: () => Navigator.pop(sheet, 'translate')),
        if (widget.canDelete) ListTile(leading: const Icon(Icons.delete_outline, color: AppThemes.kRed),
          title: const Text('Delete post', style: TextStyle(color: AppThemes.kRed)), onTap: () => Navigator.pop(sheet, 'delete')),
      ]))),
    );
    if (!mounted || choice == null) return;
    if (choice == 'copy') {
      await Clipboard.setData(ClipboardData(text: _text));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Text copied')));
    } else { widget.onAction(choice, null); }
  }
  Widget _reaction(String emoji, String key, int vote) {
    final selected = widget.post['reaction'] == vote;
    return Padding(padding: const EdgeInsets.only(right: 5), child: InkWell(
      borderRadius: BorderRadius.circular(20), onTap: () => widget.onAction('reaction', vote),
      child: Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(color: selected ? _mayaMint.withOpacity(.2) : Colors.white.withOpacity(.055),
          borderRadius: BorderRadius.circular(20)),
        child: Text('$emoji ${widget.post[key] ?? 0}', style: TextStyle(fontSize: 12,
          fontFamily: 'Roboto', color: selected ? _mayaMint : Colors.white70)),
      ),
    ));
  }
  @override void dispose() {
    _timer?.cancel();
    for (final link in _links) { link.dispose(); }
    if (_image != null && _imageListener != null) _image!.removeListener(_imageListener!);
    super.dispose();
  }
  @override Widget build(BuildContext context) {
    final p = widget.post;
    final screen = MediaQuery.sizeOf(context);
    final maxWidth = math.min(430.0, math.max(180.0, screen.width - (widget.sharing ? 62 : 22)));
    final rawWidth = (p['width'] as num?)?.toDouble() ?? _imageSize?.width ?? 0;
    final rawHeight = (p['height'] as num?)?.toDouble() ?? _imageSize?.height ?? 0;
    final ratio = rawWidth > 0 && rawHeight > 0 ? rawWidth / rawHeight : 16 / 9;
    final heightLimit = math.min(560.0, screen.height * .62);
    final mediaWidth = math.min(maxWidth, math.max(180.0, heightLimit * ratio));
    final mediaHeight = math.min(heightLimit, mediaWidth / ratio);
    final hasMedia = _kind == 'image' || _kind == 'video';
    final width = hasMedia ? mediaWidth : maxWidth;
    final created = mayaPostTime(p);
    final time = created == null ? '' : TimeOfDay.fromDateTime(created).format(context);
    final filename = '${p['filename'] ?? 'Document'}';
    final bytes = num.tryParse('${p['bytes'] ?? 0}') ?? 0;
    return Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 7), child: Row(
      crossAxisAlignment: CrossAxisAlignment.end, children: [
      Flexible(child: GestureDetector(onLongPress: _menu, child: Container(
        width: width, clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AppThemes.kCardBg,
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(15), topRight: Radius.circular(15),
            bottomRight: Radius.circular(15), bottomLeft: Radius.circular(4))),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.channelName.isNotEmpty || p['forwarded'] == true) Padding(
            padding: const EdgeInsets.fromLTRB(11, 9, 11, 6),
            child: Text(p['forwarded'] == true ? 'Forwarded message' : widget.channelName,
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _mayaMint, fontFamily: 'Roboto', fontWeight: FontWeight.w600, fontSize: 13)),
          ),
          if (hasMedia) GestureDetector(onTap: widget.onMedia, child: SizedBox(
            width: width, height: mediaHeight,
            child: Stack(fit: StackFit.expand, children: [
              if (_poster.isNotEmpty) Image.network(_poster, fit: BoxFit.contain, gaplessPlayback: true,
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 1440),
                errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white38))),
              if (_kind == 'video') Center(child: Container(width: 52, height: 52,
                decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36))),
              if (_kind == 'video' && bytes > 0) Positioned(top: 7, left: 8, child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                child: Text(VideoMetaResolver.formatSize(bytes.toInt()), style: const TextStyle(color: Colors.white, fontSize: 10)),
              )),
            ]),
          )),
          if (_kind == 'document') InkWell(onTap: widget.onMedia, child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 8, 11, 5), child: Row(children: [
              Container(width: 49, height: 49, decoration: BoxDecoration(color: _mayaMint.withOpacity(.15), shape: BoxShape.circle),
                child: const Icon(Icons.insert_drive_file_rounded, color: _mayaMint)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(filename, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(VideoMetaResolver.formatSize(bytes.toInt()), style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ])),
              const Icon(Icons.download_rounded, color: _mayaMint, size: 21),
            ]),
          )),
          if (_text.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(11, 7, 11, 4),
            child: SelectableText.rich(TextSpan(children: _textSpans),
              style: const TextStyle(fontFamily: 'Roboto', fontSize: 15, height: 1.35, color: Colors.white)),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(8, 2, 3, 3), child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center, alignment: WrapAlignment.end,
            spacing: 0, runSpacing: 4, children: [
              _reaction('👍', 'likes', 1), _reaction('👎', 'unlikes', -1),
              if (p['saved'] == true) const Padding(padding: EdgeInsets.symmetric(horizontal: 4),
                child: Icon(Icons.bookmark_rounded, color: _mayaMint, size: 14)),
              const Icon(Icons.visibility_rounded, size: 12, color: Colors.white38),
              Padding(padding: const EdgeInsets.only(left: 3, right: 7), child: Text('${p['views'] ?? 0}',
                style: const TextStyle(fontFamily: 'Roboto', fontSize: 10, color: Colors.white38))),
              Text(time, style: const TextStyle(fontFamily: 'Roboto', fontSize: 10, color: Colors.white38)),
              SizedBox(width: 30, height: 30, child: IconButton(
                tooltip: 'Message actions', onPressed: _menu, padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_horiz, color: Colors.white54, size: 18))),
            ],
          )),
        ]),
      ))),
      if (widget.sharing) Padding(padding: const EdgeInsets.only(left: 6, bottom: 4), child: SizedBox(width: 34, height: 34,
        child: IconButton.filledTonal(tooltip: 'Forward', padding: EdgeInsets.zero,
          style: IconButton.styleFrom(backgroundColor: AppThemes.kCardBg),
          onPressed: () => widget.onAction('forward', null), icon: const Icon(Icons.forward_rounded, size: 21, color: _mayaMint)))),
    ]));
  }
}
