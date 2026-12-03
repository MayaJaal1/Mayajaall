// Device-only TDLib JSON transport. Never send login data to MayaJaal servers.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';

typedef _CreateC = Int32 Function();
typedef _CreateD = int Function();
typedef _SendC = Void Function(Int32, Pointer<Utf8>);
typedef _SendD = void Function(int, Pointer<Utf8>);
typedef _ReceiveC = Pointer<Utf8> Function(Double);
typedef _ReceiveD = Pointer<Utf8> Function(double);
typedef _ExecuteC = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _ExecuteD = Pointer<Utf8> Function(Pointer<Utf8>);

/// Exactly one receive loop per process. The worker owns all native calls.
/// No credential, raw response, or native error payload is logged.
class MayaTdJson {
  MayaTdJson._();
  static MayaTdJson? _active;
  static bool _unusable = false;
  final _inbox = ReceivePort();
  final _exits = ReceivePort();
  final _ready = Completer<void>();
  final _closed = Completer<void>();
  final _pending = <int, Completer<Map<String,dynamic>>>{};
  final _updates = StreamController<Map<String,dynamic>>.broadcast();
  SendPort? _worker;
  Isolate? _isolate;
  int _next = 0;
  bool _closing = false, _ended = false;
  Map<String,dynamic>? _authorization;
  Stream<Map<String,dynamic>> get updates => _updates.stream;
  Map<String,dynamic>? get authorizationState => _authorization == null
    ? null : Map<String,dynamic>.unmodifiable(_authorization!);

  static Future<MayaTdJson> open() async {
    if (!Platform.isAndroid || _active != null || _unusable) {
      throw StateError('Telegram client unavailable');
    }
    final client = MayaTdJson._();
    _active = client;
    client._inbox.listen(client._onEvent);
    client._exits.listen((_) => client._finish());
    // Attach error handler before spawning to avoid an unhandled early exit.
    unawaited(client._ready.future.catchError((Object _) {}));
    try {
      client._isolate = await Isolate.spawn(_tdWorker,client._inbox.sendPort,
        onExit:client._exits.sendPort,onError:client._exits.sendPort);
      await client._ready.future.timeout(const Duration(seconds:10));
      return client;
    } catch (_) {
      client._isolate?.kill(priority:Isolate.immediate);
      client._finish();
      throw StateError('Telegram native library unavailable');
    }
  }

  void _onEvent(dynamic event) {
    if (_ended) return;
    if (event is SendPort) {
      _worker=event;
      if (!_ready.isCompleted) _ready.complete();
      return;
    }
    if (event is! Map) { _finish(); return; }
    final response=Map<String,dynamic>.from(event);
    final type=response['@type'];
    if(type=='updateAuthorizationState' && response['authorization_state'] is Map) {
      _authorization=Map<String,dynamic>.from(response['authorization_state'] as Map);
    } else if(type is String && type.startsWith('authorizationState')) {
      _authorization=response;
    }
    if(_authorization?['@type']=='authorizationStateClosed'&&!_closed.isCompleted) {
      _closed.complete();
    }
    final extra=response['@extra'];
    if(extra is int) {
      final pending=_pending.remove(extra);
      if(pending!=null && !pending.isCompleted)pending.complete(response);
    } else if (!_updates.isClosed) {
      _updates.add(response);
    }
  }

  Future<Map<String,dynamic>> request(Map<String,dynamic> value,
      {Duration timeout=const Duration(seconds:30)}) async {
    if(_closing||_ended||_worker==null)throw StateError('Telegram client closed');
    return _send(value,timeout);
  }

  Future<Map<String,dynamic>> _send(Map<String,dynamic> value,Duration timeout) async {
    if(_pending.length>=16 || value['@type'] is! String)throw StateError('Telegram request unavailable');
    final id=++_next;
    final pending=Completer<Map<String,dynamic>>();
    _pending[id]=pending;
    try {
      _worker!.send({...value,'@extra':id});
      return await pending.future.timeout(timeout);
    } finally { _pending.remove(id); }
  }

  Future<void> close() async {
    if(_ended||_closing)return;
    _closing=true;
    try {
      if(_worker!=null&&!_closed.isCompleted) {
        await _send({'@type':'close'},const Duration(seconds:15));
        await _closed.future.timeout(const Duration(seconds:30));
      }
    } finally { _finish(); }
  }

  void _finish() {
    if(_ended)return;
    _ended=true;
    // After an abnormal shutdown native receive state is unknown. Do not
    // create a second receiver until the application process is restarted.
    if(!_closed.isCompleted && _worker!=null)_unusable=true;
    if(!_ready.isCompleted)_ready.completeError(StateError('Telegram client unavailable'));
    for(final pending in _pending.values) {
      if(!pending.isCompleted)pending.completeError(StateError('Telegram client closed'));
    }
    _pending.clear();
    _authorization=null;
    _isolate?.kill(priority:Isolate.immediate);
    _inbox.close();
    _exits.close();
    unawaited(_updates.close());
    if(identical(_active,this))_active=null;
  }
}

void _tdWorker(SendPort output) {
  try {
    final library=DynamicLibrary.open('libtdjson.so');
    final create=library.lookupFunction<_CreateC,_CreateD>('td_create_client_id');
    final send=library.lookupFunction<_SendC,_SendD>('td_send');
    final receive=library.lookupFunction<_ReceiveC,_ReceiveD>('td_receive');
    final execute=library.lookupFunction<_ExecuteC,_ExecuteD>('td_execute');
    final setting='{"@type":"setLogVerbosityLevel","new_verbosity_level":0}'.toNativeUtf8();
    try { execute(setting); } finally { malloc.free(setting); }
    final client=create();
    if(client<=0)throw StateError('Native client unavailable');
    void transmit(Map value) {
      final data=jsonEncode(value).toNativeUtf8();
      try { send(client,data); } finally { malloc.free(data); }
    }
    final commands=ReceivePort();
    bool stopped=false;
    commands.listen((dynamic message) {
      if(stopped)return;
      try { if(message is Map)transmit(message); }
      catch (_) { stopped=true;output.send('unavailable'); }
    });
    output.send(commands.sendPort);
    transmit({'@type':'getAuthorizationState'});
    void poll() {
      if(stopped)return;
      try {
        final pointer=receive(0.02);
        if(pointer.address!=0) {
          final value=jsonDecode(pointer.toDartString());
          if(value is Map&&value['@client_id']==client) {
            output.send(value);
            final state=value['authorization_state'];
            if(value['@type']=='updateAuthorizationState'&&state is Map&&
                state['@type']=='authorizationStateClosed') {
              stopped=true;return;
            }
          }
        }
        Timer(const Duration(milliseconds:1),poll);
      } catch (_) { stopped=true;output.send('unavailable'); }
    }
    poll();
  } catch (_) { output.send('unavailable'); }
}
