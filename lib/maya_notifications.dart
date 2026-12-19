part of 'main.dart';

final _mayaPhoneAlerts = ValueNotifier<bool>(false);
bool _mayaPhonePushReady = false;
bool? _mayaServerPushConfigured;
String? _mayaPushSyncedUid;
Future<void>? _mayaPushInitialization;

Future<void> _mayaEnsurePushInitialized() {
  return _mayaPushInitialization ??= Future<void>.sync(
    () => OneSignal.initialize(oneSignalAppId),
  ).catchError((Object error, StackTrace stack) {
    _mayaPushInitialization = null;
    Error.throwWithStackTrace(error, stack);
  });
}

bool _mayaHasPushSubscription() {
  final subscription = OneSignal.User.pushSubscription;
  return subscription.optedIn == true &&
      (subscription.id?.isNotEmpty ?? false) &&
      (subscription.token?.isNotEmpty ?? false);
}

void _mayaUpdatePhonePushState(String uid) {
  if (!_mayaAuthorized(uid)) return;
  _mayaPhonePushReady = _mayaPhoneAlerts.value && _mayaHasPushSubscription();
}

bool _mayaIsAnnouncementId(String value) => RegExp(
  r'^maya_(?:(?:premiere|website|live)_[a-f0-9]{64}|updates_build_[1-9][0-9]{0,9})$',
).hasMatch(value);

_MayaLocalAnnouncements? _mayaLocalNoticeCache;

class _MayaLocalAnnouncements {
  _MayaLocalAnnouncements(this.uid);
  final String uid;
  DateTime? retryServerAfter;
  DateTime? _checked;
  Future<void>? _loading;
  Future<void> _writing = Future.value();
  List<Map<String, dynamic>> _premieres = [];
  Map<String, dynamic>? _update;

  String get _preferenceKey => 'maya_announcement_read_v1_$uid';

  Future<void> _refresh(User user) async {
    final previous = _checked;
    if (previous != null &&
        DateTime.now().difference(previous) < const Duration(minutes: 2))
      return;
    _checked = DateTime.now();
    await Future.wait([
      () async {
        try {
          final endpoint = Uri.parse(
            '$kBackendBaseUrl/api/telegram-cinema/catalog',
          ).replace(
            queryParameters: {'grouped': '1', 'sort': 'latest', 'page': '1'},
          );
          final response = await _mayaCatalogRequest(
            user,
            (token) => http
                .get(
                  endpoint,
                  headers: {
                    'Authorization': 'Bearer $token',
                    'Accept': 'application/json',
                  },
                )
                .timeout(const Duration(seconds: 8)),
          );
          if (response.statusCode != 200 ||
              response.bodyBytes.length > 512 * 1024 ||
              !_mayaAuthorized(uid))
            return;
          final body = jsonDecode(response.body);
          if (body is Map<String, dynamic> &&
              body['success'] == true &&
              body['items'] is List) {
            _premieres = MayaAnnouncementFeed.premiere(body, DateTime.now());
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final response = await http
              .get(Uri.parse('$kBackendBaseUrl/api/check-update'))
              .timeout(const Duration(seconds: 8));
          if (response.statusCode != 200 ||
              response.bodyBytes.length > 32 * 1024 ||
              !_mayaAuthorized(uid))
            return;
          final body = jsonDecode(response.body);
          if (body is Map<String, dynamic>) {
            final update = MayaAnnouncementFeed.update(
              body,
              installedBuild: kAppCurrentVersionCode,
              now: DateTime.now(),
            );
            if (update?['id'] != _update?['id']) _update = update;
          }
        } catch (_) {}
      }(),
    ]);
  }

  List<Map<String, dynamic>> get _rows => [
    ..._premieres,
    if (_update case final version?) version,
  ];

  Future<Map<String, dynamic>> list(User user) async {
    final task = _loading ??= _refresh(user);
    try {
      await task;
      return applyReadMarks({'notifications': _rows});
    } finally {
      if (identical(_loading, task)) _loading = null;
    }
  }

  Future<Map<String, dynamic>> applyReadMarks(
    Map<String, dynamic> result,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!_mayaAuthorized(uid)) return {};
    final read =
        prefs.getStringList(_preferenceKey)?.toSet() ?? const <String>{};
    final rows = result['notifications'];
    if (read.isEmpty || rows is! List) return result;
    return {
      ...result,
      'notifications':
          rows
              .whereType<Map>()
              .map(
                (row) => {...row, if (read.contains(row['id'])) 'read': true},
              )
              .toList(),
    };
  }

