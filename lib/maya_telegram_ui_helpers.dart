// Device-local Telegram UI helpers.
class MayaTelegramCountry {
  const MayaTelegramCountry(this.iso,this.name,this.dial);
  final String iso,name,dial;
  String get flag=>RegExp(r'^[A-Z]{2}$').hasMatch(iso)?String.fromCharCodes(iso.codeUnits.map((c)=>c+127397)):'🌐';
  bool matches(String raw){final q=raw.trim().toLowerCase();return name.toLowerCase().contains(q)||iso.toLowerCase().contains(q)||dial.contains(q);}
  static const defaults=[MayaTelegramCountry('IN','India','+91'),MayaTelegramCountry('US','United States','+1'),MayaTelegramCountry('GB','United Kingdom','+44'),MayaTelegramCountry('AE','United Arab Emirates','+971'),MayaTelegramCountry('PK','Pakistan','+92'),MayaTelegramCountry('BD','Bangladesh','+880'),MayaTelegramCountry('NP','Nepal','+977'),MayaTelegramCountry('LK','Sri Lanka','+94')];
  static List<MayaTelegramCountry> parse(Map result){
    final entries=result['countries'];
    if(entries is! List)return [];
    final out=<MayaTelegramCountry>[];
    for(final c in entries){
      if(c is! Map||c['is_hidden']==true)continue;
      final iso=c['country_code']?.toString().toUpperCase()??'';
      final name=c['name']?.toString()??'';
      final codes=c['calling_codes'];
      if(!RegExp(r'^[A-Z]{2}$').hasMatch(iso)||name.isEmpty||codes is! List)continue;
      for(final raw in codes){
        final code=raw.toString();
        if(RegExp(r'^\d{1,5}$').hasMatch(code))out.add(MayaTelegramCountry(iso,name,'+'+code));
      }
    }
    out.sort((a,b)=>a.iso=='IN'&&b.iso!='IN'?-1:b.iso=='IN'&&a.iso!='IN'?1:a.name.compareTo(b.name));
    return out;
  }
}
class MayaTelegramUi{
  static Uri? historyReference(int account,int chat,int message){
    if(account<=0||chat==0||message<=0)return null;
    return Uri(scheme:'maya-telegram',host:'history',path:'/'+account.toString()+'/'+chat.toString()+'/'+message.toString());
  }
  static ({int account,int chat,int message})? parseHistoryReference(Uri? uri){
    if(uri==null||uri.scheme!='maya-telegram'||uri.host!='history'||uri.userInfo.isNotEmpty||uri.hasPort||uri.hasQuery||uri.hasFragment||uri.pathSegments.length!=3)return null;
    final parts=uri.pathSegments.map((v)=>int.tryParse(v)).toList();
    if(parts.any((x)=>x==null))return null;
    final a=parts[0]!,c=parts[1]!,m=parts[2]!;
    if(a<=0||c==0||m<=0)return null;
    return (account:a,chat:c,message:m);
  }

  static List<String> recentSearches(Iterable<String> previous,String query){
    final clean=query.trim();
    if(clean.length<2)return previous.take(20).toList();
    final value=clean.length>120?clean.substring(0,120):clean;
    return [value,...previous.where((v)=>v.toLowerCase()!=value.toLowerCase())].take(20).toList();
  }

  static Map<String,dynamic> createCommunityFields({
    required String title,required String description,required bool channel,
  }){
    final name=title.trim(),about=description.trim();
    if(name.isEmpty||name.runes.length>128)throw const FormatException('Enter a name of 1–128 characters.');
    if(about.runes.length>255)throw const FormatException('Description must be at most 255 characters.');
    return {'title':name,'is_forum':false,'is_channel':channel,
      'description':about,'location':null,'message_auto_delete_time':0,'for_import':false};
  }

  static String communityCreationError(int? code,String raw){
    final reason=raw.trim().toUpperCase();
    if(reason.contains('CHANNELS_TOO_MUCH')||reason.contains('CHANNELS_ADMIN_PUBLIC_TOO_MUCH')||
       reason.contains('USER_CHANNELS_TOO_MUCH')||reason.contains('CHAT_CREATE_LIMIT'))
      return 'Telegram has reached your account’s channel or group limit. Leave an unused community or try later.';
    if(code==429||reason.contains('FLOOD_WAIT')||reason.contains('PEER_FLOOD')||reason.contains('TOO MANY REQUESTS'))
      return 'Telegram is temporarily limiting creation requests. Try again later.';
    if(reason.contains('USER_RESTRICTED')||reason.contains('CHAT_WRITE_FORBIDDEN')||
       reason.contains('CHANNEL_CREATE_FORBIDDEN')||code==403)
      return 'Telegram has restricted this account from creating this community. Check your account in Telegram.';
    if(reason.contains('CHAT_TITLE_EMPTY')||reason.contains('TITLE_INVALID')||reason.contains('TITLE IS EMPTY'))
      return 'Enter a valid channel or group name.';
    if(reason.contains('DESCRIPTION_TOO_LONG'))return 'Shorten the description and retry.';
    if(code==401)return 'Your Telegram session is no longer authorized. Sign in again.';
    if(reason.contains('UNKNOWN FUNCTION')||reason.contains('UNKNOWN CONSTRUCTOR')||reason.contains('PARSE'))
      return 'Telegram integration could not process the creation request. Update MayaJaal and retry.';
    return code==null?'Telegram could not confirm community creation. Check My Channels before retrying.':
      'Telegram could not create this community (code $code). Check your connection and account, then retry.';
  }

