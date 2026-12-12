import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_media.dart';

void main() {
  test('HTTP media references use secure transport and preserve the URL', () {
    final url = mayaSecureMediaUri('http://media.example.com/film.mp4?part=2');
    expect(url?.scheme, 'https');
    expect(url?.host, 'media.example.com');
    expect(url?.port, 443);
    expect(url?.path, '/film.mp4');
    expect(url?.query, 'part=2');
    expect(mayaSecureMediaUri('https://media.example.com/film.m3u8'),
        Uri.parse('https://media.example.com/film.m3u8'));
  });
  test('HTTP credentials, local IPs, unusual ports and malformed URLs are rejected', () {
    for (final value in [
      'http://user:pass@media.example.com/film.mp4',
      'http://127.0.0.1/film.mp4',
      'http://device.local/film.mp4',
      'http://media.example.com:8080/film.mp4',
      'http://media.example.com/film.mp4#fragment',
      'ftp://media.example.com/film.mp4',
      'http: //media.example.com/film.mp4',
    ]) {
      expect(mayaSecureMediaUri(value), isNull, reason: value);
    }
  });
}
