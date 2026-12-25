import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_join_requests.dart';

void main(){
  testWidgets('request identity stays visible when the Telegram photo is unavailable',(tester)async{
    final downloads=<int>[];
    await tester.pumpWidget(MaterialApp(home:MayaJoinRequests(
      chatId:-55,title:'Team',active:()=>true,changes:const Stream.empty(),auth:const Stream.empty(),
      request:(method,args)async{
        if(method=='getChatJoinRequests')return {'total_count':1,'requests':[{'user_id':12}]};
        if(method=='getUser')return {'id':12,'first_name':'Arun','usernames':{'active_usernames':['arun']},'profile_photo':{'small':{'id':17}}};
        if(method=='downloadFile')downloads.add(args['file_id'] as int);
        return {'@type':'error'};
      })));
    await tester.pumpAndSettle();
    expect(downloads,[17]);
    expect(find.text('@arun'),findsOneWidget);
    expect(find.text('A'),findsOneWidget);
    expect(find.text('Accept'),findsOneWidget);
  });
  test('pending badge respects reviewer rights and clears after approval',(){
    const pending={'total_count':4};
    expect(mayaPendingCount(pending,allowed:true),4);
    expect(mayaPendingCount(pending,allowed:false),0);
    for(final data in [null,{'total_count':0},{'total_count':-1},{'total_count':'4'}]){
      expect(mayaPendingCount(data,allowed:true),0);
    }
  });
  testWidgets('individual and all approvals stay scoped and require confirmed Telegram responses',(tester)async{
    final ids=[12,13,14];
    final mutations=<String>[];
    await tester.pumpWidget(MaterialApp(home:MayaJoinRequests(
      chatId:-55,title:'Team',active:()=>true,changes:const Stream.empty(),auth:const Stream.empty(),
      request:(method,args)async{
        if(method=='getUser')return {'id':args['user_id'],'first_name':'Person ${args["user_id"]}'};
        expect(args['chat_id'],-55);
        if(method=='getChatJoinRequests'){
          final more=args['offset_request']!=null;
          return {'total_count':ids.length,'requests':[for(final id in ids.skip(more?1:0).take(1)){'@type':'chatJoinRequest','user_id':id}]};
        }
        mutations.add(method);
        expect(args['approve'],true);
        if(method=='processChatJoinRequest'){expect(args['user_id'],13);ids.remove(13);}
        else{expect(args['invite_link'],'');ids.clear();}
        return {'@type':'ok'};
      })));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load more'));await tester.pumpAndSettle();
    await tester.tap(find.descendant(of:find.byKey(const ValueKey(13)),matching:find.text('Accept')));
    await tester.pumpAndSettle();
    expect(ids,[12,14]);
    await tester.tap(find.text('Accept all'));await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));await tester.pumpAndSettle();
    expect(mutations,['processChatJoinRequest']);
    await tester.tap(find.text('Accept all'));await tester.pumpAndSettle();
    await tester.tap(find.text('Accept all').last);await tester.pumpAndSettle();
    expect(mutations,['processChatJoinRequest','processChatJoinRequests']);
    expect(find.text('No pending requests'),findsOneWidget);
  });
  testWidgets('denied requests disable all actions',(tester)async{
    await tester.pumpWidget(MaterialApp(home:MayaJoinRequests(
      chatId:-1,title:'Group',active:()=>true,changes:const Stream.empty(),auth:const Stream.empty(),
      request:(method,args)async=>throw StateError('denied'))));
    await tester.pumpAndSettle();
    expect(find.textContaining('admin permissions'),findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,isNull);
  });
}
