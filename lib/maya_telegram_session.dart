// Account-scoped Telegram client. Credentials remain device-local.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'maya_td_json.dart';
import 'maya_telegram_cinema_auth.dart';

class MayaTelegramSession {
  MayaTelegramSession._(this.client,this.directory) : auth=TelegramCinemaAuth(client.request);
  final MayaTdJson client;
  final Directory directory;
  final TelegramCinemaAuth auth;
  StreamSubscription<Map<String,dynamic>>? _subscription;
  static const _storage=MethodChannel('mayajaal/telegram_storage');

  static Future<MayaTelegramSession> openForAccount(String uid) async {
    const apiId=int.fromEnvironment('TELEGRAM_API_ID');
    const apiHash=String.fromEnvironment('TELEGRAM_API_HASH');
    if(!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(uid)||apiId<=0||
        !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(apiHash)) {
      throw StateError('Telegram connection is not configured for this build');
    }
    final config=await _storage.invokeMapMethod<String,dynamic>('sessionConfig',{'uid':uid});
    if(config==null||config['directory'] is! String||config['key'] is! String) {
      throw StateError('Telegram secure storage unavailable');
    }
    final key=base64Decode(config['key'] as String);
    config.remove('key');
    if(key.length!=32||key.every((v)=>v==0))throw StateError('Secure key unavailable');
    MayaTdJson? opened;
    MayaTelegramSession? session;
    try {
      final client=await MayaTdJson.open();
      opened=client;
      final directory=Directory(config['directory'] as String);
      session=MayaTelegramSession._(client,directory);
      final current=session;
      current._subscription=client.updates.listen((_) {
        final state=client.authorizationState;
        if(state!=null)current.auth.onAuthorizationState(state);
      });
      final initial=await client.request({'@type':'getAuthorizationState'});
      if(initial['@type']!='authorizationStateWaitTdlibParameters') {
        throw StateError('Telegram client not ready');
      }
      await Directory(directory.path+'/db').create(recursive:true);
      await Directory(directory.path+'/files').create(recursive:true);
      final result=await client.request({
        '@type':'setTdlibParameters',
        'use_test_dc':false,
        'database_directory':directory.path+'/db',
        'files_directory':directory.path+'/files',
        'database_encryption_key':base64Encode(key),
        'use_file_database':true,
        'use_chat_info_database':true,
        'use_message_database':false,
        'use_secret_chats':false,
        'api_id':apiId,'api_hash':apiHash,
        'system_language_code':'en',
        'device_model':'Android',
        'system_version':Platform.operatingSystemVersion,
        'application_version':'1.9.0',
      });
      if(result['@type']!='ok')throw StateError('Telegram initialization failed');
      final state=await client.request({'@type':'getAuthorizationState'});
      current.auth.onAuthorizationState(state);
      return current;
    } catch (_) {
      try { await session?._subscription?.cancel(); } catch (_) {}
      try { await opened?.close(); } catch (_) {}
      throw StateError('Telegram connection could not be initialized');
    } finally { key.fillRange(0,key.length,0); }
  }

  Future<void> close() async {
    await _subscription?.cancel();
    _subscription=null;
    await client.close();
  }
}
