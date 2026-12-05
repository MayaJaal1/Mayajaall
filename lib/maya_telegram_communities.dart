part of 'maya_telegram_native.dart';

extension _MayaTelegramCommunities on _MayaTelegramNativeScreenState {
  Future<String?> _communityText(String title,String hint,{String initial='',int max=255})async{
    String value=initial;
    return showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:TextFormField(initialValue:initial,maxLength:max,
        decoration:InputDecoration(hintText:hint),onChanged:(v)=>value=v),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,value.trim()),child:const Text('Save'))]));
  }
  Future<bool> _communityConfirm(String title,String description)async{
    return await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),
      content:Text(description),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
      FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm'))]))==true;
  }
  void _communityNotice(String text){if(_valid)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));}
  bool _communityRight(Map? status,String key){
    final rights=status?['rights'];
    return status?['@type']=='chatMemberStatusCreator'||
      (status?['@type']=='chatMemberStatusAdministrator'&&rights is Map&&rights[key]==true);
  }
  Future<void> _createCommunity(bool channel)async{
    if(!_valid||_manageBusy||_browseBusy)return;
    final name=await _communityText(channel?'Create Telegram channel':'Create Telegram group','Name',max:128);
    if(!_valid||name==null||name.isEmpty)return;
    final description=await _communityText('Description','Optional description');
    if(!_valid||description==null)return;
    if(!await _communityConfirm('Create community','Create "$name" in your Telegram account? It will initially be private.'))return;
    if(!_valid)return;
    setState(()=>_manageBusy=true);
    try{
      final chat=await _td.request('createNewSupergroupChat',{'title':name,'is_channel':channel,'description':description,'is_forum':false,'for_import':false});
      if(!_valid||chat['id'] is! int)return;
      if (channel) _ownedChannels[chat['id'] as int] = true;
      setState(()=>_chats=[chat,..._chats.where((c)=>c['id']!=chat['id'])]);
      await _loadMessages(chat);
    }catch(_){_communityNotice('Telegram could not create the community. Check account limits.');}
    finally{if(_valid)setState(()=>_manageBusy=false);}
  }
  Future<void> _manageCommunity()async{
    final id=_chatId;
    if(!_valid||id==null||_manageBusy||!_isGroupChat)return;
    try{
      final chat=await _td.request('getChat',{'chat_id':id});
      final type=chat['type'];
      if(type is! Map||!_valid||_chatId!=id)return;
      final supergroup=type['@type']=='chatTypeSupergroup';
      final group=supergroup?await _td.request('getSupergroup',{'supergroup_id':type['supergroup_id']}):await _td.request('getBasicGroup',{'basic_group_id':type['basic_group_id']});
      if(!_valid||_chatId!=id)return;
      final raw=group['status'],status=raw is Map?raw:null;
      final owner=status?['@type']=='chatMemberStatusCreator';
      final action=await showModalBottomSheet<String>(context:context,isScrollControlled:true,builder:(ctx)=>SafeArea(child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ListTile(title:Text(chat['title']?.toString()??'Community'),subtitle:Text(owner?'Owner':status?['@type']=='chatMemberStatusAdministrator'?'Administrator':'Member')),
        ListTile(leading:const Icon(Icons.people_outline),title:const Text('Members and administrators'),onTap:()=>Navigator.pop(ctx,'members')),
        if(_communityRight(status,'can_change_info'))...[
          ListTile(leading:const Icon(Icons.edit),title:const Text('Change name'),onTap:()=>Navigator.pop(ctx,'title')),
          ListTile(leading:const Icon(Icons.description_outlined),title:const Text('Change description'),onTap:()=>Navigator.pop(ctx,'description')),
          ListTile(leading:const Icon(Icons.photo_camera_outlined),title:const Text('Change photo'),onTap:()=>Navigator.pop(ctx,'photo')),
        ],
        if(owner&&supergroup)ListTile(leading:const Icon(Icons.public),title:const Text('Public username / private'),onTap:()=>Navigator.pop(ctx,'username')),
        if(_communityRight(status,'can_invite_users'))...[
          ListTile(leading:const Icon(Icons.link),title:const Text('Create invite link'),onTap:()=>Navigator.pop(ctx,'invite')),
          ListTile(leading:const Icon(Icons.person_add),title:const Text('Add member by username'),onTap:()=>Navigator.pop(ctx,'add')),
        ],
        ListTile(leading:const Icon(Icons.notifications_outlined),title:const Text('Mute / unmute notifications'),onTap:()=>Navigator.pop(ctx,'mute')),
        if(!owner)ListTile(leading:const Icon(Icons.logout),title:const Text('Leave community'),onTap:()=>Navigator.pop(ctx,'leave')),
      ]))));
      if(!_valid||_chatId!=id||action==null)return;
      setState(()=>_manageBusy=true);
      if(action=='members'){await _communityMembers(chat,status);return;}
      if(action=='title'||action=='description'){
        final value=await _communityText(action=='title'?'Change name':'Change description',action=='title'?'Name':'Description',initial:action=='title'?chat['title']?.toString()??'':'',max:action=='title'?128:255);
        if(!_valid||_chatId!=id||value==null||(action=='title'&&value.isEmpty))return;
        await _td.request(action=='title'?'setChatTitle':'setChatDescription',{'chat_id':id,(action=='title'?'title':'description'):value});
        if(_valid&&action=='title')setState(()=>_chatTitle=value);
      }else if(action=='photo'){
        final picked=await FilePicker.platform.pickFiles(type:FileType.image,allowMultiple:false,withData:false);
        final p=picked?.files.single.path;
        if(!_valid||_chatId!=id||p==null)return;
        await _td.request('setChatPhoto',{'chat_id':id,'photo':{'@type':'inputChatPhotoStatic','photo':{'@type':'inputFileLocal','path':p}}});
      }else if(action=='username'){
        final value=await _communityText('Public username','Leave empty to make private',max:32);
        if(!_valid||_chatId!=id||value==null)return;
        final name=value.replaceFirst(RegExp(r'^@'),'');
        if(name.isNotEmpty&&!RegExp(r'^[A-Za-z][A-Za-z0-9_]{4,31}$').hasMatch(name)){_communityNotice('Invalid Telegram username.');return;}
        if(!await _communityConfirm('Change visibility',name.isEmpty?'Remove public username?':'Make this community available at t.me/$name?'))return;
        if(!_valid||_chatId!=id)return;
        await _td.request('setSupergroupUsername',{'supergroup_id':type['supergroup_id'],'username':name});
      }else if(action=='invite'){
        final result=await _td.request('createChatInviteLink',{'chat_id':id,'name':'MayaJaal','expiration_date':0,'member_limit':0,'creates_join_request':false});
        final link=result['invite_link'];
        if(!_valid||_chatId!=id||link is! String)return;
        await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Invite link'),content:SelectableText(link),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close')),TextButton(onPressed:()async{await Clipboard.setData(ClipboardData(text:link));if(ctx.mounted)Navigator.pop(ctx);},child:const Text('Copy'))]));
      }else if(action=='add'){
        final name=await _communityText('Add member','Telegram username',max:32);
        if(!_valid||_chatId!=id||name==null||name.isEmpty)return;
        final u=await _td.request('searchPublicChat',{'username':name.replaceFirst(RegExp(r'^@'),'')});
        final ut=u['type'];
        if(ut is! Map||ut['@type']!='chatTypePrivate'||ut['user_id'] is! int){_communityNotice('Choose a Telegram user.');return;}
        if(!_valid||_chatId!=id||!await _communityConfirm('Add member','Invite '+(u['title']?.toString()??name)+' to '+_chatTitle+'?'))return;
        if(!_valid||_chatId!=id)return;
        await _td.request('addChatMember',{'chat_id':id,'user_id':ut['user_id'],'forward_limit':0});
      }else if(action=='mute'){
        final old=chat['notification_settings'];
        final muted=old is Map&&old['mute_for'] is num&&(old['mute_for'] as num)>0;
        await _td.request('setChatNotificationSettings',{'chat_id':id,'notification_settings':{'@type':'chatNotificationSettings',if(old is Map)...Map<String,dynamic>.from(old),'use_default_mute_for':false,'mute_for':muted?0:2147483647}});
      }else if(action=='leave'){
        if(!await _communityConfirm('Leave community','Leave '+_chatTitle+' on Telegram?'))return;
        if(!_valid||_chatId!=id)return;
        await _td.request('leaveChat',{'chat_id':id});
        if(_valid){setState(()=>_chats.removeWhere((c)=>c['id']==id));await _loadChats();}
        return;
      }
      _communityNotice('Telegram settings updated.');
    }catch(_){_communityNotice('Telegram rejected this action. Check permissions, limits or connection.');}
    finally{if(_valid)setState(()=>_manageBusy=false);}
  }
  Future<void> _communityMembers(Map chat,Map? status)async{
    final id=chat['id'],type=chat['type'];
    if(!_valid||id!=_chatId||type is! Map)return;
    try{
      final result=type['@type']=='chatTypeSupergroup'
        ?await _td.request('getSupergroupMembers',{'supergroup_id':type['supergroup_id'],'filter':{'@type':'supergroupMembersFilterRecent'},'offset':0,'limit':100})
        :await _td.request('getBasicGroupFullInfo',{'basic_group_id':type['basic_group_id']});
      final raw=result['members'];
      if(raw is! List){_communityNotice('No member list available.');return;}
      final me=await _td.request('getMe');
      final people=await Future.wait(raw.whereType<Map>().map((member)async{
        final sender=member['member_id'];
        if(sender is! Map||sender['@type']!='messageSenderUser'||sender['user_id'] is! int)return null;
        try{
          final u=await _td.request('getUser',{'user_id':sender['user_id']},const Duration(seconds:10));
          final name=[u['first_name'],u['last_name']].whereType<String>().join(' ').trim();
          return <String,dynamic>{'id':sender['user_id'],'name':name.isEmpty?'Telegram member':name,'status':member['status']};
        }catch(_){return null;}
      }));
      if(!_valid||_chatId!=id)return;
      final list=people.whereType<Map<String,dynamic>>().toList();
      final chosen=await showModalBottomSheet<Map<String,dynamic>>(context:context,isScrollControlled:true,builder:(ctx)=>SafeArea(child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.7,child:Column(children:[
        ListTile(title:const Text('Members'),subtitle:Text('Showing '+list.length.toString()+' available members')),
        Expanded(child:ListView.builder(itemCount:list.length,itemBuilder:(ctx,i){
          final p=list[i],st=p['status'];final role=st is Map?st['@type']?.toString()??'':'';
          final canAct=p['id']!=me['id']&&role!='chatMemberStatusCreator'&&(_communityRight(status,'can_restrict_members')||_communityRight(status,'can_promote_members'));
          return ListTile(leading:const Icon(Icons.person_outline),title:Text(p['name'].toString()),subtitle:Text(role.replaceFirst('chatMemberStatus','')),onTap:canAct?()=>Navigator.pop(ctx,p):null);
        })),
      ]))));
      if(!_valid||_chatId!=id||chosen==null)return;
      final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ListTile(title:Text(chosen['name'].toString())),
        if(_communityRight(status,'can_restrict_members'))ListTile(leading:const Icon(Icons.person_remove_outlined),title:const Text('Remove member'),onTap:()=>Navigator.pop(ctx,'remove')),
        if(_communityRight(status,'can_promote_members'))ListTile(leading:const Icon(Icons.admin_panel_settings_outlined),title:const Text('Promote with limited rights'),onTap:()=>Navigator.pop(ctx,'promote')),
        if(_communityRight(status,'can_promote_members'))ListTile(leading:const Icon(Icons.person_outline),title:const Text('Remove administrator rights'),onTap:()=>Navigator.pop(ctx,'demote')),
      ])));
      if(!_valid||_chatId!=id||action==null)return;
      if(!await _communityConfirm('Confirm member change',action+' '+chosen['name'].toString()+' in '+_chatTitle+'?'))return;
      if(!_valid||_chatId!=id)return;
      final next=action=='remove'?{'@type':'chatMemberStatusLeft'}:action=='demote'?{'@type':'chatMemberStatusMember'}:{
        '@type':'chatMemberStatusAdministrator','custom_title':'','can_be_edited':true,'rights':{'@type':'chatAdministratorRights','can_manage_chat':true,'can_invite_users':true}};
      await _td.request('setChatMemberStatus',{'chat_id':id,'member_id':{'@type':'messageSenderUser','user_id':chosen['id']},'status':next});
      _communityNotice('Member settings updated.');
    }catch(_){_communityNotice('Member list or action unavailable for this account.');}
  }
}
