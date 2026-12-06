import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_ads.dart';
import 'package:mayajaal/maya_playback_health.dart';
import 'package:mayajaal/maya_surface_theme.dart';

void main() {
  test(
    'playback ad thresholds use the requested seconds and minutes exactly once',
    () {
      final schedule = MayaVideoAdSchedule();
      var previous = 0;
      for (final target in [
        10,
        60,
        300,
        900,
        1800,
        3600,
        7200,
        14400,
        18000,
        30000,
      ]) {
        expect(schedule.add((target - previous) * 1000 - 1), isNull);
        expect(schedule.add(1), target);
        expect(schedule.add(0), isNull);
        previous = target;
      }
      expect(schedule.add(3600000), isNull);
    },
  );
  test(
    'temporary playback failures expire and old successful probes stop claiming readiness',
    () {
      final now = DateTime(2026, 12, 3);
      expect(MayaPlaybackEvidence(true, now).rank(now), 2);
      expect(MayaPlaybackEvidence(true, now, prepared: true).rank(now), 1);
      expect(
        MayaPlaybackEvidence(
          true,
          now,
          prepared: true,
        ).rank(now.add(const Duration(minutes: 31))),
        0,
      );
      expect(MayaPlaybackEvidence(false, now).rank(now), -1);
      expect(
        MayaPlaybackEvidence(
          false,
          now,
        ).rank(now.add(const Duration(minutes: 11))),
        0,
      );
      expect(
        MayaPlaybackEvidence(true, now).rank(now.add(const Duration(days: 3))),
        0,
      );
      expect(
        MayaPlaybackEvidence(
          true,
          now.add(const Duration(minutes: 1)),
        ).rank(now),
        0,
      );
    },
  );
  test(
    'signed-in surfaces retain the selected accent across menus and sheets',
    () {
      const accent = Color(0xffb388ff),
          bg = Color(0xff070a08),
          surface = Color(0xff0e1511),
          border = Color(0xff1b281f);
      final theme = MayaSurfaceTheme.apply(
        ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(primary: accent),
        ),
        background: bg,
        surface: surface,
        border: border,
      );
      expect(theme.bottomSheetTheme.modalBackgroundColor, surface);
      expect(theme.popupMenuTheme.color, surface);
      expect(theme.snackBarTheme.actionTextColor, accent);
      expect(theme.navigationBarTheme.backgroundColor, bg);
      expect(theme.textButtonTheme.style?.foregroundColor?.resolve({}), accent);
    },
  );
  test('Telegram theme is origin-scoped and cosmetic only', () {
    final js = mayaTelegramThemeScript(const Color(0xff00e676));
    expect(js, contains("location.origin!=='https://web.telegram.org'"));
    expect(js, contains('#00e676'));
    expect(js, contains('color-scheme:dark'));
    for (final forbidden in [
      'localStorage',
      'sessionStorage',
      'cookie',
      'password',
      'fetch(',
      'click(',
    ])
      expect(js, isNot(contains(forbidden)));
  });
}
