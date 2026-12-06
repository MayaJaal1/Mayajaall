import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_media.dart';

void main() {
  test('a saved download must be actual video bytes despite a video filename', () {
    for (final text in ['<html>Login required</html>', '{"error":"expired"}', '#EXTM3U\n#EXTINF:10,\npart.ts']) {
      expect(() => MayaCinemaProbe.downloadFormat(utf8.encode(text), uri:Uri.parse('https://cdn.example.com/movie.mp4')),
        throwsA(isA<MayaCinemaSourceException>()));
    }
  });
  test('actual MP4 and WebM headers determine the saved file format', () {
    expect(MayaCinemaProbe.downloadFormat([0,0,0,24,...ascii.encode('ftypisom')]), 'mp4');
    expect(MayaCinemaProbe.downloadFormat([0x1a,0x45,0xdf,0xa3,...ascii.encode('webm')]), 'webm');
  });
}
