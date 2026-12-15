import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart';
import 'package:mayajaal/maya_catalog_data.dart';

void main() {
  test('localized audio names and language tags resolve to the same track', () {
    for (final entry in MayaContentLanguage.names.entries) {
      expect(MayaContentLanguage.code(entry.value), entry.key);
    }
    for (final entry in const {'guj':'gu','pan':'pa','mar':'mr','hi-IN':'hi','ta_IN':'ta'}.entries) {
      expect(MayaContentLanguage.code(entry.key), entry.value);
    }
    expect(MayaContentLanguage.code('und'), isEmpty);
  });
  testWidgets('website audio menu selects an exact label and forgets the previous title', (tester) async {
    var labels = ['हिन्दी', 'தமிழ்'];
    var selection = '';
    var opened = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => mayaShowPlaybackLanguages(context, null,
        onOriginalPlayer: () => opened = true,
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
    final original = find.byKey(const ValueKey('original_movie_audio'));
    await tester.ensureVisible(original);
    await tester.pumpAndSettle();
    await tester.tap(original);
    expect(opened, isTrue);
    await tester.pumpAndSettle();
  });
}
