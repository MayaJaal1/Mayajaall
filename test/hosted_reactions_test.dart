import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart' as app;
void main(){
  test('repeat likes stay selected and switch only on dislike',(){
    var state=0;
    for(var i=0;i<100;i++){
      state=app.mayaVideoVote(state,1);
      expect(state,1);
    }
    expect(app.mayaVideoVote(state,-1),-1);
    expect(app.mayaVideoVote(-1,1),1);
  });
  test('referral changes do not create a second hosted reaction key',(){
    for(final t in ['first','second']){
      expect(app.MayaCommunityApi.videoKey('a123','https://www.mayajaal.online/v/a123?t=$t'),'maya_a123');
    }
  });
  test('legacy and community counts preserve prior likes and exclude views',(){
    final old={'views':20,'likes':3,'unlikes':2};
    final server={'likes':1,'dislikes':0,'reaction':1};
    expect(app.mayaHostedReactionState(server,old,liked:false,disliked:false),
      {'reaction':1,'likes':4,'dislikes':2});
    expect(app.mayaHostedReactionState(server,old,liked:true,disliked:false)['likes'],3);
    expect(app.mayaHostedReactionState({},old,liked:false,disliked:true)['reaction'],-1);
    expect(old['views'],20);
  });
}
