part of 'maya_telegram_native.dart';

extension _MayaTelegramActions on _MayaTelegramNativeScreenState {
  Future<void> _chatListOptions(Map<String, dynamic> chat) async {
    final id = chat['id'];
    final positions = chat['positions'];
    if (!_valid || id is! int || positions is! List) return;
    final main = positions.whereType<Map>().where((p) => p['list'] is Map &&
      p['list']['@type'] == 'chatListMain').firstOrNull;
    if (main == null) return;
    final pinned = main['is_pinned'] == true;
    final chosen = await showModalBottomSheet<bool>(context: context, showDragHandle: true,
      builder: (sheet) => SafeArea(child: ListTile(leading: const Icon(Icons.push_pin_outlined),
        title: Text(pinned ? 'Unpin chat' : 'Pin chat'), onTap: () => Navigator.pop(sheet, true))));
    if (chosen != true || !_valid || _chatId != null) return;
    try {
      await _td.request('toggleChatIsPinned', {'chat_list': {'@type': 'chatListMain'},
        'chat_id': id, 'is_pinned': !pinned});
      if (_valid) await _loadChats();
    } catch (_) { _communityNotice('Telegram could not change the pinned chat.'); }
  }

  Future<void> _createPoll(int chat) async {
    var question = '';
    final options = List<String>.filled(4, '');
    final send = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (page) => Scaffold(
      appBar: AppBar(title: const Text('New poll'), actions: [
        TextButton(onPressed: () {
          final unique = options.map((o) => o.trim()).where((o) => o.isNotEmpty).toSet();
          if (question.trim().isNotEmpty && unique.length >= 2) Navigator.pop(page, true);
          else ScaffoldMessenger.of(page).showSnackBar(const SnackBar(content: Text('Enter a question and two distinct options.')));
        }, child: const Text('Post')),
      ]),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(18), children: [
        TextField(maxLength: 300, decoration: const InputDecoration(labelText: 'Question'),
          onChanged: (text) => question = text),
        for (var index = 0; index < options.length; index++) TextField(maxLength: 100,
          decoration: InputDecoration(labelText: 'Option ${index + 1}'),
          onChanged: (text) => options[index] = text),
      ])),
    )));
    if (send != true || !_valid || _chatId != chat) return;
    Map<String, dynamic> text(String value) => {'@type': 'formattedText', 'text': value.trim(), 'entities': []};
    await _sendContent({
      '@type': 'inputMessagePoll',
      'question': text(question),
      'options': options.map((o) => o.trim()).where((o) => o.isNotEmpty).toSet()
        .map((o) => {'@type': 'inputPollOption', 'text': text(o)}).toList(),
      'is_anonymous': true, 'type': {'@type': 'inputPollTypeRegular', 'allow_adding_options': false},
    });
  }

  Widget _pollPost(Map<String, dynamic> post) {
    final content = post['content'];
    final poll = content is Map ? content['poll'] : null;
    if (poll is! Map || poll['options'] is! List) return const SizedBox.shrink();
    final options = poll['options'] as List;
    final question = poll['question'];
    final chat = _chatId;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(question is Map ? question['text']?.toString() ?? 'Poll' : 'Poll',
        style: Theme.of(context).textTheme.titleMedium),
      for (var index = 0; index < options.length; index++)
        if (options[index] is Map) ListTile(
          leading: Icon(options[index]['is_chosen'] == true ? Icons.radio_button_checked : Icons.radio_button_unchecked),
          contentPadding: EdgeInsets.zero,
          title: Text(options[index]['text'] is Map ? '${options[index]['text']['text']}' : ''),
          trailing: poll['can_see_results'] == true ? Text('${options[index]['vote_percentage']}%') : null,
          onTap: poll['is_closed'] == true || chat == null ? null : () async {
            try {
              await _td.request('setPollAnswer', {'chat_id': chat, 'message_id': post['id'], 'option_ids': [index]});
            } catch (_) { _communityNotice('Telegram could not accept this vote.'); }
          }),
      Text('${poll['total_voter_count'] ?? 0} votes'),
    ]);
  }

  Future<void> _postChannelStory(int id) async {
    final role = await _td.request('canPostStory', {'chat_id': id});
    if (!_valid || _chatId != id) return;
    if (role['@type'] != 'canPostStoryResultOk') {
      _communityNotice('Telegram has not enabled story posting for this channel or account.');
      return;
    }
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final file = picked?.files.single.path;
    if (file == null || !_valid || _chatId != id) return;
    if (!await _communityConfirm('Post photo story', 'Publish this photo to $_chatTitle for 24 hours?') ||
        !_valid || _chatId != id) return;
    await _td.request('postStory', {
      'chat_id': id, 'content': {'@type': 'inputStoryContentPhoto',
        'photo': {'@type': 'inputFileLocal', 'path': file}},
      'privacy_settings': {'@type': 'storyPrivacySettingsEveryone', 'except_user_ids': []},
      'active_period': 86400, 'protect_content': true,
    }, const Duration(seconds: 60));
    _communityNotice('Story sent to Telegram.');
  }

  Future<void> _showChannelStories(int id) async {
    final result = await _td.request('getChatActiveStories', {'chat_id': id});
    if (!_valid || _chatId != id) return;
    final list = result['stories'];
    if (list is! List || list.isEmpty) { _communityNotice('No active channel stories.'); return; }
    final selected = await Navigator.of(context).push<int>(MaterialPageRoute(builder: (page) => Scaffold(
      appBar: AppBar(title: const Text('Channel stories')),
      body: ListView(children: [
        for (final row in list.whereType<Map>())
          if (row['story_id'] is int && row['date'] is int)
            ListTile(leading: const Icon(Icons.auto_stories_outlined),
              title: Text(MaterialLocalizations.of(page).formatFullDate(
                DateTime.fromMillisecondsSinceEpoch((row['date'] as int) * 1000))),
              onTap: () => Navigator.pop(page, row['story_id'])),
      ]),
    )));
    if (selected == null || !_valid || _chatId != id) return;
    final keys = {'story_poster_chat_id': id, 'story_id': selected};
    final story = await _td.request('getStory', {...keys, 'only_local': false});
    if (!_valid || _chatId != id) return;
    final content = story['content'];
    final photo = content is Map ? content['photo'] : null;
    final sizes = photo is Map ? photo['sizes'] : null;
    if (sizes is! List) { _communityNotice('This build opens photo stories.'); return; }
    final file = sizes.whereType<Map>().where((row) => row['photo'] is Map &&
      (row['photo']['size'] as num? ?? 0) <= 2 * 1024 * 1024).lastOrNull?['photo'];
    if (file is! Map) return;
    await _td.request('openStory', keys);
    try { if (_valid && _chatId == id) await _viewImage(file); }
    finally { try { await _td.request('closeStory', keys); } catch (_) {} }
  }

  Map? _chatPhoto(Map chat) {
    final photo = chat['photo'];
    return photo is Map && photo['small'] is Map ? photo['small'] as Map : null;
  }

  Widget _chatAvatar(Map chat, {double size = 40}) {
    final name = (chat['title']?.toString() ?? '').trim();
    return ClipOval(
      child: _image(
        _chatPhoto(chat),
        CircleAvatar(
          radius: size / 2,
          backgroundColor: AppThemes.kCardBg,
          child: Text(
            name.isEmpty ? '?' : name.characters.first.toUpperCase(),
            style: const TextStyle(
              color: AppThemes.kGreen,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        width: size,
        height: size,
      ),
    );
  }

  Widget _chatHeading() => InkWell(
    onTap: () => unawaited(_chatProfile()),
    child: Row(
      children: [
        _chatAvatar(_activeChat),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _chatTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 17,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                _botUserId != null
                    ? 'Bot'
                    : _chatMemberCount > 0
                    ? '$_chatMemberCount ${_isChannelChat ? 'subscribers' : 'members'}'
                    : _isChannelChat
                    ? 'Channel'
                    : _isGroupChat
                    ? 'Group'
                    : 'Telegram',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Set<int> _cachedPostFiles(Iterable<Map<String, dynamic>> posts) {
    final files = <int>{};
    for (final post in posts) {
      final content = post['content'];
      if (content is! Map) continue;
      final document = content['document'];
      final audio = content['audio'];
      final voice = content['voice_note'];
      for (final file in [
        _videoFile(post), _messageImage(post),
        if (document is Map) document['document'],
        if (audio is Map) audio['audio'],
        if (voice is Map) voice['voice'],
      ]) {
        if (file is! Map) continue;
        final id = file['id'], local = file['local'];
        if (id is int && local is Map && local['can_be_deleted'] == true) files.add(id);
      }
    }
    return files;
  }

  Future<void> _clearPostFiles(Set<int> files) async {
    var cleared = 0;
    for (final file in files) {
      if (!_valid) return;
      if (_td._playingFiles.containsKey(file)) continue;
      try {
        await _td.request('deleteFile', {'file_id': file}, const Duration(seconds: 5));
        cleared++;
      } catch (_) {}
    }
    if (_valid) _communityNotice(cleared == files.length
        ? 'Cached attachments cleared.' : 'Cleared $cleared of ${files.length} cached attachments.');
  }

  Future<({bool filesOnly, bool clearCache})?> _confirmPostDeletion(
    int count, {required bool forAll, required bool canClearCache, bool canDelete = true}
  ) {
    var clearCache = false;
    final title = count == 1 ? 'Delete post' : 'Delete $count selected posts';
    final message = forAll
        ? 'Delete ${count == 1 ? 'this post' : 'these posts'} for everyone where Telegram allows it?'
        : 'Delete this post from your chat?';
    return showDialog<({bool filesOnly, bool clearCache})>(context: context, builder: (dialog) =>
      StatefulBuilder(builder: (dialog, update) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (canDelete) Text(message),
          if (canClearCache && canDelete) CheckboxListTile(
            contentPadding: EdgeInsets.zero, value: clearCache,
            title: const Text('Also clear cached attachments'),
            onChanged: (value) => update(() => clearCache = value == true),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          if (canClearCache) TextButton(
            onPressed: () => Navigator.pop(dialog, (filesOnly: true, clearCache: true)),
            child: const Text('Clear cache only'),
          ),
          if (canDelete) FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(dialog).colorScheme.error,
              foregroundColor: Theme.of(dialog).colorScheme.onError),
            onPressed: () => Navigator.pop(dialog, (filesOnly: false, clearCache: clearCache)),
            child: const Text('Delete'),
          ),
        ],
      )));
  }

  Future<void> _deleteSelectedPosts() async {
    final chat = _chatId;
    final selected = _selectedPosts.toList();
    if (!_valid || chat == null || selected.isEmpty || _manageBusy) return;
    final posts = _messages.where((post) => selected.contains(post['id'])).toList();
    final cached = _cachedPostFiles(posts);
    final choice = await _confirmPostDeletion(selected.length, forAll: true, canClearCache: cached.isNotEmpty);
    if (choice == null || !_valid || _chatId != chat) return;
    if (choice.filesOnly) {
      await _clearPostFiles(cached);
      return;
    }
    setState(() => _manageBusy = true);
    var deleted = 0;
    final removed = <int>{};
    try {
      for (var offset = 0; offset < selected.length; offset += 50) {
        if (!_valid || _chatId != chat) return;
        final allowed = await Future.wait(
          selected.skip(offset).take(50).map((id) async {
            try {
              final properties = await _td.request('getMessageProperties', {
                'chat_id': chat,
                'message_id': id,
              });
              return properties['can_be_deleted_for_all_users'] == true
                  ? id
                  : null;
            } catch (_) {
              return null;
            }
          }),
        );
        final ids = allowed.whereType<int>().toList();
        if (!_valid || _chatId != chat) return;
        if (ids.isNotEmpty) {
          await _td.request('deleteMessages', {
            'chat_id': chat,
            'message_ids': ids,
            'revoke': true,
          });
          deleted += ids.length;
          removed.addAll(ids);
          if (_valid && _chatId == chat)
            setState(() {
              mayaTelegramPostsDeleted(widget.uid, chat, ids.toSet());
              _removeDeletedPosts(ids.toSet());
            });
        }
      }
      if (choice.clearCache && _valid && _chatId == chat) {
        final cleared = _cachedPostFiles(posts.where((row) => removed.contains(row['id'])));
        if (cleared.isNotEmpty) await _clearPostFiles(cleared);
      }
    } catch (_) {
      _communityNotice(
        'Telegram stopped the deletion. Deleted $deleted of ${selected.length}.',
      );
      return;
    } finally {
      if (_valid) setState(() => _manageBusy = false);
    }
    if (_valid && _chatId == chat && _messages.isEmpty && deleted > 0) {
      unawaited(_loadMessages(_activeChat));
    }
    _communityNotice('Deleted $deleted of ${selected.length} selected posts.');
  }

  Future<void> _chatProfile() async {
    final id = _chatId;
    if (!_valid || id == null) return;
    Map detail = {};
    try {
      final type = _activeChat['type'];
      if (type is Map) {
        if (type['supergroup_id'] is int) {
          detail = await _td.request('getSupergroupFullInfo', {
            'supergroup_id': type['supergroup_id'],
          });
        } else if (type['basic_group_id'] is int) {
          detail = await _td.request('getBasicGroupFullInfo', {
            'basic_group_id': type['basic_group_id'],
          });
        } else if (type['user_id'] is int) {
          detail = await _td.request('getUserFullInfo', {
            'user_id': type['user_id'],
          });
        }
      }
    } catch (_) {}
    if (!_valid || _chatId != id) return;
    final description =
        (detail['description'] ?? detail['bot_info']?['description'] ?? '')
            .toString();
    final media =
        _messages
            .where((m) => _isVideo(m) || _messageImage(m) != null)
            .take(24)
            .toList();
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder:
          (sheet) => SafeArea(
            child: FractionallySizedBox(
              heightFactor: .83,
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Center(child: _chatAvatar(_activeChat, size: 86)),
                  const SizedBox(height: 12),
                  Text(
                    _chatTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(sheet).textTheme.headlineSmall,
                  ),
                  if (_chatMemberCount > 0)
                    Text(
                      '$_chatMemberCount ${_isChannelChat ? 'subscribers' : 'members'}',
                      textAlign: TextAlign.center,
                    ),
                  if (description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(description),
                    ),
                  if (_isGroupChat)
                    ListTile(
                      leading: const Icon(Icons.tune),
                      title: const Text('Manage channel or group'),
                      onTap: () => Navigator.pop(sheet, 'manage'),
                    ),
                  ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: const Text('Notifications'),
                    onTap: () => Navigator.pop(sheet, 'mute'),
                  ),
                  if (media.isNotEmpty) ...[
                    Text(
                      'Recent media',
                      style: Theme.of(sheet).textTheme.titleMedium,
                    ),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: media.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3,
                            crossAxisSpacing: 6,
                            mainAxisSpacing: 6,
                          ),
                      itemBuilder: (_, index) {
                        final message = media[index];
                        final photo = _messageImage(message);
                        return InkWell(
                          onTap: () {
                            Navigator.pop(sheet);
                            if (_isVideo(message))
                              unawaited(_openVideo(message));
                            else if (photo != null)
                              unawaited(_viewImage(photo));
                          },
                          child: _image(
                            photo,
                            _inlineThumbnail(
                              message,
                              const Center(child: Icon(Icons.image_outlined)),
                            ),
                            width: 120,
                            height: 120,
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
    );
    if (!_valid || _chatId != id) return;
    if (choice == 'manage') await _manageCommunity();
    if (choice == 'mute') await _chatAction('mute');
  }

  Future<void> _chatAction(String action) async {
    final id = _chatId;
    if (!_valid || id == null) return;
    if (action == 'chat-id') {
      await Clipboard.setData(ClipboardData(text: id.toString()));
      _communityNotice('Telegram chat ID copied.');
      return;
    }
    if (action == 'follow') return _joinSelectedChat();
    if (action == 'leave') {
      if (_manageBusy || _browseBusy || !_canLeaveChat) return;
      final session = _td;
      bool active()=>_valid&&_chatId==id&&identical(session,_td)&&session.auth=='authorizationStateReady';
      setState(()=>_manageBusy=true);
      try {
        if (!await _communityConfirm(
          _isChannelChat ? 'Unfollow channel' : 'Leave group',
          'Leave $_chatTitle on Telegram?',
        ) || !active()) return;
        final chat=await session.request('getChat',{'chat_id':id},const Duration(seconds:8));
        if(!active())return;
        final before=await _readCommunityMembership(chat);
        if(!active())return;
        final previous=before['status'];
        if(previous is! Map||previous['@type']=='chatMemberStatusCreator')throw StateError('Cannot leave');
        if(_communityIsMember(previous))await session.request('leaveChat',{'chat_id':id},const Duration(seconds:15));
        if(!active())return;
        bool left=false;
        for(var attempt=0;attempt<3;attempt++){
          final info=await _readCommunityMembership(chat);
          if(!active())return;
          final status=info['status'];
          if(status is Map&&(status['@type']=='chatMemberStatusLeft'||status['@type']=='chatMemberStatusBanned'||(status['@type']=='chatMemberStatusRestricted'&&status['is_member']==false))){
            left=true;break;
          }
          await Future<void>.delayed(const Duration(milliseconds:400));
          if(!active())return;
        }
        if(!left)throw StateError('Membership not confirmed');
        final channel=_isChannelChat;
        setState((){
          _canLeaveChat=false;_canJoinChat=false;_ownedChannels.remove(id);
          _chats.removeWhere((row)=>row['id']==id);
        });
        await _loadChats(force:true);
        if(_valid){
          setState(()=>_chats.removeWhere((row)=>row['id']==id));
          _communityNotice(channel?'Channel unfollowed':'Group left');
        }
      } catch (_) {
        if(active())_communityNotice('Telegram could not confirm that you left this chat. Refresh and try again.');
      } finally {if(_valid)setState(()=>_manageBusy=false);}
      return;
    }
    if (action == 'profile') return _chatProfile();
    if (action == 'search') return _searchInChat();
    if(action=='requests'&&_canReviewRequests)return _reviewJoinRequests();
    if (action == 'manage') return _manageCommunity();
    if (action == 'refresh')
      return _loadMessages({'id': id, 'title': _chatTitle});
    try {
      final chat = await _td.request('getChat', {'chat_id': id});
      if (!_valid || _chatId != id) return;
      if (action == 'stories') { await _showChannelStories(id); return; }
      if (action == 'post-story') { await _postChannelStory(id); return; }
      if (action == 'mute') {
        final old = chat['notification_settings'];
        final muted =
            old is Map && old['mute_for'] is num && old['mute_for'] > 0;
        await _td.request('setChatNotificationSettings', {
          'chat_id': id,
          'notification_settings': {
            if (old is Map) ...Map<String, dynamic>.from(old),
            '@type': 'chatNotificationSettings',
            'use_default_mute_for': false,
            'mute_for': muted ? 0 : 2147483647,
          },
        });
        _communityNotice(
          muted ? 'Notifications enabled.' : 'Notifications muted.',
        );
      } else if (action == 'clear' || action == 'block') {
        final block = action == 'block';
        if (!await _communityConfirm(
              block ? 'Delete and block bot' : 'Clear chat history',
              'Remove this chat history from your Telegram account?',
            ) ||
            !_valid ||
            _chatId != id)
          return;
        final bot = _botUserId;
        if (block && bot != null) {
          await _td.request('setMessageSenderBlockList', {
            'sender_id': {'@type': 'messageSenderUser', 'user_id': bot},
            'block_list': {'@type': 'blockListMain'},
          });
        }
        await _td.request('deleteChatHistory', {
          'chat_id': id,
          'remove_from_chat_list': block,
          'revoke': false,
        });
        if (!_valid || _chatId != id) return;
        setState(() {
          _messages = [];
          _hasOlderMessages = false;
        });
        if (block) {
          _chats.removeWhere((row) => row['id'] == id);
          await _loadChats();
        }
      } else if (action == 'report') {
        await _reportChat(id);
      }
    } catch (_) {
      _communityNotice('Telegram could not complete this action.');
    }
  }

  Future<void> _reportChat(int id) async {
    var result = await _td.request('reportChat', {
      'chat_id': id,
      'option_id': '',
      'message_ids': [],
      'text': '',
    });
    while (_valid && _chatId == id) {
      final type = result['@type'];
      if (type == 'reportChatResultOk') {
        _communityNotice('Report sent.');
        return;
      }
      final options = result['options'];
      if (type == 'reportChatResultOptionRequired' && options is List) {
        final option = await showDialog<String>(
          context: context,
          builder:
              (dialog) => SimpleDialog(
                title: const Text('Report chat'),
                children: [
                  for (final row in options.whereType<Map>())
                    if (row['id'] is String)
                      SimpleDialogOption(
                        onPressed: () => Navigator.pop(dialog, row['id']),
                        child: Text('${row['text']}'),
                      ),
                ],
              ),
        );
        if (option == null || !_valid || _chatId != id) return;
        result = await _td.request('reportChat', {
          'chat_id': id,
          'option_id': option,
          'message_ids': [],
          'text': '',
        });
      } else if (type == 'reportChatResultTextRequired') {
        final note = await _communityText(
          'Report details',
          'Describe the problem',
        );
        if (note == null || !_valid || _chatId != id) return;
        result = await _td.request('reportChat', {
          'chat_id': id,
          'option_id': result['option_id'],
          'message_ids': [],
          'text': note,
        });
      } else {
        _communityNotice(
          'Telegram requires individual messages for this report.',
        );
        return;
      }
    }
  }

  Future<Uri> _telegramPostLink(int chat, int message) async {
    final info = await _td.request('getMessageLink', {
      'chat_id': chat,
      'message_id': message,
      'media_timestamp': 0,
      'checklist_task_id': 0,
      'poll_option_id': '',
      'for_album': false,
      'in_message_thread': false,
    });
    final link = MayaTelegramUi.postLink(Uri.tryParse(info['link']?.toString() ?? ''));
    if (link == null) throw const FormatException('Telegram did not provide a link for this post.');
    return link;
  }

  Future<String> _createPostShare(
    int chat,
    int message,
    Map<String, dynamic> post,
  ) async {
    if (!_valid) throw StateError('Telegram session changed');
    final video = _isVideo(post);
    final links = _messageLinks(post).where(mayaVideoPostSource).toSet();
    // A posted video should play the message itself. A single video link on
    // a text/poster card is the playable source, not the surrounding caption.
    Uri? source = !video && links.length == 1 ? links.single : null;
    if (source == null) {
      final telegramLink = await _telegramPostLink(chat, message);
      if (telegramLink.path.startsWith('/c/')) {
        final premiere = MayaTelegramUi.premierePostId(chat, message);
        if (!video || premiere == null) {
          throw const FormatException('This post is members-only. You can copy its Telegram link.');
        }
        source = Uri.https('www.mayajaal.online', '/premiere/$premiere');
      } else {
        source = video ? telegramLink :
            Uri.https('www.mayajaal.online', '/telegram-post${telegramLink.path}');
      }
    }
    if (!_valid) throw StateError('Telegram session changed');
    final referral = await mayaCreateCatalogReferral(source);
    if (!_valid) throw StateError('Telegram session changed');
    return referral.url.toString();
  }

  Future<void> _copyVideoPostLink(BuildContext page, int chat, int message,
      Map<String, dynamic> post) async {
    final shareTitle = _videoMedia(post)?['file_name']?.toString() ?? 'MayaJaal post';
    final action = await showModalBottomSheet<String>(context: page, showDragHandle: true,
      builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.link_rounded), title: const Text('Copy MayaJaal link'),
          onTap: () => Navigator.pop(sheet, 'maya')),
        ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Share MayaJaal link'),
          onTap: () => Navigator.pop(sheet, 'share')),
        ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Copy Telegram post link'),
          onTap: () => Navigator.pop(sheet, 'telegram')),
      ])));
    if (action == null || !page.mounted || !_valid) return;
    final messenger = ScaffoldMessenger.of(page);
    try {
      final link = action == 'telegram' ? (await _telegramPostLink(chat, message)).toString() :
        await _createPostShare(chat, message, post);
      if (!page.mounted || !_valid) return;
      if (action == 'share') {
        await Share.share('$shareTitle\n$link');
        return;
      }
      await Clipboard.setData(ClipboardData(text: link));
      if (page.mounted) messenger.showSnackBar(const SnackBar(content: Text('Link copied.')));
    } catch (error) {
      if (page.mounted) messenger.showSnackBar(SnackBar(content: Text(
        error is FormatException && error.source == null ? error.message : 'Unable to create this link.')));
    }
  }

  Future<void> _replaceVideoCover(
    int chat,
    int message,
    Map<String, dynamic> post,
  ) async {
    final content = post['content'];
    if (content is! Map || content['@type'] != 'messageVideo') return;
    final video = _videoMedia(post);
    final file = _videoFile(post);
    if (video == null || file?['id'] is! int) return;
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      allowMultiple: false,
    );
    final path = picked?.files.single.path;
    if (!_valid || _chatId != chat || path == null) return;
    final cover = await const MethodChannel('mayajaal/telegram_device')
        .invokeMethod<String>('prepareCover', path);
    if (cover == null) throw const FormatException('Choose a readable photo.');
    try {
      if (!_valid || _chatId != chat) return;
      final updated = await _td.request('editMessageMedia', {
        'chat_id': chat,
        'message_id': message,
        if (post['reply_markup'] is Map) 'reply_markup': post['reply_markup'],
        'input_message_content': {
          '@type': 'inputMessageVideo',
          'video': {'@type': 'inputFileId', 'id': file!['id']},
          'cover': {'@type': 'inputFileLocal', 'path': cover},
          'start_timestamp': content['start_timestamp'] ?? 0,
          'duration': video['duration'] ?? 0,
          'width': video['width'] ?? 0,
          'height': video['height'] ?? 0,
          'supports_streaming': video['supports_streaming'] == true,
          'caption': content['caption'],
          'show_caption_above_media': content['show_caption_above_media'] == true,
          'has_spoiler': content['has_spoiler'] == true,
        },
      }, const Duration(seconds: 45));
      if (!_valid || _chatId != chat) return;
      final index = _messages.indexWhere((row) => row['id'] == message);
      if (updated['@type'] != 'message' || updated['id'] != message) {
        throw const FormatException('Telegram did not confirm the thumbnail change.');
      }
      if (index >= 0) {
        setState(() => _messages[index] = updated);
      }
      _communityNotice('Video thumbnail updated.');
    } finally {
      unawaited(File(cover).delete().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  Future<void> _forwardPost(
    int id,
    int messageId,
    Map<String, dynamic> post, {
    List<int>? selectedIds,
  }) async {
    if (!_valid || _chatId != id || _forwarding) return;
    setState(() => _forwarding = true);
    try {
      await _forwardToChats(id, messageId, post, selectedIds: selectedIds);
    } finally {
      if (_valid) setState(() => _forwarding = false);
    }
  }

  Future<void> _forwardToChats(
    int id,
    int messageId,
    Map<String, dynamic> post, {
    List<int>? selectedIds,
  }) async {
    final messageIds = (selectedIds ?? [messageId]).toSet().toList()..sort();
    if (messageIds.isEmpty || messageIds.length > 100) return;
    final batch = messageIds.length > 1;
    Future<Map<String, dynamic>> lookup(String method, Map<String, dynamic> fields) =>
        _td.request(method, fields, const Duration(seconds: 5))
          .catchError((Object _) => <String, dynamic>{});
    final saved = await _savedMessagesChat();
    if (!_valid || _chatId != id) return;
    final chats = <int, Map<String, dynamic>>{
      if (saved != null) saved['id'] as int: saved,
      for (final chat in _chats)
        if (chat['id'] is int && chat['id'] != saved?['id']) chat['id'] as int: chat,
    };
    if (chats.length <= 1) {
      final lists = await Future.wait(['chatListMain', 'chatListArchive'].map((list) =>
        lookup('getChats', {'chat_list': {'@type': list}, 'limit': 35})));
      if (!_valid || _chatId != id) return;
      final known = <int>{
        for (final result in lists)
          if (result['chat_ids'] is List) ...(result['chat_ids'] as List).whereType<int>(),
      }..remove(saved?['id']);
      final rows = await Future.wait(known.map((target) => lookup('getChat', {'chat_id': target})));
      if (!_valid || _chatId != id) return;
      for (final row in rows) {
        if (row['id'] case final int target) chats.putIfAbsent(target, () => row);
      }
    }
    final selected = <int>{};
    var query = '', comment = '';
    var searched = <int>{};
    var searchGeneration = 0;
    var silent = false, copy = false, open = false, withMayaLink = false;
    DateTime? schedule;
    final send = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder:
          (sheet) => StatefulBuilder(
            builder:
                (sheet, update) => SafeArea(
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.viewInsetsOf(sheet).bottom,
                    ),
                    child: FractionallySizedBox(
                      heightFactor: .85,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: TextField(
                              decoration: const InputDecoration(
                                hintText: 'Search chats or contacts',
                                prefixIcon: Icon(Icons.search),
                              ),
                              onChanged: (value) async {
                                final generation = ++searchGeneration;
                                final term = value.trim().replaceFirst(RegExp(r'^@'), '');
                                update(() {
                                  query = term.toLowerCase();
                                  searched = {};
                                });
                                if (term.length < 2) return;
                                await Future<void>.delayed(const Duration(milliseconds: 300));
                                if (!sheet.mounted || generation != searchGeneration || !_valid || _chatId != id) return;
                                try {
                                  final contacts = _telegramContactIds(term, limit: 20);
                                  final results = await Future.wait([
                                    lookup('searchChats', {'query': term, 'limit': 30}),
                                    lookup('searchChatsOnServer', {'query': term, 'limit': 30}),
                                    lookup('searchPublicChats', {'query': term}),
                                  ]);
                                  final users = await contacts;
                                  if (!sheet.mounted || generation != searchGeneration || !_valid || _chatId != id) return;
                                  final chatIds = <int>{
                                    for (final result in results)
                                      if (result['chat_ids'] is List) ...(result['chat_ids'] as List).whereType<int>(),
                                  };
                                  final rows = await Future.wait([
                                    for (final target in chatIds.take(40))
                                      if (!chats.containsKey(target)) lookup('getChat', {'chat_id': target}),
                                    for (final user in users)
                                      lookup('createPrivateChat', {'user_id': user, 'force': true}),
                                  ]);
                                  if (!sheet.mounted || generation != searchGeneration || !_valid || _chatId != id) return;
                                  update(() {
                                    searched = chatIds;
                                    for (final row in rows) {
                                      final target = row['id'];
                                      if (target is! int) continue;
                                      searched.add(target);
                                      chats.putIfAbsent(target, () => row);
                                    }
                                  });
                                } catch (_) {}
                              },
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              children: [
                                for (final chat in chats.values)
                                  if (searched.contains(chat['id']) || (chat['title']?.toString() ?? '')
                                      .toLowerCase()
                                      .contains(query) || (chat['maya_saved_messages']==true && 'saved messages self me'.contains(query)))
                                    CheckboxListTile(
                                      value: selected.contains(chat['id']),
                                      secondary: chat['maya_saved_messages'] == true
                                          ? const CircleAvatar(child: Icon(Icons.bookmark_outline_rounded))
                                          : _chatAvatar(chat),
                                      title: Text(
                                        chat['title']?.toString() ?? 'Chat',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      onChanged:
                                          (value) => update(() {
                                            final target = chat['id'] as int;
                                            if (value == true) {
                                              selected.add(target);
                                            } else {
                                              selected.remove(target);
                                            }
                                          }),
                                    ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: TextField(
                              minLines: 1,
                              maxLines: 3,
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.newline,
                              decoration: const InputDecoration(
                                labelText: 'Add a comment',
                              ),
                              onChanged: (value) => comment = value,
                            ),
                          ),
                          Wrap(
                            children: [
                              if (!batch && _isVideo(post))
                                FilterChip(
                                  label: const Text('Poster & MayaJaal link'),
                                  selected: withMayaLink,
                                  onSelected:
                                      (value) =>
                                          update(() => withMayaLink = value),
                                ),
                              FilterChip(
                                label: const Text('Silent'),
                                selected: silent,
                                onSelected: (v) => update(() => silent = v),
                              ),
                              FilterChip(
                                label: const Text('Send as copy'),
                                selected: copy,
                                onSelected: (v) => update(() => copy = v),
                              ),
                              FilterChip(
                                label: const Text('Open chat'),
                                selected: open,
                                onSelected: (v) => update(() => open = v),
                              ),
                              ActionChip(
                                label: Text(
                                  schedule == null ? 'Schedule' : 'Scheduled',
                                ),
                                onPressed: () async {
                                  final now = DateTime.now();
                                  final day = await showDatePicker(
                                    context: sheet,
                                    firstDate: now,
                                    lastDate: now.add(
                                      const Duration(days: 365),
                                    ),
                                  );
                                  if (day == null || !sheet.mounted) return;
                                  final time = await showTimePicker(
                                    context: sheet,
                                    initialTime: TimeOfDay.now(),
                                  );
                                  if (time == null || !sheet.mounted) return;
                                  final picked = DateTime(
                                    day.year,
                                    day.month,
                                    day.day,
                                    time.hour,
                                    time.minute,
                                  );
                                  if (!picked.isAfter(DateTime.now())) return;
                                  update(() => schedule = picked);
                                },
                              ),
                            ],
                          ),
                          FilledButton(
                            onPressed:
                                selected.isEmpty
                                    ? null
                                    : () => Navigator.pop(sheet, true),
                            child: Text(
                              selected.isEmpty
                                  ? 'Forward'
                                  : 'Forward to ${selected.length}',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ),
    );
    if (send != true || !_valid || _chatId != id) return;
    Map<String, dynamic>? linkedCaption;
    String? sharePoster;
    if (withMayaLink) {
      try {
        final link = await _createPostShare(id, messageId, post);
        if (!_valid || _chatId != id) return;
        final poster = _messageImage(post);
        if (poster != null) {
          try {
            sharePoster = await _cachedImage(poster);
          } catch (_) {
            // A missing thumbnail should not discard a valid video link.
          }
        }
        if (!_valid || _chatId != id) return;
        final content = post['content'];
        final original = content is Map ? content['caption'] : null;
        final caption =
            original is Map &&
                    (original['text']?.toString().isNotEmpty ?? false)
                ? original['text'].toString()
                : (_videoMedia(post)?['file_name']?.toString() ?? '');
        final suffix = '${caption.isEmpty ? '' : '\n\n'}$link';
        linkedCaption = {
          '@type': 'formattedText',
          'text': caption + suffix,
          'entities': [
            if (original is Map && original['entities'] is List)
              ...(original['entities'] as List),
            {
              '@type': 'textEntity',
              'offset':
                  caption.length + suffix.length - link.length,
              'length': link.length,
              'type': {'@type': 'textEntityTypeTextUrl', 'url': link},
            },
          ],
        };
      } on FormatException catch (error) {
        if (_valid && _chatId == id) _communityNotice(error.message);
        return;
      } catch (_) {
        if (_valid && _chatId == id) {
          _communityNotice('Could not create a MayaJaal link. Try again.');
        }
        return;
      }
    }
    final options = {
      '@type': 'messageSendOptions',
      'disable_notification': silent,
      if (schedule != null)
        'scheduling_state': {
          '@type': 'messageSchedulingStateSendAtDate',
          'send_date': schedule!.millisecondsSinceEpoch ~/ 1000,
        },
    };
    var forwarded = 0, deliveredPosts = 0, commentsFailed = 0;
    Map<String, dynamic>? destination;
    final note = comment.trim();
    final formatted = note.isEmpty ? null : await _formatted(note);
    for (final target in selected) {
      if (!_valid || _chatId != id) break;
      try {
        if (linkedCaption != null) {
          final photo = sharePoster;
          final result = await _td.request('sendMessage', {
            'chat_id': target,
            'options': options,
            'input_message_content':
                photo != null &&
                        (linkedCaption['text'] as String).length <= 1024
                    ? {
                      '@type': 'inputMessagePhoto',
                      'photo': {'@type': 'inputFileLocal', 'path': photo},
                      'caption': linkedCaption,
                    }
                    : {'@type': 'inputMessageText', 'text': linkedCaption},
          });
          if (result['@type'] != 'message') continue;
          deliveredPosts++;
        } else {
          final result = await _td.request('forwardMessages', {
            'chat_id': target,
            'from_chat_id': id,
            'message_ids': messageIds,
            'options': options,
            'send_copy': copy,
            'remove_caption': false,
          });
          final rows = result['messages'];
          if (rows is! List || rows.every((row) => row == null)) continue;
          deliveredPosts += rows.whereType<Map>().length;
        }
        forwarded++;
        destination ??= chats[target];
        if (formatted != null) {
          try {
            await _td.request('sendMessage', {
              'chat_id': target,
              'options': options,
              'input_message_content': {
                '@type': 'inputMessageText',
                'text': formatted,
              },
            });
          } catch (_) {
            commentsFailed++;
          }
        }
      } catch (_) {}
    }
    _communityNotice(
      'Forwarded $deliveredPosts of ${messageIds.length * selected.length} posts to $forwarded chats.'
      '${commentsFailed > 0 ? ' Some comments could not be sent.' : ''}',
    );
    if (forwarded > 0 && _valid && _chatId == id) setState(_selectedPosts.clear);
    if (open &&
        selected.length == 1 &&
        destination != null &&
        _valid &&
        _chatId == id) {
      await _loadMessages(destination);
    }
  }

  String _autoDeleteLabel(int seconds) {
    if (seconds <= 0) return 'Off';
    if (seconds % 86400 == 0) return '${seconds ~/ 86400} days';
    if (seconds % 3600 == 0) return '${seconds ~/ 3600} hours';
    return '${(seconds / 60).ceil()} min';
  }

  Widget _interactionLine(Map message) {
    final info = message['interaction_info'];
    final reactions = info is Map ? info['reactions'] : null;
    final rows = reactions is Map ? reactions['reactions'] : null;
    final reactionLabels = <String>[];
    if (rows is List) {
      for (final row in rows.whereType<Map>()) {
        final type = row['type'];
        if (type is Map && type['emoji'] is String)
          reactionLabels.add('${type['emoji']} ${row['total_count']}');
      }
    }
    final views = info is Map ? info['view_count'] : null;
    final forwards = info is Map ? info['forward_count'] : null;
    final expires = message['auto_delete_in'];
    final labels = [
      if (views is int && views > 0) '$views views',
      if (forwards is int && forwards > 0) '$forwards forwards',
      if (message['edit_date'] is int && message['edit_date'] > 0) 'Edited',
      if (expires is num && expires > 0)
        'Deletes in ${_autoDeleteLabel(expires.ceil())}',
      ...reactionLabels,
    ];
    if (labels.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        labels.join('  ·  '),
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Future<void> _telegramStats(int id, {int? message}) async {
    try {
      final result = await _td.request(
        message == null ? 'getChatStatistics' : 'getMessageStatistics',
        {
          'chat_id': id,
          if (message != null) 'message_id': message,
          'is_dark': true,
        },
      );
      if (!_valid || _chatId != id) return;
      final stats = <String, String>{};
      for (final (key, label) in const [
        ('member_count', 'Members'),
        ('mean_message_view_count', 'Average views'),
        ('mean_message_share_count', 'Average shares'),
        ('mean_message_reaction_count', 'Average reactions'),
        ('view_count', 'Views'),
        ('forward_count', 'Forwards'),
        ('reaction_count', 'Reactions'),
      ]) {
        final raw = result[key];
        final value = raw is Map ? raw['value'] : raw;
        if (value is num) stats[label] = value.toStringAsFixed(0);
      }
      if (message != null) {
        for (final row in _messages.where((row) => row['id'] == message)) {
          final info = row['interaction_info'];
          if (info is Map) {
            stats['Views'] = '${info['view_count'] ?? 0}';
            stats['Forwards'] = '${info['forward_count'] ?? 0}';
          }
        }
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (page) => Scaffold(
        appBar: AppBar(title: Text(message == null ? 'Channel statistics' : 'Post statistics')),
        body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
          if (message == null) ListTile(leading: _chatAvatar(_activeChat, size: 48),
            title: Text(_chatTitle), subtitle: const Text('Overview')),
          if (stats.isEmpty) const ListTile(title: Text('No statistics available yet.')),
          if (stats.isNotEmpty) Wrap(spacing: 10, runSpacing: 10, children: [
            for (final item in stats.entries)
              SizedBox(width: (MediaQuery.sizeOf(page).width - 42) / 2, child: Card(
                margin: EdgeInsets.zero, child: Padding(padding: const EdgeInsets.all(14), child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(item.value, style: Theme.of(page).textTheme.headlineSmall),
                    const SizedBox(height: 4),
                    Text(item.key, style: Theme.of(page).textTheme.bodySmall),
                  ],
                )),
              )),
          ]),
        ])),
      )));
    } catch (_) {
      _communityNotice(
        'Telegram statistics are unavailable for this chat or post.',
      );
    }
  }
}
