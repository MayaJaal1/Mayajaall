import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_premiere_thumbnail.dart';

void main() {
  Map<String,dynamic> file(String label,{String lang='Hindi',String ep='movie'}) =>
      {'id':'$label-$lang-$ep','quality':label,'languages':[lang],
       'editionEpisode':ep,'playbackAvailable':true,'playbackMode':'telegram'};
  final high=file('1080p'), mid=file('720p'), low=file('480p');
  test('starts in the middle and keeps every manual choice in original order',(){
    final rows=[high,low,mid];
    expect(mayaPremiereStartEdition(high,rows),same(mid));
    expect(rows,[high,low,mid]);
    expect(mayaPremiereStartEdition(low,[mid,low,high]),same(mid));
  });
  test('lower middle for two and four distinct qualities',(){
    expect(mayaPremiereStartEdition(high,[high,mid]),same(mid));
    expect(mayaPremiereStartEdition(high,[high,mid,low,file('4K')]),same(mid));
  });
  test('duplicate labels, drafts and unavailable files do not skew selection',(){
    expect(mayaPremiereStartEdition(high,[high,mid,low,file('480P'),file('480 p'),
      {...file('360p'),'draft':true},{...file('240p'),'playbackAvailable':false}]),same(mid));
  });
  test('preserves episode and audio, including a manual upgrade option',(){
    final rows=[high,file('720p',lang:'English'),file('360p',ep:'other'),mid,low];
    expect(mayaPremiereStartEdition(high,rows),same(mid));
    expect(rows.contains(high),isTrue);
    expect(mayaPremiereStartEdition(high,[high,file('480p',lang:'Tamil')]),same(high));
  });
  test('keeps original if single or unknown and parses filename labels',(){
    expect(mayaPremiereStartEdition(high,[high]),same(high));
    final only=file('Original');
    expect(mayaPremiereStartEdition(only,[only]),same(only));
    expect(mayaPremiereHeight({'title':'Title_720p_WEB-DL'}),720);
    expect(mayaPremiereHeight({'quality':'4K'}),2160);
    expect(mayaPremiereHeight({'quality':'8K'}),4320);
  });
}
