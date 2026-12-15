import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_media.dart';

void main() {
  final url = Uri.https('example.com','/movie');
  test('file sizes stay in MB and only a known bitrate can estimate HLS', () {
    expect(MayaCinemaMedia(url:url,format:'mp4',fileSizeBytes:1572864000).sizeInMB(),'1500.0 MB');
    final hls = MayaCinemaMedia(url:url,format:'hls',fileSizeBytes:1736,duration:const Duration(seconds:20));
    expect(hls.sizeInMB(),isEmpty);
    expect(hls.sizeInMB(bitrate:4194304),'≈ 10.0 MB');
  });
}
