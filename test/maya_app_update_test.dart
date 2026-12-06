import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_app_update.dart';

void main() {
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
    final first = update.check(navigator);
    await tester.pumpAndSettle();
    expect(find.text('What’s new'), findsOneWidget);
    expect(find.text('v1.8.1'), findsOneWidget);
    expect(find.text('237.4 MB'), findsOneWidget);
    expect(find.text('Updated playback'), findsOneWidget);
    await update.check(navigator);
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await first;
    expect(find.byTooltip('Close'), findsNothing);
    final reopened = update.check(navigator);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.ensureVisible(find.text('Remind Me Later'));
    await tester.tap(find.text('Remind Me Later'));
    await tester.pumpAndSettle();
    await reopened;
    expect(find.byTooltip('Close'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
