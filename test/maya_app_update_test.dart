import 'dart:io';
import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_app_update.dart';

void main() {
  test("Patch label distinguishes applied, pending and base", () {
    expect(mayaPatchLabel(0, 0), contains("No active patch"));
    expect(mayaPatchLabel(5, 5), "Active patch #5");
    expect(mayaPatchLabel(5, 6), contains("Patch #6 ready to apply"));
    expect(mayaPatchLabel(5, 0), "Active patch #5");
  });
  Map<String, dynamic> release() => {
    'tag_name': 'v1.8.1-1000',
    'body': '- Updated playback\n- New interface',
    'draft': false, 'prerelease': false,
    'assets': [{
      'name': 'MayaJaal.apk',
      'size': 237431621,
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
  testWidgets('startup and notifications never fall back to APK even on OTA error', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final navigator = GlobalKey<NavigatorState>();
    var apkLookups = 0, patchChecks = 0;
    final update = MayaAppUpdate(
      checkDelay: Duration.zero,
      loadRelease: () async {
        apkLookups++;
        return MayaUpdateRelease.parse(release(), 999);
      },
      checkPatch: (_) async {
        patchChecks++;
        if (patchChecks.isEven) throw Exception('offline');
      },
    );
    addTearDown(update.dispose);
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold()));
    for (final notification in [false, false, true, true]) {
      final check = update.check(navigator, fromNotification: notification);
      await tester.pumpAndSettle();
      expect(find.text('Update now'), findsNothing);
      expect(apkLookups, 0);
      await check;
    }
    expect(patchChecks, 4);
  });

  testWidgets('dismissed update reappears on a new check without stacking dialogs', (tester) async {
    tester.view.physicalSize = const Size(400, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final navigator = GlobalKey<NavigatorState>();
    final info = MayaUpdateRelease.parse(release(), 999)!;
    final update = MayaAppUpdate(loadRelease: () async => info, checkDelay: Duration.zero);
    addTearDown(update.dispose);
    await tester.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold(body: Text('MayaJaal home'))));
    final first = update.check(navigator, requestFullApk: true);
    await tester.pumpAndSettle();
    expect(find.text('What’s new'), findsOneWidget);
    expect(find.text('v1.8.1'), findsOneWidget);
    expect(find.text('237.4 MB'), findsOneWidget);
    expect(find.text('Updated playback'), findsOneWidget);
    await update.check(navigator, requestFullApk: true);
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await first;
    expect(find.byTooltip('Close'), findsNothing);
    final reopened = update.check(navigator, requestFullApk: true);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.ensureVisible(find.text('Remind Me Later'));
    await tester.tap(find.text('Remind Me Later'));
    await tester.pumpAndSettle();
    await reopened;
    expect(find.byTooltip('Close'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  test('cached APK is reused and partial download resumes', () async {
    final dir = await Directory.systemTemp.createTemp('maya-update-test');
    addTearDown(() => dir.delete(recursive: true));
    final bytes = [1,2,3,4,5,6];
    final info = MayaUpdateRelease('1.8.2', 1001, bytes.length,
      'https://example.com/MayaJaal.apk', crypto.sha256.convert(bytes).toString(), []);
    var requests = 0;
    final downloader = MayaUpdateDownload(info, dir, client: MockClient((request) async {
      requests++;
      expect(request.headers['range'], 'bytes=3-');
      return http.Response.bytes(bytes.sublist(3), 206, headers: {'content-range':'bytes 3-5/6'});
    }));
    addTearDown(downloader.close);
    await downloader.partial.writeAsBytes(bytes.sublist(0,3));
    final first = await downloader.obtain((_,__) {});
    expect(await first.readAsBytes(), bytes);
    expect(requests, 1);
    final second = await downloader.obtain((_,__) {});
    expect(second.path, first.path);
    expect(requests, 1);
  });
  test('dual website releases select the equivalence for each installed base', () {
    final metadata=release();
    metadata['body']='OTA-Equivalent: 997:12\nOTA-Base: 1.8.1+997\nOTA-Equivalent: 999:3\nOTA-Base: 1.8.1+999';
    expect(MayaUpdateRelease.parse(metadata,997)?.equivalentPatch,12);
    expect(MayaUpdateRelease.parse(metadata,999)?.equivalentPatch,3);
    expect(MayaUpdateRelease.parse(metadata,998)?.equivalentPatch,isNull);
  });
  test('website APK equivalence is parsed only for an older base build', () {
    final metadata = release();
    metadata['body'] = '- New interface\nOTA-Equivalent: 999:7';
    final valid = MayaUpdateRelease.parse(metadata, 999);
    expect(valid?.equivalentBuild, 999);
    expect(valid?.equivalentPatch, 7);
    metadata['body'] = 'OTA-Equivalent: 1000:7';
    expect(MayaUpdateRelease.parse(metadata, 999)?.equivalentBuild, isNull);
    expect(mayaPatchRestartKey(999, 1, 2), isNot(mayaPatchRestartKey(999, 2, 3)));
    expect(mayaPatchRestartKey(999, 1, 2), isNot(mayaPatchRestartKey(1000, 1, 2)));
  });
}
