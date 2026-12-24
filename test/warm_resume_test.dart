import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart' as app;
void main(){
 test('drag previews positions until one final target',(){
   final gesture=app.MayaSeekGesture();
   for(var i=0;i<100;i++){gesture.drag(i*1000.0);}
   expect(gesture.preview,const Duration(seconds:99));
   expect(gesture.finish(90000),const Duration(seconds:90));
   expect(gesture.preview,isNull);
 });
 test('normal foreground return only reuses a healthy active player',(){
   for(var m=0;m<32;m++){
     expect(app.mayaCanResumeBuffer(ordinaryReturn:m.isOdd,initialized:(m&2)!=0,
       failed:(m&4)!=0,active:(m&8)!=0,foreground:(m&16)!=0),m==27);
   }
 });
 test('network failures can retry, port numbers and denials cannot',(){
   expect(app.mayaRetrySeek(0,'SocketException: connection reset, port = 443'),isTrue);
   expect(app.mayaRetrySeek(0,'443'),isFalse);
   for(final code in [401,403,404,410,416,443]){
     expect(app.mayaRetrySeek(code,'connection reset'),isFalse);
   }
   expect(app.mayaRetrySeek(206,'decoder failed'),isFalse);
   expect(app.mayaRetrySeek(504,''),isTrue);
 });
}
