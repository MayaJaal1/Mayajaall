import 'dart:async';

/// Source setup and the decoder event share one deadline. Either failure must
/// release the next mirror immediately, even if the other operation is stuck.
class MayaCinemaReadiness {
  static Future<void> wait(
    Future<dynamic> setup,
    Future<void> initialized, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    await Future.wait<dynamic>([
      setup,
      initialized,
    ], eagerError: true).timeout(timeout);
  }
}
