import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Ads never gate playback, downloads, login, live rooms or creator earnings.
class MayaAds {
  static const enabled = bool.fromEnvironment('MAYA_ADS_ENABLED');
  static const test = false; // Production only; retained for source compatibility.
  // Enable only after verifying non-targeted delivery, audience and regional privacy requirements.
  static const contextualApproved = bool.fromEnvironment('MAYA_ADS_CONTEXTUAL_APPROVED');
  static const startEnabled = bool.fromEnvironment('MAYA_STARTIO_ENABLED');
  static const inmobiEnabled = false; // Start.io only.
  static const startContextualApproved = bool.fromEnvironment('MAYA_STARTIO_CONTEXTUAL_APPROVED');
  static const _bridge = MethodChannel('mayajaal/ads');
  static const _oldConsentKey = 'maya_ads_live_consent_v2';
  static const _consentKey = 'maya_ads_live_consent_v3';
  static const _personalizedKey = 'maya_ads_personalized_opt_in_v1';
  static const _consentTimeKey = 'maya_ads_choice_time_v1';
  static bool personalized = false;
  static int _consentTimestamp = 0;
  static final nativeConfiguration = ValueNotifier<String>('Not checked');
  static const _adFreeKey = 'maya_ads_live_free_until_v2';
  // Real video interstitials only; no sample VAST tags in a production build.
  static bool get scheduledVideoAvailable => available && (startEnabled || inmobiEnabled);
  static final changes = ValueNotifier<int>(0);
  static int retryGeneration = 0;
  static DateTime? _lastManualRetry;
  static bool get breakActive => adFreeUntil?.isAfter(DateTime.now()) ?? false;
  static String get networkNames => [if (_startPermitted) 'Start.io', if (_inmobiPermitted) 'InMobi'].join(' → ');
  static bool? consent;
  static DateTime? adFreeUntil;
  static Timer? _expiry;
  static Timer? _sdkRecovery;
  static int _recoveryAttempts = 0;
  static bool _loaded = false;
  static bool sdkReady = false;
  static bool configuring = false;
  static String sdkStatus = 'Not initialized';
  static final deliveryStatus = ValueNotifier<String>('No ad request yet');
  static final probeStatus = ValueNotifier<String>('Not checked yet');
  static DateTime? lastProbeAt;
  // Separate playback diagnostics from banner callbacks. Keep a bounded, local-only history.
  static final videoStatus = ValueNotifier<String>('No video ad attempted');
  static final videoHistory = ValueNotifier<List<String>>(<String>[]);
  static final slotStatuses = ValueNotifier<Map<String, String>>(<String, String>{});
  static void recordVideo(String message) {
    videoStatus.value = message;
    final next = <String>[...videoHistory.value, message];
    videoHistory.value = next.length > 12 ? next.sublist(next.length - 12) : next;
    debugPrint('MayaAds video: $message');
  }
  static void recordSlot(String slot, String message) {
    if (slotStatuses.value[slot] == message) return;
    final next = Map<String, String>.of(slotStatuses.value)..remove(slot);
    next[slot] = message;
    while (next.length > 20) { next.remove(next.keys.first); }
    slotStatuses.value = next;
    debugPrint('MayaAds slot $slot: $message');
  }
  static Future<void>? _loading;
  static DateTime? _qualifiedExit;
  static bool get available => enabled && Platform.isAndroid;
  static bool get _startPermitted => startEnabled && (consent == true || (startContextualApproved && consent == null));
  static bool get _inmobiPermitted => inmobiEnabled && (consent == true || (contextualApproved && consent == null));
  static bool get permitted => available && (_startPermitted || _inmobiPermitted);
  static bool get canShow => available && (_startPermitted || _inmobiPermitted) && sdkReady && !breakActive;
  static String get eligibilityStatus {
    if (!Platform.isAndroid) return 'Android ad SDK only';
    if (!enabled) return 'Ads disabled in this APK (build flag)';
    if (!startEnabled && !inmobiEnabled) return 'No ad network enabled in this APK';
    if (consent == false) return 'Ads disabled by saved privacy choice';
    if (!permitted) return 'No permitted ad network for the current privacy choice';
    if (breakActive) return 'Existing ad-free reward active until ${adFreeUntil!.toLocal()}';
    if (configuring) return 'Initializing SDK';
    if (!sdkReady) return sdkStatus;
    return 'Eligible to request ads';
  }

