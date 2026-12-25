import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';

typedef TelegramCall = Future<Map<String,dynamic>> Function(String,Map<String,dynamic>);

class MayaJoinRequests extends StatefulWidget {
  final int chatId;
  final String title;
  final TelegramCall request;
  final bool Function() active;
  final Stream<Map<String,dynamic>> changes;
  final Stream<String> auth;
  const MayaJoinRequests({super.key,required this.chatId,required this.title,
    required this.request,required this.active,required this.changes,required this.auth});
  @override State<MayaJoinRequests> createState()=>_JoinRequestsState();
}

class _JoinRequestsState extends State<MayaJoinRequests>{
  final rows=<int,Map<String,dynamic>>{};
  final photos=<int,String>{}, handles=<int,String>{};
  final names=<int,String>{};
  late final StreamSubscription<Map<String,dynamic>> changes;
  late final StreamSubscription<String> auth;
  bool confirming=false, busy=false, ended=false, dirty=false;
  String error='';
  int total=0;
  Map<String,dynamic>? cursor;
  bool get live=>mounted&&!ended&&widget.active();
  @override void initState(){
    super.initState();
    changes=widget.changes.listen((_){
      if(!live)return;
      if(busy){dirty=true;}else{unawaited(load());}
    });
    auth=widget.auth.listen((value){
      if(mounted&&value!='authorizationStateReady')setState((){
        ended=true;rows.clear();names.clear();photos.clear();handles.clear();busy=false;error='Telegram session closed.';
      });
    });
    unawaited(load());
  }
  @override void dispose(){changes.cancel();auth.cancel();super.dispose();}
  Future<void> load({bool more=false})async{
    if(!live||busy)return;
    setState((){busy=true;error='';});
    try{
      final result=await widget.request('getChatJoinRequests',{
        'chat_id':widget.chatId,'invite_link':'','query':'',
        'offset_request':more?cursor:null,'limit':30,
      });
      if(!live)return;
      final raw=result['requests'];
      if(raw is! List)throw StateError('Invalid response');
      final batch=raw.whereType<Map>().where((r)=>r['user_id'] is int)
          .map((r)=>Map<String,dynamic>.from(r)).toList();
      if(!more)rows.clear();
      final before=rows.length;
      for(final row in batch){rows[row['user_id'] as int]=row;}
      total=(result['total_count'] as int?)??rows.length;
      cursor=batch.isNotEmpty&&rows.length>before&&rows.length<total?batch.last:null;
      for(final id in rows.keys.where((id)=>!names.containsKey(id)).toList()){
        names[id]='User $id';
        unawaited(resolve(id));
      }
    }catch(_){
      if(live){rows.clear();cursor=null;error='Could not load requests. Check Telegram admin permissions and retry.';}
    }finally{finish();}
  }
  void finish(){
    if(!live)return;
    setState((){busy=false;confirming=false;});
    if(dirty){dirty=false;unawaited(load());}
  }
  Future<void> resolve(int id)async{
    try{
      final u=await widget.request('getUser',{'user_id':id});
      final name=[u['first_name'],u['last_name']].whereType<String>().join(' ').trim();
      if(!live||u['id']!=id||!rows.containsKey(id))return;
      final usernames=u['usernames'];
      final active=usernames is Map?usernames['active_usernames']:null;
      final username=active is List&&active.isNotEmpty?active.first:u['username'];
      setState((){
        if(name.isNotEmpty)names[id]=name;
        if(username is String&&username.isNotEmpty)handles[id]='@$username';
      });
      final profile=u['profile_photo'];
      final photo=profile is Map?profile['small']:null;
      if(photo is! Map||photo['id'] is! int)return;
      final local=photo['local'];
      final file=local is Map&&local['is_downloading_completed']==true?photo:
        await widget.request('downloadFile',{'file_id':photo['id'],'priority':4,'offset':0,'limit':0,'synchronous':true});
      if(!live||!rows.containsKey(id)||file['id']!=photo['id'])return;
      final saved=file['local'];
      if(saved is Map&&saved['is_downloading_completed']==true&&saved['path'] is String&&saved['path']!=''){
        setState(()=>photos[id]=saved['path'] as String);
      }
    }catch(_){}
  }
  Future<void> accept([int? id])async{
    if(!live||busy||rows.isEmpty||error.isNotEmpty)return;
    setState((){busy=true;confirming=id==null;});
    try{
      if(id==null){
        final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
          title:const Text('Accept all requests?'),
          content:Text('Approve all pending requests in ${widget.title}, including people on other pages and new requests pending when Telegram processes this action.'),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Accept all')),
          ]));
        if(ok!=true||!live)return;
        setState(()=>confirming=false);
      }
      if(!live)return;
      final result=await widget.request(id==null?'processChatJoinRequests':'processChatJoinRequest',{
        'chat_id':widget.chatId,'approve':true,
        if(id==null)'invite_link':'' else 'user_id':id,
      });
      if(!live)return;
      if(result['@type']!='ok')throw StateError('Unconfirmed');
      if(id==null){rows.clear();}else{rows.remove(id);}
      dirty=true;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(id==null?'Requests accepted':'Request accepted')));
    }catch(_){
      if(live)error='Approval not confirmed. Refresh before trying again.';
    }finally{finish();}
  }
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Join requests'),actions:[
      IconButton(tooltip:'Refresh',onPressed:busy||ended?null:()=>load(),icon:const Icon(Icons.refresh)),
    ]),
    body:SafeArea(child:Column(children:[
      ListTile(title:Text(widget.title,maxLines:1,overflow:TextOverflow.ellipsis),
        subtitle:Text('$total pending'),
        trailing:FilledButton(onPressed:busy||ended||rows.isEmpty||error.isNotEmpty?null:()=>accept(),child:const Text('Accept all'))),
      if(busy&&!confirming)const LinearProgressIndicator(),
      if(error.isNotEmpty)Padding(padding:const EdgeInsets.all(16),child:Text(error)),
      if(!busy&&error.isEmpty&&rows.isEmpty)const Padding(padding:EdgeInsets.all(24),child:Text('No pending requests')),
      Expanded(child:ListView.builder(itemCount:rows.length+(cursor!=null?1:0),itemBuilder:(context,i){
        if(i==rows.length)return TextButton(onPressed:busy?null:()=>load(more:true),child:const Text('Load more'));
        final id=rows.keys.elementAt(i);
        final bio=rows[id]?['bio']?.toString().trim()??'';
        final name=names[id]??'User $id';
        final path=photos[id];
        final initial=Text(name.characters.first.toUpperCase(),style:const TextStyle(fontWeight:FontWeight.bold,color:Color(0xff80f0be)));
        return Card(key:ValueKey(id),margin:const EdgeInsets.fromLTRB(12,4,12,4),color:const Color(0xff101b17),
          child:ListTile(contentPadding:const EdgeInsets.symmetric(horizontal:12,vertical:5),
          leading:CircleAvatar(radius:22,backgroundColor:const Color(0xff214338),
            child:path==null?initial:ClipOval(child:Image.file(File(path),width:44,height:44,cacheWidth:144,fit:BoxFit.cover,errorBuilder:(_,__,___)=>initial))),
          title:Text(name,style:const TextStyle(fontWeight:FontWeight.w600,color:Colors.white),maxLines:1,overflow:TextOverflow.ellipsis),
          subtitle:Text([handles[id]??'ID $id',if(bio.isNotEmpty)bio].join(' · '),style:const TextStyle(fontSize:12,color:Color(0xffadc3b9)),maxLines:2,overflow:TextOverflow.ellipsis),
          trailing:OutlinedButton(onPressed:busy||error.isNotEmpty?null:()=>accept(id),child:const Text('Accept'))));
      })),
    ])));
}

int mayaPendingCount(Object? pending,{required bool allowed}){
  if(!allowed||pending is! Map)return 0;
  final count=pending['total_count'];
  return count is int&&count>0?count:0;
}
