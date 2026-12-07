import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_telegram_ui_helpers.dart';
void main(){
  test('device-local Telegram reference preserves account and message identity',(){
    final uri=MayaTelegramUi.historyReference(123,-100123456,1048576)!;
    final parsed=MayaTelegramUi.parseHistoryReference(uri)!;
    expect(parsed.account,123);expect(parsed.chat,-100123456);expect(parsed.message,1048576);
    expect(MayaTelegramUi.parseHistoryReference(Uri.parse('https://history/123/-100123456/1048576')),isNull);
    expect(MayaTelegramUi.historyReference(0,1,2),isNull);
  });
  test('recent searches are unique, ordered and bounded',(){
    expect(MayaTelegramUi.recentSearches(['Movies','News'],' movies '),['movies','News']);
    expect(MayaTelegramUi.recentSearches(List.generate(25,(i)=>'Search '+i.toString()),'new').length,20);
    expect(MayaTelegramUi.recentSearches(['News'],' '),['News']);
  });
  test('Telegram creation request includes the full native schema',(){
    final channel=MayaTelegramUi.createCommunityFields(title:' My channel ',description:' About ',channel:true);
    expect(channel,{'title':'My channel','description':'About','is_channel':true,
      'is_forum':false,'location':null,'message_auto_delete_time':0,'for_import':false});
    expect(MayaTelegramUi.createCommunityFields(title:'My group',description:'',channel:false)['is_channel'],false);
    expect(()=>MayaTelegramUi.createCommunityFields(title:' ',description:'',channel:true),throwsFormatException);
  });
  test('creation errors distinguish limits and integration errors without leaking raw server text',(){
    expect(MayaTelegramUi.communityCreationError(400,'CHANNELS_TOO_MUCH'),contains('limit'));
    expect(MayaTelegramUi.communityCreationError(429,'FLOOD_WAIT_60'),contains('temporarily'));
    expect(MayaTelegramUi.communityCreationError(403,'USER_RESTRICTED'),contains('restricted'));
    expect(MayaTelegramUi.communityCreationError(400,'Unknown function'),contains('integration'));
    expect(MayaTelegramUi.communityCreationError(400,'private data'),isNot(contains('private data')));
  });
  test('normal bot actions supported and unsupported actions disabled',(){
    final rows=MayaTelegramUi.buttonRows({'rows':[[{'text':'Next','type':{'@type':'inlineKeyboardButtonTypeCallback','data':'YQ=='}},{'text':'Open','type':{'@type':'inlineKeyboardButtonTypeUrl','url':'https://example.org'}},{'text':'Login','type':{'@type':'inlineKeyboardButtonTypeLoginUrl'}}]]});
    expect(rows.single.map((b)=>b['supported']),[true,true,false]);
  });
  test('India default, flags and international input',(){
    expect(MayaTelegramCountry.defaults.first.dial,'+91');
    expect(MayaTelegramCountry.defaults.first.flag,'🇮🇳');
    expect(MayaTelegramUi.phone('98765 43210','+91'),'+919876543210');
    expect(MayaTelegramUi.phone('+44 123456789','+91'),'+44123456789');
    expect(MayaTelegramUi.phone('abc','+91'),isNull);
    expect(MayaTelegramCountry.parse({'countries':[{'country_code':'IN','name':'India','calling_codes':['91']}]}).single.flag,'🇮🇳');
  });
  test('OTP instructions follow delivery state',(){
    expect(MayaTelegramUi.otpHint({'@type':'authorizationStateWaitCode','code_info':{'type':{'@type':'authenticationCodeTypeTelegramMessage'}}}),contains('Telegram app'));
    expect(MayaTelegramUi.otpHint({'@type':'authorizationStateWaitCode','code_info':{'type':{'@type':'authenticationCodeTypeSms'}}}),contains('SMS'));
    expect(MayaTelegramUi.otpHint({'@type':'authorizationStateWaitEmailCode','code_info':{'email_address_pattern':'a***@gmail.com'}}),contains('a***@gmail.com'));
  });
  test('post links and buttons',(){
    final links=MayaTelegramUi.links({'content':{'text':{'text':'https://t.me/example/42','entities':[{'type':{'@type':'textEntityTypeTextUrl','url':'https://example.org/post'}}]}},'reply_markup':{'rows':[[{'type':{'@type':'inlineKeyboardButtonTypeUrl','url':'https://example.net/a'}}]]}});
    expect(links.map((x)=>x.host),containsAll(['t.me','example.org','example.net']));
    expect(MayaTelegramUi.links({'content':{'text':{'text':'javascript:alert(1)'}}}),isEmpty);
  });
  test('phone sync deduplicates local and international Indian numbers', () {
    for (final raw in [
      '98765 43210', '09876543210', '919876543210', '+91 (98765) 43210', '0091-9876543210',
    ]) {
      expect(MayaTelegramUi.contactPhone(raw, '+91'), '+919876543210');
    }
    expect(MayaTelegramUi.contactPhone('+44 7700 900123', '+91'), '+447700900123');
    expect(MayaTelegramUi.contactPhone('98765 43210 ext 5', '+91'), isNull);
    expect(MayaTelegramUi.contactPhone('98765', '+91'), isNull);
  });
  test('contact sync uses Telegram matches alongside local contact names', () {
    final contacts = [
      {'first_name': 'One', 'phone_number': '+919800000001'},
      {'first_name': 'Unregistered', 'phone_number': '+919800000002'},
      {'first_name': 'Duplicate', 'phone_number': '+919800000003'},
      {'first_name': 'Four', 'phone_number': '+919800000004'},
    ];
    expect(MayaTelegramUi.importedContactNames(contacts, [10, 0, 10, 40]), {
      10: 'One', 40: 'Four',
    });
    expect(MayaTelegramUi.importedContactNames(contacts, [40]), isEmpty);
  });
  test('post links accept Telegram single-view URLs and reject other destinations', () {
    expect(
      MayaTelegramUi.postLink(Uri.parse('https://telegram.me/channelname/42?single')),
      Uri.parse('https://t.me/channelname/42'),
    );
    expect(
      MayaTelegramUi.postLink(Uri.parse('https://t.me/c/1234567890/42')),
      Uri.parse('https://t.me/c/1234567890/42'),
    );
    for (final link in [
      'https://t.me.evil.invalid/channelname/42',
      'https://t.me:8080/channelname/42',
      'https://t.me/c/1234567890/0',
      'https://t.me/channelname/42?target=elsewhere',
      'https://t.me/channelname/42?single=1&single=1',
    ]) {
      expect(MayaTelegramUi.postLink(Uri.parse(link)), isNull, reason: link);
    }
  });
  test('deleted or shareable channel messages resolve to their exact Premiere IDs', () {
    const channel = -1001234567890;
    const message = 42 << 20;
    expect(MayaTelegramUi.premierePostId(channel, message), 'tg_n1001234567890_42');
    expect(MayaTelegramUi.premierePostId(channel, message + 1), isNull);
    expect(MayaTelegramUi.premierePostId(1234567890, message), isNull);
    expect(MayaTelegramUi.premierePostId(channel, 0), isNull);
  });
  test('attachment payloads use TDLib InputFile directly and retain caption',(){
    final file={'@type':'inputFileLocal','path':'/tmp/example'};
    final caption={'@type':'formattedText','text':'A caption','entities':[]};
    for(final mode in ['photo','video','document']){
      final result=MayaTelegramUi.attachmentContent(mode,file,caption,cover:'/tmp/cover.jpg');
      expect(result[mode],file);
      expect(result['caption'],caption);
      expect(result.containsKey('cover'),mode=='video');
      if(mode=='document')expect(result['disable_content_type_detection'],true);
    }
  });
  test('community banner placement works with a one-post feed and repeats at five-post intervals', () {
    expect(MayaTelegramUi.communityBannerIndex(0),isTrue);
    expect(MayaTelegramUi.communityBannerIndex(1),isFalse);
    expect(MayaTelegramUi.communityBannerIndex(5),isTrue);
    expect(MayaTelegramUi.communityBannerIndex(10),isTrue);
    expect(MayaTelegramUi.communityBannerIndex(-1),isFalse);
  });
  test('new account registration validates names and does not send contact notifications', () {
    expect(MayaTelegramUi.registrationFields(' Ajay ', ' '), {
      'first_name': 'Ajay', 'last_name': '', 'disable_notification': true,
    });
    expect(MayaTelegramUi.registrationFields(' ', 'Name'), isNull);
    expect(MayaTelegramUi.registrationFields(List.filled(65, 'a').join(), ''), isNull);
    expect(MayaTelegramUi.registrationError('PHONE_NUMBER_APP_SIGNUP_FORBIDDEN'), contains('official Telegram app'));
    expect(MayaTelegramUi.registrationError('PHONE_CODE_INVALID'), contains('incorrect'));
    expect(MayaTelegramUi.registrationError('UNKNOWN'), isNull);
  });
}
