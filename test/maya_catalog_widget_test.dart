import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/main.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mayajaal/maya_watch_progress.dart';
import 'maya_catalog_test.dart' show cinemaListing, cinemaCard, cinemaResponse, cinemaSeries;

Future<void> waitForCatalog(WidgetTester tester, Finder finder) async {
  for (var frame = 0; frame < 40; frame++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  debugPrint('Visible catalog text: ' + tester.widgetList<Text>(find.byType(Text))
      .map((text) => text.data ?? '').join(' | '));
  fail('Catalog did not render the expected result within two seconds.');
}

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
      return cinemaResponse(cinemaListing([
        cinemaCard(series ? 'show' : 'film', request.url.queryParameters['q'] ?? (series ? 'Example Show' : 'Example Film'),
          type: series ? 'series' : 'movie'),
      ]), 200);
    }));
    await tester.pumpWidget(app(MayaCatalogScreen(repository: repo)));
    await waitForCatalog(tester, find.text('Example Film'));
    expect(find.text('Example Film'), findsOneWidget);
    await tester.tap(find.text('Web Series').first);
    await waitForCatalog(tester, find.text('Example Show'));
    expect(find.text('Example Show'), findsOneWidget);
    expect(requests.last.queryParameters['type'], 'tv');
    await tester.enterText(find.byType(TextField), 'A&B movie');
    await tester.pump(const Duration(milliseconds: 450));
    await waitForCatalog(tester, find.descendant(of:find.byType(MayaCatalogGrid),matching:find.text('A&B movie')));
    expect(requests.last.queryParameters['q'], 'A&B movie');
    expect(requests.last.queryParameters['sort'], 'latest');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('global movie search preserves a separate People results view', (tester) async {
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async =>
      cinemaResponse(cinemaListing([cinemaCard('film', 'Movie result')]), 200)));
    await tester.pumpWidget(app(Scaffold(body: MayaCatalogSearchPanel(
      query: 'movie', repository: repo,
      peopleBuilder: () => const Center(child: Text('Existing people results')),
    ))));
    await waitForCatalog(tester, find.text('Movie result'));
    expect(find.text('Movie result'), findsOneWidget);
    await tester.tap(find.text('People'));
    await waitForCatalog(tester, find.text('Existing people results'));
    expect(find.text('Existing people results'), findsOneWidget);
    expect(find.text('Movie result'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('automatic refresh preserves a catalog after loading additional pages', (tester) async {
    final requests = <int>[];
    final repo = MayaCatalogRepository(
      origin: Uri.parse('https://catalog.example.test'),
      persist: false,
      client: MockClient((request) async {
        final page = int.parse(request.url.queryParameters['page'] ?? '1');
        requests.add(page);
        return cinemaResponse(cinemaListing([
          cinemaCard('film-$page', 'Example Film $page'),
        ], next: page == 1), 200);
      }),
    );
    await tester.pumpWidget(app(Scaffold(body: MayaCatalogGrid(repository: repo))));
    await waitForCatalog(tester, find.text('Example Film 1'));
    // TextButton.icon may build a private TextButton subclass. Match by
    // assignability, not by the exact runtime type.
    final more = find.ancestor(
      of: find.text('Load more'),
      matching: find.byWidgetPredicate((widget) => widget is TextButton),
    );
    for (var frame = 0; frame < 40 && !requests.contains(2); frame++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
      if (more.evaluate().length == 1) {
        final button = tester.widget<TextButton>(more);
        if (button.onPressed != null) {
          button.onPressed!();
          break;
        }
      }
    }
    await waitForCatalog(tester, find.text('Example Film 2'));
    expect(requests, contains(2));
    final scroll = tester.widget<CustomScrollView>(find.byType(CustomScrollView));
    scroll.controller!.jumpTo(0);
    await tester.pump();
    final beforeRefresh = requests.length;
    await tester.pump(const Duration(minutes: 2));
    expect(requests.length, beforeRefresh);
    expect(find.text('Example Film 1'), findsOneWidget);
    expect(find.text('Example Film 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('source errors show a retry and recover without an endless spinner', (tester) async {
    var fail = true;
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async =>
      fail ? cinemaResponse('Unavailable', 503) :
        cinemaResponse(cinemaListing([cinemaCard('film', 'Recovered movie')]), 200)));
    await tester.pumpWidget(app(MayaCatalogScreen(repository: repo)));
    await waitForCatalog(tester, find.text('Retry'));
    expect(find.text('Retry'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    fail = false;
    await tester.tap(find.text('Retry'));
    await waitForCatalog(tester, find.text('Recovered movie'));
    expect(find.text('Recovered movie'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('title page lists real episodes and remembers audio before playback', (tester) async {
    final uri=Uri.parse('https://m1.multimovies.courses/series/example');
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>cinemaResponse(
      cinemaSeries.replaceFirst('<div id="playerServerGrid">','<span class="cinejoy-badge-audio">Hindi &amp; English</span><div id="playerServerGrid">'),200)));
    await tester.pumpWidget(app(MayaCatalogDetailScreen(source:uri,repository:repo)));
    await waitForCatalog(tester,find.byKey(const ValueKey('cinema_title_audio')));
    expect(find.byKey(const ValueKey('cinema_title_play')),findsOneWidget);
    final dropdown=find.byKey(const ValueKey('cinema_title_audio'));
    await tester.ensureVisible(dropdown);await tester.pumpAndSettle();
    await tester.tap(dropdown);await tester.pumpAndSettle();
    await tester.tap(find.text('हिन्दी').last);await tester.pumpAndSettle();
    await tester.runAsync(() async {await Future<void>.delayed(const Duration(milliseconds:30));});
    expect((await SharedPreferences.getInstance()).getString('maya_preferred_audio'),'hi');
    await tester.ensureVisible(find.text('Episode One'));await tester.pumpAndSettle();
    expect(find.text('Episode One'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app(MayaCatalogDetailScreen(source:uri,repository:repo)));
    await waitForCatalog(tester,find.byKey(const ValueKey('cinema_title_audio')));
    expect(tester.widget<DropdownButton<String>>(find.byKey(const ValueKey('cinema_title_audio'))).value,'hi');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('episode sharing exposes only MayaJaal actions and never copies a source URL', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final uri = Uri.parse('https://m1.multimovies.courses/series/example');
    final repo = MayaCatalogRepository(persist: false, client: MockClient((_) async => cinemaResponse(cinemaSeries, 200)));
    await tester.pumpWidget(app(MayaCatalogDetailScreen(source: uri, repository: repo)));
    final episodeShare = find.byTooltip('Copy or share episode link');
    await waitForCatalog(tester, find.byKey(const ValueKey('cinema_title_audio')));
    await tester.scrollUntilVisible(episodeShare, 300,
      scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(episodeShare);
    await tester.pumpAndSettle();
    await tester.tap(episodeShare);
    await tester.pumpAndSettle();
    expect(find.text('Copy MayaJaal referral link'), findsOneWidget);
    expect(find.text('Share MayaJaal referral link'), findsOneWidget);
    expect(find.text('Copy video/episode link'), findsNothing);
    expect(find.text('Share original link (no earnings)'), findsNothing);
    expect(copied, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('opening a title begins source preparation before pressing Play', (tester) async {
    var opens=0;
    const bridge=MethodChannel('mayajaal/cinema');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge,(call) async {
      if(call.method=='open') {opens++;throw PlatformException(code:'SOURCE_UNAVAILABLE');}
      return null;
    });
    addTearDown(()=>tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge,null));
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>cinemaResponse(cinemaSeries,200)));
    await tester.pumpWidget(app(MayaCatalogDetailScreen(source:Uri.parse('https://m1.multimovies.courses/series/example'),repository:repo)));
    for(var frame=0;frame<60&&opens==0;frame++) {
      await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:5)));
      await tester.pump(const Duration(milliseconds:50));
    }
    expect(opens,greaterThan(0));
    expect(find.byKey(const ValueKey('cinema_title_play')),findsOneWidget);
    expect(find.byType(StreamPreviewScreen),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('saved Hindi audio survives an exact-identity metadata fallback', (tester) async {
    String? preparedSource;
    const bridge=MethodChannel('mayajaal/cinema');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge,(call) async {
      if(call.method=='open'){preparedSource=(call.arguments as Map)['source'] as String?;throw PlatformException(code:'SOURCE_UNAVAILABLE');}
      return null;
    });
    addTearDown(()=>tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(bridge,null));
    final source=Uri.parse('https://7reels.cc/movie/123/watch');
    SharedPreferences.setMockInitialValues({
      'maya_watch_progress_v1_guest':jsonEncode({'audio:${MayaWatchProgress.family(source)}':'hi'}),
    });
    final previous=MayaCatalogRepository.renderDocument;
    MayaCatalogRepository.renderDocument=(_) async=>throw const MayaCatalogException('Metadata unavailable');
    addTearDown(()=>MayaCatalogRepository.renderDocument=previous);
    final repo=MayaCatalogRepository(persist:false,client:MockClient((r) async=>cinemaResponse(
      r.url.path=='/catalog'?cinemaListing([cinemaCard('sample','Sample',year:'2026')]):
      '<h1 class="cinejoy-detail-title">Sample</h1><span class="cinejoy-meta-pill">2026</span>'
      '<span class="cinejoy-badge-audio">Hindi &amp; English</span><div id="playerServerGrid">'
      '<button class="server-chip" data-url="https://rozgarlelo.modiplay.xyz/player?id=123" data-server-index="0"><span class="server-name">Cineverse</span></button></div>',200)));
    await tester.pumpWidget(app(MayaCatalogDetailScreen(source:source,repository:repo,
      initialTitle:MayaCatalogTitle(uri:source,title:'Sample',year:'2026'))));
    await waitForCatalog(tester,find.byKey(const ValueKey('cinema_title_audio')));
    for(var i=0;i<60&&preparedSource==null;i++){
      await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:5)));
      await tester.pump(const Duration(milliseconds:50));
    }
    expect(preparedSource,'https://m1.multimovies.courses/movie/sample');
    expect(tester.widget<DropdownButton<String>>(find.byKey(const ValueKey('cinema_title_audio'))).value,'hi');
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
