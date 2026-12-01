import 'dart:async';
import 'package:flutter_test/flutter_test.dart';

/// Network preparation must leave Flutter producing frames, like the real
/// loading UI. A static test screen otherwise leaves native view attachment
/// and video-surface updates without the app's normal frame loop.
Future<T> waitWithLiveFrames<T>(WidgetTester tester,Future<T> future,{required Duration timeout}) async {
  late T value;
  Object? failure;
  StackTrace? trace;
  var done=false;
  unawaited(future.then<void>((result){value=result;done=true;},onError:(Object error,StackTrace stack){failure=error;trace=stack;done=true;}));
  final clock=Stopwatch()..start();
  while(!done){
    if(clock.elapsed>timeout)throw TimeoutException('Native preparation exceeded its limit.',timeout);
    await tester.pump(const Duration(milliseconds:100)).timeout(const Duration(seconds:15));
  }
  if(failure!=null)Error.throwWithStackTrace(failure!,trace!);
  return value;
}
