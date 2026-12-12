import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_subtitles.dart';

void main() {
  const source='1\r\n00:00:01,200 --> 00:00:04,500\r\nHello\r\n\r\n2\r\n00:00:05,000 --> 00:00:07,000\r\nGoodbye';
  test('preserves indices and timestamps in translated output', () {
    final cues=MayaSubtitles.parse(source);
    expect(cues.length,2);
    final result=MayaSubtitles.render(cues,['नमस्ते','अलविदा']);
    expect(result,'1\n00:00:01,200 --> 00:00:04,500\nनमस्ते\n\n2\n00:00:05,000 --> 00:00:07,000\nअलविदा\n');
  });
  test('rejects malformed and excessive cues', () {
    expect(()=>MayaSubtitles.parse('1\nbad timing\nHello'),throwsFormatException);
    expect(()=>MayaSubtitles.parse(List.filled(31,source).join('\n\n')),throwsFormatException);
    expect(()=>MayaSubtitles.render(MayaSubtitles.parse(source),['hello']),throwsArgumentError);
  });
  test('translated line breaks cannot introduce extra cue blocks', () {
    final result=MayaSubtitles.render(MayaSubtitles.parse(source),['one\n\n two','three']);
    expect(MayaSubtitles.parse(result).length,2);
  });
}
