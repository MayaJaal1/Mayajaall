import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_app_update.dart';

void main() {
  Map<String, dynamic> release() => {
    'tag_name': 'v1.8.1-1000',
    'body': '- Updated playback\n- New interface',
    'draft': false, 'prerelease': false,
    'assets': [{
      'name': 'MayaJaal.apk',
      'size': 123456,
      'digest': 'sha256:' + List.filled(64, 'a').join(),
      'browser_download_url': 'https://github.com/MayaJaal1/MayaJaal-Downloads/releases/download/v1.8.1-1000/MayaJaal.apk',
    }]
  };
  test('only newer official releases with verified asset metadata', () {
    final parsed = MayaUpdateRelease.parse(release(), 999);
    expect(parsed?.build, 1000);
    expect(parsed?.notes, ['Updated playback', 'New interface']);
    expect(MayaUpdateRelease.parse(release(), 1000), isNull);
    expect(MayaUpdateRelease.parse(release()..['prerelease'] = true, 999), isNull);
    final wrong = release();
    wrong['assets'][0]['browser_download_url'] = 'https://example.com/MayaJaal.apk';
    expect(MayaUpdateRelease.parse(wrong, 999), isNull);
    final missing = release();
    missing['assets'][0].remove('digest');
    expect(MayaUpdateRelease.parse(missing, 999), isNull);
  });
}
