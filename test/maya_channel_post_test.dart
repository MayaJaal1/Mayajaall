import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart';

void main() {
  Widget app(Widget child) => MaterialApp(theme: ThemeData.dark(useMaterial3: true),
    home: Scaffold(body: SingleChildScrollView(child: child)));
  Map<String, dynamic> post() => {
    'id': 'post1', 'kind': 'text', 'created': 1796054400,
    'text': 'First https://first.example.com/one and second https://second.example.com/two.',
    'views': 12, 'likes': 2, 'unlikes': 0,
  };

  testWidgets('caption links open their own targets and normal text remains selectable', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(app(MayaChannelPost(post: post(), channelName: 'MayaJaal',
      canDelete: false, sharing: false, translate: false, onVisible: () {}, onMedia: () {},
      onLink: () {}, onOpenUrl: opened.add, onAction: (_, __) {})));
    final caption = tester.widget<SelectableText>(find.byType(SelectableText));
    final spans = caption.textSpan!.children!.whereType<TextSpan>().toList();
    final linked = spans.where((span) => span.recognizer is TapGestureRecognizer).toList();
    expect(linked.map((s) => s.text).toList(), ['https://first.example.com/one', 'https://second.example.com/two']);
    (linked[1].recognizer as TapGestureRecognizer).onTap!();
    expect(opened, ['https://second.example.com/two']);
    expect(spans.first.style?.color, isNull);
    expect(find.text('MayaJaal'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('message menu preserves save, sharing and owner delete actions', (tester) async {
    final actions = <String>[];
    await tester.pumpWidget(app(MayaChannelPost(post: post(), canDelete: true, sharing: true,
      translate: true, onVisible: () {}, onMedia: () {}, onLink: () {},
      onAction: (action, _) => actions.add(action))));
    await tester.tap(find.byTooltip('Message actions'));
    await tester.pumpAndSettle();
    expect(find.text('Copy text'), findsOneWidget);
    expect(find.text('Translate'), findsOneWidget);
    expect(find.text('Delete post'), findsOneWidget);
    await tester.tap(find.text('Save message'));
    await tester.pumpAndSettle();
    expect(actions, ['save']);
    await tester.tap(find.byTooltip('Forward'));
    expect(actions.last, 'forward');
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('portrait attachment fits a narrow screen without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(MayaChannelPost(post: {...post(), 'kind': 'video', 'width': 720, 'height': 1280},
      canDelete: false, sharing: true, translate: false, onVisible: () {},
      onMedia: () {}, onLink: () {}, onAction: (_, __) {})));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Forward'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('channel dates accept both seconds and milliseconds', () {
    expect(mayaSamePostDay({'created': 1796054400}, {'created': 1796054400000}), isTrue);
    expect(mayaSamePostDay({'created': 1796054400}, {'created': 1796054400 + 86400}), isFalse);
    expect(mayaPostTime({'created': 'invalid'}), isNull);
  });
}
