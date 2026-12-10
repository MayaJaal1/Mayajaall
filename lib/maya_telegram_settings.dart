part of 'maya_telegram_native.dart';

extension _MayaGramSettings on _MayaTelegramNativeScreenState {
  bool _settingsValid(_TdSession session)=>_valid&&identical(session,_td)&&session.auth=='authorizationStateReady';

  Future<void> _openMayaGramSettings() async {
    if(!_valid||_state!='authorizationStateReady'||_manageBusy)return;
    final session=_td;
    setState(()=>_manageBusy=true);
    try{
      while(_settingsValid(session)){
        final me=await session.request('getMe',const {},const Duration(seconds:8));
        if(!_settingsValid(session))return;
        final usernames=me['usernames'];
        final active=usernames is Map?usernames['active_usernames']:null;
        final username=active is List&&active.isNotEmpty?active.first.toString():me['username']?.toString()??'';
        final name=[me['first_name'],me['last_name']].whereType<String>().where((v)=>v.isNotEmpty).join(' ');
        final photo=me['profile_photo'];
        final autoJoinKey=me['id'] is int?_premiereAutoJoinKey(me['id'] as int):null;
        final preferences=await SharedPreferences.getInstance();
        await preferences.reload();
        if(!_settingsValid(session))return;
        final autoJoin=autoJoinKey!=null&&preferences.getBool(autoJoinKey)==true;
        final action=await Navigator.of(context).push<String>(MaterialPageRoute(builder:(page)=>Scaffold(
          backgroundColor:AppThemes.kBg,appBar:AppBar(title:const Text('MayaGram Settings')),
          body:SafeArea(child:ListView(padding:const EdgeInsets.symmetric(vertical:14),children:[
            Center(child:ClipOval(child:SizedBox(width:96,height:96,
              child:_image(photo is Map&&photo['small'] is Map?photo['small'] as Map:null,
                const CircleAvatar(backgroundColor:AppThemes.kCardBg,child:Icon(Icons.person,size:48,color:AppThemes.kGreen)),width:96,height:96)))),
            const SizedBox(height:14),
            Center(child:Text(name.isEmpty?'Telegram account':name,style:const TextStyle(fontSize:23,fontWeight:FontWeight.w800))),
            if(username.isNotEmpty)Center(child:Text('@'+username,style:const TextStyle(color:AppThemes.kGreen,fontSize:16))),
            if(me['phone_number']?.toString().isNotEmpty==true)Center(child:Text('+'+me['phone_number'].toString(),style:const TextStyle(color:Colors.white60))),
            const SizedBox(height:24),
            for(final entry in const [
              ('profile','Edit profile',Icons.edit_outlined),
              ('notifications','Notifications and sounds',Icons.notifications_outlined),
              ('privacy','Privacy and security',Icons.shield_outlined),
              ('sessions','Active sessions',Icons.phone_android_outlined),
              ('storage','Telegram cache',Icons.sd_storage_outlined),
              ('search','Clear recent searches',Icons.history),
              ('proxy','Connection and proxy',Icons.link),
            ])ListTile(leading:Icon(entry.$3,color:AppThemes.kGreen),title:Text(entry.$2),
              trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(page,entry.$1)),
            if(autoJoinKey!=null)SwitchListTile(
              secondary:const Icon(Icons.play_circle_outline,color:AppThemes.kGreen),
              title:const Text('Automatic Premiere channel joining'),
              subtitle:const Text('When needed, join a public or invited private Telegram channel on poster tap. This changes your Telegram memberships.'),
              value:autoJoin,
              onChanged:(value)=>Navigator.pop(page,value?'premiereJoinOn':'premiereJoinOff'),
            ),
            const Divider(),
            ListTile(leading:const Icon(Icons.person_outline),title:Text(name),subtitle:const Text('Current Telegram account'),trailing:const Icon(Icons.check,color:AppThemes.kGreen)),
            ListTile(leading:const Icon(Icons.logout,color:Colors.redAccent),title:const Text('Log out',style:TextStyle(color:Colors.redAccent)),onTap:()=>Navigator.pop(page,'logout')),
          ])),
        )));
        if(action==null||!_settingsValid(session))return;
        try{
          switch(action){
            case 'profile':await _editMayaGramProfile(session,me,username);break;
            case 'notifications':await _mayaGramNotifications(session);break;
            case 'privacy':await _mayaGramPrivacy(session);break;
            case 'sessions':await _mayaGramSessions(session);break;
            case 'storage':await _mayaGramStorage(session);break;
            case 'search':
              if(await _communityConfirm('Clear search history?','Remove recent MayaGram searches on this device.')&&_settingsValid(session)){
                _search.clear();_queueSearch('',remember:false);await _clearSearchHistory();
              }break;
            case 'proxy':await _mayaGramProxyStatus(session);break;
            case 'premiereJoinOn':
            case 'premiereJoinOff':
              if(autoJoinKey==null||!_settingsValid(session))break;
              final enabled=action=='premiereJoinOn';
              if(enabled&&!await _communityConfirm('Enable automatic channel joining?','When you tap a Premiere poster, MayaGram may join its public or invited private Telegram channel if needed. This adds the channel to your Telegram account and may give access to its other posts. You can turn this off at any time.'))break;
              final currentKey=await _currentPremiereAutoJoinKey();
              if(!_settingsValid(session)||currentKey!=autoJoinKey)break;
              if(!await preferences.setBool(autoJoinKey,enabled))throw StateError('Preference not saved');
              if(_settingsValid(session))_communityNotice(enabled?'Automatic Premiere joining enabled.':'Automatic Premiere joining disabled.');
              break;
            case 'logout':
              if(await _communityConfirm('Log out of Telegram?','This ends the MayaGram Telegram session on this device. Your MayaJaal Google account remains signed in.')&&_settingsValid(session)){
                await _clearSearchHistory();
                if(!_settingsValid(session))return;
                setState(()=>_logoutRequested=true);
                try{
                  await session.request('logOut',const {},const Duration(seconds:30));
                }catch(_){
                  if(_settingsValid(session))setState(()=>_logoutRequested=false);
                  rethrow;
                }
                return;
              }break;
          }
        }catch(_){if(_settingsValid(session))_communityNotice('Telegram could not complete this settings action. Check connection and try again.');}
      }
    }catch(_){if(_valid)_communityNotice('Unable to load Telegram account settings.');}
    finally{if(_valid)setState(()=>_manageBusy=false);}
  }

