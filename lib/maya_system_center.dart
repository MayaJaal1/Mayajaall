part of 'main.dart';

 
/// Opt-in catalog watch progress, keyed by a digest rather than raw media URLs.
class _MayaCloudWatchProgress {
  static String key(String uid) => 'maya_cloud_watch_progress_v1_$uid';
  static String? _identity(Uri source) {
    if (!MayaCatalogSource.isWatchUri(source)) return null;
    return crypto.sha256.convert(utf8.encode(MayaWatchProgress.identity(source))).toString();
  }

  static Future<User?> _user(String uid) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != uid || !_mayaAuthorized(uid)) return null;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key(uid)) == true && _mayaAuthorized(uid) ? user : null;
  }

  static Future<MayaWatchPoint?> read(String uid, Uri source) async {
    try {
      final id = _identity(source);
      if (id == null) return null;
      final user = await _user(uid);
      if (user == null) return null;
      final response = await _mayaCatalogRequest(user, (token) => http.get(
        Uri.parse('$kBackendBaseUrl/api/account/watch-progress/$id'),
        headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      )).timeout(const Duration(seconds: 2));
      if (response.statusCode != 200 || response.bodyBytes.length > 4096 ||
          !_mayaAuthorized(uid)) return null;
      final raw = jsonDecode(response.body);
      final point = raw is Map ? raw['point'] : null;
      if (point is! Map) return null;
      return MayaWatchPoint.parse({...point, 'source': source.toString()});
    } catch (_) { return null; }
  }

  static Future<void> save(String uid, MayaWatchPoint point) async {
    try {
      final id = _identity(point.source);
      if (id == null || point.duration <= Duration.zero) return;
      final user = await _user(uid);
      if (user == null) return;
      final duration = point.duration.inMilliseconds;
      await _mayaCatalogRequest(user, (token) => http.post(
        Uri.parse('$kBackendBaseUrl/api/account/watch-progress/$id'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'position': point.position.inMilliseconds.clamp(0, duration).toInt(),
          'duration': duration,
          'audio': String.fromCharCodes(point.audio.runes.take(32)),
          'updated': point.updated,
        }),
      )).timeout(const Duration(seconds: 5));
    } catch (_) {}
  }
}


/// Local device verification at financial navigation entry points. Server
/// authorization and browser login are unchanged and remain mandatory.
class _MayaWalletAccess {
  static const channel = MethodChannel('mayajaal/system');
  static String key(String uid) => 'maya_wallet_device_auth_v1_$uid';

  static Future<bool> confirm(String uid, {bool always = false}) async {
    if (!_mayaAuthorized(uid)) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!always && prefs.getBool(key(uid)) != true) return _mayaAuthorized(uid);
      if (!Platform.isAndroid) return false;
      final verified = await _PermissionQueue.run(() async {
        if (!_mayaAuthorized(uid)) return false;
        return await channel.invokeMethod<bool>('confirmDeviceAuth') == true;
      });
      return verified && _mayaAuthorized(uid);
    } catch (_) {
      return false;
    }
  }
}

