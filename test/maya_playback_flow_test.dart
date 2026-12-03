import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_media.dart';
import 'package:mayajaal/maya_ads.dart';

void main() {
  Map<String, dynamic> event({String url = 'https://media.example.com/master.m3u8'}) => {
    'url': url, 'duration': 5421.25, 'format': 'hls', 'drm': false,
    'headers': {'Cookie': 'private', 'Authorization': 'private',
      'Origin': 'https://player.example.com',
      'Referer': 'https://player.example.com/embed?id=secret', 'User-Agent': 'Maya test'},
  };

  test('preview unlocks after ten visible ticks and stays locked in background', () {
    final clock = MayaPreviewClock();
    for (var i = 0; i < 60; i++) { clock.tick(visible: false); }
    expect(clock.remaining, 10);
    for (var i = 0; i < 9; i++) { clock.tick(visible: true); }
    expect(clock.ready, isFalse);
    clock.tick(visible: true);
    expect(clock.ready, isTrue);
    clock.tick(visible: true);
    expect(clock.remaining, 0);
    clock.reset();
    expect(clock.ready, isFalse);
    expect(clock.remaining, 10);
  });

  test('native handoff keeps only safe request headers and does not export credentials', () {
    final media = MayaCinemaMedia.fromEvent(event())!;
    expect(media.url.path, '/master.m3u8');
    expect(media.duration, const Duration(milliseconds: 5421250));
    expect(media.headers, {
      'Origin': 'https://player.example.com', 'Referer': 'https://player.example.com/embed', 'User-Agent': 'Maya test',
    });
  });
  test('embed pages, blob URLs, ads, private hosts and protected media are rejected', () {
    for (final url in ['blob:https://player.example.com/video', 'https://127.0.0.1/a.m3u8',
      'http://media.example.com/a.m3u8', 'https://localhost/a.m3u8', 'https://x.local/a.m3u8',
      'https://user:pass@media.example.com/a.m3u8', 'https://media.example.com/ads/preroll.m3u8']) {
      expect(MayaCinemaMedia.fromEvent(event(url: url)), isNull, reason: url);
    }
    expect(MayaCinemaMedia.fromEvent({...event(), 'format': '', 'url': 'https://player.example.com/embed/1'}), isNull);
    expect(MayaCinemaMedia.fromEvent({...event(), 'drm': true}), isNull);
    expect(MayaCinemaMedia.fromEvent({...event(), 'duration': 30}), isNull);
    expect(MayaCinemaMedia.fromEvent({...event(), 'duration': double.infinity}), isNull);
  });
  test('header injection is discarded', () {
    final media = MayaCinemaMedia.fromEvent({...event(), 'headers': {
      'User-Agent': 'bad\r\nInjected: x', 'Referer': 'https://localhost/',
      'Origin': 'https://safe.example.com', 'X-Secret': 'private',
    }})!;
    expect(media.headers, {'Origin': 'https://safe.example.com'});
  });
  test('extensionless HLS retains the observed format for native playback', () {
    final media = MayaCinemaMedia.fromEvent(event(url: 'https://media.example.com/playlist?id=example'))!;
    expect(media.format, 'hls');
    expect(media.url.path, '/playlist');
  });
  test('ad breaks follow foreground watch time once each, independent of seeks', () {
    final schedule = MayaVideoAdSchedule();
    expect(schedule.add(0), isNull);
    expect(schedule.add(-100), isNull);
    expect(schedule.add(9999), isNull);
    expect(schedule.add(1), 10);
    expect(schedule.add(1), isNull);
    expect(schedule.add(49999), 60);
    expect(schedule.add(240000), 300);
    expect(schedule.add(600000), 900);
    expect(schedule.add(900000), 1800);
    expect(schedule.add(1800000), 3600);
    expect(schedule.add(3600000), 7200);
    expect(schedule.add(7200000), 14400);
    expect(schedule.add(3600000), 18000);
    expect(schedule.add(12000000), 30000);
    expect(schedule.add(1), isNull);
  });
}