  /// Include a banner in short eligible community feeds as well as longer feeds.
  static bool communityBannerIndex(int index) => index >= 0 && index % 5 == 0;

  static Map<String,dynamic> attachmentContent(String mode,Map<String,dynamic> file,Map<String,dynamic> caption,{String? cover}) {
    if(!const {'photo','video','document'}.contains(mode))throw ArgumentError.value(mode);
    return {'@type':mode=='photo'?'inputMessagePhoto':mode=='video'?'inputMessageVideo':'inputMessageDocument',
      mode:file,'caption':caption,
      if(mode=='video') ...{'supports_streaming':true,if(cover!=null)'cover':{'@type':'inputFileLocal','path':cover}},
      if(mode=='document')'disable_content_type_detection':true,
    };
  }

  static String? contactPhone(String raw, String dial) {
    final clean = raw.trim();
    if (!RegExp(r'^\+?[0-9\s()\-\.]+$').hasMatch(clean)) return null;
    final digits = clean.replaceAll(RegExp(r'\D'), '');
    if (clean.startsWith('+')) return phone('+$digits', dial);
    if (digits.startsWith('00')) return phone('+${digits.substring(2)}', dial);
    if (dial == '+91') {
      if (RegExp(r'^91\d{10}$').hasMatch(digits)) return '+$digits';
      if (RegExp(r'^0\d{10}$').hasMatch(digits)) return '+91${digits.substring(1)}';
      if (!RegExp(r'^\d{10}$').hasMatch(digits)) return null;
    }
    return phone(digits, dial);
  }

  static Map<int, String> importedContactNames(
    List<Map<String, dynamic>> contacts, Object? userIds,
  ) {
    if (userIds is! List || userIds.length != contacts.length) return {};
    final names = <int, String>{};
    for (var i = 0; i < contacts.length; i++) {
      final id = userIds[i];
      final name = contacts[i]['first_name'];
      if (id is int && id > 0 && name is String && name.isNotEmpty) {
        names.putIfAbsent(id, () => name);
      }
    }
    return names;
  }

  static String? premierePostId(int chatId, int messageId) {
    final channel = chatId.toString();
    if (!RegExp(r'^-100[1-9]\d{4,15}$').hasMatch(channel) || messageId <= 0 ||
        messageId % (1 << 20) != 0) return null;
    return 'tg_n${channel.substring(1)}_${messageId >> 20}';
  }

  static Uri? postLink(Uri? uri) {
    if (uri == null || uri.scheme != 'https' || uri.port != 443 ||
        !const {'t.me', 'telegram.me'}.contains(uri.host) ||
        uri.userInfo.isNotEmpty || uri.hasFragment ||
        uri.queryParametersAll.entries.any((entry) =>
          entry.key != 'single' || entry.value.length != 1 ||
          !const {'', '1', 'true'}.contains(entry.value.single))) return null;
    if (!RegExp(r'^/(?:c/[1-9][0-9]{4,15}|[A-Za-z][A-Za-z0-9_]{3,31})/[1-9][0-9]{0,15}$')
        .hasMatch(uri.path)) return null;
    return Uri.https('t.me', uri.path);
  }

