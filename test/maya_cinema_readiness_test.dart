import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_cinema_readiness.dart';

void main() {
  testWidgets('decoder failure releases fallback even while setup is stuck', (
    tester,
  ) async {
    final setup = Completer<void>(), initialized = Completer<void>();
    final error = StateError('decoder failed');
    final pending = expectLater(
      MayaCinemaReadiness.wait(setup.future, initialized.future),
      throwsA(same(error)),
    );
    initialized.completeError(error);
    await tester.pump();
    await pending;
    setup.complete();
  });
  testWidgets('setup failure releases fallback without a decoder event', (
    tester,
  ) async {
    final setup = Completer<void>(), initialized = Completer<void>();
    final error = StateError('connection failed');
    final pending = expectLater(
      MayaCinemaReadiness.wait(setup.future, initialized.future),
      throwsA(same(error)),
    );
    setup.completeError(error);
    await tester.pump();
    await pending;
    initialized.complete();
  });
  testWidgets('setup and decoder readiness share one total deadline', (
    tester,
  ) async {
    final setup = Completer<void>(), initialized = Completer<void>();
    final pending = expectLater(
      MayaCinemaReadiness.wait(setup.future, initialized.future),
      throwsA(isA<TimeoutException>()),
    );
    await tester.pump(const Duration(seconds: 15));
    setup.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await pending;
    initialized.complete();
  });
}
