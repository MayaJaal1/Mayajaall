import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_browser.dart';

void main(){
  test('platform listings retain the selected filter across movie pages',()async{
    final calls=<Uri>[];
    final repo=SevenPlatformRepository('Amazon Prime Video',series:false,
      resolve:(name,{required bool series})async{
        expect(name,'Amazon Prime Video');
        expect(series,isFalse);
        return '123';
      },
      document:(uri)async{
        calls.add(uri);
        return '<a href="/movie/111"><img alt="Sample" src="/poster.jpg"></a>'
            '<a href="/tv/222"><img alt="Other" src="/show.jpg"></a><a rel="next"></a>';
      });
    final page=await repo.watchPage().single;
    expect(page.items.single.title,'Sample');
    await repo.page(page:page.nextPage!);
    expect(calls.map((u)=>u.queryParameters['page']),['1','2']);
    expect(calls.every((u)=>u.path=='/movies'&&u.queryParameters['provider']=='123'),isTrue);
  });
  test('unresolved filter never falls back to popular titles',()async{
    final repo=SevenPlatformRepository('Unknown',series:true,
      resolve:(_,{required bool series})async=>'ALL',document:(_)async=>fail('unfiltered page'));
    await expectLater(repo.page(),throwsA(anything));
  });
}
