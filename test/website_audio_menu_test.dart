import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart';

void main() {
  testWidgets('website audio menu selects an exact label and forgets the previous title', (tester) async {
    var labels = ['हिन्दी', 'தமிழ்'];
    var selection = '';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => mayaShowPlaybackLanguages(context, null,
        siteLabels: labels, activeSiteLabel: labels.first,
        onSiteAudio: (label) => selection = label),
        child: const Text('Open audio'))))));
    await tester.tap(find.text('Open audio'));
    await tester.pumpAndSettle();
    expect(find.text('हिन्दी'), findsOneWidget);
    expect(find.text('தமிழ்'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    await tester.ensureVisible(find.text('தமிழ்'));
    await tester.tap(find.text('தமிழ்'));
    await tester.pumpAndSettle();
    expect(selection, 'தமிழ்');
    labels = ['বাংলা', 'French commentary', 'తెలుగు'];
    await tester.tap(find.text('Open audio'));
    await tester.pumpAndSettle();
    expect(find.text('हिन्दी'), findsNothing);
    expect(find.text('தமிழ்'), findsNothing);
    for (final label in labels) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });
}
