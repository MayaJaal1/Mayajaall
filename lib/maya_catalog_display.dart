part of 'maya_catalog_data.dart';

/// Homepage identity: one published title per kind/year/season. Search results
/// retain provider records, including duplicates requested by the user.
class MayaCatalogDisplay {
  static String identity(MayaCatalogTitle title){
    var name=title.title.toLowerCase().trim();
    final season=RegExp(r'\b(?:season\s*|s)(\d{1,3})\b',caseSensitive:false).firstMatch(name)?.group(1)??'';
    if(title.year.isNotEmpty){final index=name.indexOf(title.year);if(index>0)name=name.substring(0,index);}
    name=name.replaceAll(RegExp(r'[^a-z0-9\u0080-\uffff]+'),' ').trim();
    return '${title.kind.name}|$name|${title.year}|$season';
  }
  static List<MayaCatalogTitle> distinct(Iterable<MayaCatalogTitle> titles){
    final result=<String,MayaCatalogTitle>{};
    for(final title in titles){
      final key=identity(title),existing=result[key];
      if(existing==null||existing.poster.isEmpty&&title.poster.isNotEmpty)result[key]=title;
    }
    return result.values.toList();
  }
}
