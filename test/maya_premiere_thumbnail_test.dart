import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mayajaal/maya_premiere_thumbnail.dart';

void main(){
  test('yearless Fauda series has one poster across seasons and pages',(){
    Map<String,dynamic> episode(String id,int season,int number,String quality)=>{'id':id,'title':'Fauda S${season}E$number','seriesTitle':'Fauda','category':'series','season':season,'episodeStart':number,'episodeEnd':number,'quality':quality};
    final first=mayaPremiereGroupRows([episode('a',1,1,'720p'),episode('b',1,2,'720p')]);
    expect(first.length,1);
    final merged=mayaPremiereGroupRows([...first,episode('c',2,1,'1080p'),episode('d',1,1,'1080p')]);
    expect(merged.length,1);
    expect(merged.single['title'],'Fauda');
    expect(merged.single['episodeCount'],3);
    expect(merged.single['editionCount'],4);
    expect((merged.single['_localEditions'] as List).map((m)=>m['id']).toSet(),{'a','b','c','d'});
  });

  test('Maatrubhumi uploads collapse on an older server and retain source ids',(){
    final rows=[
      <String,dynamic>{'id':'a','category':'movies','title':'Maatrubhumi.2026.1080p.HDTC.Hindi-Clean.x264-HDHUB4u.Ag','quality':'1080p'},
      <String,dynamic>{'id':'b','category':'movies','title':'MaatruBhumi (2026) Hindi HDTC 480p x264 AAC CineVood','quality':'480p'},
      <String,dynamic>{'id':'c','category':'movies','title':'MaatruBhumi (2026) Hindi HDTC 720p x265 HEVC AAC CineVood','quality':'720p'},
    ];
    final grouped=mayaPremiereGroupRows(rows);
    expect(grouped.length,1);
    expect(grouped.single['editionCount'],3);
    expect(mayaPremiereGroupRows([grouped.single,rows.last]).single['editionCount'],3);
    expect(mayaPremiereGroupRows([...rows,{'id':'d','category':'movies','title':'Maatrubhumi (2025) Hindi 720p'}]).length,2);
  });
  final jpeg=Uint8List.fromList([255,216,255,224,0,1,255,217]);
  test('binary JPEG responses work and simultaneous cards share one request',()async{
    var calls=0;
    final loader=MayaPremiereThumbnailLoader(clientFactory:()=>MockClient((r)async{
      calls++;
      expect(r.headers['Authorization'],'Bearer token');
      expect(r.url.queryParameters['thumbnail'],'video1');
      await Future<void>.delayed(const Duration(milliseconds:5));
      return http.Response.bytes(jpeg,200,headers:{'content-type':'application/octet-stream'});
    }));
    Future<Uint8List?> load()=>loader.load(uid:'a',id:'video1',version:'1',ownerPreview:false,currentUid:()=> 'a',token:(_)async=>'token');
    final values=await Future.wait(List.generate(12,(_)=>load()));
    for(final v in values){expect(v,jpeg);}
    expect(await load(),jpeg);
    expect(calls,1);
    expect(loader.peek(uid:'a',id:'video1',version:'1',ownerPreview:false),jpeg);
    expect(loader.peek(uid:'b',id:'video1',version:'1',ownerPreview:false),isNull);
    expect(loader.peek(uid:'a',id:'video1',version:'2',ownerPreview:false),isNull);
    expect(loader.peek(uid:'a',id:'video1',version:'1',ownerPreview:true),isNull);
    loader.clear();
    expect(loader.peek(uid:'a',id:'video1',version:'1',ownerPreview:false),isNull);
  });
  test('transient failure retries and refreshes token on unauthorized response',()async{
    var calls=0;
    final refreshes=<bool>[];
    final loader=MayaPremiereThumbnailLoader(retryDelay:Duration.zero,clientFactory:()=>MockClient((r)async{
      calls++;
      if(calls==1)return http.Response('',503);
      if(calls==2)return http.Response('',401);
      return http.Response.bytes(jpeg,200);
    }));
    final data=await loader.load(uid:'a',id:'v',version:'1',ownerPreview:false,currentUid:()=> 'a',token:(r)async{refreshes.add(r);return 'token';});
    expect(data,jpeg);expect(refreshes,[false,false,true]);
  });
  test('non-image bytes and revoked account cannot reuse cached data',()async{
    String? uid='a';var calls=0;
    final loader=MayaPremiereThumbnailLoader(retryDelay:Duration.zero,clientFactory:()=>MockClient((r)async{
      calls++;return http.Response.bytes(jpeg,200);
    }));
    Future<Uint8List?> load(String owner)=>loader.load(uid:owner,id:'v',version:'1',ownerPreview:false,currentUid:()=>uid,token:(_)async=>'token');
    expect(await load('a'),jpeg);uid='b';expect(await load('a'),isNull);
    expect(await load('b'),jpeg);expect(calls,2);
    expect(MayaPremiereThumbnailLoader.isImage(Uint8List.fromList([60,104,116,109,108,62])),false);
  });

  test('Premiere matches online artwork by clean title and year',(){
    final row={'title':'Example-Film.2026.1080p.HDTC.mkv','category':'movies'};
    final q=mayaPremiereArtworkQuery(row);
    expect(mayaPremiereArtworkKey(q.title),'examplefilm');
    expect(q.year,'2026');
    final candidates=<Map<String,dynamic>>[
      {'title':'Example Film','year':'2014','poster':'https://image.tmdb.org/t/p/w500/old.jpg'},
      {'title':'Example Film','year':'2026','poster':'https://image.tmdb.org/t/p/w500/new.jpg'},
    ];
    expect(mayaPremierePosterUrl(candidates,row),'https://image.tmdb.org/t/p/w780/new.jpg');
    expect(mayaPremierePosterUrl(candidates,{'title':'Example Film'}),isNull);
    expect(mayaPremierePosterUrl([{'title':'Example Film','year':'2026','poster':'https://example.com/wrong.jpg'}],row),isNull);
  });
  test('series without a release year can use unique online artwork',(){
    final row={'title':'Example.Show.S02E04.1080p.mkv','category':'series'};
    expect(mayaPremiereArtworkKey(mayaPremiereArtworkQuery(row).title),'exampleshow');
    expect(mayaPremierePosterUrl([{'title':'Example Show','year':'2022','poster':'https://image.tmdb.org/t/p/w342/show.jpg'}],row),'https://image.tmdb.org/t/p/w780/show.jpg');
  });

  test('title cleanup handles Unicode, edited filenames, season notation and numeric titles',(){
    final film=mayaPremiereArtworkQuery({'title':'🎬 Example.Film (2026) Hindi 1080p.mkv'});
    expect(film.title,'Example Film');
    expect(film.year,'2026');
    final series=mayaPremiereArtworkQuery({'title':'Example_Show 2x03 WEB-DL.mp4','seriesTitle':''});
    expect(series.title,'Example Show');
    expect(mayaPremiereArtworkQuery({'title':'2012','year':'2009'}).title,'2012');
    expect(mayaPremiereArtworkQuery({'title':'नया.सफर.2026.720p.mkv'}).title,'नया सफर');
  });
  test('language and bracketed line tags do not become part of the poster title',(){
    for(final language in ['Japanese (Line)','Marathi','Korean [Dubbed]','Hindi (Clean)']){
      final row={'title':'Godzilla Minus Zero (2026) $language HDTC 1080p x264 AAC'};
      final q=mayaPremiereArtworkQuery(row);
      expect(q.title,'Godzilla Minus Zero');
      expect(q.year,'2026');
      expect(mayaPremierePosterUrl([
        {'title':'Godzilla Minus Zero','year':'2023','poster':'https://image.tmdb.org/t/p/w500/wrong.jpg'},
        {'title':'Godzilla Minus Zero','year':'2026','poster':'https://image.tmdb.org/t/p/w500/right.jpg'}
      ],row),'https://image.tmdb.org/t/p/w780/right.jpg');
    }
    expect(mayaPremiereArtworkQuery({'title':'Gondhal (2026) Hindi HDTC 1080p x264 AVC AAC CineVood'}).title,'Gondhal');
  });


  test('dual audio and codec release suffixes do not hide movie artwork',(){
    for(final caption in [
      'Example Film (2026) (Hindi + English) Dual Audio Hollywood Movie BluRay HEVC 480p ESub.mkv',
      '#Example_Film (2026) (Hindi DD5.1 224Kbps + English DD7.1 192Kbps) Dual Audio Hollywood Movie BluRay HD 1080p ESub.mkv',
      'Example Film (2026) Hindi & English Dual Audio 720p',
    ]){
      final query=mayaPremiereArtworkQuery({'title':caption,'category':'movies'});
      expect(query.title,'Example Film');
      expect(query.year,'2026');
    }
    expect(mayaPremiereArtworkQuery({'title':'Example Film (2026) The Sequel'}).title,'Example Film (2026) The Sequel');
  });

  test('verified online poster lookup selects the anime rather than live action',() async {
    expect(mayaPremiereTvmazeId({'title':'One Piece','category':'anime'}),1505);
    expect(mayaPremiereTvmazeId({'title':'One Piece (Live Action)','category':'series'}),isNull);
    expect(mayaPremiereTvmazeId({'title':'Vikings','category':'series','year':2013}),29);
    expect(mayaPremiereTvmazeId({'title':'Vikings: Valhalla','category':'series'}),isNull);
    expect(mayaPremiereTvmazeId({'title':'Spartacus','category':'series'}),716);
    final row=<String,dynamic>{'title':'One Piece','category':'anime'};
    final client=MockClient((request) async {
      expect(request.url.toString(),'https://api.tvmaze.com/shows/1505');
      expect(request.headers['Authorization'],isNull);
      return http.Response('{"id":1505,"image":{"original":"https://static.tvmaze.com/uploads/images/original_untouched/10/123.jpg"}}',200);
    });
    expect(await mayaPremiereTvmazePoster(row,client:client),'https://static.tvmaze.com/uploads/images/original_untouched/10/123.jpg');
    client.close();
    final invalid=MockClient((_)async=>http.Response('{"id":1505,"image":{"original":"https://example.com/poster.jpg"}}',200));
    expect(await mayaPremiereTvmazePoster(row,client:invalid),isNull);
    invalid.close();
  });
}
