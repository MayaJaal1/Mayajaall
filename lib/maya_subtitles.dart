class MayaSubtitleCue {
  final String index, timing, text;
  const MayaSubtitleCue(this.index, this.timing, this.text);
}

class MayaSubtitles {
  static const maxCues = 30;
  static const maxCueLength = 1000;
  static const maxBytes = 64 * 1024;
  static final _timing = RegExp(
    r'^\d{2}:[0-5]\d:[0-5]\d,\d{3} --> \d{2}:[0-5]\d:[0-5]\d,\d{3}$',
  );

  static List<MayaSubtitleCue> parse(String input) {
    final normalized = input.replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (normalized.isEmpty) throw const FormatException('Empty subtitle file.');
    final blocks = normalized.split(RegExp(r'\n[ \t]*\n+'));
    if (blocks.length > maxCues) {
      throw const FormatException('Select an SRT clip containing at most 30 cues.');
    }
    final cues = <MayaSubtitleCue>[];
    for (final block in blocks) {
      final lines = block.split('\n');
      if (lines.length < 3 || !RegExp(r'^\d+$').hasMatch(lines[0].trim()) ||
          !_timing.hasMatch(lines[1].trim())) {
        throw const FormatException('Invalid SRT cue or timestamp.');
      }
      final text = lines.skip(2).join('\n').trim();
      if (text.isEmpty || text.length > maxCueLength) {
        throw const FormatException('Subtitle text must contain 1–1000 characters per cue.');
      }
      cues.add(MayaSubtitleCue(lines[0].trim(), lines[1].trim(), text));
    }
    return List.unmodifiable(cues);
  }

  static String render(List<MayaSubtitleCue> cues, List<String> translations) {
    if (cues.length != translations.length) throw ArgumentError('Incomplete translation.');
    final blocks = <String>[];
    for (var i = 0; i < cues.length; i++) {
      final text = translations[i].replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) throw const FormatException('Empty translation.');
      blocks.add([cues[i].index, cues[i].timing, text].join('\n'));
    }
    return blocks.join('\n\n') + '\n';
  }
}
