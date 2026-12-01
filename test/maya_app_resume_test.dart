import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mayajaal/maya_app_resume.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(()=>SharedPreferences.setMockInitialValues({}));
  test('last app destination survives a fresh read and stays account scoped',() async {
    await MayaAppResume.write('ajay',{'type':'player','source':'https://m1.multimovies.courses/series/demo/season/2/episode/3','title':'Demo','tab':0,'audio':'hi'});
    expect((await MayaAppResume.read('ajay'))?['audio'],'hi');
    expect(await MayaAppResume.read('other'),isNull);
  });
  test('corrupt state, local addresses and unsupported screen types are ignored',() async {
    final prefs=await SharedPreferences.getInstance();
    for(final raw in ['{broken','{"type":"camera"}','{"type":"player","source":"https://127.0.0.1/movie"}']){
      await prefs.setString(MayaAppResume.key('ajay'),raw);expect(await MayaAppResume.read('ajay'),isNull);
    }
  });
  testWidgets('returning from a child restores the parent destination without leaking across accounts',(tester) async {
    var owner='ajay';final observer=MayaResumeObserver(()=>owner)..enabled=true;
    final navigator=GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey:navigator,navigatorObservers:[observer],home:Builder(builder:(context){
      observer.track(ModalRoute.of(context)!,{'type':'title','source':'https://m1.multimovies.courses/movie/demo','title':'Demo'});
      return const Scaffold(body:Text('Parent'));
    })));
    navigator.currentState!.push(MaterialPageRoute<void>(builder:(context){
      observer.track(ModalRoute.of(context)!,{'type':'preview','source':'https://m1.multimovies.courses/movie/demo'});
      return const Scaffold(body:Text('Child'));
    }));
    await tester.pumpAndSettle();
    expect((await MayaAppResume.read('ajay'))?['type'],'preview');
    navigator.currentState!.pop();await tester.pumpAndSettle();
    expect((await MayaAppResume.read('ajay'))?['type'],'title');
    owner='other';observer.selectTab(4,null);await tester.pump();
    expect((await MayaAppResume.read('other'))?['type'],'tab');
    expect((await MayaAppResume.read('ajay'))?['type'],'title');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
