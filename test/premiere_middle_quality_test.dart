import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_premiere_thumbnail.dart';

void main() {
  Map<String,dynamic> file(String label,{String lang='Hindi',String ep='movie'}) =>
      {'id':'$label-$lang-$ep','quality':label,'languages':[lang],
       'editionEpisode':ep,'playbackAvailable':true,'playbackMode':'telegram'};
  final high=file('1080p'), mid=file('720p'), low=file('480p');
  test('uses actual bytes before resolution without changing episode or audio',(){
    final small={...mid,'size':'100'};
    final large={...low,'size':400};
    final rows=[high,large,small,{...file('360p',lang:'English'),'size':1},
      {...file('360p',ep:'other'),'size':2},{...file('240p'),'size':0}];
    expect(mayaPremiereStartEdition(high,rows),same(small));
    expect(rows.first,same(high));
    expect(mayaPremiereStartEdition(high,[high,{...low,'premiereGroup':'other','size':1}]),same(high));
  });
  test('starts at lowest resolution without sizes and keeps every manual choice in original order',(){
    final rows=[high,low,mid];
    expect(mayaPremiereStartEdition(high,rows),same(low));
    expect(rows,[high,low,mid]);
    expect(mayaPremiereStartEdition(low,[mid,low,high]),same(low));
  });
  test('smallest for two and four distinct qualities',(){
    expect(mayaPremiereStartEdition(high,[high,mid]),same(mid));
    expect(mayaPremiereStartEdition(high,[high,mid,low,file('4K')]),same(low));
  });
  test('duplicate labels, drafts and unavailable files do not skew selection',(){
    expect(mayaPremiereStartEdition(high,[high,mid,low,file('480P'),file('480 p'),
      {...file('360p'),'draft':true},{...file('240p'),'playbackAvailable':false}]),same(low));
  });
  test('preserves episode and audio, including a manual upgrade option',(){
    final rows=[high,file('720p',lang:'English'),file('360p',ep:'other'),mid,low];
    expect(mayaPremiereStartEdition(high,rows),same(low));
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
