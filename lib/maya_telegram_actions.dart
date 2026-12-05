part of 'maya_telegram_native.dart';

extension _MayaTelegramActions on _MayaTelegramNativeScreenState {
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

  Future<void> _deleteSelectedPosts() async {
    final chat = _chatId;
    final selected = _selectedPosts.toList();
    if (!_valid || chat == null || selected.isEmpty || _manageBusy) return;
    if (!await _communityConfirm(
          'Delete selected posts',
          'Delete ${selected.length} selected posts for everyone where Telegram allows it?',
        ) ||
        !_valid ||
        _chatId != chat)
      return;
    setState(() => _manageBusy = true);
    var deleted = 0;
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
          if (_valid && _chatId == chat)
            setState(() {
              _selectedPosts.removeAll(ids);
              _messages.removeWhere((post) => ids.contains(post['id']));
            });
        }
      }
    } catch (_) {
      _communityNotice(
        'Telegram stopped the deletion. Deleted $deleted of ${selected.length}.',
      );
      return;
    } finally {
      if (_valid) setState(() => _manageBusy = false);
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
    if (action == 'follow') return _joinSelectedChat();
    if (action == 'leave') {
      if (!await _communityConfirm(
            _isChannelChat ? 'Unfollow channel' : 'Leave group',
            'Leave $_chatTitle on Telegram?',
          ) ||
          !_valid ||
          _chatId != id)
        return;
      try {
        await _td.request('leaveChat', {'chat_id': id});
        if (_valid && _chatId == id) {
          _ownedChannels.remove(id);
          _chats.removeWhere((row) => row['id'] == id);
          await _loadChats();
        }
      } catch (_) {
        _communityNotice('Telegram could not leave this chat.');
      }
      return;
    }
    if (action == 'profile') return _chatProfile();
    if (action == 'search') return _searchInChat();
    if (action == 'manage') return _manageCommunity();
    if (action == 'refresh')
      return _loadMessages({'id': id, 'title': _chatTitle});
    try {
      final chat = await _td.request('getChat', {'chat_id': id});
      if (!_valid || _chatId != id) return;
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

  Future<String> _createPostShare(
    int chat,
    int message,
    Map<String, dynamic> post,
  ) async {
    Uri? source;
    for (final link in _messageLinks(post)) {
      if (link.scheme == 'https' &&
          const {
            'www.mayajaal.online',
            'mayajaal.online',
          }.contains(link.host) &&
          RegExp(
            r'^/(?:cinema-share/[a-f0-9]{36}|v/[a-f0-9]{8})$',
          ).hasMatch(link.path)) {
        source = link;
        break;
      }
    }
    if (source == null) {
      final info = await _td.request('getMessageLink', {
        'chat_id': chat,
        'message_id': message,
        'for_album': false,
        'in_message_thread': false,
      });
      if (info['is_public'] != true)
        throw StateError('Public video link unavailable');
      source = Uri.tryParse(info['link']?.toString() ?? '');
    }
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    if (!_valid || _chatId != chat || token == null || source == null) {
      throw StateError('Unable to create a link');
    }
    final response = await http
        .post(
          Uri.https('www.mayajaal.online', '/api/catalog-share'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
            'X-Maya-Catalog-Rewards': '1',
          },
          body: jsonEncode({'source': source.toString()}),
        )
        .timeout(const Duration(seconds: 15));
    final result = jsonDecode(response.body);
    final link =
        result is Map ? Uri.tryParse(result['url']?.toString() ?? '') : null;
    if (response.statusCode != 200 ||
        result is! Map ||
        result['success'] != true ||
        link == null ||
        link.scheme != 'https' ||
        link.host != 'www.mayajaal.online' ||
        link.userInfo.isNotEmpty ||
        link.port != 443 ||
        link.hasFragment ||
        !RegExp(
          r'^/(?:cinema-share/[a-f0-9]{36}|v/[a-f0-9]{8})$',
        ).hasMatch(link.path)) {
      throw StateError('Share unavailable');
    }
    return link.toString();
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
    await _td.request('editMessageMedia', {
      'chat_id': chat,
      'message_id': message,
      if (post['reply_markup'] is Map) 'reply_markup': post['reply_markup'],
      'input_message_content': {
        '@type': 'inputMessageVideo',
        'video': {
          '@type': 'inputVideo',
          'video': {'@type': 'inputFileId', 'id': file!['id']},
          'cover': {'@type': 'inputFileLocal', 'path': path},
          'duration': video['duration'] ?? 0,
          'width': video['width'] ?? 0,
          'height': video['height'] ?? 0,
          'supports_streaming': video['supports_streaming'] == true,
        },
        'caption': content['caption'],
        'show_caption_above_media': content['show_caption_above_media'] == true,
        'has_spoiler': content['has_spoiler'] == true,
      },
    }, const Duration(seconds: 45));
    _communityNotice('Video cover updated.');
  }

  Future<void> _forwardPost(
    int id,
    int messageId,
    Map<String, dynamic> post,
  ) async {
    final ids = <int>{};
    final chats = <Map<String, dynamic>>[];
    for (final name in ['chatListMain', 'chatListArchive']) {
      try {
        final result = await _td.request('getChats', {
          'chat_list': {'@type': name},
          'limit': 100,
        });
        final rows = result['chat_ids'];
        if (rows is List) ids.addAll(rows.whereType<int>());
      } catch (_) {}
    }
    final local = {for (final chat in _chats) chat['id']: chat};
    for (var offset = 0; offset < ids.length; offset += 16) {
      if (!_valid || _chatId != id) return;
      final batch = await Future.wait(
        ids.skip(offset).take(16).map((target) async {
          try {
            return local[target] ??
                await _td.request('getChat', {'chat_id': target});
          } catch (_) {
            return null;
          }
        }),
      );
      chats.addAll(batch.whereType<Map<String, dynamic>>());
    }
    if (!_valid || _chatId != id) return;
    final selected = <int>{};
    var query = '', comment = '';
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
                    child: SizedBox(
                      height: MediaQuery.sizeOf(sheet).height * .64,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            child: TextField(
                              decoration: const InputDecoration(
                                labelText: 'Find a destination chat',
                                prefixIcon: Icon(Icons.search),
                              ),
                              onChanged:
                                  (value) => update(
                                    () => query = value.trim().toLowerCase(),
                                  ),
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              children: [
                                for (final chat in chats)
                                  if ((chat['title']?.toString() ?? '')
                                      .toLowerCase()
                                      .contains(query))
                                    CheckboxListTile(
                                      value: selected.contains(chat['id']),
                                      secondary: _chatAvatar(chat),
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
                              decoration: const InputDecoration(
                                labelText: 'Add a comment',
                              ),
                              onChanged: (value) => comment = value,
                            ),
                          ),
                          Wrap(
                            children: [
                              if (_isVideo(post))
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
        if (poster != null) sharePoster = await _cachedImage(poster);
        if (!_valid || _chatId != id) return;
        final content = post['content'];
        final original = content is Map ? content['caption'] : null;
        final caption =
            original is Map &&
                    (original['text']?.toString().isNotEmpty ?? false)
                ? original['text'].toString()
                : (_videoMedia(post)?['file_name']?.toString() ?? '');
        final suffix = '${caption.isEmpty ? '' : '\n\n'}Watch on MayaJaal';
        linkedCaption = {
          '@type': 'formattedText',
          'text': caption + suffix,
          'entities': [
            if (original is Map && original['entities'] is List)
              ...(original['entities'] as List),
            {
              '@type': 'textEntity',
              'offset':
                  caption.length + suffix.length - 'Watch on MayaJaal'.length,
              'length': 'Watch on MayaJaal'.length,
              'type': {'@type': 'textEntityTypeTextUrl', 'url': link},
            },
          ],
        };
      } catch (_) {
        _communityNotice(
          'MayaJaal link unavailable for this post. Choose standard forwarding to send it.',
        );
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
    var forwarded = 0, commentsFailed = 0;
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
                      'photo': {
                        '@type': 'inputPhoto',
                        'photo': {'@type': 'inputFileLocal', 'path': photo},
                      },
                      'caption': linkedCaption,
                    }
                    : {'@type': 'inputMessageText', 'text': linkedCaption},
          });
          if (result['@type'] != 'message') continue;
        } else {
          final result = await _td.request('forwardMessages', {
            'chat_id': target,
            'from_chat_id': id,
            'message_ids': [messageId],
            'options': options,
            'send_copy': copy,
            'remove_caption': false,
          });
          final rows = result['messages'];
          if (rows is! List || rows.every((row) => row == null)) continue;
        }
        forwarded++;
        destination ??= chats.firstWhere((chat) => chat['id'] == target);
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
      'Forwarded to $forwarded of ${selected.length} chats.'
      '${commentsFailed > 0 ? ' Some comments could not be sent.' : ''}',
    );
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
      await showDialog<void>(
        context: context,
        builder:
            (dialog) => AlertDialog(
              title: Text(
                message == null ? 'Channel statistics' : 'Post statistics',
              ),
              content: Text(
                stats.isEmpty
                    ? 'Telegram returned no summary counters.'
                    : stats.entries
                        .map((entry) => '${entry.key}  ${entry.value}')
                        .join('\n'),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Done'),
                ),
              ],
            ),
      );
    } catch (_) {
      _communityNotice(
        'Telegram statistics are unavailable for this chat or post.',
      );
    }
  }
}
