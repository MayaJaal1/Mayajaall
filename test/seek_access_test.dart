import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/main.dart' as app;
void main(){
 test('recognize HTTP forbidden without confusing file offsets and ports',(){
  for(final s in ['HTTP 403','Response code: 403','HTTP/1.1 403 Forbidden','statusCode=403','HTTP status code: 403']){
    expect(app.mayaSeekForbidden(s),isTrue,reason:s);
    expect(app.mayaRetrySeek(206,s),isFalse);
  }
  for(final s in ['port 443','offset 403','HTTP 4030','status 404','http://localhost:403/file']){
    expect(app.mayaSeekForbidden(s),isFalse,reason:s);
  }
 });
}
