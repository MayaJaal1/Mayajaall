import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_media.dart';
import 'package:mayajaal/maya_cinema_session.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  const context='native-context-one';
  final file=MayaCinemaMedia(url:Uri.parse('https://media.example.com/movie.mp4'),
    headers:const {MayaCinemaSession.mediaHeader:context},format:'mp4',duration:const Duration(minutes:90));
  tearDown(()=>TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
    .setMockMethodCallHandler(MayaCinemaSession.bridge,null));
  test('download verification reuses native playback context instead of a second HTTP connection',() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(MayaCinemaSession.bridge,(call) async {
        expect(call.method,'probe');expect(call.arguments,{'context':context,'url':file.url.toString()});
        return {'url':'https://media.example.com/verified.mp4','format':'mp4',
          'headers':{MayaCinemaSession.mediaHeader:context,'Referer':'https://player.example.com/'}};
      });
    final verified=await MayaCinemaSession.verifyMedia(file);
    expect(verified.downloadable,isTrue);expect(verified.duration,file.duration);
    expect(verified.headers[MayaCinemaSession.mediaHeader],context);
    expect(verified.url.path,'/verified.mp4');
  });
  test('a native streaming playlist is not relabeled as a downloadable MP4',() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(MayaCinemaSession.bridge,(call) async=>{
        'url':'https://media.example.com/master.m3u8','format':'hls',
        'headers':{MayaCinemaSession.mediaHeader:context}});
    expect((await MayaCinemaSession.verifyMedia(file)).downloadable,isFalse);
  });
  test('invalid native responses cannot discard context or return HTML as video',() async {
    for(final response in [
      {'url':'https://media.example.com/movie.mp4','format':'mp4','headers':<String,String>{}},
      {'url':'https://media.example.com/error','format':'html','headers':{MayaCinemaSession.mediaHeader:context}},
      {'url':'http://localhost/movie.mp4','format':'mp4','headers':{MayaCinemaSession.mediaHeader:context}},
    ]){
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MayaCinemaSession.bridge,(call) async=>response);
      await expectLater(MayaCinemaSession.verifyMedia(file),throwsA(isA<MayaCinemaSourceException>()));
    }
  });
}
