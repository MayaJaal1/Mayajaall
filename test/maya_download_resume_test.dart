import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_download_resume.dart';

void main() {
  test('resume requires a strong quoted entity tag', () {
    expect(MayaDownloadResume.strongEtag('"abc"'), isTrue);
    expect(MayaDownloadResume.strongEtag('W/"abc"'), isFalse);
    expect(MayaDownloadResume.strongEtag('abc'), isFalse);
    expect(MayaDownloadResume.strongEtag(''), isFalse);
  });
  test('resume rejects incorrect start, end, total and length', () {
    expect(MayaDownloadResume.validRange('bytes 20-99/100',20,100,80), isTrue);
    expect(MayaDownloadResume.validRange('bytes 0-99/100',20,100,80), isFalse);
    expect(MayaDownloadResume.validRange('bytes 20-89/100',20,100,80), isFalse);
    expect(MayaDownloadResume.validRange('bytes 20-100/101',20,100,81), isFalse);
    expect(MayaDownloadResume.validRange('bytes 20-99/100',20,100,79), isFalse);
    expect(MayaDownloadResume.validRange(null,20,100,80), isFalse);
  });
}
