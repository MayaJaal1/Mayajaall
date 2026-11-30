import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/main.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_test.dart' show cinemaListing, cinemaCard;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  Widget app(Widget home) => MaterialApp(
    theme: ThemeData.dark(useMaterial3: true),
    home: home,
  );

  testWidgets('native catalog connects type filters and debounced title search', (tester) async {
    final requests = <Uri>[];
    final repo = MayaCatalogRepository(persist: false, client: MockClient((request) async {
      requests.add(request.url);
      final series = request.url.queryParameters['type'] == 'tv';
      return http.Response(cinemaListing([
        cinemaCard(series ? 'show' : 'film', series ? 'Example Show' : 'Example Film',
          type: series ? 'series' : 'movie'),
      ]), 200);
    }));
    await tester.pumpWidget(app(MayaCatalogScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Example Film'), findsOneWidget);
    await tester.tap(find.text('Web Series').first);
    await tester.pumpAndSettle();
    expect(find.text('Example Show'), findsOneWidget);
    expect(requests.last.queryParameters['type'], 'tv');
    await tester.enterText(find.byType(TextField), 'A&B movie');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['q'], 'A&B movie');
    expect(requests.last.queryParameters['sort'], 'latest');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('global movie search preserves a separate People results view', (tester) async {
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async =>
      http.Response(cinemaListing([cinemaCard('film', 'Movie result')]), 200)));
    await tester.pumpWidget(app(Scaffold(body: MayaCatalogSearchPanel(
      query: 'movie', repository: repo,
      peopleBuilder: () => const Center(child: Text('Existing people results')),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Movie result'), findsOneWidget);
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    expect(find.text('Existing people results'), findsOneWidget);
    expect(find.text('Movie result'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('source errors show a retry and recover without an endless spinner', (tester) async {
    var fail = true;
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async =>
      fail ? http.Response('Unavailable', 503) :
        http.Response(cinemaListing([cinemaCard('film', 'Recovered movie')]), 200)));
    await tester.pumpWidget(app(MayaCatalogScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    fail = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Recovered movie'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
