// Login prerequisites and account-scoped session initialization.
// A platform secure-storage adapter must supply a persistent random database
// key; the public catalog UI must not collect codes until that adapter works.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'dart:io';
import 'maya_td_json.dart';
import 'maya_telegram_cinema_auth.dart';

class MayaTelegramSession {
  MayaTelegramSession(this.client) : auth=TelegramCinemaAuth(client.request);
  final MayaTdJson client;
  final TelegramCinemaAuth auth;
  bool _initialized=false;
  Directory? _directory;
  Directory get directory => _directory ?? (throw StateError('Telegram session unavailable'));
  StreamSubscription<Map<String,dynamic>>? _subscription;

  static const _storage=MethodChannel('mayajaal/telegram_storage');

  /// Must only be called for the currently authenticated MayaJaal Firebase UID.
  /// Credentials come from a controlled build, never an HTTP endpoint.
  static Future<MayaTelegramSession> openForAccount(String uid) async {
    const apiId=int.fromEnvironment('TELEGRAM_API_ID');
    const apiHash=String.fromEnvironment('TELEGRAM_API_HASH');
    if(!RegExp(r'^[A-Za-z0-9_-]{1,128}

  Future<void> initialize({
    required Directory directory,
    required List<int> encryptionKey,
    required int apiId,
    required String apiHash,
    required String language,
    required String appVersion,
  }) async {
    if(_initialized || encryptionKey.length!=32 || encryptionKey.any((v)=>v<0||v>255) ||
        encryptionKey.every((v)=>v==0) || apiId<=0 ||
        !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(apiHash) ||
        client.authorizationState?['@type']!='authorizationStateWaitTdlibParameters') {
      throw StateError('Telegram secure session configuration unavailable');
    }
    await directory.create(recursive:true);
    final result=await client.request({
      '@type':'setTdlibParameters',
      'use_test_dc':false,
      'database_directory':directory.path+'/db',
      'files_directory':directory.path+'/files',
      'database_encryption_key':base64Encode(encryptionKey),
      'use_file_database':true,
      'use_chat_info_database':true,
      'use_message_database':false,
      'use_secret_chats':false,
      'api_id':apiId,'api_hash':apiHash,
      'system_language_code':language.isEmpty?'en':language,
      'device_model':'Android',
      'system_version':Platform.operatingSystemVersion,
      'application_version':appVersion,
    });
    if(result['@type']!='ok')throw StateError('Telegram session initialization failed');
    _directory=directory;
    _initialized=true;
  }
}
).hasMatch(uid) || apiId<=0 || apiHash.isEmpty) {
      throw StateError('Telegram connection is not configured for this build');
    }
    final config=await _storage.invokeMapMethod<String,dynamic>('sessionConfig',{'uid':uid});
    if(config==null || config['directory'] is! String || config['key'] is! String) {
      throw StateError('Telegram secure storage unavailable');
    }
    final key=base64Decode(config['key'] as String);
    config.remove('key');
    MayaTdJson? client;
    try {
      client=await MayaTdJson.open();
      final session=MayaTelegramSession(client);
      session._subscription=client.updates.listen((update){
        final state=client!.authorizationState;
        if(state!=null)session.auth.onAuthorizationState(state);
      });
      final initial=await client.request({'@type':'getAuthorizationState'});
      if(initial['@type']!='authorizationStateWaitTdlibParameters')throw StateError('Telegram client not ready');
      await session.initialize(directory:Directory(config['directory'] as String),encryptionKey:key,
        apiId:apiId,apiHash:apiHash,language:'en',appVersion:'1.9.0');
      final state=client.authorizationState;
      if(state!=null)session.auth.onAuthorizationState(state);
      return session;
    } catch (_) {
      try { await client?.close(); } catch (_) {}
      throw StateError('Telegram connection could not be initialized');
    } finally { key.fillRange(0,key.length,0); }
  }

  Future<void> close() async {
    await _subscription?.cancel();
    _subscription=null;
    await client.close();
  }

  Future<void> initialize({
    required Directory directory,
    required List<int> encryptionKey,
    required int apiId,
    required String apiHash,
    required String language,
    required String appVersion,
  }) async {
    if(_initialized || encryptionKey.length!=32 || encryptionKey.any((v)=>v<0||v>255) ||
        encryptionKey.every((v)=>v==0) || apiId<=0 ||
        !RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(apiHash) ||
        client.authorizationState?['@type']!='authorizationStateWaitTdlibParameters') {
      throw StateError('Telegram secure session configuration unavailable');
    }
    await directory.create(recursive:true);
    final result=await client.request({
      '@type':'setTdlibParameters',
      'use_test_dc':false,
      'database_directory':directory.path+'/db',
      'files_directory':directory.path+'/files',
      'database_encryption_key':base64Encode(encryptionKey),
      'use_file_database':true,
      'use_chat_info_database':true,
      'use_message_database':false,
      'use_secret_chats':false,
      'api_id':apiId,'api_hash':apiHash,
      'system_language_code':language.isEmpty?'en':language,
      'device_model':'Android',
      'system_version':Platform.operatingSystemVersion,
      'application_version':appVersion,
    });
    if(result['@type']!='ok')throw StateError('Telegram session initialization failed');
    _initialized=true;
  }
}