  static Future<void> load() {
    if (!available) return Future<void>.value();
    if (_loaded) {
      // Returning from the background must not leave a failed SDK permanently idle.
      if (permitted && !sdkReady && !configuring && !(_sdkRecovery?.isActive ?? false)) {
        _scheduleSdkRecovery();
      }
      return Future<void>.value();
    }
    return _loading ??= _load().whenComplete(() => _loading = null);
  }
  static Future<void> _load() async {
    if (_loaded || !available) return;
    try {
      final p = await SharedPreferences.getInstance();
      consent = p.getBool(_consentKey) ?? (p.getBool(_oldConsentKey) == false ? false : null);
      personalized = consent == true && p.getBool(_personalizedKey) == true;
      _consentTimestamp = p.getInt(_consentTimeKey) ?? 0;
      adFreeUntil = DateTime.fromMillisecondsSinceEpoch(p.getInt(_adFreeKey) ?? 0);
      _loaded = true;
      _scheduleExpiry();
      if (_startPermitted || _inmobiPermitted) await _configure(true);
    } catch (e) {
      sdkStatus = 'Could not read advertising preferences. Retry Start.io connection.';
      deliveryStatus.value = sdkStatus;
      debugPrint('MayaAds init: $e');
    }
    finally { changes.value++; }
  }
  static void _scheduleExpiry() {
    _expiry?.cancel();
    final remaining = adFreeUntil?.difference(DateTime.now());
    if (remaining != null && remaining > Duration.zero) {
      _expiry = Timer(remaining, () {
        adFreeUntil = null;
        retryGeneration++;
        deliveryStatus.value = 'Ad-free break ended; waiting for visible ad slot';
        changes.value++;
      });
    }
  }
  static void _scheduleSdkRecovery() {
    _sdkRecovery?.cancel();
    if (!available || !(_startPermitted || _inmobiPermitted) || sdkReady || _recoveryAttempts >= 4) return;
    final delay = [60, 120, 240, 300][_recoveryAttempts];
    _sdkRecovery = Timer(Duration(seconds: delay), () async {
      if (!available || !(_startPermitted || _inmobiPermitted) || sdkReady) return;
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed || configuring || breakActive) {
        _scheduleSdkRecovery();
        return;
      }
      _recoveryAttempts++;
      await _configure(true);
    });
  }
  static Future<void> _configure(bool allowed) async {
    _sdkRecovery?.cancel();
    configuring = true;
    sdkReady = false;
    sdkStatus = allowed ? 'Initializing ad networks…' : 'Advertising disabled';
    deliveryStatus.value = allowed ? 'Initializing permitted networks' : 'Ads disabled by privacy choice or build configuration';
    changes.value++;
    try {
      final ok = await _bridge.invokeMethod<bool>('configure', {'start': allowed && _startPermitted, 'inmobi': allowed && _inmobiPermitted, 'personalized': allowed && consent == true && personalized, 'consentTimestamp': _consentTimestamp}).timeout(const Duration(seconds: 20));
      sdkReady = allowed && ok == true;
      sdkStatus = allowed ? (sdkReady ? 'Ad SDK ready' : 'Ad SDK initialization unsuccessful') : 'Advertising disabled';
      deliveryStatus.value = !allowed ? 'Ads disabled' : !sdkReady ? 'SDK initialization failed' : breakActive ? 'Existing ad-free break active until ${adFreeUntil!.toLocal()}' : 'SDK ready: $networkNames. Waiting for visible ad slot';
      debugPrint('MayaAds: $sdkStatus');
      try { nativeConfiguration.value = await _bridge.invokeMethod<String>('startConfiguration').timeout(const Duration(seconds: 3)) ?? 'Unavailable'; } catch (_) { nativeConfiguration.value = 'Native configuration unavailable'; }
    } catch (e) {
      sdkStatus = 'Ad SDK initialization error: $e';
      deliveryStatus.value = sdkStatus;
      debugPrint('MayaAds configure: $e');
    } finally {
      configuring = false;
      if (sdkReady || !allowed) { _recoveryAttempts = 0; }
      if (allowed && !sdkReady) _scheduleSdkRecovery();
      changes.value++;
    }
  }
  static Future<void> setConsent(bool allowed) async {
    if (!available) return;
    await load();
    final p = await SharedPreferences.getInstance();
    await p.setBool(_consentKey, allowed);
    consent = allowed;
    if (!allowed) { personalized = false; await p.setBool(_personalizedKey, false); }
    _consentTimestamp = DateTime.now().millisecondsSinceEpoch;
    await p.setInt(_consentTimeKey, _consentTimestamp);
    if (!allowed) _qualifiedExit = null;
    if (!allowed) {
      slotStatuses.value = <String, String>{};
      probeStatus.value = 'Not checked for current privacy choice';
      lastProbeAt = null;
    }
    if (_startPermitted || _inmobiPermitted || !allowed) await _configure(allowed); else changes.value++;
  }
  static Future<void> setPersonalized(bool value) async {
    await load();
    if (!available || consent != true || configuring) return;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_personalizedKey, value);
    personalized = value;
    _consentTimestamp = DateTime.now().millisecondsSinceEpoch;
    await p.setInt(_consentTimeKey, _consentTimestamp);
    retryGeneration++;
    await _configure(true);
  }
  static Future<bool> retryAds() async {
    await load();
    if (!permitted || configuring) return false;
    if (breakActive) {
      deliveryStatus.value = 'Existing ad-free break active until ${adFreeUntil!.toLocal()}';
      return false;
    }
    final now = DateTime.now();
    if (_lastManualRetry != null && now.difference(_lastManualRetry!) < const Duration(seconds: 60)) {
      return false;
    }
    _lastManualRetry = now;
    // Retain the last real placement results while the user is on settings.
    // Clearing these here hides the actual network error until another slot mounts.
    // A ready SDK does not need to be reinitialized to recreate visible slots.
    if (!sdkReady) {
      _recoveryAttempts = 0;
      await _configure(true);
    }
    if (!canShow) return false;
    retryGeneration++;
    deliveryStatus.value = 'Connection ready. Refreshing visible placements when you return.';
    changes.value++;
    return true;
  }
  static Future<String> checkStartDelivery() async {
    await load();
    if (!canShow || !_startPermitted) return 'Start.io unavailable or not permitted';
    probeStatus.value = 'Checking live interstitial delivery…';
    String outcome;
    try {
      outcome = await _bridge.invokeMethod<String>('checkStartDelivery').timeout(const Duration(seconds: 35))
        ?? 'No diagnostic result returned';
    } catch (_) { outcome = 'Delivery check unavailable. Verify connection and installed version.'; }
    lastProbeAt = DateTime.now();
    probeStatus.value = outcome;
    return outcome;
  }
  static bool _videoTransitionBusy = false;
  static bool _visibleRoute(BuildContext context) => context.mounted &&
      ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Load the first video creative while content plays, without showing an ad.
  static Future<String?>? _preloadingVideo;
  static Future<String?> preloadFirstVideo(BuildContext context) {
    if (_preloadingVideo != null) return _preloadingVideo!;
    if (!canShow || _videoTransitionBusy || !_visibleRoute(context)) return Future.value();
    final request = _preloadVideo();
    _preloadingVideo = request;
    unawaited(request.then((_) {
      if (identical(_preloadingVideo, request)) _preloadingVideo = null;
    }));
    return request;
  }
  static Future<String?> _preloadVideo() async {
    try {
      recordVideo('First playback break: preloading video / approved interstitial fallback');
      final result = await _bridge.invokeMethod<String>('prepareTransitionVideo').timeout(const Duration(seconds: 62));
      recordVideo('First playback preload: ${result ?? 'unavailable'}');
      return result;
    } catch (e) {
      recordVideo('First playback preload: $e');
      return null;
    }
  }

  /// Start.io VIDEO, Start.io AUTOMATIC, then an approved fallback network.
  /// Failure/no-fill never prevents playback or download. The native layer caps requests.
  static Future<void> videoTransition(BuildContext context, {
    required String placement, Future<void> Function()? beforeDisplay, bool Function()? mayDisplay,
    Future<String?>? prepared,
  }) async {
    if (!available || _videoTransitionBusy || !_visibleRoute(context)) {
      recordVideo('$placement: ${!available ? 'Ads not enabled in this build' : _videoTransitionBusy ? 'Another video ad is in progress' : 'Player route not visible'}');
      return;
    }
    _videoTransitionBusy = true;
    try {
      // Never hold the user for a slow SDK initialization.
      if (!canShow) {
        recordVideo('$placement: ${!permitted ? 'Ads not permitted' : breakActive ? 'Ad-free break active' : 'SDK not ready'}');
        unawaited(load());
        return;
      }
      recordVideo('$placement: requesting video / approved interstitial fallback');
      // A download must never wait for an entire network ad-load timeout.
      // During playback the content keeps playing while an ad is prepared.
      final budget = placement.startsWith('before ')
          ? const Duration(seconds: 4) : const Duration(seconds: 12);
      final request = prepared ?? _bridge.invokeMethod<String>('prepareTransitionVideo');
      String? status = await request.timeout(budget, onTimeout: () => 'Ad not ready within placement window; content continues');
      // A speculative request may have been skipped before reaching the SDK.
      // Do not immediately repeat an actual no-fill or timeout request.
      if (prepared != null && (status == 'Activity not focused/visible' ||
          status == 'Another full-screen ad is busy' || status == 'Start.io disabled or SDK not ready' || status == 'No permitted network ready') &&
          canShow && _visibleRoute(context) && (mayDisplay == null || mayDisplay())) {
        status = await _bridge.invokeMethod<String>('prepareTransitionVideo').timeout(budget, onTimeout: () => 'Ad not ready within placement window; content continues');
      }
      final readyStatus = status?.split(' | ').first;
      if (readyStatus != 'ready' && readyStatus != 'ready: InMobi interstitial' && readyStatus != 'ready: Start.io interstitial') {
        recordVideo('Full-screen ad ($placement): ${status ?? "unavailable"}');
        return;
      }
      recordVideo('Full-screen load ($placement): $status');
      if (!canShow || !_visibleRoute(context) || (mayDisplay != null && !mayDisplay())) {
        recordVideo('$placement: loaded, skipped because playback or screen changed');
        return;
      }
      if (beforeDisplay != null) await beforeDisplay();
      if (!canShow || !_visibleRoute(context)) { recordVideo('$placement: screen changed before display'); return; }
      final outcome = await _bridge.invokeMethod<String>('showTransitionVideo')
          .timeout(const Duration(seconds: 125));
      recordVideo('Full-screen ad ($placement): ${outcome ?? "unavailable"}');
    } catch (e) {
      recordVideo('Full-screen ad ($placement): $e');
      debugPrint('MayaAds transition: $e');
    } finally {
      // SDK dismissal may arrive just before Flutter resumes.
      for (var i = 0; i < 12 && context.mounted &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      _videoTransitionBusy = false;
    }
  }
  static Future<String> offers(BuildContext context) async {
    await load();
    if (!canShow || !startEnabled || _videoTransitionBusy || !_visibleRoute(context)) return 'unavailable';
    _videoTransitionBusy = true;
    try { return await _bridge.invokeMethod<String>('offerwall').timeout(const Duration(seconds: 140)) ?? 'unavailable'; }
    catch (_) { return 'unavailable'; }
    finally { _videoTransitionBusy = false; }
  }
  static Future<bool> rewardedBreak(BuildContext context) async {
    await load();
    if (!canShow || _videoTransitionBusy || !_visibleRoute(context)) return false;
    _videoTransitionBusy = true;
    try {
      final earned = await _bridge.invokeMethod<bool>('reward').timeout(const Duration(seconds: 150)) == true;
      if (!earned) return false;
      adFreeUntil = DateTime.now().add(const Duration(minutes: 2));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_adFreeKey, adFreeUntil!.millisecondsSinceEpoch);
      _scheduleExpiry(); changes.value++;
      return true;
    } catch (_) { return false; }
    finally { _videoTransitionBusy = false; }
  }
  static Future<void> prepareInterstitial() async {
    await load();
    if (!canShow) return;
    try { await _bridge.invokeMethod<void>('preload'); } catch (_) {}
  }
  static void beginVideo() { _qualifiedExit = null; }
  static void qualifyVideoExit() {
    if (canShow) _qualifiedExit = DateTime.now();
  }
  static Future<void> afterVideo(BuildContext context) async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    final at = _qualifiedExit; _qualifiedExit = null;
    if (!canShow || at == null || DateTime.now().difference(at) > const Duration(seconds: 8)) return;
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true || !canShow || WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    try { await _bridge.invokeMethod<void>('showInterstitial'); } catch (_) {}
  }
  static Future<void> settings(BuildContext context) => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const _AdsSettings()));
}

