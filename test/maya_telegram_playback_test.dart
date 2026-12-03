import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_telegram_playback.dart';

Map<String,dynamic> approval()=>{'success':true,'playback':<String,dynamic>{
  'id':'owned_fixture_1','chatId':-1001234,'supergroupId':1234,'messageId':12,
  'size':1000,'fileUniqueId':'fixture_identity','mimeType':'video/mp4',
  'title':'Original test clip','sourceFingerprint':List.filled(64,'a').join(),
}};

void main() {
  test('HTTP range parsing handles large positions, suffix and invalid ranges',(){
    const size=5*1024*1024*1024;
    final full=MayaTelegramByteRange.parse(null,size)!;
    expect(full.start,0);expect(full.length,size);expect(full.partial,isFalse);
    final seek=MayaTelegramByteRange.parse('bytes=4294967296-',size)!;
    expect(seek.start,4294967296);expect(seek.end,size-1);
    final suffix=MayaTelegramByteRange.parse('bytes=-500',1000)!;
    expect(suffix.start,500);expect(suffix.length,500);
    expect(MayaTelegramByteRange.parse('bytes=100-10000',1000)!.end,999);
    for(final header in ['bytes=1000-','bytes=-0','bytes=4-3','bytes=0-4,8-9','items=0-1','bytes=-']) {
      expect(MayaTelegramByteRange.parse(header,1000),isNull);
    }
  });
  test('descriptor rejects mismatched chat identity, file type, size and revision',(){
    final data=approval();
    final row=MayaTelegramPlaybackDescriptor.parse(data,'owned_fixture_1');
    expect(row.chatId,-1001234);expect(row.postId,12);
    expect(()=>MayaTelegramPlaybackDescriptor.parse(data,'other'),throwsStateError);
    for(final patch in <Map<String,dynamic>>[
      {'chatId':-1004321},{'size':0},{'size':6*1024*1024*1024},{'mimeType':'text/html'},
      {'fileUniqueId':''},{'sourceFingerprint':'invalid'},{'messageId':-1},
    ]){
      final invalid=approval();
      (invalid['playback'] as Map).addAll(patch);
      expect(()=>MayaTelegramPlaybackDescriptor.parse(invalid,'owned_fixture_1'),throwsStateError);
    }
  });
}
