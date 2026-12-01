import 'dart:convert';
import 'dart:async';
import 'maya_cinema_media.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MayaAppResume {
  static String key(String owner)=>'maya_app_place_v1_$owner';
  static Future<Map<String,dynamic>?> read(String owner) async {
    try{
      final data=jsonDecode((await SharedPreferences.getInstance()).getString(key(owner))??'null');
      if(data is! Map)return null;
      final value=Map<String,dynamic>.from(data);
      if(!const {'tab','title','catalog','preview','player'}.contains(value['type']))return null;
      if(value['type']!='tab'&&value['type']!='catalog'){
        final source=Uri.tryParse('${value['source']??''}');
        if(!MayaCinemaMedia.publicHttps(source))return null;
      }
      return value;
    }catch(_){return null;}
  }
  static Future<void> write(String owner,Map<String,dynamic> value) async {
    try{await (await SharedPreferences.getInstance()).setString(key(owner),jsonEncode(value));}catch(_){}
  }
}

/// Track only explicitly registered app destinations. Never store resolved media
/// URLs, headers, live camera sessions, credentials or another user's state.
class MayaResumeObserver extends NavigatorObserver {
  final String Function() owner;
  MayaResumeObserver(this.owner);
  bool enabled=false;
  int tab=0;
  final Map<Route<dynamic>,Map<String,dynamic>> _places={};
  final Map<Route<dynamic>,String> _owners={};
  String _last='';
  void track(Route<dynamic> route,Map<String,dynamic> place){
    _places[route]=place;_owners[route]=owner();
    if(route.isCurrent)_save(place);
  }
  void _save(Map<String,dynamic> value){
    if(!enabled)return;
    final user=owner(),encoded=jsonEncode(value),identity='$user:$encoded';
    if(_last==identity)return;_last=identity;
    unawaited(MayaAppResume.write(user,value));
  }
  void selectTab(int value,Route<dynamic>? route){
    tab=value.clamp(0,5);final place=<String,dynamic>{'type':'tab','tab':tab};
    if(route!=null){_places[route]=place;_owners[route]=owner();}
    _save(place);
  }
  void _record(Route<dynamic>? route){
    if(route==null||route is PopupRoute)return;
    _save(_owners[route]==owner()?(_places[route]??{'type':'tab','tab':tab}):{'type':'tab','tab':tab});
  }
  @override void didPush(Route<dynamic> route,Route<dynamic>? previousRoute){_record(route);}
  @override void didPop(Route<dynamic> route,Route<dynamic>? previousRoute){_places.remove(route);_owners.remove(route);_record(previousRoute);}
  @override void didReplace({Route<dynamic>? newRoute,Route<dynamic>? oldRoute}){if(oldRoute!=null){_places.remove(oldRoute);_owners.remove(oldRoute);}_record(newRoute);}
  @override void didRemove(Route<dynamic> route,Route<dynamic>? previousRoute){_places.remove(route);_owners.remove(route);}
}
