import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'maya_catalog_test.dart' show cinemaResponse;

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  final source=Uri.parse('https://nightflix.st/movie/1726');
  final previous=MayaCatalogRepository.renderDocument;
  tearDown(()=>MayaCatalogRepository.renderDocument=previous);
  test('a rendered provider does not depend on a preliminary failing HTTP request',() async {
    var http=0;
    MayaCatalogRepository.renderDocument=(uri) async=>'<main><h1>Iron Man</h1><p>2008</p><iframe src="https://vidzen.fun/movie/1726"></iframe></main>';
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async{http++;return cinemaResponse('Forbidden',403);}));
    expect((await repo.detail(source)).title.title,'Iron Man');expect(http,0);
  });
  test('concurrent details consumers share one in-flight public document read',() async {
    final pending=Completer<String>();var reads=0;
    MayaCatalogRepository.renderDocument=(uri){reads++;return pending.future;};
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>cinemaResponse('',403)));
    final a=repo.detail(source),b=repo.detail(source);
    pending.complete('<main><h1>Iron Man</h1><p>2008</p></main>');
    await Future.wait([a,b]);expect(reads,1);
  });
  test('background poster recovery never opens a rendered web page',() async {
    var reads=0;
    MayaCatalogRepository.renderDocument=(uri) async {reads++;return '<h1>Unexpected web view</h1>';};
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>cinemaResponse('Unavailable',503)));
    expect(await repo.backgroundPoster(Uri.parse('https://cinegram.tv/movie/123')),isEmpty);
    expect(await repo.backgroundPoster(source),isEmpty);
    expect(reads,0);
  });
  test('the known blocked source is not retried through a different client',() async {
    var reads=0;MayaCatalogRepository.renderDocument=(uri) async{reads++;return '<h1>Unreachable</h1>';};
    final repo=MayaCatalogRepository(persist:false,client:MockClient((_) async=>cinemaResponse('Access denied',403)));
    await expectLater(repo.detail(Uri.parse('https://ghostflix.st/movie/123')),throwsA(isA<MayaCatalogException>()));
    expect(reads,0);
  });
}
