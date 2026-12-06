part of 'main.dart';

/// Hosted and catalog links share the branded /v format. Resolve the catalog
/// alias first; a confirmed 404 falls back to the existing hosted player.
class MayaCatalogAliasScreen extends StatefulWidget {
  final Uri source;
  const MayaCatalogAliasScreen({super.key,required this.source});
  @override State<MayaCatalogAliasScreen> createState()=>_MayaCatalogAliasScreenState();
}
class _MayaCatalogAliasScreenState extends State<MayaCatalogAliasScreen> {
  Widget? _target;
  String? _error;
  @override void initState(){super.initState();unawaited(_resolve());}
  Future<void> _resolve() async {
    if(mounted)setState(()=>_error=null);
    try {
      final user=FirebaseAuth.instance.currentUser;
      if(user==null)throw StateError('Sign in to open this link.');
      final token=await user.getIdToken();
      if(token==null||token.isEmpty)throw StateError('Sign in again.');
      final uri=Uri.parse('$kBackendBaseUrl/api/catalog-share/alias/${widget.source.pathSegments.last}')
        .replace(queryParameters:{'t':widget.source.queryParameters['t']!});
      final response=await http.get(uri,headers:{'Authorization':'Bearer $token'})
        .timeout(const Duration(seconds:20));
      if(!mounted||FirebaseAuth.instance.currentUser?.uid!=user.uid)return;
      if(response.statusCode==404){setState(()=>_target=StreamPreviewScreen(targetUrl:widget.source.toString()));return;}
      if(response.statusCode!=200)throw StateError('This link could not be verified. Please retry.');
      final data=jsonDecode(response.body);
      final id=data is Map?'${data['referral']??''}':'';
      if(!RegExp(r'^[a-f0-9]{36}$').hasMatch(id))throw const FormatException();
      setState(()=>_target=MayaCatalogReferralScreen(source:Uri.parse('$kBackendBaseUrl/cinema-share/$id')));
    }catch(error){if(mounted)setState(()=>_error=error is StateError?error.message.toString():'Could not open this link. Retry.');}
  }
  @override Widget build(BuildContext context)=>_target??Scaffold(appBar:AppBar(title:const Text('MayaJaal')),
    body:Center(child:_error==null?const CircularProgressIndicator():Column(mainAxisSize:MainAxisSize.min,
      children:[Text(_error!,textAlign:TextAlign.center),TextButton(onPressed:_resolve,child:const Text('Retry'))])));
}

/// Referral identity stays on this player route and is scoped to its account.
/// Backend timing, device matching and atomic receipts qualify the report;
/// decoded foreground playback is measured here, never on the countdown page.
class MayaCatalogRewardTracker {
  MayaCatalogRewardTracker(this.referral, this.owner);
  final String referral, owner;
  final _clock = MayaCatalogWatchClock();
  final _elapsed = Stopwatch()..start();
  String? _session;
  bool _busy = false, _done = false, _disposed = false;
  int _attempts = 0, _nextAttempt = 0;
  void tick({required Duration position, required bool playing, required bool eligible}) {
    if (_disposed || _done || MayaJaalAccount.cachedUid != owner) return;
    _clock.tick(nowMilliseconds: _elapsed.elapsedMilliseconds,
      position: position, playing: playing, eligible: eligible);
    if (!playing || !eligible || _busy || _attempts >= 6 || _elapsed.elapsedMilliseconds < _nextAttempt) return;
    if (_session == null || _clock.qualified) unawaited(_send());
  }
  Future<void> _send() async {
    _busy = true; _attempts++;
    _nextAttempt = _elapsed.elapsedMilliseconds + 15000;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.uid != owner) return;
      final auth = await user.getIdToken();
      if (auth == null || auth.isEmpty || _disposed) return;
      final device = await DeviceIdHelper.get();
      final path = '/api/catalog-share/$referral/watch';
      final body = jsonEncode({'action': _session == null ? 'start' : 'complete',
        'deviceId': device, if (_session != null) 'session': _session,
        if (_session != null) 'playedSeconds': _clock.watchedMilliseconds / 1000});
      final headers = SecurityGuard.signedHeaders(method: 'POST', path: path,
        body: body, deviceId: device, uid: owner);
      headers['Authorization'] = 'Bearer $auth';
      headers['X-Maya-Catalog-Rewards'] = '1';
      final response = await http.post(Uri.parse('$kBackendBaseUrl$path'),
        headers: headers, body: body).timeout(const Duration(seconds: 20));
      if (_disposed || FirebaseAuth.instance.currentUser?.uid != owner) return;
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        if (result is Map && result['success'] == true) {
          if (result['counted'] is bool) { _done = true; return; }
          if (result['session'] is String && (result['session'] as String).length <= 2048) {
            _session = result['session'] as String; _clock.reset(); _attempts = 0;
            _nextAttempt = 0;
          }
        }
      } else if (response.statusCode == 403 && _session != null) {
        // A process restart/expired session requires a fresh full watch window.
        _session = null; _clock.reset();
      } else if (response.statusCode == 404) { _done = true; }
    } catch (_) {
      // Retry with the same referral. A lost response cannot mint extra credit.
    } finally { _busy = false; }
  }
  void dispose() { _disposed = true; _elapsed.stop(); }
}
