import 'package:flutter_test/flutter_test.dart';
import 'package:mayajaal/maya_catalog_data.dart';
import 'package:mayajaal/maya_cinema_session.dart';

void main(){
  final source=Uri.parse('https://nightflix.st/watch/movie/1726');
  final servers=List.generate(4,(i)=>MayaCatalogServer(i,'Source ${i+1}',source));
  test('Nightflix starts with the observed working alternate and retains every fallback',(){
    final order=MayaCinemaSession.orderedServers(source,servers);
    expect(order.map((s)=>s.index),[2,0,1,3]);
    expect(servers.map((s)=>s.index),[0,1,2,3]);
  });
  test('a success on the actual device overrides the initial provider preference',(){
    expect(MayaCinemaSession.orderedServers(source,servers,lastWorking:'Source 4').map((s)=>s.index),[3,0,1,2]);
    expect(MayaCinemaSession.orderedServers(source,servers,lastWorking:'Removed server').map((s)=>s.index),[0,1,2,3]);
  });
  test('unrelated providers keep their published order',(){
    expect(MayaCinemaSession.orderedServers(Uri.parse('https://cinegram.tv/movie/1-test'),servers).map((s)=>s.index),[0,1,2,3]);
  });
}