  Future<void> _editMayaGramProfile(_TdSession session,Map<String,dynamic> me,String username)async{
    final selection=await showModalBottomSheet<String>(context:context,builder:(sheet)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      for(final entry in const [('name','Edit name',Icons.person_outline),('username','Edit username',Icons.email_outlined),('bio','Edit bio',Icons.description_outlined),('photo','Change profile photo',Icons.photo_camera_outlined)])
        ListTile(leading:Icon(entry.$3),title:Text(entry.$2),onTap:()=>Navigator.pop(sheet,entry.$1)),
    ])));
    if(selection==null||!_settingsValid(session))return;
    switch(selection){
      case 'name':
        final first=await _communityText('First name','First name',initial:me['first_name']?.toString()??'',max:64);
        if(first==null||first.trim().isEmpty||!_settingsValid(session))return;
        final last=await _communityText('Last name','Last name (optional)',initial:me['last_name']?.toString()??'',max:64);
        if(last==null||!_settingsValid(session))return;
        await session.request('setName',{'first_name':first,'last_name':last});break;
      case 'username':
        final value=await _communityText('Username','Public username (blank removes it)',initial:username,max:32);
        if(value==null||!_settingsValid(session))return;
        final clean=value.replaceFirst(RegExp(r'^@'),'');
        if(clean.isNotEmpty&&!RegExp(r'^[A-Za-z][A-Za-z0-9_]{4,31}$').hasMatch(clean)){_communityNotice('Invalid Telegram username.');return;}
        await session.request('setUsername',{'username':clean});break;
      case 'bio':
        final full=await session.request('getUserFullInfo',{'user_id':me['id']});
        if(!_settingsValid(session))return;
        final bio=full['bio'];
        final value=await _communityText('Bio','About you',initial:bio is Map?bio['text']?.toString()??'':bio?.toString()??'',max:140);
        if(value==null||!_settingsValid(session))return;
        await session.request('setBio',{'bio':value});break;
      case 'photo':
        final picked=await FilePicker.platform.pickFiles(type:FileType.image,allowMultiple:false);
        final path=picked?.files.single.path;
        if(path==null||!_settingsValid(session))return;
        await session.request('setProfilePhoto',{'photo':{'@type':'inputChatPhotoStatic','photo':{'@type':'inputFileLocal','path':path}},'is_public':false},const Duration(seconds:60));break;
    }
    if(_settingsValid(session))_communityNotice('Telegram profile updated.');
  }

  Future<void> _mayaGramNotifications(_TdSession session)async{
    final scopes=const [('Private chats','notificationSettingsScopePrivateChats'),('Groups','notificationSettingsScopeGroupChats'),('Channels','notificationSettingsScopeChannelChats')];
    final values=<String,Map<String,dynamic>>{};
    for(final item in scopes){
      values[item.$2]=await session.request('getScopeNotificationSettings',{'scope':{'@type':item.$2}});
    }
    if(!_settingsValid(session))return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(page)=>StatefulBuilder(builder:(ctx,update)=>Scaffold(
      appBar:AppBar(title:const Text('Notifications and sounds')),
      body:ListView(children:[
        const ListTile(subtitle:Text('Telegram notification settings for each chat type.')),
        for(final item in scopes)SwitchListTile(title:Text(item.$1),
          value:(values[item.$2]?['mute_for'] as num? ?? 0)==0,
          onChanged:(enabled)async{
            if(!_settingsValid(session))return;
            final next={...values[item.$2]!, 'mute_for':enabled?0:2147483647};
            try{
              await session.request('setScopeNotificationSettings',{'scope':{'@type':item.$2},'notification_settings':next});
              if(ctx.mounted&&_settingsValid(session))update(()=>values[item.$2]=next);
            }catch(_){if(ctx.mounted)ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Telegram did not save this change.')));}
          }),
      ]),
    ))));
  }

  Future<void> _mayaGramPrivacy(_TdSession session)async{
    final settings=const [('Phone number','userPrivacySettingShowPhoneNumber'),('Last seen and online','userPrivacySettingShowStatus'),('Profile photo','userPrivacySettingShowProfilePhoto'),('Group invitations','userPrivacySettingAllowChatInvites')];
    final selected=await showModalBottomSheet<String>(context:context,builder:(sheet)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      for(final item in settings)ListTile(title:Text(item.$1),trailing:const Icon(Icons.chevron_right),onTap:()=>Navigator.pop(sheet,item.$2)),
    ])));
    if(selected==null||!_settingsValid(session))return;
    final setting={'@type':selected};
    final response=await session.request('getUserPrivacySettingRules',{'setting':setting});
    if(!_settingsValid(session))return;
    final rules=response['rules'];
    final current=rules is List&&rules.length==1&&rules.first is Map?rules.first['@type']:null;
    final choices=const [('Everybody','userPrivacySettingRuleAllowAll'),('My contacts','userPrivacySettingRuleAllowContacts'),('Nobody','userPrivacySettingRuleRestrictAll')];
    final choice=await showModalBottomSheet<String>(context:context,builder:(sheet)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(current==null)const ListTile(subtitle:Text('Custom privacy rules or exceptions are currently configured. Choosing a new rule replaces them.')),
      for(final item in choices)ListTile(title:Text(item.$1),trailing:current==item.$2?const Icon(Icons.check,color:AppThemes.kGreen):null,onTap:()=>Navigator.pop(sheet,item.$2)),
    ])));
    if(choice==null||choice==current||!_settingsValid(session))return;
    if(!await _communityConfirm('Change Telegram privacy?','This replaces the existing rule and any exceptions for this setting.')||!_settingsValid(session))return;
    await session.request('setUserPrivacySettingRules',{'setting':setting,'rules':{'@type':'userPrivacySettingRules','rules':[{'@type':choice}]}});
    if(_settingsValid(session))_communityNotice('Privacy setting saved.');
  }

  Future<void> _mayaGramSessions(_TdSession session)async{
    final response=await session.request('getActiveSessions');
    if(!_settingsValid(session))return;
    final rows=(response['sessions'] is List?response['sessions'] as List:const []).whereType<Map>().toList();
    final id=await Navigator.of(context).push<int>(MaterialPageRoute(builder:(page)=>Scaffold(
      appBar:AppBar(title:Text('Active sessions · '+rows.length.toString())),
      body:ListView(children:[
        for(final row in rows)ListTile(leading:const Icon(Icons.phone_android_outlined),
          title:Text((row['device_model']??'Device').toString()+' · '+(row['application_name']??'Telegram').toString()),
          subtitle:Text(row['is_current']==true?'Current session':((row['platform']??'').toString()+' '+(row['system_version']??'').toString()).trim()),
          trailing:row['is_current']==true?const Icon(Icons.check,color:AppThemes.kGreen):const Icon(Icons.logout),
          onTap:row['is_current']==true||row['id'] is! int?null:()=>Navigator.pop(page,row['id'] as int)),
      ]),
    )));
    if(id==null||!_settingsValid(session))return;
    if(await _communityConfirm('Terminate this session?','The selected device will be signed out of your Telegram account.')&&_settingsValid(session)){
      await session.request('terminateSession',{'session_id':id});
      if(_settingsValid(session))_communityNotice('Session terminated.');
    }
  }

  Future<void> _mayaGramStorage(_TdSession session)async{
    final stats=await session.request('getStorageStatistics',{'chat_limit':0});
    if(!_settingsValid(session))return;
    final bytes=(stats['size'] as num?)??0;
    if(!await _communityConfirm('Telegram cache · '+(bytes/1048576).toStringAsFixed(1)+' MB','Clear Telegram cached media from this device? Messages and exported downloads are not deleted.')||!_settingsValid(session))return;
    if(session._playingFiles.isNotEmpty||_downloading){_communityNotice('Close active videos and downloads before clearing cache.');return;}
    await session.request('optimizeStorage',{'size':0,'ttl':0,'count':0,'immunity_delay':0,'file_types':[],'chat_ids':[],'exclude_chat_ids':[],'return_deleted_file_statistics':true,'chat_limit':0},const Duration(seconds:90));
    _imageCache.clear();
    if(_settingsValid(session))_communityNotice('Telegram cache cleared.');
  }

  Future<void> _mayaGramProxyStatus(_TdSession session)async{
    final response=await session.request('getProxies');
    if(!_settingsValid(session))return;
    final rows=(response['proxies'] is List?response['proxies'] as List:const []).whereType<Map>().toList();
    final choice=await showModalBottomSheet<int>(context:context,builder:(sheet)=>SafeArea(child:ListView(shrinkWrap:true,children:[
      ListTile(title:const Text('Direct connection'),trailing:rows.any((r)=>r['is_enabled']==true)?null:const Icon(Icons.check,color:AppThemes.kGreen),onTap:()=>Navigator.pop(sheet,0)),
      for(final row in rows)if(row['id'] is int)ListTile(title:Text((row['server']??'').toString()+':'+(row['port']??'').toString()),trailing:row['is_enabled']==true?const Icon(Icons.check,color:AppThemes.kGreen):null,onTap:()=>Navigator.pop(sheet,row['id'] as int)),
    ])));
    if(choice==null||!_settingsValid(session))return;
    await session.request(choice==0?'disableProxy':'enableProxy',choice==0?{}:{'proxy_id':choice});
    if(_settingsValid(session))_communityNotice('Connection preference saved.');
  }
}
