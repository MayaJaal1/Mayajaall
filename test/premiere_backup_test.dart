import 'package:flutter_test/flutter_test.dart';
import '../lib/main.dart' show mayaPremiereBackup;

void main(){
  final current=<String,dynamic>{'id':'a','languages':['Hindi'],'quality':'720p','title':'10bit'};
  final other=<String,dynamic>{...current,'id':'b','quality':'480p','title':'AVC'};
  test('select a compatible alternative without changing language',(){
    expect(mayaPremiereBackup([current,{...current,'id':'c'},other],'a'),other);
    for(final change in <Map<String,dynamic>>[
      {'quality':'1080p'}, {'languages':['English']}, {'draft':true},
      {'playbackAvailable':false}, {'id':'a'}, {'languages':[]}
    ]){
      expect(mayaPremiereBackup([current,{...other,...change}],'a'),isNull);
    }
  });
}
