import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_telegram_ui_helpers.dart';
void main(){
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
}
