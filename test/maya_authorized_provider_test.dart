import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_authorized_provider.dart';
import 'package:mayajaal/maya_cinema_media.dart';

void main() {
  final now = DateTime.utc(2026, 12, 12);
  final valid = <String,dynamic>{
    'authorized':true,'drm':false,'format':'hls',
    'url':'https://media.example.org/public/video.m3u8',
    'expiresAt':now.add(const Duration(minutes:5)).toIso8601String(),
  };
  MayaAuthorizedProvider provider(Map<String,dynamic> data) =>
    MayaAuthorizedProvider(mediaHosts:{'media.example.org'},
      fetchPlayback: (_) async => data, clock:()=>now);

  test('accepts an explicitly authorized, unexpired HLS URL', () async {
    final media = await provider(valid).resolve('asset_01');
    expect(media.url.host,'media.example.org');
    expect(media.format,'hls');
    expect(media.headers,isEmpty);
  });
  test('rejects DRM, unauthorized, expired and unapproved origins', () async {
    for(final change in [
      {'authorized':false},
      {'drm':true},
      {'expiresAt':now.toIso8601String()},
      {'url':'http://media.example.org/video.m3u8'},
      {'url':'https://other.example.org/video.m3u8'},
      {'url':'https://name:password@media.example.org/video.m3u8'},
      {'format':'unknown'},
    ]) {
      await expectLater(provider({...valid,...change}).resolve('asset_01'),
        throwsA(isA<MayaCinemaSourceException>()));
    }
  });
  test('invalid asset identifier does not call provider', () async {
    var called=false;
    final adapter=MayaAuthorizedProvider(mediaHosts:{'media.example.org'},
      fetchPlayback: (_) async {called=true;return valid;},clock:()=>now);
    await expectLater(adapter.resolve('../invalid'),throwsA(isA<MayaCinemaSourceException>()));
    expect(called,isFalse);
  });

  test('verified provider accepts a real HLS manifest prefix', () async {
    final client = MockClient((_) async => http.Response(
      '#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\nsegment.ts\n', 200));
    final result = await provider(valid).resolveVerified('asset_01', client:client);
    expect(result.format,'hls');
    client.close();
  });

  test('provider probe refuses HTML and redirects outside approved origins', () async {
    for (final redirect in [false,true]) {
      var requests=0;
      final client=MockClient((_) async {
        requests++;
        return redirect ? http.Response('',302,headers:{'location':'https://other.example.org/video.m3u8'})
          : http.Response('<html>Unavailable</html>',200);
      });
      await expectLater(provider(valid).resolveVerified('asset_01',client:client),
        throwsA(isA<MayaCinemaSourceException>()));
      expect(requests,1);
      client.close();
    }
  });

  test('provider transport errors do not disclose request credentials', () async {
    final adapter=MayaAuthorizedProvider(mediaHosts:{'media.example.org'},
      fetchPlayback: (_) async => throw StateError('secret-token'),clock:()=>now);
    await expectLater(adapter.resolve('asset_01'),
      throwsA(isA<MayaCinemaSourceException>().having((e)=>e.message,'message',
        isNot(contains('secret-token')))));
  });
}