class _AdsSettings extends StatefulWidget {
  const _AdsSettings();
  @override State<_AdsSettings> createState() => _AdsSettingsState();
}
class _AdsSettingsState extends State<_AdsSettings> {
  bool busy = false;
  String message = '';
  @override void initState() { super.initState(); unawaited(MayaAds.load()); }
  Future<void> _choose(bool allowed) async {
    setState(() { busy = true; message = ''; });
    try { await MayaAds.setConsent(allowed); }
    catch (_) { if (mounted) setState(() => message = 'Could not save your privacy choice. Please retry.'); }
    finally { if (mounted) setState(() => busy = false); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff080e0b),
    appBar: AppBar(title: const Text('Privacy preferences')),
    body: ValueListenableBuilder<int>(valueListenable: MayaAds.changes, builder: (_, __, ___) => ListView(
      padding: const EdgeInsets.all(20), children: [
      const Icon(Icons.shield_outlined, color: Color(0xff00e676), size: 44),
      const SizedBox(height: 16),
      const Text('Advertising and data privacy', style: TextStyle(fontSize: 22, color: Colors.white, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      const Text('MayaJaal is supported by ads. Limited advertising is automatic where permitted. Start.io may process device and network information and advertising identifiers for delivery, measurement and fraud prevention. You can choose whether to allow optional ad data processing. If you decline, SDKs that require your permission will not be used. Core features remain available.', style: TextStyle(color: Colors.white70, height: 1.5)),
      if (MayaAds.available && (MayaAds.startEnabled || MayaAds.inmobiEnabled)) ...[
        const SizedBox(height: 24),
        Text(MayaAds.consent == true ? 'Data choice: permission granted' : MayaAds.consent == false ? 'Data choice: permission declined' : 'Data choice: not set', style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: busy ? null : () => _choose(true), child: const Text('I am 18+ and allow optional ad data processing')),
        OutlinedButton(onPressed: busy ? null : () => _choose(false), child: const Text('Decline optional ad data processing')),
        if (MayaAds.consent == true)
          SwitchListTile(contentPadding: EdgeInsets.zero,
            title: const Text('Allow personalized ads (optional)'),
            subtitle: const Text('Start.io may use advertising identifiers and interests to personalize ads. Off by default. You can turn this off at any time.'),
            value: MayaAds.personalized, onChanged: busy || MayaAds.configuring ? null : (value) async {
              setState(() => busy = true);
              try { await MayaAds.setPersonalized(value); } catch (_) { if (mounted) setState(() => message = 'Could not update advertising preference'); }
              finally { if (mounted) setState(() => busy = false); }
            }),
      ],
      if (busy) const LinearProgressIndicator(),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: SelectableText(message, style: const TextStyle(color: Colors.white70))),
      const SizedBox(height: 24),
      const Text('Start.io • Advertising status', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
      const Text('SDK ready means the SDK can request ads, not that an advertiser has returned one. No-fill or network errors can still occur.', style: TextStyle(color: Colors.white70, height: 1.4)),
      const SizedBox(height: 12),
      SelectableText(MayaAds.eligibilityStatus),
      SelectableText('Build: ads ${MayaAds.enabled ? 'enabled' : 'disabled'} · Start.io ${MayaAds.startEnabled ? 'enabled' : 'disabled'}'),
      ValueListenableBuilder<String>(valueListenable: MayaAds.deliveryStatus,
        builder: (_, status, __) => SelectableText(status)),
      ValueListenableBuilder<String>(valueListenable: MayaAds.nativeConfiguration,
        builder: (_, status, __) => SelectableText(status, style: const TextStyle(color: Colors.white70, fontSize: 12))),
      const SizedBox(height: 12),
      const Text('Recent ad placement results', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
      const Text('Results are recorded on the screens where ads are requested; they are not live impressions on this settings page.', style: TextStyle(color: Colors.white54, fontSize: 12)),
      ValueListenableBuilder<Map<String, String>>(valueListenable: MayaAds.slotStatuses,
        builder: (_, slots, __) => SelectableText(slots.isEmpty ? 'No visible ad slot requested yet.' :
          slots.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
          style: const TextStyle(color: Colors.white54, fontSize: 12))),
      OutlinedButton(onPressed: busy || !MayaAds.permitted || MayaAds.breakActive ? null : () async {
        setState(() { busy = true; message = ''; });
        try {
          final ready = await MayaAds.retryAds();
          if (mounted) setState(() => message = ready ? 'Connection ready. Return to Home or the player to refresh visible ad slots. Delivery depends on Start.io inventory.' :
            'Ad retry unavailable or unsuccessful. Check status above; retry after 60 seconds.');
        } finally { if (mounted) setState(() => busy = false); }
      }, child: const Text('Retry Start.io connection')),
      OutlinedButton(onPressed: busy || !MayaAds.canShow ? null : () async {
        setState(() { busy = true; message = 'Checking real Start.io delivery…'; });
        final outcome = await MayaAds.checkStartDelivery();
        if (mounted) setState(() { busy = false; message = outcome; });
      }, child: const Text('Check real Start.io delivery')),
      ValueListenableBuilder<String>(valueListenable: MayaAds.probeStatus, builder: (_, result, __) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xff14221c), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Latest real delivery check', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6), SelectableText(result),
          if (MayaAds.lastProbeAt != null) Text('Checked: ${MayaAds.lastProbeAt!.toLocal()}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
      )),
      const SizedBox(height: 8),
      const Text('This checks an actual interstitial request without displaying it. Banner availability may differ. If requests fail on both Wi-Fi and mobile data, verify app approval, app ID and delivery status in the Start.io publisher dashboard.', style: TextStyle(color: Colors.white54, fontSize: 12)),
      const SizedBox(height: 20),
      const Text('Playback ad diagnostics (local)', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
      ValueListenableBuilder<List<String>>(
        valueListenable: MayaAds.videoHistory,
        builder: (_, history, __) => SelectableText(
          history.isEmpty ? 'No playback ad attempted yet.' : history.reversed.take(8).join('\n\n'),
          style: const TextStyle(color: Colors.white54, fontSize: 12),
        ),
      ),
    ])),
  );
}

/// A real Android platform view; it collapses when the network has no ad.
class MayaAdSlot extends StatefulWidget {
  final bool nativeAd;
  final bool mrec;
  final bool cover;
  final bool active;
  final bool retryAutomatically;
  final String? placement;
  const MayaAdSlot({super.key, this.nativeAd = false, this.mrec = false, this.cover = false, this.active = true, this.retryAutomatically = true, this.placement}) : assert(!(nativeAd && mrec) && !(cover && (nativeAd || mrec)));
  @override State<MayaAdSlot> createState() => _MayaAdSlotState();
}
class _MayaAdSlotState extends State<MayaAdSlot> with WidgetsBindingObserver {
  bool foreground = true, failed = false;
  bool _creativeLoaded = false;
  bool _waitingForSdkRetry = false;
  MethodChannel? _channel;
  int? _viewId;
  Timer? _timeout;
  Timer? _retry;
  int _attempt = 0;
  int _generation = MayaAds.retryGeneration;
  int _viewEpoch = 0;
  bool _routeVisible = false;
  String get _placement => widget.placement ?? (widget.key is ValueKey ? (widget.key as ValueKey).value.toString() : widget.nativeAd ? 'native feed' : widget.mrec ? 'MREC feed' : widget.cover ? 'Cover feed' : 'banner');
  String? _widthNote;
  String? _blockedNote;
  void _recordBlocked(String message) {
    if (_blockedNote == message) return;
    _blockedNote = message;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _blockedNote == message) _record(message);
    });
  }
  void _record(String message) => MayaAds.recordSlot(_placement, message);
  @override void initState() {
    super.initState(); WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    MayaAds.changes.addListener(_changed); unawaited(MayaAds.load());
  }
  bool get _eligibleHere => mounted && foreground && widget.active && MayaAds.canShow && ModalRoute.of(context)?.isCurrent == true;
  @override void didChangeDependencies() {
    super.didChangeDependencies();
    final visible=ModalRoute.of(context)?.isCurrent == true;
    if(visible&&!_routeVisible&&failed) _scheduleRetry();
    _routeVisible=visible;
  }
  void _changed() {
    if (!mounted) return;
    setState(() {
      if (!MayaAds.canShow || _generation != MayaAds.retryGeneration) {
        _generation = MayaAds.retryGeneration;
        failed = false; _retry?.cancel(); _attempt = 0;
        _viewEpoch++;
        _forgetView();
      }
    });
  }
  void _failed(String message) {
    if (!mounted || failed) return;
    _timeout?.cancel();
    MayaAds.deliveryStatus.value = message;
    _record(message);
    setState(() => failed = true);
    _retry?.cancel();
    _scheduleRetry();
  }
  void _scheduleRetry() {
    if (!mounted || !failed || !widget.retryAutomatically || (_retry?.isActive ?? false)) return;
    final delay = [60, 120, 240, 300][_attempt.clamp(0, 3).toInt()];
    _retry = Timer(Duration(seconds: delay), () {
      _retry = null;
      if (_eligibleHere) {
        _attempt++;
        setState(() { failed = false; _viewEpoch++; });
      }
      // When an inactive route becomes visible, build() schedules another retry.
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() {
      foreground = state == AppLifecycleState.resumed;
      if (!foreground) { _viewEpoch++; _forgetView(); _retry?.cancel(); }
    });
    if (foreground) {
      unawaited(MayaAds.load());
      if (failed) _scheduleRetry();
    }
  }
  @override void didUpdateWidget(covariant MayaAdSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && failed) _scheduleRetry();
    if (widget.nativeAd != oldWidget.nativeAd || widget.mrec != oldWidget.mrec || widget.cover != oldWidget.cover) { failed = false; _retry?.cancel(); _attempt = 0; _forgetView(); }
    if (!widget.active && oldWidget.active) { _viewEpoch++; _retry?.cancel(); _forgetView(); }
  }
  void _forgetView() {
    _timeout?.cancel();
    _channel?.setMethodCallHandler(null);
    _channel = null;
    _viewId = null;
    _creativeLoaded = false;
    _waitingForSdkRetry = false;
  }
  void _onView(int id, int epoch) {
    if (!_eligibleHere || epoch != _viewEpoch) return;
    _channel?.setMethodCallHandler(null); _timeout?.cancel();
    _viewId = id;
    final ch = MethodChannel('mayajaal/ads/view/$id'); _channel = ch;
    ch.setMethodCallHandler((call) async {
      if (!_eligibleHere || _viewId != id || epoch != _viewEpoch || failed) return;
      if (call.method == 'status') {
        MayaAds.deliveryStatus.value = '${call.arguments ?? 'Ad request in progress'}';
        _record(MayaAds.deliveryStatus.value);
      }
      if (call.method == 'sdkRetry') {
        // Allow SDK-managed retries, but never leave an empty slot stuck forever.
        // Recreate only after the normal backoff if the SDK cannot recover.
        if (!_waitingForSdkRetry) {
          _waitingForSdkRetry = true;
          _timeout?.cancel();
          _timeout = Timer(const Duration(minutes: 2), () {
            if (mounted && _viewId == id && !_creativeLoaded) {
              _failed('Start.io: no banner delivered during SDK retry window');
            }
          });
        }
      }
      if (call.method == 'loaded') {
        _timeout?.cancel();
        _waitingForSdkRetry = false;
        _attempt = 0;
        if (!_creativeLoaded) setState(() => _creativeLoaded = true);
        MayaAds.deliveryStatus.value = '${call.arguments ?? 'Ad network'}: ${widget.nativeAd ? 'Native ad loaded' : widget.mrec ? 'MREC loaded' : widget.cover ? 'Cover loaded' : 'Banner loaded'}';
        _record(MayaAds.deliveryStatus.value);
      }
      if (call.method == 'failed') {
        _failed('${call.arguments ?? 'Ad request failed'}');
      }
    });
    MayaAds.deliveryStatus.value = 'Requesting ${widget.nativeAd ? 'native' : widget.mrec ? 'MREC' : widget.cover ? 'Cover' : 'banner'} via ${MayaAds.networkNames}';
    _record(MayaAds.deliveryStatus.value);
    _timeout = Timer(const Duration(seconds: 55), () { if (mounted && _viewId == id) { _failed('Ad request timed out'); } });
    unawaited(ch.invokeMethod<void>('load').catchError((Object e) { if (mounted && _viewId == id) { _failed('Ad bridge error: $e'); } }));
  }
  @override void dispose() {
    _retry?.cancel(); _timeout?.cancel(); _channel?.setMethodCallHandler(null); MayaAds.changes.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this); super.dispose();
  }
  @override Widget build(BuildContext context) {
    if (!widget.active || !foreground || ModalRoute.of(context)?.isCurrent != true) {
      _forgetView(); return const SizedBox.shrink();
    }
    if (!MayaAds.canShow || ((widget.mrec || widget.cover) && !MayaAds._startPermitted)) {
      _recordBlocked((widget.mrec || widget.cover) && !MayaAds._startPermitted ? 'Start.io rectangle not permitted' : MayaAds.eligibilityStatus);
      _forgetView(); return const SizedBox.shrink();
    }
    _blockedNote = null;
    if (failed) {
      _forgetView();
      if (!(_retry?.isActive ?? false)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && foreground && widget.active && MayaAds.canShow) _scheduleRetry();
        });
      }
      return const SizedBox.shrink();
    }
    return LayoutBuilder(builder: (_, box) {
      if (box.maxWidth < (widget.nativeAd ? 260 : (widget.mrec || widget.cover) ? 300 : 320)) {
        _forgetView();
        final note = 'Insufficient width: ${box.maxWidth.toStringAsFixed(0)}dp; requires ${widget.nativeAd ? 260 : (widget.mrec || widget.cover) ? 300 : 320}dp';
        if (_widthNote != note) {
          _widthNote = note;
          WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && _widthNote == note) _record(note); });
        }
        if (!widget.retryAutomatically) return const Text('Not enough width for a 320dp banner. Rotate your device.', style: TextStyle(color: Colors.white70));
        return const SizedBox.shrink();
      }
      _widthNote = null;
      final epoch = _viewEpoch;
      // Keep the native view laid out for loading without reserving visible space.
      return Offstage(offstage: !_creativeLoaded, child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Sponsored', style: TextStyle(fontSize: 10, color: Colors.white54)),
        SizedBox(height: widget.nativeAd ? 320 : widget.mrec ? 250 : widget.cover ? 157 : 50, width: widget.nativeAd ? box.maxWidth : (widget.mrec || widget.cover) ? 300 : 320,
          child: AndroidView(key: ValueKey('$_generation:$epoch:${widget.nativeAd}:${widget.mrec}:${widget.cover}'), viewType: 'mayajaal/inmobi_slot', creationParams: {'native': widget.nativeAd, 'mrec': widget.mrec, 'cover': widget.cover}, creationParamsCodec: const StandardMessageCodec(), onPlatformViewCreated: (id) => _onView(id, epoch))),
      ])));
    });
  }
}

/// Elapsed foreground watch time, not the seekable media position.
/// Each threshold is consumed at most once in the current video screen.
class MayaVideoAdSchedule {
  static const seconds = <int>[10, 60, 300, 900, 1800, 3600, 7200, 14400, 18000, 30000];
  int _elapsedMs = 0;
  int _next = 0;
  int? add(int elapsedMs) {
    if (elapsedMs <= 0) return null;
    _elapsedMs += elapsedMs;
    int? due;
    while (_next < seconds.length && _elapsedMs >= seconds[_next] * 1000) {
      due = seconds[_next++];
    }
    return due;
  }
}
