// Login prerequisites and account-scoped session initialization.
// A platform secure-storage adapter must supply a persistent random database
// key; the public catalog UI must not collect codes until that adapter works.
import 'dart:convert';
import 'dart:io';
import 'maya_td_json.dart';
import 'maya_telegram_cinema_auth.dart';

class MayaTelegramSession {
  MayaTelegramSession(this.client) : auth=TelegramCinemaAuth(client.request);
  final MayaTdJson client;
  final TelegramCinemaAuth auth;
  bool _initialized=false;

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
