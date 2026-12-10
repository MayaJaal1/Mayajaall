import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_announcement_feed.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10, 12);
  final group = List.filled(64, 'a').join();

  test(
    'the existing Premiere feed produces one tappable notice per playable title',
    () {
      final row = {
        'premiereGroup': group,
        'category': 'series',
        'title': 'Example show',
        'playbackAvailable': true,
        'publishedAt': now.millisecondsSinceEpoch,
        'id': 'tg_sample',
        'thumbnailAvailable': true,
      };
      final notices = MayaAnnouncementFeed.premiere({
        'success': true,
        'items': [
          row,
          {...row, 'id': 'another_quality'},
          {...row, 'premiereGroup': 'bad id'},
          {...row, 'draft': true},
          {...row, 'playbackAvailable': false},
          {
            ...row,
            'firstPublishedAt':
                now.subtract(const Duration(days: 20)).millisecondsSinceEpoch,
          },
        ],
      }, now);
      expect(notices, hasLength(1));
      expect(notices.single['id'], 'maya_premiere_$group');
      expect(notices.single['thumbnailId'], 'tg_sample');
      expect(
        notices.single['data'],
        containsPair('premiere_category', 'series'),
      );
    },
  );

  test('only a newer official APK creates a version announcement', () {
    final manifest = {
      'latestVersionCode': 1300,
      'latestVersionName': '1.8.2',
      'apkSize': 245000000,
      'sha256': List.filled(64, 'b').join(),
      'updateUrl':
          'https://github.com/MayaJaal1/MayaJaal-Downloads/releases/download/v1.8.2-1300/MayaJaal.apk',
    };
    Map<String, dynamic>? notice(Map<String, dynamic> value, int installed) =>
        MayaAnnouncementFeed.update(value, installedBuild: installed, now: now);
    expect(notice(manifest, 1299)?['id'], 'maya_updates_build_1300');
    expect(notice(manifest, 1300), isNull);
    expect(
      notice({
        ...manifest,
        'updateUrl': 'https://example.invalid/update.apk',
      }, 1299),
      isNull,
    );
    expect(notice({...manifest, 'sha256': 'missing'}, 1299), isNull);
  });
}
