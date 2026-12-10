part of 'main.dart';

final _mayaPhoneAlerts = ValueNotifier<bool>(false);
bool? _mayaServerPushConfigured;
String? _mayaPushSyncedUid;

bool _mayaIsAnnouncementId(String value) => RegExp(
  r'^maya_(?:premiere_[a-f0-9]{64}|updates_build_[1-9][0-9]{0,9})$',
).hasMatch(value);

Future<Map<String, dynamic>> _mayaAnnouncements(
  String uid, {
  bool markRead = false,
  String? id,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user?.uid != uid || !_mayaAuthorized(uid)) return {};
  final endpoint = Uri.parse(
    '$kBackendBaseUrl/api/app-notifications' + (markRead ? '/read' : ''),
  );
  final response = await _mayaCatalogRequest(user!, (token) {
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
  if (response.statusCode != 200) {
    throw const HttpException('Announcements are unavailable');
  }
  final result = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  if (!markRead && _mayaAuthorized(uid)) {
    _mayaServerPushConfigured = result['pushConfigured'] as bool?;
  }
  return result;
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
  if (await OneSignal.User.getExternalId() != uid) {
    if (!_mayaAuthorized(uid)) return false;
    await OneSignal.login(uid);
  }
  if (!_mayaAuthorized(uid)) return false;
  _mayaPushLogin = 'Requested';
  final enabled = wantsPush && granted;
  final subscription = OneSignal.User.pushSubscription;
  if (enabled && subscription.optedIn != true) await subscription.optIn();
  if (!wantsPush && subscription.optedIn != false) await subscription.optOut();
  if (!_mayaAuthorized(uid)) return false;
  _mayaPhoneAlerts.value = enabled;
  if (choice != null || (enabled && _mayaPushSyncedUid != uid)) {
    try {
      await MayaChannelsApi.request(
        '/account/notification-preferences',
        method: 'PATCH',
        body: {'push': choice ?? enabled},
      );
      if (_mayaAuthorized(uid)) _mayaPushSyncedUid = uid;
    } catch (_) {}
  }
  return enabled;
});

void _mayaResumePhonePush(String uid) {
  unawaited(
    _mayaSyncPhonePush(uid).then<void>(
      (_) {},
      onError: (Object error) {
        _mayaPushLogin = 'Connection error: ' + error.runtimeType.toString();
      },
    ),
  );
}

void showMayaNotificationInbox(BuildContext context) {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  final state = _MyAppState.instance;
  if (uid == null || state == null || !_mayaAuthorized(uid)) return;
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
                        ? () => unawaited(FirebaseService.markAllRead(uid))
                        : null,
              ),
              IconButton(
                tooltip: 'Notification settings',
                icon: const Icon(Icons.tune_rounded),
                onPressed:
                    authorized
                        ? () => showMayaNotificationSettings(context)
                        : null,
              ),
            ],
          ),
          body:
              items == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                    itemCount: items.isEmpty ? 2 : items.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return ValueListenableBuilder(
                          valueListenable: _mayaPhoneAlerts,
                          builder:
                              (context, enabled, _) =>
                                  enabled || !authorized
                                      ? const SizedBox.shrink()
                                      : ListTile(
                                        leading: const Icon(
                                          Icons.notifications_off_outlined,
                                          color: _mayaMint,
                                        ),
                                        title: const Text(
                                          'Enable phone alerts',
                                        ),
                                        subtitle: const Text(
                                          'New releases and app updates',
                                        ),
                                        trailing: const Icon(
                                          Icons.chevron_right_rounded,
                                        ),
                                        onTap:
                                            () => showMayaNotificationSettings(
                                              context,
                                            ),
                                      ),
                        );
                      }
                      if (items.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: Text('No notifications yet')),
                        );
                      }
                      return _MayaNotificationTile(
                        uid: uid,
                        notice: items[index - 1],
                      );
                    },
                  ),
        );
      },
    );
  }
}

class _MayaNotificationTile extends StatelessWidget {
  final String uid;
  final Map<String, dynamic> notice;
  const _MayaNotificationTile({required this.uid, required this.notice});

  @override
  Widget build(BuildContext context) {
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
    final thumbnailId = notice['thumbnailId'];
    final Widget image;
    if (type == 'update') {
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
      image = Icon(
        type == 'link_expiry'
            ? Icons.schedule_rounded
            : Icons.notifications_outlined,
        color: _mayaMint,
      );
    }
    final radius = BorderRadius.circular(16);
    return Material(
      color: read ? AppThemes.kCardBg : const Color(0xFF14241C),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: () => unawaited(_openMayaNotice(notice)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  width: 46,
                  height: 58,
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
              const Icon(Icons.chevron_right_rounded, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }
}