  Future<Map<String, dynamic>> markRead(String? id) async {
    final previous = _writing;
    final done = Completer<void>();
    _writing = done.future;
    try {
      await previous;
      final prefs = await SharedPreferences.getInstance();
      if (!_mayaAuthorized(uid)) return {};
      final keys = id == null ? _rows.map((row) => row['id'] as String) : [id];
      final read = {...?prefs.getStringList(_preferenceKey), ...keys}.toList();
      final keep = math.max(0, read.length - 100);
      await prefs.setStringList(_preferenceKey, read.sublist(keep));
      return {'success': true};
    } finally {
      done.complete();
    }
  }
}

Future<Map<String, dynamic>> _mayaAnnouncements(
  String uid, {
  bool markRead = false,
  String? id,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null || user.uid != uid || !_mayaAuthorized(uid)) return {};
  final saved = _mayaLocalNoticeCache;
  final cache =
      saved?.uid == uid
          ? saved!
          : (_mayaLocalNoticeCache = _MayaLocalAnnouncements(uid));
  Future<Map<String, dynamic>> fromExistingFeeds() {
    if (!_mayaAuthorized(uid)) return Future.value({});
    return markRead ? cache.markRead(id) : cache.list(user);
  }

  final retryAfter = cache.retryServerAfter;
  if (retryAfter != null && DateTime.now().isBefore(retryAfter)) {
    return fromExistingFeeds();
  }
  final endpoint = Uri.parse(
    '$kBackendBaseUrl/api/app-notifications' + (markRead ? '/read' : ''),
  );
  final http.Response response;
  try {
    response = await _mayaCatalogRequest(user, (token) {
      final headers = {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      };
      return (markRead
              ? http.post(
                endpoint,
                headers: {...headers, 'Content-Type': 'application/json'},
                body: jsonEncode({if (id != null) 'id': id}),
              )
              : http.get(endpoint, headers: headers))
          .timeout(const Duration(seconds: 10));
    });
  } on Exception {
    return fromExistingFeeds();
  }
  if (!_mayaAuthorized(uid)) return {};
  if (response.statusCode == 404) {
    if (!markRead) {
      _mayaServerPushConfigured = false;
      cache.retryServerAfter = DateTime.now().add(const Duration(minutes: 2));
    }
    return fromExistingFeeds();
  }
  if (response.statusCode >= 500) return fromExistingFeeds();
  if (response.statusCode != 200) {
    throw const HttpException('Announcements are unavailable');
  }
  cache.retryServerAfter = null;
  final result = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  if (!markRead) {
    _mayaServerPushConfigured = result['pushConfigured'] as bool?;
    if ((result['notifications'] as List?)?.isEmpty ?? true) {
      return fromExistingFeeds();
    }
  }
  if (markRead) return result;
  return cache.applyReadMarks(result);
}

Future<bool> _mayaSyncPhonePush(
  String uid, {
  bool askOnce = false,
  bool? choice,
}) => _PermissionQueue.run(() async {
  if (!_mayaAuthorized(uid)) return false;
  final prefs = await SharedPreferences.getInstance();
  final key = 'maya_push_choice_v2_$uid';
  if (choice != null) await prefs.setBool(key, choice);
  final wantsPush = prefs.getBool(key) != false;
  await _mayaEnsurePushInitialized();
  if (!_mayaAuthorized(uid)) return false;
  final needsAccountLink = await OneSignal.User.getExternalId() != uid;
  if (!_mayaAuthorized(uid)) return false;
  if (needsAccountLink) await OneSignal.login(uid);
  if (!_mayaAuthorized(uid)) return false;

  var granted = (await Permission.notification.status).isGranted;
  const askedKey = 'maya_native_push_requested_v3';
  if (wantsPush &&
      !granted &&
      _mayaAuthorized(uid) &&
      (choice == true || (askOnce && prefs.getBool(askedKey) != true))) {
    granted = await OneSignal.Notifications.requestPermission(false);
    await prefs.setBool(askedKey, true);
  }
  if (!_mayaAuthorized(uid)) return false;
  final enabled = wantsPush && granted;
  final subscription = OneSignal.User.pushSubscription;
  if (enabled &&
      (choice == true || needsAccountLink || !_mayaHasPushSubscription())) {
    await subscription.optIn();
  } else if (!wantsPush &&
      (choice == false || needsAccountLink || subscription.optedIn != false)) {
    await subscription.optOut();
  }
  if (!_mayaAuthorized(uid)) return false;
  _mayaPhoneAlerts.value = enabled;
  _mayaUpdatePhonePushState(uid);
  if (choice != null || (enabled && _mayaPushSyncedUid != uid)) {
    try {
      final push = choice ?? enabled;
      final result = await MayaChannelsApi.request(
        '/account/notification-preferences',
        method: 'PATCH',
        body: {'push': push},
      );
      if (_mayaAuthorized(uid) && result['push'] == push) {
        _mayaPushSyncedUid = uid;
      }
    } catch (_) {}
  }
  return enabled;
});

