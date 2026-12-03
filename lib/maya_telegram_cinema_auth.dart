/// Telegram Cinema authorization flow; transport must be a device-local TDLib
/// client. Do not forward these requests to MayaJaal HTTP APIs or analytics.
library;

typedef TelegramLocalRequest = Future<Map<String, dynamic>> Function(
    Map<String, dynamic> request);

enum TelegramCinemaStep { phone, code, password, email, emailCode, ready, unavailable }

class TelegramCinemaAuth {
  TelegramCinemaAuth(this._request);
  final TelegramLocalRequest _request;
  TelegramCinemaStep step = TelegramCinemaStep.unavailable;
  bool _joinConsent = false;
  bool _busy = false;

  /// Present the membership disclosure on the Connect & Watch action before
  /// passing true. Do not infer consent solely from a tap on a movie poster.
  void setJoinConsent(bool agreed) {
    _joinConsent = agreed;
  }

  void onAuthorizationState(Map<String, dynamic> state) {
    step = switch (state['@type']) {
      'authorizationStateWaitPhoneNumber' => TelegramCinemaStep.phone,
      'authorizationStateWaitCode' => TelegramCinemaStep.code,
      'authorizationStateWaitPassword' => TelegramCinemaStep.password,
      'authorizationStateWaitEmailAddress' => TelegramCinemaStep.email,
      'authorizationStateWaitEmailCode' => TelegramCinemaStep.emailCode,
      'authorizationStateReady' => TelegramCinemaStep.ready,
      _ => TelegramCinemaStep.unavailable,
    };
    if (step == TelegramCinemaStep.phone) _joinConsent = false;
  }

  Future<Map<String, dynamic>> _send(Map<String, dynamic> request) async {
    if (_busy) throw StateError('Telegram request already in progress');
    _busy = true;
    try {
      final result = await _request(request);
      if (result['@type'] == 'error') {
        // Never display or log raw error payloads that could include secrets.
        throw StateError('Telegram request unsuccessful. Check and retry.');
      }
      return result;
    } finally {
      _busy = false;
    }
  }

  Future<void> phone(String number) async {
    if (step != TelegramCinemaStep.phone ||
        !RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(number)) {
      throw StateError('Enter a valid international phone number');
    }
    await _send({'@type':'setAuthenticationPhoneNumber',
      'phone_number':number,'settings':{'@type':'phoneNumberAuthenticationSettings'}});
  }

  Future<void> code(String value) async {
    if (step != TelegramCinemaStep.code || value.trim().isEmpty) {
      throw StateError('Telegram login code required');
    }
    await _send({'@type':'checkAuthenticationCode','code':value.trim()});
  }

  Future<void> password(String value) async {
    if (step != TelegramCinemaStep.password || value.isEmpty) {
      throw StateError('Telegram two-step verification required');
    }
    await _send({'@type':'checkAuthenticationPassword','password':value});
  }

  Future<void> email(String value) async {
    if (step != TelegramCinemaStep.email || !value.contains('@')) {
      throw StateError('Telegram verification email required');
    }
    await _send({'@type':'setAuthenticationEmailAddress','email_address':value.trim()});
  }

  Future<void> emailCode(String value) async {
    if (step != TelegramCinemaStep.emailCode || value.trim().isEmpty) {
      throw StateError('Telegram email code required');
    }
    await _send({'@type':'checkAuthenticationEmailCode',
      'code':{'@type':'emailAddressAuthenticationCode','code':value.trim()}});
  }

  /// Reuse an existing authorized session and skip the join if already a member.
  /// A private invite is supplied only by the trusted catalog configuration.
  /// No membership changes before explicit informed Connect & Watch consent.
  Future<void> ensureMembership({
    required int expectedSupergroupId,
    required int expectedChatId,
    required String invite,
  }) async {
    if (step != TelegramCinemaStep.ready) {
      throw StateError('Connect Telegram first');
    }
    final me = await _send({'@type':'getMe'});
    final userId = me['id'];
    if (me['@type'] != 'user' || userId is! int) {
      throw StateError('Telegram identity unavailable');
    }
    Future<bool> member() async {
      final result = await _send({'@type':'getChatMember','chat_id':expectedChatId,
        'member_id':{'@type':'messageSenderUser','user_id':userId}});
      final status = result['status'];
      if (status is! Map) return false;
      return const {'chatMemberStatusMember','chatMemberStatusAdministrator',
        'chatMemberStatusCreator'}.contains(status['@type']) ||
        (status['@type']=='chatMemberStatusRestricted' && status['is_member']==true);
    }
    try { if (await member()) return; } catch (_) {
      // An inaccessible private chat may not yet be in the local TDLib cache.
    }
    if (!_joinConsent) throw StateError('Channel membership consent required');
    final url = Uri.tryParse(invite);
    if (url == null || url.scheme != 'https' || url.host != 't.me' ||
        url.userInfo.isNotEmpty || url.port != 443 || url.hasQuery || url.hasFragment ||
        !RegExp(r'^/(?:\+[A-Za-z0-9_-]+|joinchat/[A-Za-z0-9_-]+)$').hasMatch(url.path)) {
      throw StateError('Catalog invite unavailable');
    }
    final info = await _send({'@type':'checkChatInviteLink','invite_link':invite});
    // TDLib may not disclose an unknown private chat's ID before joining.
    // Fail closed until a trusted configuration resolves its identity.
    if (info['@type']!='chatInviteLinkInfo' || info['chat_id']!=expectedChatId) {
      throw StateError('Catalog channel identity could not be verified');
    }
    final joined = await _send({'@type':'joinChatByInviteLink','invite_link':invite});
    final type = joined['type'];
    if (joined['@type']!='chat' || joined['id']!=expectedChatId ||
        type is! Map || type['@type']!='chatTypeSupergroup' ||
        type['supergroup_id']!=expectedSupergroupId || type['is_channel']!=true ||
        !await member()) {
      throw StateError('Channel membership not confirmed');
    }
    _joinConsent = false;
  }
}
