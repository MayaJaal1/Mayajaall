import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mayajaal/main.dart' as app;

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('screen is held only during visible foreground playback',(){
    for(var i=0;i<16;i++){
      expect(app.mayaHoldDisplay(playing:i.isOdd,visible:(i&2)!=0,resumed:(i&4)!=0,failed:(i&8)!=0),i==7);
    }
  });
  test('recent watches persist in order and repeated videos move to the front',()async{
    SharedPreferences.setMockInitialValues({});
    final p=await SharedPreferences.getInstance();
    Map<String,dynamic> row(String id,int t)=>{'id':id,'url':'https://www.mayajaal.online/v/$id','syncedAt':t};
    final rows=app.WatchHistory.mergeRecords([row('a',1),row('b',2),row('a',3)]);
    const key='watch_history_v2_user';
    await app.WatchHistory.persistHistory(p,key,rows);
    await p.reload();
    expect(app.WatchHistory.localRecords(p,key).map((r)=>r['id']),['a','b']);
    expect(app.WatchHistory.localRecords(p,'watch_history_v2_other'),isEmpty);
  });
}
