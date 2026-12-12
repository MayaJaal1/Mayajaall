part of 'main.dart';

/// Read-only overview of real OS permissions. Requests are made only from
/// the corresponding feature (or the explicitly selected notification action).
class _MayaSystemCenter extends StatefulWidget {
  const _MayaSystemCenter();
  @override
  State<_MayaSystemCenter> createState() => _MayaSystemCenterState();
}

class _MayaSystemCenterState extends State<_MayaSystemCenter>
    with WidgetsBindingObserver {
  final Map<Permission, PermissionStatus> _states = {};
  bool _loading = true;
  int _generation = 0;

  static const _items = <(Permission, IconData, String, String)>[
    (Permission.notification, Icons.notifications_outlined, 'Notifications', 'New releases, messages and updates'),
    (Permission.camera, Icons.videocam_outlined, 'Camera', 'When using camera or video features'),
    (Permission.microphone, Icons.mic_none, 'Microphone', 'When using audio or live features'),
    (Permission.contacts, Icons.contacts_outlined, 'Contacts', 'Only if you choose to use contact features'),
    (Permission.photos, Icons.photo_outlined, 'Photos', 'When selecting images to share'),
    (Permission.videos, Icons.video_library_outlined, 'Videos', 'When selecting videos to share'),
    (Permission.audio, Icons.audiotrack, 'Music and audio', 'When selecting audio to share'),
    (Permission.bluetoothConnect, Icons.bluetooth, 'Nearby devices', 'Supported Bluetooth connections'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final generation = ++_generation;
    final result = <Permission, PermissionStatus>{};
    for (final item in _items) {
      try {
        result[item.$1] = await item.$1.status;
      } catch (_) {
        // An unsupported permission is not presented as granted.
      }
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _states..clear()..addAll(result);
      _loading = false;
    });
  }

  String _label(PermissionStatus? status) {
    if (status == null) return 'Unavailable';
    if (status.isGranted) return 'Allowed';
    if (status.isLimited) return 'Limited access';
    if (status.isRestricted) return 'Restricted';
    return 'Not allowed / not available';
  }

  Future<void> _openSystem(String page) async {
    try {
      final opened = await const MethodChannel('mayajaal/system')
          .invokeMethod<bool>('openSettings', page);
      if (opened == true) return;
    } catch (_) {
      // Existing OTA bases may not have the new native channel.
    }
    await openAppSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('System & permissions'),
        actions: [
          IconButton(tooltip: 'Refresh permissions', onPressed: _refresh,
            icon: const Icon(Icons.refresh)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Your device, your choice',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('MayaJaal requests access only when a feature needs it. Android controls the actual permissions and device settings.'),
          const SizedBox(height: 16),
          if (_loading) const LinearProgressIndicator(),
          for (final item in _items)
            ListTile(
              leading: Icon(item.$2),
              title: Text(item.$3),
              subtitle: Text(item.$4 + '\n' + _label(_states[item.$1])),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                if (item.$1 == Permission.notification) {
                  await showMayaNotificationSettings(context);
                } else {
                  await openAppSettings();
                }
                if (mounted) await _refresh();
              },
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.monitor_heart_outlined),
            title: const Text('Notification connection'),
            subtitle: const Text('Subscription, device token and private push test'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showMayaPushDiagnostics(context),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Android notification settings'),
            subtitle: const Text('Allow alerts, sounds and lock screen visibility'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('notifications'),
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Open by default'),
            subtitle: const Text('Manage supported MayaJaal links'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('links'),
          ),
          ListTile(
            leading: const Icon(Icons.picture_in_picture_alt),
            title: const Text('Picture-in-picture'),
            subtitle: const Text('Manage Android floating video access'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('pip'),
          ),
          ListTile(
            leading: const Icon(Icons.system_update),
            title: const Text('Install app updates'),
            subtitle: const Text('Manage installation permission for website APK updates'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('updates'),
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Android app information'),
            subtitle: const Text('Battery, storage, data, links and special access'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('app'),
          ),
        ],
      ),
    );
  }
}