void _mayaResumePhonePush(String uid) {
  unawaited(
    _mayaSyncPhonePush(uid).then<void>(
      (_) {},
      onError: (Object error) {
        debugPrint('Maya push connection: ${error.runtimeType}');
      },
    ),
  );
}

class _MayaNotificationPreferences extends StatefulWidget {
  const _MayaNotificationPreferences({required this.uid});

  final String uid;

  @override
  State<_MayaNotificationPreferences> createState() =>
      _MayaNotificationPreferencesState();
}

class _MayaNotificationPreferencesState
    extends State<_MayaNotificationPreferences> {
  bool _saving = false;
  bool _needsPermission = false;

  Future<void> _savePushPreference(bool enabled) async {
    if (_saving || !_mayaAuthorized(widget.uid)) return;
    setState(() => _saving = true);
    try {
      final allowed = await _mayaSyncPhonePush(widget.uid, choice: enabled);
      _needsPermission = enabled && !allowed && _mayaAuthorized(widget.uid);
    } catch (error) {
      debugPrint('Maya push preference: ${error.runtimeType}');
      if (mounted) {
        _channelNotice(context, 'Could not change notifications. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: ValueListenableBuilder<bool>(
        valueListenable: _mayaPhoneAlerts,
        builder:
            (context, enabled, _) => ListView(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
              children: [
                Material(
                  color: AppThemes.kCardBg,
                  borderRadius: BorderRadius.circular(15),
                  clipBehavior: Clip.antiAlias,
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    secondary: const Icon(
                      Icons.notifications_outlined,
                      color: _mayaMint,
                    ),
                    title: const Text('Phone notifications'),
                    subtitle: const Text(
                      'New releases, app updates and reminders',
                    ),
                    value: enabled,
                    onChanged: _saving ? null : _savePushPreference,
                  ),
                ),
                if (!enabled && _needsPermission)
                  ListTile(
                    title: const Text('Allow in phone settings'),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: () => openAppSettings(),
                  ),
              ],
            ),
      ),
    );
  }
}

void showMayaNotificationInbox(BuildContext context) {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  final state = _MyAppState.instance;
  if (uid == null || state == null || !_mayaAuthorized(uid)) return;
  state._viewNotificationInbox(uid);
  FirebaseService._noticeRefresh.value++;
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder:
          (_) => _MayaNotificationInbox(uid: uid, rows: state._noticeInbox),
    ),
  );
}

class _MayaNotificationInbox extends StatelessWidget {
  final String uid;
  final ValueNotifier<List<Map<String, dynamic>>?> rows;
  const _MayaNotificationInbox({required this.uid, required this.rows});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: rows,
      builder: (context, notices, _) {
        final authorized = _mayaAuthorized(uid);
        final items = authorized ? notices : const <Map<String, dynamic>>[];
        return Scaffold(
          appBar: AppBar(
            title: const Text('Notifications'),
            actions: [
              IconButton(
                tooltip: 'Mark all as read',
                icon: const Icon(Icons.done_all_rounded),
                onPressed:
                    items?.any((n) => n['read'] != true) == true
                        ? () {
                          _MyAppState.instance?._viewNotificationInbox(uid);
                          unawaited(FirebaseService.markAllRead(uid));
                        }
                        : null,
              ),
            ],
          ),
          body:
              items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                  ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.notifications_none_rounded,
                          size: 36,
                          color: Colors.white54,
                        ),
                        SizedBox(height: 12),
                        Text('No notifications yet'),
                      ],
                    ),
                  )
                  : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder:
                        (context, index) => _MayaNotificationTile(
                          key: ValueKey(items[index]['id']),
                          uid: uid,
                          notice: items[index],
                        ),
                  ),
        );
      },
    );
  }
}

