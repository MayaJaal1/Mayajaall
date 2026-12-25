part of 'maya_telegram_native.dart';

extension _MayaTelegramCommunities on _MayaTelegramNativeScreenState {
  Future<String?> _communityText(String title,String hint,{String initial='',int max=255})async{
    var value = initial;
    final multipleLines = hint.toLowerCase().contains('description');
    return Navigator.of(context).push<String>(MaterialPageRoute(builder: (page) => Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        TextButton(onPressed: () => Navigator.pop(page, value.trim()), child: const Text('Save')),
      ]),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(18), children: [
        TextFormField(initialValue: initial, maxLength: max, minLines: multipleLines ? 7 : 1,
          maxLines: multipleLines ? null : 1, autofocus: true,
          decoration: InputDecoration(labelText: hint, alignLabelWithHint: multipleLines),
          onChanged: (text) => value = text),
      ])),
    )));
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
    if(!_valid||_manageBusy||_browseBusy||_state!='authorizationStateReady')return;
    final session=_td;
    final kind=channel?'channel':'group';
    var name='',description='',error='';
    var creating=false,uncertain=false;
    setState(()=>_manageBusy=true);
    Map<String,dynamic>? created;
    try{
      created=await Navigator.of(context).push<Map<String,dynamic>>(MaterialPageRoute(builder:(route)=>StatefulBuilder(
        builder:(page,update)=>PopScope(
          canPop:!creating,
          child:Scaffold(
            appBar:AppBar(title:Text('New $kind'),actions:[
              TextButton(onPressed:creating||uncertain?null:() async {
                Map<String,dynamic> fields;
                try{
                  fields=MayaTelegramUi.createCommunityFields(title:name,description:description,channel:channel);
                } on FormatException catch(e){update(()=>error=e.message);return;}
                if(!_valid||!identical(session,_td)||session.auth!='authorizationStateReady'){
                  update(()=>error='Sign in to Telegram again before creating a $kind.');return;
                }
                update((){creating=true;error='';});
                try{
                  final chat=await session.request('createNewSupergroupChat',fields,const Duration(seconds:60));
                  if(chat['id'] is! int||chat['@type']!='chat')throw const FormatException('Telegram returned an unexpected response. Refresh your chats before retrying.');
                  if(page.mounted&&_valid&&identical(session,_td)&&session.auth=='authorizationStateReady'){
                    Navigator.of(page).pop(chat);
                  }
                }on TimeoutException{
                  if(page.mounted)update((){uncertain=true;error='Telegram did not confirm creation. Close this page and refresh My Channels before trying again.';});
                }on StateError catch(e){
                  if(page.mounted)update(()=>error=e.message.toString());
                }on FormatException catch(e){
                  if(page.mounted)update((){uncertain=true;error=e.message;});
                }catch(_){
                  if(page.mounted)update((){uncertain=true;error='Connection interrupted. Refresh your chats before trying again.';});
                }finally{
                  if(page.mounted)update(()=>creating=false);
                }
              },child:Text(creating?'Creating…':'Create')),
            ]),
            body:SafeArea(child:ListView(padding:const EdgeInsets.all(18),children:[
              Center(child:CircleAvatar(radius:38,backgroundColor:AppThemes.kCardBg,
                child:Icon(channel?Icons.campaign_outlined:Icons.group_add_outlined,size:36,color:AppThemes.kGreen))),
              const SizedBox(height:20),
              TextField(autofocus:true,enabled:!creating&&!uncertain,maxLength:128,onChanged:(text)=>name=text,
                decoration:InputDecoration(labelText:channel?'Channel name':'Group name')),
              const SizedBox(height:12),
              TextField(enabled:!creating&&!uncertain,minLines:4,maxLines:6,maxLength:255,onChanged:(text)=>description=text,
                decoration:const InputDecoration(labelText:'Description (optional)',alignLabelWithHint:true)),
              Text('Private by default. Created directly in your Telegram account. Add a public username only if you choose to make it public. Photo and members are available in Manage.',
                style:const TextStyle(color:Colors.white60,height:1.4)),
              if(creating)const Padding(padding:EdgeInsets.only(top:18),child:LinearProgressIndicator()),
              if(error.isNotEmpty)Padding(padding:const EdgeInsets.only(top:16),
                child:Text(error,style:const TextStyle(color:Colors.orangeAccent,height:1.4))),
            ])),
          ),
        ),
      )));
      if(!_valid||!identical(session,_td)||created==null)return;
      final id=created['id'] as int;
      _ownedChannels[id]=true;
      setState((){
        _search.clear();_searchResults=[];_chatFilter='All';_chatListOffset=0;
        _chats=[created!,..._chats.where((chat)=>chat['id']!=id)];
      });
      _communityNotice(channel?'Channel created on Telegram.':'Group created on Telegram.');
      await _loadMessages(created);
    }finally{if(_valid)setState(()=>_manageBusy=false);}
  }
  Future<void> _reviewJoinRequests()async{
    final id=_chatId, session=_td;
    if(id==null||!_isGroupChat||!_valid||_manageBusy||_browseBusy)return;
    bool active()=>_valid&&_chatId==id&&identical(_td,session)&&session.auth=='authorizationStateReady';
    if(!active())return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>MayaJoinRequests(
      chatId:id,title:_chatTitle,active:active,
      changes:session.messageUpdates.stream.where((e)=>e['@type']=='updateChatPendingJoinRequests'&&e['chat_id']==id),
      auth:session.authUpdates.stream,
      request:(method,args)async{
        if(!active())throw StateError('Chat closed');
        return session.request(method,args);
      },
    )));
    if(active())unawaited(_refreshPendingRequests());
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
      final admin = owner || status?['@type'] == 'chatMemberStatusAdministrator';
      final changeInfo = _communityRight(status, 'can_change_info');
      final timer = (chat['message_auto_delete_time'] as num?)?.toInt() ?? 0;
      final protected = chat['has_protected_content'] == true;
      final signed = group['sign_messages'] == true;
      final action = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (ctx) => Scaffold(
        appBar: AppBar(title: Text(_isChannelChat ? 'Manage channel' : 'Manage group')),
        body: SafeArea(child: ListView(padding: const EdgeInsets.symmetric(vertical: 12), children: [
        ListTile(leading: _chatAvatar(chat, size: 52), title: Text(chat['title']?.toString() ?? 'Community',
          style: Theme.of(ctx).textTheme.titleLarge),
          subtitle: Text(owner ? 'Owner' : admin ? 'Administrator' : 'Member')),
        const Divider(),
        ListTile(leading: const Icon(Icons.people_outline), title: const Text('Members'), onTap: () => Navigator.pop(ctx, 'members')),
        if (admin && supergroup) ...[
          ListTile(leading: const Icon(Icons.admin_panel_settings_outlined), title: const Text('Administrators'), onTap: () => Navigator.pop(ctx, 'admins')),
          ListTile(leading: const Icon(Icons.block_outlined), title: const Text('Blocked members'), onTap: () => Navigator.pop(ctx, 'blocked')),
        ],
        if(_communityRight(status,'can_change_info'))...[
          ListTile(leading:const Icon(Icons.edit),title:const Text('Change name'),onTap:()=>Navigator.pop(ctx,'title')),
          ListTile(leading:const Icon(Icons.description_outlined),title:const Text('Change description'),onTap:()=>Navigator.pop(ctx,'description')),
          ListTile(leading:const Icon(Icons.photo_camera_outlined),title:const Text('Change photo'),onTap:()=>Navigator.pop(ctx,'photo')),
        ],
        if(owner&&supergroup)ListTile(leading:const Icon(Icons.public),title:const Text('Public username / private'),onTap:()=>Navigator.pop(ctx,'username')),
        if(_communityRight(status,'can_invite_users'))...[
          ListTile(leading:const Icon(Icons.group_add_outlined),title:const Text('Join requests'),onTap:()=>Navigator.pop(ctx,'requests')),
          ListTile(leading:const Icon(Icons.link),title:const Text('Invite links'),onTap:()=>Navigator.pop(ctx,'invite')),
          ListTile(leading: const Icon(Icons.contacts_outlined), title: const Text('Add Telegram contacts'),
            onTap: () => Navigator.pop(ctx, 'contacts')),
          ListTile(leading:const Icon(Icons.person_add),title:const Text('Add member by username'),onTap:()=>Navigator.pop(ctx,'add')),
        ],
        if (changeInfo) ...[
          ListTile(leading: const Icon(Icons.timer_outlined), title: const Text('Auto-delete posts'),
            subtitle: Text(_autoDeleteLabel(timer)), onTap: () => Navigator.pop(ctx, 'timer')),
          ListTile(leading: const Icon(Icons.emoji_emotions_outlined), title: const Text('Allowed reactions'),
            onTap: () => Navigator.pop(ctx, 'reactions')),
        ],
        if (owner) ListTile(leading: const Icon(Icons.lock_outline), title: const Text('Restrict saving content'),
          subtitle: Text(protected ? 'On' : 'Off'), onTap: () => Navigator.pop(ctx, 'protection')),
        if (changeInfo && supergroup) ...[
          if (_isChannelChat) ListTile(leading: const Icon(Icons.edit_note), title: const Text('Sign posts'),
            subtitle: Text(signed ? 'On' : 'Off'), onTap: () => Navigator.pop(ctx, 'signature')),
          ListTile(leading: const Icon(Icons.forum_outlined), title: Text(_isChannelChat ? 'Linked discussion group' : 'Linked channel'),
            onTap: () => Navigator.pop(ctx, 'discussion')),
        ],
        if (admin && supergroup) ...[
          ListTile(leading: const Icon(Icons.bar_chart), title: const Text('Channel statistics'),
            onTap: () => Navigator.pop(ctx, 'stats')),
          ListTile(leading: const Icon(Icons.history), title: const Text('Recent actions'),
            onTap: () => Navigator.pop(ctx, 'events')),
        ],
        ListTile(leading:const Icon(Icons.notifications_outlined),title:const Text('Mute / unmute notifications'),onTap:()=>Navigator.pop(ctx,'mute')),
        if (!owner) ListTile(leading: const Icon(Icons.logout), title: const Text('Leave community'), onTap: () => Navigator.pop(ctx, 'leave')),
        if (owner && chat['can_be_deleted_for_all_users'] == true) ...[
          ListTile(leading: const Icon(Icons.delete_sweep_outlined), title: const Text('Delete all posts'),
            onTap: () => Navigator.pop(ctx, 'deletePosts')),
          ListTile(leading: Icon(Icons.delete_forever_outlined, color: Theme.of(ctx).colorScheme.error),
            title: Text(_isChannelChat ? 'Delete channel' : 'Delete group'), onTap: () => Navigator.pop(ctx, 'deleteChat')),
        ],
      ])))));
      if(!_valid||_chatId!=id||action==null)return;
      if(action=='requests')return _reviewJoinRequests();
      setState(()=>_manageBusy=true);
      if (const {'members', 'admins', 'blocked'}.contains(action)) { await _communityMembers(chat, status, filter: action); return; }
      if (action == 'contacts') { await _addTelegramContacts(id); return; }
      if (action == 'deletePosts') {
        if (!await _communityConfirm('Delete all posts', 'Permanently delete all posts in $_chatTitle for everyone?') ||
            !_valid || _chatId != id) return;
        await _td.request('deleteChatHistory', {'chat_id': id, 'remove_from_chat_list': false, 'revoke': true});
        if (_valid && _chatId == id) {
          setState(() { _messages = []; _selectedPosts.clear(); _hasOlderMessages = false; });
          _communityNotice('Channel history deleted.');
        }
        return;
      }
      if (action == 'deleteChat') {
        if (!await _communityConfirm('Delete permanently', 'Delete $_chatTitle and its posts for everyone? This cannot be undone.') ||
            !_valid || _chatId != id) return;
        await _td.request('deleteChat', {'chat_id': id});
        if (_valid && _chatId == id) {
          _ownedChannels.remove(id);
          _chats.removeWhere((chat) => chat['id'] == id);
          await _loadChats();
        }
        return;
      }
      if(action=='title'||action=='description'){
        var description = '';
        if (action == 'description') {
          final full = await _td.request(supergroup ? 'getSupergroupFullInfo' : 'getBasicGroupFullInfo',
            supergroup ? {'supergroup_id': type['supergroup_id']} : {'basic_group_id': type['basic_group_id']});
          if (!_valid || _chatId != id) return;
          description = full['description']?.toString() ?? '';
        }
        final value=await _communityText(action=='title'?'Change name':'Change description',action=='title'?'Name':'Description',initial:action=='title'?chat['title']?.toString()??'':description,max:action=='title'?128:255);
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
      } else if (action == 'invite') {
        await _inviteLinks(id);
        return;
      } else if (action == 'stats') {
        await _telegramStats(id);
        return;
      } else if (action == 'events') {
        await _recentActions(id);
        return;
      } else if (action == 'timer') {
        final value = await showDialog<int>(context: context, builder: (dialog) => SimpleDialog(
          title: const Text('Auto-delete new posts'), children: [
            for (final seconds in [0, 86400, 604800, 2592000])
              SimpleDialogOption(onPressed: () => Navigator.pop(dialog, seconds),
                child: Text('${_autoDeleteLabel(seconds)}${seconds == timer ? '  ✓' : ''}')),
          ]));
        if (value == null || value == timer || !_valid || _chatId != id) return;
        if (!await _communityConfirm('Change auto-delete', value == 0 ? 'Turn off auto-delete for new posts?' :
          'Automatically delete new posts after ${_autoDeleteLabel(value)}?') || !_valid || _chatId != id) return;
        await _td.request('setChatMessageAutoDeleteTime', {'chat_id': id, 'message_auto_delete_time': value});
      } else if (action == 'protection') {
        await _td.request('toggleChatHasProtectedContent', {'chat_id': id, 'has_protected_content': !protected});
        if (_valid && _chatId == id) setState(() {
          _activeChat = {..._activeChat, 'has_protected_content': !protected};
          if (!protected) _chatAdsEligible = false;
        });
      } else if (action == 'signature') {
        await _td.request('toggleSupergroupSignMessages', {'supergroup_id': type['supergroup_id'],
          'sign_messages': !signed, 'show_message_sender': false});
      } else if (action == 'reactions') {
        final value = await showDialog<String>(context: context, builder: (dialog) => SimpleDialog(
          title: const Text('Allowed reactions'), children: [
            for (final mode in ['All', 'Common emoji', 'Off'])
              SimpleDialogOption(onPressed: () => Navigator.pop(dialog, mode), child: Text(mode)),
          ]));
        if (value == null || !_valid || _chatId != id) return;
        await _td.request('setChatAvailableReactions', {'chat_id': id, 'available_reactions': {
          '@type': value == 'All' ? 'chatAvailableReactionsAll' : 'chatAvailableReactionsSome',
          'max_reaction_count': 11,
          if (value != 'All') 'reactions': [
            if (value == 'Common emoji') for (final emoji in ['👍', '❤️', '🔥', '👏', '😂', '👎'])
              {'@type': 'reactionTypeEmoji', 'emoji': emoji},
          ],
        }});
      } else if (action == 'discussion') {
        final channel = _isChannelChat;
        final groups = <Map>[];
        if (channel) {
          final options = await _td.request('getSuitableDiscussionChats', {});
          final ids = options['chat_ids'];
          if (ids is List) {
            final found = await Future.wait(ids.whereType<int>().take(50).map((target) async {
              try { return await _td.request('getChat', {'chat_id': target}); } catch (_) { return null; }
            }));
            groups.addAll(found.whereType<Map>());
          }
        } else {
          final result = await _td.request('getChats', {'chat_list': {'@type': 'chatListMain'}, 'limit': 100});
          final ids = result['chat_ids'];
          if (ids is List) {
            final found = await Future.wait(ids.whereType<int>().where((target) => target < 0).map((target) async {
              try { return await _td.request('getChat', {'chat_id': target}); } catch (_) { return null; }
            }));
            groups.addAll(found.whereType<Map>().where((row) => row['type'] is Map && row['type']['is_channel'] == true));
          }
        }
        if (!_valid || _chatId != id) return;
        final target = await Navigator.of(context).push<int>(MaterialPageRoute(builder: (page) => Scaffold(
          appBar: AppBar(title: Text(channel ? 'Link discussion group' : 'Link channel')),
          body: SafeArea(child: ListView(children: [
            for (final row in groups) ListTile(leading: _chatAvatar(row),
              title: Text('${row['title']}'), onTap: () => Navigator.pop(page, row['id'])),
            if (channel) ListTile(leading: const Icon(Icons.link_off), title: const Text('Unlink group'),
              onTap: () => Navigator.pop(page, 0)),
            if (groups.isEmpty) const ListTile(title: Text('No available chats')),
          ])),
        )));
        if (target == null || !_valid || _chatId != id) return;
        await _td.request('setChatDiscussionGroup', {
          'chat_id': channel ? id : target, 'discussion_chat_id': channel ? target : id,
        });
      }else if(action=='add'){
        await _addTelegramContacts(id);
        return;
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
  Future<void> _addTelegramContacts(int id) async {
    Future<List<Map<String, dynamic>>> findPeople(String query) async {
      final found = (await _telegramContactIds(query, limit: 80)).toSet();
      if (_valid && RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$').hasMatch(query)) {
        try {
          final chat = await _td.request('searchPublicChat', {'username': query},
            const Duration(seconds: 5));
          final type = chat['type'];
          if (type is Map && type['@type'] == 'chatTypePrivate' && type['user_id'] is int) {
            found.add(type['user_id'] as int);
          }
        } catch (_) {}
      }
      if (!_valid || _chatId != id) return [];
      final people = await Future.wait(found.map((userId) async {
        try {
          final user = await _td.request('getUser', {'user_id': userId}, const Duration(seconds: 4));
          final type = user['type'];
          if (user['id'] is int && type is Map && type['@type'] == 'userTypeRegular') return user;
        } catch (_) {}
        return null;
      }));
      return people.whereType<Map<String, dynamic>>().toList();
    }

    if (!_valid || _chatId != id) return;
    final selected = <int>{};
    var query = '';
    var generation = 0;
    var syncing = false;
    var people = findPeople(query);
    final confirmed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) =>
      StatefulBuilder(builder: (page, update) => Scaffold(
        appBar: AppBar(title: const Text('Add members'), actions: [
          TextButton(onPressed: selected.isEmpty || syncing ? null : () => Navigator.pop(page, true),
            child: Text(selected.isEmpty ? 'Add' : 'Add ${selected.length}')),
        ]),
        body: SafeArea(child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: TextField(
            decoration: const InputDecoration(hintText: 'Contact name or @username', prefixIcon: Icon(Icons.search_rounded)),
            onChanged: (value) async {
              final request = ++generation;
              query = value.trim().replaceFirst(RegExp(r'^@'), '');
              await Future<void>.delayed(const Duration(milliseconds: 280));
              if (page.mounted && _valid && _chatId == id && request == generation) {
                update(() => people = findPeople(query));
              }
            })),
          Align(alignment: Alignment.centerLeft, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextButton.icon(
              onPressed: syncing ? null : () async {
                update(() => syncing = true);
                final synced = await _syncTelegramContacts();
                if (page.mounted) {
                  update(() {
                    syncing = false;
                    if (synced) people = findPeople(query);
                  });
                }
              },
              icon: const Icon(Icons.sync_rounded), label: const Text('Sync phone contacts'),
            ),
          )),
          Expanded(child: FutureBuilder<List<Map<String, dynamic>>>(future: people, builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            final visible = snapshot.data ?? [];
            if (visible.isEmpty) return Center(child: Text(query.isEmpty
                ? 'Sync phone contacts or search by @username.'
                : 'No matching Telegram contacts.'));
            return ListView.builder(itemCount: visible.length, itemBuilder: (context, index) {
              final user = visible[index];
              final userId = user['id'] as int;
              final name = [user['first_name'], user['last_name']].whereType<String>().join(' ').trim();
              return CheckboxListTile(
                secondary: const CircleAvatar(child: Icon(Icons.person_outline_rounded)),
                value: selected.contains(userId),
                title: Text(name.isEmpty ? 'Telegram user' : name),
                onChanged: (value) => update(() {
                  if (value == true) { selected.add(userId); } else { selected.remove(userId); }
                }),
              );
            });
          })),
        ])),
      ))));
    if (confirmed != true || !_valid || _chatId != id) return;
    var failed = 0;
    final chosen = selected.toList();
    final chatType = _activeChat?['type'];
    final basicGroup = chatType is Map && chatType['@type'] == 'chatTypeBasicGroup';
    final batchSize = basicGroup ? 1 : 20;
    for (var index = 0; index < chosen.length; index += batchSize) {
      if (!_valid || _chatId != id) return;
      final batch = chosen.skip(index).take(batchSize).toList();
      try {
        final reply = await _td.request(basicGroup ? 'addChatMember' : 'addChatMembers', {
          'chat_id': id,
          if (basicGroup) 'user_id': batch.single else 'user_ids': batch,
          if (basicGroup) 'forward_limit': 0,
        });
        final rejected = reply['failed_to_add_members'];
        if (rejected is List) failed += rejected.length;
      } catch (_) { failed += batch.length; }
    }
    _communityNotice(failed == 0 ? 'Contacts added.' :
      '$failed contacts could not be added. You can share an invite link with them.');
  }

  Future<void> _inviteLinks(int id) async {
    final me = await _td.request('getMe', {});
    final counts = await _td.request('getChatInviteLinkCounts', {'chat_id': id}).catchError((Object _) => <String, dynamic>{});
    final creators = {if (me['id'] is int) me['id'] as int};
    final creatorCounts = counts['invite_link_counts'];
    if (creatorCounts is List) {
      creators.addAll(creatorCounts.whereType<Map>().map((row) => row['user_id']).whereType<int>());
    }
    final links = <Map>[];
    for (final creator in creators.take(25)) {
      try {
        final response = await _td.request('getChatInviteLinks', {'chat_id': id, 'creator_user_id': creator,
          'is_revoked': false, 'offset_date': 0, 'offset_invite_link': '', 'limit': 100});
        final list = response['invite_links'];
        if (list is List) links.addAll(list.whereType<Map>());
      } catch (_) {}
    }
    if (!_valid || _chatId != id) return;
    final selected = await showModalBottomSheet<Map>(context: context, showDragHandle: true,
      isScrollControlled: true, builder: (sheet) => SafeArea(child: SizedBox(
        height: MediaQuery.sizeOf(sheet).height * .66, child: ListView(children: [
          ListTile(title: Text('Invite links', style: Theme.of(sheet).textTheme.titleLarge)),
          ListTile(leading: const Icon(Icons.add_link), title: const Text('Create invite link'),
            onTap: () => Navigator.pop(sheet, <String, dynamic>{})),
          for (final row in links)
            ListTile(leading: const Icon(Icons.link), title: Text(row['is_primary'] == true ? 'Primary invite link' :
              (row['name']?.toString().isNotEmpty == true ? row['name'].toString() : 'Invite link')),
              subtitle: Text('${row['member_count'] ?? 0} joined'),
              onTap: () => Navigator.pop(sheet, row)),
        ]),
      )));
    if (selected == null || !_valid || _chatId != id) return;
    Map row = selected;
    if (selected.isEmpty) {
      final name = await _communityText('New invite link', 'Optional name', max: 32);
      if (name == null || !_valid || _chatId != id) return;
      final days = await showDialog<int>(context: context, builder: (dlg) => SimpleDialog(
        title: const Text('Invite link expiry'), children: [
          for (final d in [0, 1, 7, 30])
            SimpleDialogOption(onPressed: () => Navigator.pop(dlg, d), child: Text(d == 0 ? 'No expiry' : '$d days')),
        ]));
      if (days == null || !_valid || _chatId != id) return;
      final cap = await _communityText('Invite link limit', 'Maximum joins, or leave blank', max: 5);
      if (cap == null || !_valid || _chatId != id) return;
      final limit = cap.isEmpty ? 0 : int.tryParse(cap);
      if (limit == null || limit < 0 || limit > 99999) { _communityNotice('Enter a valid member limit.'); return; }
      row = await _td.request('createChatInviteLink', {'chat_id': id, 'name': name,
        'expiration_date': days == 0 ? 0 : DateTime.now().add(Duration(days: days)).millisecondsSinceEpoch ~/ 1000,
        'member_limit': limit, 'creates_join_request': false});
    }
    final link = row['invite_link'];
    if (!_valid || _chatId != id || link is! String) return;
    final action = await showModalBottomSheet<String>(
      context: context, showDragHandle: true, isScrollControlled: true,
      builder: (sheet) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Invite link', style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(color: AppThemes.kBg, borderRadius: BorderRadius.circular(14)),
            child: Padding(padding: const EdgeInsets.all(14), child: SelectableText(link,
              style: const TextStyle(color: AppThemes.kGreen))),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: () => Navigator.pop(sheet, 'copy'),
            icon: const Icon(Icons.copy_rounded), label: const Text('Copy link')),
          if (row['creator_user_id'] == me['id'])
            TextButton.icon(onPressed: () => Navigator.pop(sheet, 'revoke'),
              icon: const Icon(Icons.link_off_rounded), label: const Text('Revoke link')),
        ]),
      )),
    );
    if (!_valid || _chatId != id) return;
    if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: link));
      if (_valid) _communityNotice('Invite link copied.');
    }
    if (action == 'revoke' && await _communityConfirm('Revoke invite link', 'This link will stop accepting new members.')
        && _valid && _chatId == id) {
      await _td.request('revokeChatInviteLink', {'chat_id': id, 'invite_link': link});
      _communityNotice('Invite link revoked.');
    }
  }

  Future<void> _recentActions(int id) async {
    final result = await _td.request('getChatEventLog', {'chat_id': id, 'query': '', 'from_event_id': 0,
      'limit': 50, 'user_ids': []});
    if (!_valid || _chatId != id) return;
    final events = result['events'];
    await showModalBottomSheet<void>(context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: ListView(children: [
        ListTile(title: Text('Recent actions', style: Theme.of(sheet).textTheme.titleLarge)),
        if (events is List) for (final event in events.whereType<Map>())
          if (event['action'] is Map && event['date'] is int)
            ListTile(leading: const Icon(Icons.history),
              title: Text((event['action']['@type']?.toString() ?? 'Action').replaceFirst('chatEvent', '')
                .replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ')),
              subtitle: Text(MaterialLocalizations.of(sheet).formatFullDate(
                DateTime.fromMillisecondsSinceEpoch((event['date'] as int) * 1000)))),
        if (events is! List || events.isEmpty) const ListTile(title: Text('No recent actions')),
      ])));
  }

  Future<void> _communityMembers(Map chat,Map? status,{required String filter})async{
    final id=chat['id'],type=chat['type'];
    if(!_valid||id!=_chatId||type is! Map)return;
    try{
      final result=type['@type']=='chatTypeSupergroup'
        ?await _td.request('getSupergroupMembers',{'supergroup_id':type['supergroup_id'],'filter':{'@type':switch(filter){'admins'=>'supergroupMembersFilterAdministrators','blocked'=>'supergroupMembersFilterBanned',_=>'supergroupMembersFilterRecent'},if(filter=='blocked')'query':''},'offset':0,'limit':100})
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
        ListTile(title:Text(switch(filter){'admins'=>'Administrators','blocked'=>'Blocked members',_=>'Members'}),subtitle:Text('Showing '+list.length.toString()+' available members')),
        Expanded(child:ListView.builder(itemCount:list.length,itemBuilder:(ctx,i){
          final p=list[i],st=p['status'];final role=st is Map?st['@type']?.toString()??'':'';
          final canAct=p['id']!=me['id']&&role!='chatMemberStatusCreator'&&(_communityRight(status,'can_restrict_members')||_communityRight(status,'can_promote_members'));
          return ListTile(leading:const Icon(Icons.person_outline),title:Text(p['name'].toString()),subtitle:Text(role.replaceFirst('chatMemberStatus','')),onTap:canAct?()=>Navigator.pop(ctx,p):null);
        })),
      ]))));
      if(!_valid||_chatId!=id||chosen==null)return;
      final action=await showModalBottomSheet<String>(context:context,builder:(ctx)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
        ListTile(title:Text(chosen['name'].toString())),
        if(_communityRight(status,'can_restrict_members')) ...[
          if(filter=='blocked') ListTile(leading:const Icon(Icons.lock_open),title:const Text('Unban member'),onTap:()=>Navigator.pop(ctx,'remove'))
          else ...[
            ListTile(leading:const Icon(Icons.person_remove_outlined),title:const Text('Remove member'),onTap:()=>Navigator.pop(ctx,'remove')),
            ListTile(leading:const Icon(Icons.block),title:const Text('Ban member'),onTap:()=>Navigator.pop(ctx,'ban')),
          ],
        ],
        if(_communityRight(status,'can_promote_members'))ListTile(leading:const Icon(Icons.admin_panel_settings_outlined),title:const Text('Promote with limited rights'),onTap:()=>Navigator.pop(ctx,'promote')),
        if(_communityRight(status,'can_promote_members'))ListTile(leading:const Icon(Icons.person_outline),title:const Text('Remove administrator rights'),onTap:()=>Navigator.pop(ctx,'demote')),
        if (status?['@type'] == 'chatMemberStatusCreator' && filter == 'admins')
          ListTile(leading: const Icon(Icons.admin_panel_settings), title: const Text('Transfer ownership'),
            onTap: () => Navigator.pop(ctx, 'transfer')),
      ])));
      if(!_valid||_chatId!=id||action==null)return;
      if (action == 'transfer') {
        final result = await _td.request('canTransferOwnership');
        final type = result['@type'];
        if (!_valid || _chatId != id) return;
        if (!const {'canTransferOwnershipResultOk', 'canTransferOwnershipResultPasswordNeeded'}.contains(type)) {
          _communityNotice('Telegram requires more time before this account can transfer ownership.');
          return;
        }
        if (!await _communityConfirm('Transfer ownership', 'Make ${chosen['name']} the owner of $_chatTitle?') ||
            !_valid || _chatId != id) return;
        var pass = '';
        final allowed = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
          title: const Text('Telegram two-step verification'),
          content: TextField(obscureText: true, enableSuggestions: false, autocorrect: false,
            decoration: const InputDecoration(hintText: 'Telegram password'), onChanged: (value) => pass = value),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Transfer')),
          ]));
        if (allowed != true || !_valid || _chatId != id || pass.isEmpty) return;
        await _td.request('transferChatOwnership', {'chat_id': id, 'user_id': chosen['id'], 'password': pass});
        if (_valid && _chatId == id) {
          _ownedChannels.remove(id);
          _communityNotice('Ownership transferred.');
        }
        return;
      }
      if(!await _communityConfirm('Confirm member change',action+' '+chosen['name'].toString()+' in '+_chatTitle+'?'))return;
      if(!_valid||_chatId!=id)return;
      final next=action=='ban'?{'@type':'chatMemberStatusBanned','banned_until_date':0}:action=='remove'?{'@type':'chatMemberStatusLeft'}:action=='demote'?{'@type':'chatMemberStatusMember'}:{
        '@type':'chatMemberStatusAdministrator','custom_title':'','can_be_edited':true,'rights':{'@type':'chatAdministratorRights','can_manage_chat':true,'can_invite_users':true}};
      await _td.request('setChatMemberStatus',{'chat_id':id,'member_id':{'@type':'messageSenderUser','user_id':chosen['id']},'status':next});
      _communityNotice('Member settings updated.');
    }catch(_){_communityNotice('Member list or action unavailable for this account.');}
  }
}
