part of 'maya_catalog_data.dart';

class _MayaCatalogCursor {
  final Uri uri;
  final int offset;
  const _MayaCatalogCursor(this.uri,this.offset);
}

/// App pages resume a public DOM batch, then follow only the source's actual
/// published Next route. The source's page numbers are never guessed.
class MayaRenderedCatalog {
  final _pages=<String,Map<int,_MayaCatalogCursor?>>{};
  final _pending=<String,Future<MayaCatalogPage>>{};
  Future<MayaCatalogPage> read({required Uri first,required int page,
      required MayaCatalogKind kind,required Future<String> Function(Uri,int) read}) async {
    final key='$first|$page';
    final request=_pending.putIfAbsent(key,()=>_read(first:first,page:page,read:read).whenComplete((){_pending.remove(key);}));
    final result=await request;
    return MayaCatalogPage(items:result.items.where((t)=>kind==MayaCatalogKind.all||t.kind==kind).toList(),page:page,nextPage:result.nextPage);
  }
  Future<MayaCatalogPage> _read({required Uri first,required int page,
      required Future<String> Function(Uri,int) read}) async {
    if(page<1)throw const MayaCatalogException('Invalid catalog page.');
    final key=first.toString();
    if(page==1){if(_pages.length>=30)_pages.remove(_pages.keys.first);_pages[key]={1:_MayaCatalogCursor(first,0)};}
    final cursors=_pages[key];
    if(cursors==null||!cursors.containsKey(page))throw const MayaCatalogException('Refresh the library before loading the next page.');
    final cursor=cursors[page];
    if(cursor==null)return MayaCatalogPage(items:const [],page:page);
    final source=await read(cursor.uri,cursor.offset);
    if(!identical(_pages[key],cursors))throw const MayaCatalogException('The library refreshed. Please retry this page.');
    final root=html.parse(source).querySelector('main[data-maya-catalog]');
    if(root==null||root.attributes['data-maya-offset']!='${cursor.offset}'||root.attributes['data-maya-complete']!='1'){
      throw const MayaCatalogException('The catalog read was interrupted. Please retry.');
    }
    final all=MayaCatalogProviders.parsePage(source,cursor.uri,page:page);
    final raw=root.attributes['data-maya-next-offset'];
    final link=root.querySelector('a[rel="next"][href]');
    _MayaCatalogCursor? next;
    if(raw!=null){
      final offset=int.tryParse(raw),total=int.tryParse(root.attributes['data-maya-total-cards']??'');
      if(offset==null||offset<=cursor.offset||total==null||offset>=total)throw const MayaCatalogException('The catalog did not advance. Please retry.');
      next=_MayaCatalogCursor(cursor.uri,offset);
    }else if(link!=null){
      final uri=cursor.uri.resolve(link.attributes['href']!);
      final prior=int.tryParse(cursor.uri.queryParameters['page']??'1');
      final number=int.tryParse(uri.queryParameters['page']??'');
      if(uri.scheme!='https'||uri.origin!=first.origin||uri.path!=first.path||uri.userInfo.isNotEmpty||uri.hasFragment||
          first.queryParameters.entries.any((e)=>e.key!='page'&&uri.queryParameters[e.key]!=e.value)||
          prior==null||number==null||number<=prior){
        throw const MayaCatalogException('The source returned an invalid next page.');
      }
      next=_MayaCatalogCursor(uri,0);
    }
    final following=next;
    if(following!=null&&cursors.entries.any((e)=>e.key<=page&&e.value?.uri==following.uri&&e.value?.offset==following.offset)){
      throw const MayaCatalogException('The source repeated a catalog page.');
    }
    cursors[page+1]=next;
    return MayaCatalogPage(items:all.items,page:page,nextPage:next==null?null:page+1);
  }
}

/// Follow each provider's advertised catalog routes, including nonconsecutive
/// pages and search/series routes, without inventing URLs or repeating page one.
class MayaLinkedCatalog {
  final _routes = <String, Map<int, Uri?>>{};
  Future<MayaCatalogPage> read({required Uri first, required int page,
      required MayaCatalogKind kind, required Future<String> Function(Uri) read}) async {
    if (page < 1) throw const MayaCatalogException('Invalid catalog page.');
    final key = '$first|${kind.name}';
    if (page == 1) {
      if (_routes.length >= 40) _routes.remove(_routes.keys.first);
      _routes[key] = {1: first};
    }
    final routes = _routes[key];
    if (routes == null || !routes.containsKey(page)) {
      throw const MayaCatalogException('Refresh the library before loading the next page.');
    }
    final uri = routes[page];
    if (uri == null) return MayaCatalogPage(items: const [], page: page);
    final source = await read(uri);
    if (!identical(_routes[key], routes)) {
      throw const MayaCatalogException('The library refreshed. Please retry.');
    }
    final result = MayaCatalogProviders.parsePage(source, uri, kind: kind, page: page);
    final link = html.parse(source).querySelector('a[rel="next"][href], .pagination .next a[href], .pagination a.next[href], a.next.page-numbers[href]');
    final raw = link?.attributes['href'];
    final next = raw == null ? null : uri.resolve(raw);
    final safe = next != null && next.scheme == 'https' && next.origin == first.origin &&
        next.userInfo.isEmpty && !next.hasFragment &&
        !routes.entries.any((e) => e.key <= page && e.value == next);
    routes[page + 1] = safe ? next : null;
    return MayaCatalogPage(items: result.items, page: page,
      nextPage: safe ? page + 1 : null, stale: result.stale, total: result.total);
  }
}
