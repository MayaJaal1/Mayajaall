import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart' show mayaFullPostLink, mayaPostLinkVersion, mayaChannelPostLink,
    mayaVideoPostSource, mayaResumeScreen, MayaChannelPostEntry, StreamPreviewScreen;

void main() {
  const base = 'https://www.mayajaal.online';
  final code = List.filled(32, 'a').join();
  final share = '$base/v/abcdef12?t=9999999999.$code';
  final post = '$base/channel/news_channel?post=$code';
  final referral = List.filled(36, 'b').join();
  const compact = '$base/v/abcdef12?t=8111111111.abcdef';
  test('the app requests 58-character signed links and still accepts v1', () {
    expect(mayaPostLinkVersion, '2');
    expect(compact.length, 58);
    expect(mayaFullPostLink(Uri.parse(compact)), isTrue);
    expect(mayaVideoPostSource(Uri.parse(compact)), isTrue);
    expect(mayaFullPostLink(Uri.parse(share)), isTrue);
    for (final input in ['$base/v/abcdef12?t=1999999999.abcdef', '$base/cinema-share/$referral', post]) {
      expect(mayaVideoPostSource(Uri.parse(input)), isTrue, reason: input);
      expect(mayaFullPostLink(Uri.parse(input)), isFalse);
    }
    for (final input in ['$compact&t=other', '$compact#x', '$compact&ref=$referral',
      '${compact}a', compact.replaceFirst('.abcdef', '.abcde'), compact.replaceFirst('www.', 'fake.'),
      compact.replaceFirst('8111111111', '7111111111'), '$share&t=other', '$share#x', '$share&ref=$referral',
      share.replaceFirst('www.', 'fake.'), '${share}a', share.replaceFirst('https:', 'http:')]) {
      expect(mayaFullPostLink(Uri.parse(input)), isFalse, reason: input);
    }
  });
  test('only an exact channel post can open a channel referral', () {
    expect(mayaChannelPostLink(Uri.parse(post)), isTrue);
    for (final input in ['$post&post=$code', '$post&debug=1', '$post#x',
      '$base/channel/join_private?post=$code', '$base/channel/news_channel?post=bad',
      post.replaceFirst('www.', 'evil.')]) {
      expect(mayaChannelPostLink(Uri.parse(input)), isFalse, reason: input);
    }
  });
  test('post sharing distinguishes video pages from profiles and arbitrary URLs', () {
    for (final input in ['https://www.youtube.com/watch?v=abcXYZ12345',
      'https://www.instagram.com/reel/example/', 'https://openfile.one/s/abcXYZ12345',
      'https://m1.multimovies.courses/movie/demo', '$base/premiere/tg_n10012345_6']) {
      expect(mayaVideoPostSource(Uri.parse(input)), isTrue, reason: input);
    }
    for (final input in ['https://www.youtube.com/channel/example',
      'https://instagram.com/user/', 'https://example.com/video.mp4',
      'https://t.me/c/123456/9', 'https://user@www.instagram.com/p/abcdef']) {
      expect(mayaVideoPostSource(Uri.parse(input)), isFalse, reason: input);
    }
  });
  test('restoring a channel or upload preserves the verified watch path', () {
    final entry = mayaResumeScreen({'type':'player', 'source':post, 'catalogReferral':referral});
    expect((entry as MayaChannelPostEntry).catalogReferral, referral);
    final upload = mayaResumeScreen({'type':'preview','source':'$base/v/abcdef12?t=1999999999.abcdef',
      'catalogReferral':referral});
    expect((upload as StreamPreviewScreen).catalogReferral, referral);
  });
}