class _MayaNotificationTile extends StatefulWidget {
  final String uid;
  final Map<String, dynamic> notice;
  const _MayaNotificationTile({
    super.key,
    required this.uid,
    required this.notice,
  });

  @override
  State<_MayaNotificationTile> createState() => _MayaNotificationTileState();
}

class _MayaNotificationTileState extends State<_MayaNotificationTile> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening || !_mayaAuthorized(widget.uid)) return;
    setState(() => _opening = true);
    try {
      await _openMayaNotice(widget.notice);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notice = widget.notice;
    final uid = widget.uid;
    final hindi = languageNotifier.value == 'Hindi';
    final title =
        ((hindi ? notice['titleHi'] : null) ??
                notice['title'] ??
                'Notification')
            .toString();
    final message =
        ((hindi ? notice['messageHi'] : null) ?? notice['message'] ?? '')
            .toString();
    final read = notice['read'] == true;
    final time = (notice['time'] as num?)?.toInt() ?? 0;
    final date = DateTime.fromMillisecondsSinceEpoch(time);
    final labels = MaterialLocalizations.of(context);
    final timestamp =
        DateUtils.isSameDay(date, DateTime.now())
            ? labels.formatTimeOfDay(TimeOfDay.fromDateTime(date))
            : labels.formatShortDate(date);
    final type = notice['type'];
    final category = switch (type) {
      'update' => hindi ? 'ऐप अपडेट' : 'App update',
      'premiere' => 'MayaJaal Premiere',
      'live' => '🔴 MayaJaal Live',
      'website' => hindi ? 'नई रिलीज़' : 'New release',
      'link_expiry' => hindi ? 'लिंक रिमाइंडर' : 'Link reminder',
      _ => '',
    };
    final thumbnailId = notice['thumbnailId'];
    final Widget image;
    final payload = notice['data'];
    final batch = type == 'premiere' && payload is Map &&
        (int.tryParse(payload['premiere_count']?.toString() ?? '') ?? 0) > 1;
    if (type == 'update' || batch) {
      image = Image.asset('assets/icon/logo.png', fit: BoxFit.cover);
    } else if (type == 'premiere' &&
        thumbnailId is String &&
        RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(thumbnailId)) {
      final destination = notice['data'];
      image = _MayaOwnerCatalogThumb(
        uid: uid,
        id: thumbnailId,
        height: 58,
        width: 46,
        ownerPreview: false,
        version: notice['thumbnailVersion']?.toString() ?? '0',
        row: {
          'id': thumbnailId,
          'title': title,
          'editorialPoster': notice['poster'],
          'category':
              destination is Map ? destination['premiere_category'] : null,
          'thumbnailAvailable': notice['thumbnailAvailable'],
        },
      );
    } else {
      final fallback = Icon(
        type == 'link_expiry'
            ? Icons.schedule_rounded
            : type == 'website'
                ? Icons.movie_outlined
                : Icons.notifications_outlined,
        color: _mayaMint,
      );
      final poster = Uri.tryParse(notice['poster']?.toString() ?? '');
      image = (type == 'live' || type == 'website' || type == 'premiere') &&
              poster != null && poster.scheme == 'https' && poster.host.isNotEmpty &&
              poster.userInfo.isEmpty && poster.port == 443
          ? Image.network(poster.toString(), fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback)
          : fallback;
    }
    final radius = BorderRadius.circular(16);
    return Material(
      color: read ? AppThemes.kCardBg : const Color(0xFF14241C),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: _opening ? null : _open,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  width: 50,
                  height: 64,
                  child: ColoredBox(
                    color: const Color(0xFF203326),
                    child: image,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (category.isNotEmpty) ...[
                      Text(
                        category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _mayaMint,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: read ? FontWeight.w500 : FontWeight.w700,
                      ),
                    ),
                    if (message.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        message,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    if (time > 0) ...[
                      const SizedBox(height: 5),
                      Text(
                        timestamp,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!read) const Icon(Icons.circle, size: 7, color: _mayaMint),
              if (_opening)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }
}
