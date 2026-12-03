import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mayajaal/maya_td_json.dart';
import 'live_wait.dart';

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android loads the real TDLib JSON library and closes its client',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Checking local Telegram client'))));
    final client=await waitWithLiveFrames(tester,MayaTdJson.open(),timeout:const Duration(seconds:20));
    addTearDown(()=>client.close());
    final state=await waitWithLiveFrames(tester,client.request({'@type':'getAuthorizationState'}),
      timeout:const Duration(seconds:15));
    expect(state['@type'],'authorizationStateWaitTdlibParameters');
    await waitWithLiveFrames(tester,client.close(),timeout:const Duration(seconds:45));
  },timeout:const Timeout(Duration(minutes:2)));

  testWidgets('Android encrypted storage is persistent and isolated by account',(tester) async {
    await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Text('Checking secure session storage'))));
    const channel=MethodChannel('mayajaal/telegram_storage');
    Future<Map<dynamic,dynamic>?> config(String uid)=>channel.invokeMapMethod('sessionConfig',{'uid':uid});
    final a=await config('ci_telegram_fixture_a');
    final again=await config('ci_telegram_fixture_a');
    final b=await config('ci_telegram_fixture_b');
    expect(a,isNotNull);expect(again,isNotNull);expect(b,isNotNull);
    expect(a!['directory']==again!['directory'],isTrue);
    expect(a['key']==again['key'],isTrue);
    expect(a['directory']!=b!['directory'],isTrue);
    expect(a['key']!=b['key'],isTrue);
  });
}
