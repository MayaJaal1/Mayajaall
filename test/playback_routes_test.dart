import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/maya_playback_routes.dart';

class _Probe extends StatefulWidget {
  const _Probe();
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with MayaPauseWhenCovered<_Probe> {
  int pauses = 0;
  @override
  void pauseMedia() { pauses++; }
  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('first'));
}

void main() {
  test('attach a surface before decoder dimensions arrive and adopt the real size', () {
    for (final value in <Size?>[null, Size.zero, const Size(0,720), const Size(double.nan, 240)]) {
      expect(mayaPlaybackFrame(value), const Size(1280,720));
    }
    expect(mayaPlaybackFrame(const Size(720,1280)), const Size(720,1280));
  });
  test('inline player fits short windows and rotation without inverted bounds', () {
    expect(mayaInlinePlaybackHeight(const Size(800,360)), closeTo(144, .001));
    expect(mayaInlinePlaybackHeight(const Size(360,800)), 202.5);
    expect(mayaInlinePlaybackHeight(Size.zero), 0);
  });
  testWidgets('one page per link, pause on cover and no resume on Back', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key,
      navigatorObservers: [mayaMediaRoutes], home: const _Probe()));
    final first = tester.state<_ProbeState>(find.byType(_Probe));
    void open() => mayaOpenLinkOnce(key.currentState!, 'video',
        (_) => const Scaffold(body: Text('second')));
    open();
    open();
    await tester.pumpAndSettle();
    expect(first.pauses, 1);
    expect(find.text('second'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);
    expect(first.covered, isTrue);
    expect(key.currentState!.canPop(), isFalse);
    open();
    await tester.pumpAndSettle();
    expect(first.pauses, 2);
    expect(find.text('second'), findsOneWidget);
  });

  test('main tabs return Home, drawer and Telegram consume Back first', () {
    for (var tab = 0; tab <= 5; tab++) {
      expect(mayaTabBack(tab, drawer: false, nested: false),
          tab == 0 ? MayaTabBack.leave : MayaTabBack.home);
      expect(mayaTabBack(tab, drawer: true, nested: true), MayaTabBack.drawer);
    }
    for (final tab in [1, 2]) {
      expect(mayaTabBack(tab, drawer: false, nested: true), MayaTabBack.nested);
    }
  });

  testWidgets('first Back closes fullscreen and second returns to origin', (tester) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key,
        home: const Scaffold(body: Text('origin'))));
    var fullscreen = true;
    key.currentState!.push<void>(MaterialPageRoute<void>(builder: (_) =>
      StatefulBuilder(builder: (_, update) => fullscreen
          ? MayaFullscreenBack(exit: () => update(() => fullscreen = false),
              child: const Scaffold(body: Text('full')))
          : const Scaffold(body: Text('player')))));
    await tester.pumpAndSettle();
    expect(find.text('full'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('player'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('origin'), findsOneWidget);
  });
}
