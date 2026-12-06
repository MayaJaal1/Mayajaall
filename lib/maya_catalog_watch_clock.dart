/// Counts advancing foreground playback, excluding stalled ticks and seeks.
class MayaCatalogWatchClock {
  int watchedMilliseconds = 0;
  int? _lastTick;
  Duration? _lastPosition;
  bool get qualified => watchedMilliseconds >= 10000;
  void reset() { watchedMilliseconds = 0; _lastTick = null; _lastPosition = null; }
  void tick({required int nowMilliseconds, required Duration position,
      required bool playing, required bool eligible}) {
    final lastTick = _lastTick, lastPosition = _lastPosition;
    _lastTick = nowMilliseconds;
    _lastPosition = playing && eligible ? position : null;
    if (!playing || !eligible || lastTick == null || lastPosition == null) return;
    final wall = nowMilliseconds - lastTick;
    final advance = (position - lastPosition).inMilliseconds;
    if (wall <= 0 || wall > 2500 || advance <= 0 || advance > wall * 3) return;
    watchedMilliseconds += advance < wall ? advance : wall;
  }
}