  static bool isGroupChat(Map chat){final type=chat['type'];return type is Map&&const ['chatTypeSupergroup','chatTypeBasicGroup'].contains(type['@type']);}
  static List<List<Map<String,dynamic>>> buttonRows(Map markup){
    final rows=markup['rows'];if(rows is! List)return [];
    return rows.whereType<List>().take(20).map((row)=>row.whereType<Map>().take(8).map((button){
      final type=button['type'];final kind=type is Map?type['@type']:null;
      return <String,dynamic>{...Map<String,dynamic>.from(button),'supported':const ['inlineKeyboardButtonTypeUrl','inlineKeyboardButtonTypeCallback','keyboardButtonTypeText'].contains(kind)};
    }).toList()).where((row)=>row.isNotEmpty).toList();
  }
  static String? phone(String raw,String dial){
    final clean=raw.replaceAll(RegExp(r'[\s()-]'),'');
    final result=clean.startsWith('+')?clean:dial+clean;
    return RegExp(r'^\+[1-9]\d{6,14}$').hasMatch(result)?result:null;
  }
  static Map<String, dynamic>? registrationFields(String first, String last) {
    final name = first.trim(), surname = last.trim();
    if (name.isEmpty || name.runes.length > 64 || surname.runes.length > 64) return null;
    return {'first_name': name, 'last_name': surname, 'disable_notification': true};
  }
  static String? registrationError(String message) {
    final value = message.toUpperCase();
    if (value.contains('PHONE_NUMBER_APP_SIGNUP_FORBIDDEN')) {
      return 'Telegram does not allow new account creation through this app for this number. Use an official Telegram app to register, then sign in here.';
    }
    if (value.contains('SMS_CODE_CREATE_FAILED') || value.contains('SEND_CODE_UNAVAILABLE')) {
      return 'Telegram could not send a verification code. Try again later or use an official Telegram app.';
    }
    if (value.contains('PHONE_CODE_INVALID')) return 'The verification code is incorrect.';
    if (value.contains('PHONE_CODE_EXPIRED')) return 'The verification code has expired. Request a fresh code.';
    if (value.contains('FLOOD_WAIT') || value.contains('PHONE_NUMBER_FLOOD')) return 'Too many attempts. Please try again later.';
    return null;
  }
  static String otpHint(Map state){
    if(state['@type']=='authorizationStateWaitEmailCode'){
      final info=state['code_info'];
      final pattern=info is Map?info['email_address_pattern']?.toString()??'':'';
      return 'Open your email app (Gmail if applicable). '+pattern+' Check Inbox or Spam, and enter the code sent by Telegram here.';
    }
    final info=state['code_info'];
    final type=info is Map?info['type']:null;
    final name=type is Map?type['@type']?.toString()??'':'';
    if(name=='authenticationCodeTypeTelegramMessage')return 'Open the Telegram app on a device where you are already logged in. Find the official Telegram login message and enter its code here.';
    if(name.contains('Email')){
      final pattern=type is Map?type['email_address_pattern']?.toString()??'':'';
      return 'Check your email (Gmail if applicable). '+pattern+' Check Inbox or Spam for the Telegram code and enter it here.';
    }
    if(name.contains('Sms')||name.contains('SMS'))return 'Open your phone Messages (SMS) app. Enter the verification code sent by Telegram.';
    if(name.contains('Call'))return 'Telegram is using phone call verification. Follow the instructions from Telegram and enter the requested code.';
    if(name.contains('Fragment'))return 'Telegram is using Fragment verification. Follow the instructions shown by Telegram.';
    return 'Check Telegram on your other signed-in device, SMS or email as indicated by Telegram. Enter the received login code here.';
  }
  static List<Uri> links(Map message){
    final out=<Uri>[];
    void add(Object? value){
      if(value is! String)return;
      final raw=value.trim().replaceFirst(RegExp(r'[.,!;:)\]}]+$'),'');
      final url=Uri.tryParse(raw.startsWith('www.')||raw.startsWith('t.me/')?'https://'+raw:raw);
      if(url!=null&&const ['http','https'].contains(url.scheme)&&url.host.isNotEmpty&&url.userInfo.isEmpty&&!out.contains(url))out.add(url);
    }
    final content=message['content'];
    if(content is Map){
      final formatted=content['text']??content['caption'];
      if(formatted is Map){
        final text=formatted['text']?.toString()??'';
        final entities=formatted['entities'];
        if(entities is List){
          for(final entity in entities){
            if(entity is! Map||entity['type'] is! Map)continue;
            final type=entity['type'] as Map;
            if(type['@type']=='textEntityTypeTextUrl')add(type['url']);
            if(type['@type']=='textEntityTypeUrl'){
              final start=entity['offset'],len=entity['length'];
              if(start is int&&len is int&&start>=0&&len>0&&start+len<=text.length)add(text.substring(start,start+len));
            }
          }
        }
        for(final match in RegExp(r'(?:https?://|www\.|t\.me/)[^\s<>"]+',caseSensitive:false).allMatches(text)){add(match.group(0));}
      }
    }
    final markup=message['reply_markup'];
    if(markup is Map&&markup['rows'] is List){
      for(final row in markup['rows']){
        if(row is! List)continue;
        for(final button in row){
          if(button is Map&&button['type'] is Map&&button['type']['@type']=='inlineKeyboardButtonTypeUrl')add(button['type']['url']);
        }
      }
    }
    return out.take(30).toList();
  }
}
