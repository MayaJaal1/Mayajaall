import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'maya_catalog_test.dart' show cinemaResponse,cinemaListing,cinemaCard;

String batch({int offset=0,int count=12,int total=49,int? nextOffset,String? next,bool complete=true,bool series=false,String prefix='Film'})=>
  '<main data-maya-catalog="1" data-maya-offset="$offset" data-maya-total-cards="$total" data-maya-complete="${complete?1:0}" ${nextOffset==null?'':'data-maya-next-offset="$nextOffset"'}>'+List.generate(count,(i)=>
    '<a href="/${series?'tv':'movie'}/${100+offset+i}"><img alt="$prefix ${offset+i}" src="https://image.tmdb.org/${offset+i}.jpg"><h3>$prefix ${offset+i} </h3><span>2026</span></a>').join()+
  (count==0?'No results':'')+(next==null?'':'<a rel="next" href="$next">Next</a>')+'</main>';

void main(){
  final first=Uri.parse('https://7reels.cc/movies?sort=recent&page=1');
  test('all 49 cards resume before following the actual source page nine',() async {
    final catalog=MayaRenderedCatalog();final calls=<String>[];final ids=<String>[];
    Future<String> read(Uri uri,int offset) async {
      calls.add('${uri.queryParameters['page']}:$offset');
      if(uri.queryParameters['page']=='9')return batch(count:1,total:1);
      return batch(offset:offset,count:offset==48?1:12,nextOffset:offset<48?offset+12:null,next:offset==48?'?sort=recent&page=9':null);
    }
    for(var page=1;page<=5;page++){
      final result=await catalog.read(first:first,page:page,kind:MayaCatalogKind.movies,read:read);
      ids.addAll(result.items.map((e)=>e.uri.toString()));expect(result.nextPage,page+1);
    }
    expect(ids.length,49);expect(ids.toSet().length,49);
    expect((await catalog.read(first:first,page:6,kind:MayaCatalogKind.movies,read:read)).nextPage,isNull);
    expect(calls,['1:0','1:12','1:24','1:36','1:48','9:0']);
    expect((await catalog.read(first:first,page:7,kind:MayaCatalogKind.movies,read:read)).items,isEmpty);
    expect(calls.length,6);
  });
  test('external, changed-filter and backward next links are rejected',() async {
    for(final next in ['https://other.example/movies?sort=recent&page=9','?sort=popular&page=9','?sort=recent&page=1']){
      await expectLater(MayaRenderedCatalog().read(first:first,page:1,kind:MayaCatalogKind.movies,read:(_,__)async=>batch(count:1,total:1,next:next)),throwsA(isA<MayaCatalogException>()));
    }
  });
  test('an interrupted read and a repeated offset stay retryable',() async {
    for(final html in [batch(complete:false),batch(nextOffset:0)]){
      final catalog=MayaRenderedCatalog();
      await expectLater(catalog.read(first:first,page:1,kind:MayaCatalogKind.movies,read:(_,__)async=>html),throwsA(isA<MayaCatalogException>()));
      expect((await catalog.read(first:first,page:1,kind:MayaCatalogKind.movies,read:(_,__)async=>batch(count:1,total:1))).items.length,1);
    }
  });
  test('searches have independent cursors and a missing cursor never guesses a page',() async {
    final catalog=MayaRenderedCatalog();var calls=0;
    Future<String> read(Uri uri,int offset)async{calls++;return batch(offset:offset,count:1,total:2,nextOffset:offset==0?1:null,prefix:uri.queryParameters['q']!);}
    final a=Uri.parse('https://7reels.cc/search?q=alpha'),b=Uri.parse('https://7reels.cc/search?q=beta');
    await catalog.read(first:a,page:1,kind:MayaCatalogKind.movies,read:read);
    await catalog.read(first:b,page:1,kind:MayaCatalogKind.movies,read:read);
    expect((await catalog.read(first:a,page:2,kind:MayaCatalogKind.movies,read:read)).items.single.title,'alpha 1');
    expect((await catalog.read(first:b,page:2,kind:MayaCatalogKind.movies,read:read)).items.single.title,'beta 1');
    await expectLater(catalog.read(first:first,page:2,kind:MayaCatalogKind.movies,read:read),throwsA(isA<MayaCatalogException>()));
    expect(calls,4);
  });
  test('repository loads movies and series beyond the first batch without preliminary HTTP',() async {
    final old=MayaCatalogRepository.renderCatalog,doc=MayaCatalogRepository.renderDocument;
    addTearDown((){MayaCatalogRepository.renderCatalog=old;MayaCatalogRepository.renderDocument=doc;});
    final calls=<String>[];var http7=0;
    MayaCatalogRepository.renderDocument=(_)async=>throw const MayaCatalogException('Fixture unavailable');
    MayaCatalogRepository.renderCatalog=(uri,offset)async {
      expect(uri.queryParameters['sort'],'recent');expect(uri.queryParameters['page'],'1');
      calls.add('${uri.path}:$offset');return batch(offset:offset,count:1,total:2,nextOffset:offset==0?1:null,series:uri.path=='/series');
    };
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,client:MockClient((request)async {
      if(request.url.host=='7reels.cc')http7++;
      return cinemaResponse('Unavailable',403);
    }));
    final initial=await repo.watchPage().last;
    expect(initial.items.map((e)=>e.kind).toSet(),{MayaCatalogKind.movies,MayaCatalogKind.series});expect(initial.nextPage,2);
    final more=await repo.page(page:2);
    expect(more.items.length,2);expect(more.items.every((e)=>e.uri.path.endsWith('/101')),isTrue);expect(more.nextPage,isNull);
    expect(http7,0);expect(calls,['/movies:0','/series:0','/movies:1','/series:1']);
  });
  test('a slow DOM batch can arrive after eleven seconds while cached titles stay visible',() async {
    final old=MayaCatalogRepository.renderCatalog,doc=MayaCatalogRepository.renderDocument;
    addTearDown((){MayaCatalogRepository.renderCatalog=old;MayaCatalogRepository.renderDocument=doc;});
    MayaCatalogRepository.renderDocument=(_)async=>throw const MayaCatalogException('Fixture unavailable');
    MayaCatalogRepository.renderCatalog=(uri,offset)async=>batch(count:1,total:1,series:uri.path=='/series');
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,client:MockClient((request) async=>
      request.url.host==MayaCatalogSource.base.host?cinemaResponse(cinemaListing([cinemaCard('instant','Instant cached title')]),200):cinemaResponse('Unavailable',403)));
    await repo.watchPage().last;
    // Keep the repository, stream subscriptions and delayed futures in the
    // same real async zone. The hydrated Future was created outside FakeAsync.
    final started=Completer<void>();
    final release=Completer<void>();
    MayaCatalogRepository.renderCatalog=(uri,offset)async {
      if(!started.isCompleted)started.complete();
      await release.future;
      return batch(count:1,total:1,series:uri.path=='/series',prefix:'Delayed result');
    };
    final snapshots=<MayaCatalogPage>[];
    final firstSnapshot=Completer<void>();
    final done=Completer<void>();
    final subscription=repo.watchPage(force:true).listen((snapshot){
      snapshots.add(snapshot);
      if(!firstSnapshot.isCompleted)firstSnapshot.complete();
    },onError:(Object error,StackTrace stack){
      if(!done.isCompleted)done.completeError(error,stack);
    },onDone:(){if(!done.isCompleted)done.complete();});
    try {
      await firstSnapshot.future.timeout(const Duration(seconds:3));
      expect(snapshots.first.items.any((e)=>e.title=='Instant cached title'),isTrue);
      await started.future.timeout(const Duration(seconds:3));
      await Future<void>.delayed(const Duration(seconds:12));
      expect(snapshots.last.items.any((e)=>e.title.startsWith('Delayed result')),isFalse);
      release.complete();
      await done.future.timeout(const Duration(seconds:5));
      expect(snapshots.last.items.where((e)=>e.title.startsWith('Delayed result')).length,2);
    } finally {
      if(!release.isCompleted)release.complete();
      await subscription.cancel();
    }
  });
  test('rendered catalogs skip preliminary HTTP and a denied source is not retried in DOM',() async {
    final old=MayaCatalogRepository.renderCatalog,doc=MayaCatalogRepository.renderDocument;
    addTearDown((){MayaCatalogRepository.renderCatalog=old;MayaCatalogRepository.renderDocument=doc;});
    var nightHttp=0;final documents=<String>[];MayaCatalogRepository.renderCatalog=null;
    MayaCatalogRepository.renderDocument=(uri)async {
      documents.add(uri.host);
      if(uri.host=='nightflix.st')return '<main><a href="/movie/1726"><img alt="Iron Man" src="https://image.tmdb.org/iron.jpg"><h3>Iron Man </h3><span>2008</span></a></main>';
      throw const MayaCatalogException('Fixture unavailable');
    };
    final repo=MayaCatalogRepository(persist:false,includeAdditionalSources:true,client:MockClient((request) async{if(request.url.host=='nightflix.st')nightHttp++;return cinemaResponse('Unavailable',403);}));
    expect((await repo.watchPage().last).items.single.title,'Iron Man');expect(nightHttp,0);expect(documents, isNot(contains('ghostflix.st')));
  });

  test('concurrent shelves share one catalog read without corrupting the next cursor',() async {
    final paging=MayaRenderedCatalog(),pending=Completer<String>();var reads=0;
    Future<String> read(Uri _,int offset){reads++;return pending.future;}
    final a=paging.read(first:first,page:1,kind:MayaCatalogKind.all,read:read);
    final b=paging.read(first:first,page:1,kind:MayaCatalogKind.movies,read:read);
    pending.complete(batch(count:1,total:2,nextOffset:1));
    expect((await a.timeout(const Duration(seconds:1))).nextPage,2);expect((await b).items.length,1);expect(reads,1);
    expect((await paging.read(first:first,page:2,kind:MayaCatalogKind.movies,read:(_,offset)async=>batch(offset:offset,count:1,total:2))).nextPage,isNull);
  });
  test('a real empty catalog terminates without a fabricated next page',() async {
    final result=await MayaRenderedCatalog().read(first:first,page:1,kind:MayaCatalogKind.movies,read:(_,__)async=>batch(count:0,total:0));
    expect(result.items,isEmpty);expect(result.nextPage,isNull);
  });

}