/// Additional local verification on session validation, not a passkey or
/// continuous foreground lock. Google/Firebase remains the identity authority.
class _MayaStartupProtection {
  static String key(String uid) => 'maya_startup_device_auth_v1_$uid';
  static Future<bool> verify(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key(uid)) != true) return true;
      if (!Platform.isAndroid || FirebaseAuth.instance.currentUser?.uid != uid) return false;
      final accepted = await _PermissionQueue.run(() async {
        if (FirebaseAuth.instance.currentUser?.uid != uid ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return false;
        return await _MayaWalletAccess.channel.invokeMethod<bool>('confirmDeviceAuth') == true;
      });
      return accepted && FirebaseAuth.instance.currentUser?.uid == uid;
    } catch (_) { return false; }
  }
}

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
  bool _testing = false;
  bool _autoExport = true;
  bool _savingExport = false;
  bool _wifiOnly = false;
  bool _savingNetwork = false;
  bool _activeDownloadService = true;
  bool _savingTransfer = false;
  bool _walletProtected = false;
  bool _walletAvailable = false;
  bool _savingWallet = false;
  bool _startupProtected = false;
  bool _savingStartup = false;
  bool _cloudProgress = false;
  bool _savingCloudProgress = false;
  Map<String, dynamic> _health = {};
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
    Map<String, dynamic> health = {};
    try {
      final value = await const MethodChannel('mayajaal/system')
          .invokeMapMethod<String, dynamic>('deviceHealth');
      health = value ?? {};
    } catch (_) {}
    bool autoExport = true;
    bool wifiOnly = false;
    bool activeDownloadService = true;
    bool walletProtected = false;
    bool startupProtected = false;
    bool cloudProgress = false;
    bool walletAvailable = false;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    try {
      final prefs = await SharedPreferences.getInstance();
      autoExport = prefs.getBool('maya_download_auto_export_v1') ?? true;
      wifiOnly = prefs.getBool('maya_download_unmetered_start_v1') ?? false;
      activeDownloadService = prefs.getBool('maya_active_download_service_v1') ?? true;
      if (uid != null) {
        walletProtected = prefs.getBool(_MayaWalletAccess.key(uid)) ?? false;
        startupProtected = prefs.getBool(_MayaStartupProtection.key(uid)) ?? false;
        cloudProgress = prefs.getBool(_MayaCloudWatchProgress.key(uid)) ?? false;
      }
    } catch (_) {}
    try {
      walletAvailable = await _MayaWalletAccess.channel.invokeMethod<bool>('deviceAuthAvailable') ?? false;
    } catch (_) {}
    if (!mounted || generation != _generation) return;
    setState(() {
      _autoExport = autoExport;
      _wifiOnly = wifiOnly;
      _activeDownloadService = activeDownloadService;
      _walletProtected = walletProtected;
      _startupProtected = startupProtected;
      _cloudProgress = cloudProgress;
      _walletAvailable = walletAvailable;
      _states..clear()..addAll(result);
      _health = health;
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

  Future<void> _setAutoExport(bool value) async {
    if (_savingExport) return;
    setState(() => _savingExport = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setBool('maya_download_auto_export_v1', value);
      if (!saved) throw StateError('Preference not saved');
      if (mounted) setState(() => _autoExport = value);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save download preference.')),
      );
    } finally {
      if (mounted) setState(() => _savingExport = false);
    }
  }

  Future<void> _setTransferService(bool value) async {
    if (_savingTransfer) return;
    setState(() => _savingTransfer = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool('maya_active_download_service_v1', value)) {
        throw StateError('Preference not saved');
      }
      if (mounted) setState(() => _activeDownloadService = value);
      if (value && MayaDownloads.jobs.value.any((j) => !j.failed && !j.cancelled)) {
        MayaDownloads._trackTransferNotice();
      } else {
        unawaited(MayaDownloads._refreshTransferNotice());
      }
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save transfer preference.')));
    } finally {
      if (mounted) setState(() => _savingTransfer = false);
    }
  }

  Future<void> _setWifiOnly(bool value) async {
    if (_savingNetwork) return;
    setState(() => _savingNetwork = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool('maya_download_unmetered_start_v1', value)) {
        throw StateError('Preference not saved');
      }
      if (mounted) setState(() => _wifiOnly = value);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save network preference.')));
    } finally {
      if (mounted) setState(() => _savingNetwork = false);
    }
  }

  Future<void> _setCloudProgress(bool value) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || !_mayaAuthorized(uid) || _savingCloudProgress) return;
    setState(() => _savingCloudProgress = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_mayaAuthorized(uid)) return;
      if (!await prefs.setBool(_MayaCloudWatchProgress.key(uid), value)) {
        throw StateError('Preference not saved');
      }
      if (mounted) setState(() => _cloudProgress = value);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save watch progress preference.')));
    } finally {
      if (mounted) setState(() => _savingCloudProgress = false);
    }
  }

  Future<void> _setStartupProtection(bool value) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || !_mayaAuthorized(uid) || _savingStartup) return;
    setState(() => _savingStartup = true);
    try {
      if (!await _MayaWalletAccess.confirm(uid, always: true)) return;
      final prefs = await SharedPreferences.getInstance();
      if (!_mayaAuthorized(uid)) return;
      if (!await prefs.setBool(_MayaStartupProtection.key(uid), value)) {
        throw StateError('Preference not saved');
      }
      if (mounted) setState(() => _startupProtected = value);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save startup protection.')));
    } finally {
      if (mounted) setState(() => _savingStartup = false);
    }
  }

  Future<void> _setWalletProtection(bool value) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || !_mayaAuthorized(uid) || _savingWallet) return;
    setState(() => _savingWallet = true);
    try {
      if (!await _MayaWalletAccess.confirm(uid, always: true)) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Device verification was not completed.')));
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!_mayaAuthorized(uid)) return;
      if (!await prefs.setBool(_MayaWalletAccess.key(uid), value)) {
        throw StateError('Preference not saved');
      }
      if (mounted) setState(() => _walletProtected = value);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save wallet protection.')));
    } finally {
      if (mounted) setState(() => _savingWallet = false);
    }
  }

  String _bytes(String key) {
    final value = _health[key];
    if (value is! num || value < 0) return 'Unavailable';
    if (value >= 1073741824) return '${(value / 1073741824).toStringAsFixed(2)} GiB';
    return '${(value / 1048576).toStringAsFixed(1)} MiB';
  }

  String _yesNo(String key) {
    final value = _health[key];
    return value is bool ? (value ? 'Yes' : 'No') : 'Unavailable';
  }

  String _channelStatus(String key) {
    switch (_health[key]) {
      case 'enabled': return 'Enabled';
      case 'disabled': return 'Disabled in Android';
      case 'missing': return 'Not created';
      case 'unsupported': return 'Not supported on this Android version';
      default: return 'Unavailable';
    }
  }

  Future<void> _enableShortcuts() async {
    bool enabled = false;
    try {
      enabled = await const MethodChannel('mayajaal/system')
          .invokeMethod<bool>('enableShortcuts') ?? false;
    } catch (_) {}
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(enabled
        ? 'Shortcuts added. Touch and hold the MayaJaal launcher icon.'
        : 'This launcher or Android build does not support these shortcuts.')));
  }

  Future<void> _localTest() async {
    if (_testing) return;
    setState(() => _testing = true);
    String message;
    try {
      final result = await const MethodChannel('mayajaal/system')
          .invokeMethod<String>('localNotificationTest');
      message = switch (result) {
        'posted' => 'Test submitted to Android. Check your notification shade.',
        'permission_denied' => 'Allow MayaJaal notifications in Android settings first.',
        'channel_disabled' => 'Enable the Connection tests notification category first.',
        _ => 'Local notification test unavailable.',
      };
    } catch (_) {
      message = 'Local notification test requires the new Android build.';
    }
    if (!mounted) return;
    setState(() => _testing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    await _refresh();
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
          Text('Notification categories', style: Theme.of(context).textTheme.titleLarge),
          const Text('Manage sound and visibility in Android. Remote routing requires the matching server rollout.'),
          ListTile(
            leading: const Icon(Icons.movie_outlined),
            title: const Text('Premiere & new releases'),
            subtitle: Text(_channelStatus('premiereChannel')),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('channel_premiere'),
          ),
          ListTile(
            leading: const Icon(Icons.system_update),
            title: const Text('App updates'),
            subtitle: Text(_channelStatus('updatesChannel')),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('channel_updates'),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Connection tests'),
            subtitle: Text(_channelStatus('testChannel')),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('channel_test'),
          ),
          ListTile(
            leading: const Icon(Icons.download_done),
            title: const Text('Downloads'),
            subtitle: Text(_channelStatus('downloadsChannel')),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('channel_downloads'),
          ),
          ListTile(
            leading: const Icon(Icons.phone_android),
            title: const Text('Test this device'),
            subtitle: const Text('Check Android notification display without using the internet'),
            onTap: _testing ? null : _localTest,
          ),
          const Divider(),
          Text('Quick access', style: Theme.of(context).textTheme.titleLarge),
          ListTile(
            leading: const Icon(Icons.apps),
            title: const Text('Enable launcher shortcuts'),
            subtitle: const Text('Touch and hold the MayaJaal icon to open downloads, alerts or settings.'),
            onTap: _enableShortcuts,
          ),
          const ListTile(
            leading: Icon(Icons.widgets_outlined),
            title: Text('Home screen widget'),
            subtitle: Text('Touch and hold an empty area of your home screen, open Widgets and select MayaJaal.'),
          ),
          const ListTile(
            leading: Icon(Icons.dashboard_outlined),
            title: Text('Quick Settings tile'),
            subtitle: Text('Edit Android Quick Settings and add the MayaJaal tile.'),
          ),
          const Divider(),
          Text('Device health', style: Theme.of(context).textTheme.titleLarge),
          ListTile(
            leading: const Icon(Icons.battery_charging_full),
            title: const Text('Battery & background activity'),
            subtitle: Text('Battery: ${_health['batteryPercent'] ?? 'Unavailable'}'
                '${_health['batteryPercent'] is num ? '%' : ''}\n'
                'Battery saver: ${_yesNo('batterySaver')} · Background restricted: ${_yesNo('backgroundRestricted')}'),
            isThreeLine: true,
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('battery'),
          ),
          ListTile(
            leading: const Icon(Icons.network_check),
            title: const Text('Network connection'),
            subtitle: Text('Connection: ${_health['network'] ?? 'Unavailable'}\n'
                'Internet validated: ${_yesNo('internetValidated')} · Metered: ${_yesNo('metered')}'),
            isThreeLine: true,
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('network'),
          ),
          ListTile(
            leading: const Icon(Icons.data_usage),
            title: const Text('Data usage since device restart'),
            subtitle: Text('Received: ${_bytes('receivedSinceBoot')} · Sent: ${_bytes('sentSinceBoot')}\n'
                'Data saver: ${_yesNo('dataSaver')}'),
            isThreeLine: true,
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('data'),
          ),
          ListTile(
            leading: const Icon(Icons.storage),
            title: const Text('Device storage'),
            subtitle: Text('Available: ${_bytes('storageAvailable')} of ${_bytes('storageTotal')}'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => _openSystem('storage'),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.download_for_offline_outlined),
            title: const Text('Keep active downloads running'),
            subtitle: const Text('Shows download progress in Android while an active transfer continues. Android may stop it; transfers do not restart after process death.'),
            value: _activeDownloadService,
            onChanged: _savingTransfer ? null : _setTransferService,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.wifi),
            title: const Text('Start downloads on unmetered internet only'),
            subtitle: const Text('Checks the active connection before a new download. Existing transfers are not paused when the connection changes.'),
            value: _wifiOnly,
            onChanged: _savingNetwork ? null : _setWifiOnly,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.save_alt),
            title: const Text('Also save downloads to phone'),
            subtitle: const Text('Off saves storage by keeping only the MayaJaal offline copy. You can export it manually later.'),
            value: _autoExport,
            onChanged: _savingExport ? null : _setAutoExport,
          ),
          const Divider(),
          Text('Media playback', style: Theme.of(context).textTheme.titleLarge),
          SwitchListTile(
            secondary: const Icon(Icons.devices),
            title: const Text('Sync watch position between devices'),
            subtitle: const Text('Opt in on each device. Stores the playback position, duration, language and catalog identifier on the server. Does not sync private Telegram or local files.'),
            value: _cloudProgress,
            onChanged: _savingCloudProgress ? null : _setCloudProgress,
          ),
          const ListTile(
            leading: Icon(Icons.download_outlined),
            title: Text('Resume interrupted direct downloads'),
            subtitle: Text('Select the same direct HTTPS file again within seven days. Resume requires a matching server validator and byte-range support. Other sources start from the beginning.'),
          ),
          const ListTile(
            leading: Icon(Icons.headphones),
            title: Text('Offline background audio'),
            subtitle: Text('Open a completed video in Downloads and select Listen in background. Android media controls support play, pause and stop.'),
          ),
          ListTile(
            leading: const Icon(Icons.stop_circle_outlined),
            title: const Text('Stop offline audio'),
            onTap: () async {
              await _MayaOfflineAudio.stop();
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Stop requested.')));
            },
          ),
          const Divider(),
          Text('Account protection', style: Theme.of(context).textTheme.titleLarge),
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline),
            title: const Text('Verify identity when starting MayaJaal'),
            subtitle: const Text('Requires Android biometric or screen lock when the account session is restored. Keep a device screen lock configured.'),
            value: _startupProtected,
            onChanged: _savingStartup || !_walletAvailable ? null : _setStartupProtection,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint),
            title: const Text('Verify identity before opening wallet'),
            subtitle: Text(_walletAvailable
                ? 'Android strong biometric or screen-lock verification for wallet and dashboard links.'
                : 'Set a secure Android screen lock to use this feature.'),
            value: _walletProtected,
            onChanged: _savingWallet || !_walletAvailable ? null : _setWalletProtection,
          ),
          const Text('This is a local navigation safeguard, not a replacement for server authorization or web account security.'),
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
