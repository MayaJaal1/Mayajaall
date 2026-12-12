import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mayajaal/maya_app_update.dart';
import 'package:handy_tdlib_next/handy_tdlib_next.dart' show TdPlugin;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android updater reports installed version and rejects corrupt APK', (tester) async {
    await tester.runAsync(() async {
      const channel = MethodChannel('mayajaal/app_update');
      final build = (await channel.invokeMethod<int>('installedBuild'))!;
      expect(build, greaterThan(0));
      final dir = await mayaUpdateDirectory();
      await dir.create(recursive: true);
      final file = File('${dir.path}/maya-${build + 1}.apk');
      try {
        await file.writeAsBytes([0, 1, 2, 3], flush: true);
        await expectLater(
          channel.invokeMethod<String>('install', {'path': file.path, 'build': build + 1}),
          throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'VERIFY')),
        );
      } finally {
        if (await file.exists()) await file.delete();
      }
    });
  });

  testWidgets('Android system bridge reports real storage and notification channel status', (tester) async {
    await tester.runAsync(() async {
      const channel = MethodChannel('mayajaal/system');
      final health = (await channel.invokeMapMethod<String, dynamic>('deviceHealth'))!;
      expect(health['androidSdk'], greaterThanOrEqualTo(23));
      expect(health['storageTotal'], greaterThan(0));
      expect(health['storageAvailable'], greaterThanOrEqualTo(0));
      expect(health['storageAvailable'], lessThanOrEqualTo(health['storageTotal'] as num));
      expect(health['batterySaver'], isA<bool>());
      expect(health['internetValidated'], isA<bool>());
      for (final key in ['premiereChannel', 'updatesChannel', 'testChannel', 'downloadsChannel']) {
        expect(health[key], anyOf('enabled', 'disabled', 'unsupported'));
      }
      expect(await channel.invokeMethod<String>('localNotificationTest'),
          anyOf('posted', 'permission_denied', 'channel_disabled'));
    });
  });

  testWidgets('native quick access bridge returns only an allowlisted destination', (tester) async {
    await tester.runAsync(() async {
      const channel = MethodChannel('mayajaal/system');
      final page = await channel.invokeMethod<String>('takeSystemPage');
      expect(page, anyOf(isNull, 'system', 'downloads', 'notifications'));
      expect(await channel.invokeMethod<String>('takeSystemPage'), isNull);
      expect(await channel.invokeMethod<bool>('enableShortcuts'), isA<bool>());
    });
  });

  testWidgets('device authentication bridge reports capability without prompting', (tester) async {
    await tester.runAsync(() async {
      const channel = MethodChannel('mayajaal/system');
      expect(await channel.invokeMethod<bool>('deviceAuthAvailable'), isA<bool>());
    });
  });

  testWidgets('transfer bridge can stop an idle foreground service safely', (tester) async {
    await tester.runAsync(() async {
      const channel = MethodChannel('mayajaal/system');
      expect(await channel.invokeMethod<bool>('transferProgress', {
        'count': 0, 'progress': -1,
      }), isTrue);
    });
  });

  testWidgets('offline audio bridge rejects paths outside completed private downloads', (tester) async {
    await tester.runAsync(() async {
      const channel = MethodChannel('mayajaal/system');
      expect(await channel.invokeMethod<bool>('offlineAudioStart', {
        'path': '/system/build.prop',
      }), isFalse);
      expect(await channel.invokeMethod<bool>('offlineAudioStop'), isTrue);
    });
  });

  testWidgets('current MayaGram TDLib plugin can load its Android native library', (tester) async {
    await tester.runAsync(() async {
      await TdPlugin.initialize();
      final td = TdPlugin.instance;
      final id = td.tdCreateClientId();
      expect(id, greaterThan(0));
      td.tdSend(id, '{"@type":"close"}');
    });
  });
}
