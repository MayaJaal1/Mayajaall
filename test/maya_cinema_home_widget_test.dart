import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/main.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'maya_catalog_test.dart' show cinemaResponse,cinemaListing,cinemaCard;

void main(){
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  testWidgets('the orbit logo stays centered without the old side slogans',(tester) async {
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>cinemaResponse(cinemaListing([cinemaCard('first','First'),cinemaCard('second','Second')]),200)));
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(child:SizedBox(key:const ValueKey('hero'),width:360,height:210,child:MayaCinemaHero(active:false,repository:repo))))));
    await tester.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:20)));await tester.pump();
    expect(tester.getCenter(find.byKey(const ValueKey('home_orbit_logo'))),tester.getCenter(find.byKey(const ValueKey('hero'))));
    expect(find.text('Your\nStreaming\nUniverse'),findsNothing);expect(find.text('MOVIES\nWEB SERIES\nLIVE TV\n& MORE'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('red snake-light Play remains a user action',(tester) async {
    var clicks=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(child:MayaSnakePlayButton(onPressed:()=>clicks++)))));
    await tester.pump(const Duration(seconds:1));expect(clicks,0);
    final paints=tester.widgetList<CustomPaint>(find.byType(CustomPaint)).where((p)=>p.foregroundPainter is SnakeBorderPainter).toList();
    expect(paints,isNotEmpty);expect((paints.first.foregroundPainter as SnakeBorderPainter).color,AppThemes.kRed);
    await tester.tap(find.text('Play video'));await tester.pump();expect(clicks,1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
