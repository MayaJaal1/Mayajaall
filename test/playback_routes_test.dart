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
}
