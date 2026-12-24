import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/premiere_adaptation.dart';

void main(){
  Map<String,dynamic> row(String id,int size)=>{'id':id,'size':size,'quality':id,'languages':['Hindi'],'premiereGroup':'g','editionEpisode':'1','duration':600};
  final low=row('360p',100), high=row('720p',200);
  late PremiereAdaptation a;
  setUp(()=>a=PremiereAdaptation());
  String? tick(int now,int buffered,{bool stall=false,List<Map<String,dynamic>>? rows})=>
      a.sample(now:now,position:stall?10000:now,bufferedEnd:buffered,buffering:stall,speed:1,
          currentId:stall?'720p':'360p',rows:rows??[low,high]);
  test('sustained download headroom upgrades, a seek does not',(){
    expect(tick(0,2000),isNull);
    expect(tick(12000,45000),isNull);
    for(var i=16000;i<28000;i+=1000){expect(tick(i,i*4),isNull);}
    expect(tick(28000,112000),'720p');
  });
  test('short starvation ignored, sustained stall falls back and cools down',(){
    expect(tick(0,10000,stall:true),isNull);
    expect(tick(3000,10000,stall:true),isNull);
    expect(tick(3500,10000,stall:true),'360p');
    expect(tick(8500,10000,stall:true),isNull);
  });
  test('no cross-language, cross-episode or unavailable switch',(){
    for(final patch in [{'languages':['Tamil']},{'editionEpisode':'2'},{'premiereGroup':'g2'},{'duration':300},{'playbackAvailable':false}]){
      a=PremiereAdaptation();
      final rows=[{...low,...patch},high];
      tick(0,10000,stall:true,rows:rows);
      expect(tick(4000,10000,stall:true,rows:rows),isNull);
    }
  });
}
