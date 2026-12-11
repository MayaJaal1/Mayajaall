part of 'main.dart';

class _MayaPremierePermissionsPage extends StatefulWidget {
  final String uid;

  const _MayaPremierePermissionsPage({required this.uid});

  @override
  State<_MayaPremierePermissionsPage> createState() =>
      _MayaPremierePermissionsPageState();
}

class _MayaPremierePermissionsPageState
    extends State<_MayaPremierePermissionsPage> {
  static const _labels = {
    'all': 'All',
    'active': 'Active',
    'ready': 'Ready to approve',
    'review': 'Needs source review',
    'protected': 'Protected',
    'unavailable': 'Unavailable',
    'unpublished': 'Publication pending',
  };

  final _search = TextEditingController();
  final _rows = <Map<String, dynamic>>[];
  final _selected = <String, Map<String, dynamic>>{};
  Map<String, dynamic> _counts = {};
  StreamSubscription<User?>? _account;
  String _filter = 'all', _error = '';
  int _request = 0;
  int? _nextPage;
  bool _loading = true,
      _saving = false,
      _enabled = true,
      _dialogPending = false;

  bool get _authorized => _mayaAuthorized(widget.uid);

  @override
  void initState() {
    super.initState();
    _account = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == widget.uid) return;
      _request++;
      setState(() {
        _rows.clear();
        _selected.clear();
        _counts = {};
        _loading = false;
      });
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _request++;
    unawaited(_account?.cancel());
    _search.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _call({
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user?.uid != widget.uid || !_authorized) {
      throw const FormatException(
        'Reopen Premiere with the catalog owner account.',
      );
    }
    final endpoint = Uri.parse(
      '$kBackendBaseUrl/api/telegram-cinema/playback-permissions',
    ).replace(queryParameters: query);
    final response = await _mayaCatalogRequest(user!, (token) {
      final headers = {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      };
      return (body == null
              ? http.get(endpoint, headers: headers)
              : http.post(
                endpoint,
                headers: {...headers, 'Content-Type': 'application/json'},
                body: jsonEncode(body),
              ))
          .timeout(const Duration(seconds: 15));
    });
    if (response.statusCode == 404) {
      throw const FormatException(
        'Playback permissions are waiting for the server update.',
      );
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const FormatException(
        'Playback permissions are available to the catalog owner.',
      );
    }
    Object? payload;
    try {
      payload = jsonDecode(response.body);
    } on FormatException {
      throw const FormatException(
        'Playback permissions are temporarily unavailable.',
      );
    }
    if (payload is! Map<String, dynamic>) {
      throw const FormatException(
        'Playback permissions are temporarily unavailable.',
      );
    }
    if (response.statusCode != 200 || payload['success'] != true) {
      final message = payload['error'];
      throw FormatException(
        message is String && message.length < 250
            ? message
            : 'Playback permissions are temporarily unavailable.',
      );
    }
    return payload;
  }

  String _message(Object error) =>
      error is FormatException && error.message.length < 250
          ? error.message
          : 'Could not reach Playback Permissions. Try again.';

  Future<T?> _confirm<T>(WidgetBuilder builder) async {
    if (_dialogPending || !_authorized) return null;
    _dialogPending = true;
    try {
      return await showDialog<T>(context: context, builder: builder);
    } finally {
      _dialogPending = false;
    }
  }

  Future<void> _load({bool more = false}) async {
    if (!_authorized || (more && (_loading || _nextPage == null))) return;
    final request = ++_request;
    final page = more ? _nextPage! : 1;
    setState(() {
      _loading = true;
      _error = '';
      if (!more) {
        _rows.clear();
        _nextPage = null;
      }
    });
    try {
      final data = await _call(
        query: {'q': _search.text.trim(), 'status': _filter, 'page': '$page'},
      );
      if (!mounted || request != _request || !_authorized) return;
      final items = (data['items'] as List)
          .whereType<Map<String, dynamic>>()
          .where(
            (row) =>
                row['id'] is String &&
                row['postId'] is int &&
                row['title'] is String &&
                row['status'] is String &&
                _labels.containsKey(row['status']),
          );
      setState(() {
        final existing = _rows.map((row) => row['id']).toSet();
        _rows.addAll(items.where((row) => existing.add(row['id'])));
        _counts = Map<String, dynamic>.from(data['counts'] as Map);
        _nextPage = data['nextPage'] is int ? data['nextPage'] as int : null;
        _enabled = data['enabled'] == true;
      });
    } catch (error) {
      if (mounted && request == _request && _authorized)
        setState(() => _error = _message(error));
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _select(Map<String, dynamic> row) async {
    if (_saving || !_enabled || row['fingerprint'] is! String || !_authorized)
      return;
    final id = row['id'] as String;
    if (_selected.containsKey(id)) {
      setState(() => _selected.remove(id));
      return;
    }
    if (_selected.length == 30) {
      _notice('Review these 30 editions before selecting more.');
      return;
    }
    final needsReview = row['needsAttachmentReview'] == true;
    if (needsReview) {
      final kind = row['mediaKind'] == 'video' ? 'Video' : 'Document';
      final confirmed = await _confirm<bool>(
        (context) => AlertDialog(
          title: const Text('Confirm Telegram attachment'),
          content: Text(
            '${row['title']} was recorded as $kind. Confirm that the original post uses this attachment type.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Confirm $kind'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || !_authorized) return;
    }
    setState(
      () =>
          _selected[id] = {
            'id': id,
            'fingerprint': row['fingerprint'],
            'mediaKind': row['mediaKind'],
            if (needsReview) 'attachmentReviewed': true,
          },
    );
  }

  Future<void> _approve() async {
    if (_saving || _selected.isEmpty || !_enabled || !_authorized) return;
    final entries = _selected.values.toList(growable: false);
    final approval = await _confirm<(String, int)>(
      (_) => _MayaPremiereApprovalDialog(count: entries.length),
    );
    if (approval == null || !mounted || !_authorized) return;
    await _save({
      'action': 'grant',
      'entries': entries,
      'confirmedRights': true,
      'rightsReference': approval.$1,
      'days': approval.$2,
    });
  }

  Future<void> _revoke(Map<String, dynamic> row) async {
    if (_saving || !_authorized || row['grantFingerprint'] is! String) return;
    final confirm = await _confirm<bool>(
      (context) => AlertDialog(
        title: const Text('Revoke playback permission?'),
        content: Text(
          'This stops new Premiere playback sessions for ${row['title']} using this permission.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted || !_authorized) return;
    await _save({
      'action': 'revoke',
      'entries': [
        {'id': row['id'], 'fingerprint': row['grantFingerprint']},
      ],
    });
  }

  void _notice(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _save(Map<String, dynamic> body) async {
    if (_saving || !_authorized) return;
    setState(() => _saving = true);
    try {
      final result = await _call(body: body);
      if (!mounted || !_authorized) return;
      setState(_selected.clear);
      _notice(
        body['action'] == 'grant'
            ? 'Activated permissions for ${result['updated']} editions.'
            : 'Playback permission revoked.',
      );
      await _load();
    } catch (error) {
      if (mounted && _authorized) _notice(_message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _edition(Map<String, dynamic> row) {
    final status = row['status'] as String;
    final until = row['grantedUntil'];
    final type = switch (row['mediaKind']) {
      'video' => 'Video',
      'document' => 'Document',
      _ => '',
    };
    final subtitle = [
      'Post ${row['postId']}',
      if (type.isNotEmpty) type,
      _labels[status]!,
      if (until is int && until > 0 && until < 8640000000000000)
        'Until ${MaterialLocalizations.of(context).formatShortDate(DateTime.fromMillisecondsSinceEpoch(until))}',
    ].join(' · ');
    final details = Text('$subtitle\n${row['reason'] ?? ''}');
    if (status == 'ready') {
      return CheckboxListTile(
        value: _selected.containsKey(row['id']),
        onChanged: _saving || !_enabled ? null : (_) => unawaited(_select(row)),
        title: Text(row['title'] as String),
        subtitle: details,
        isThreeLine: true,
      );
    }
    return ListTile(
      title: Text(row['title'] as String),
      subtitle: details,
      isThreeLine: true,
      trailing:
          row['grantFingerprint'] is String
              ? IconButton(
                tooltip: 'Revoke playback permission',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _saving ? null : () => unawaited(_revoke(row)),
              )
              : null,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Playback permissions'),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh permissions',
          onPressed:
              _authorized && !_loading && !_saving
                  ? () => unawaited(_load())
                  : null,
        ),
      ],
    ),
    bottomNavigationBar:
        _authorized && _selected.isNotEmpty
            ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed:
                      _saving || !_enabled ? null : () => unawaited(_approve()),
                  child: Text(
                    _saving ? 'Saving…' : 'Review ${_selected.length} selected',
                  ),
                ),
              ),
            )
            : null,
    body:
        !_authorized
            ? const Center(
              child: Text('Open this page with the catalog owner account.'),
            )
            : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _search,
                    maxLength: 160,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => unawaited(_load()),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Search title or post ID',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        tooltip: 'Search permissions',
                        icon: const Icon(Icons.arrow_forward),
                        onPressed: _saving ? null : () => unawaited(_load()),
                      ),
                    ),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      for (final label in _labels.entries)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            selected: _filter == label.key,
                            onSelected:
                                _saving
                                    ? null
                                    : (_) {
                                      if (_filter == label.key) return;
                                      setState(() => _filter = label.key);
                                      unawaited(_load());
                                    },
                            label: Text(
                              '${label.value}${_counts[label.key] is int ? ' ${_counts[label.key]}' : ''}',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_loading) const LinearProgressIndicator(),
                if (!_enabled)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'Playback permissions are paused on the server.',
                    ),
                  ),
                if (_error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error, textAlign: TextAlign.center),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () => _load(),
                    child: ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: _rows.length + 1,
                      itemBuilder: (context, index) {
                        if (index < _rows.length) return _edition(_rows[index]);
                        if (_nextPage != null)
                          return TextButton(
                            onPressed:
                                _loading || _saving
                                    ? null
                                    : () => unawaited(_load(more: true)),
                            child: const Text('Load more editions'),
                          );
                        if (_rows.isEmpty && !_loading && _error.isEmpty) {
                          return const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: Text('No matching editions.')),
                          );
                        }
                        return const SizedBox(height: 16);
                      },
                    ),
                  ),
                ),
              ],
            ),
  );
}

class _MayaPremiereApprovalDialog extends StatefulWidget {
  final int count;
  const _MayaPremiereApprovalDialog({required this.count});

  @override
  State<_MayaPremiereApprovalDialog> createState() =>
      _MayaPremiereApprovalDialogState();
}

class _MayaPremiereApprovalDialogState
    extends State<_MayaPremiereApprovalDialog> {
  final _rights = TextEditingController();
  int _days = 30;
  bool _confirmed = false;

  @override
  void dispose() {
    _rights.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Approve ${widget.count} editions'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _rights,
          maxLength: 200,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Rights reference',
            hintText: 'Original upload or license reference',
          ),
        ),
        DropdownButton<int>(
          value: _days,
          isExpanded: true,
          items: [
            for (final days in [7, 30, 90])
              DropdownMenuItem(value: days, child: Text('$days days')),
          ],
          onChanged: (days) {
            if (days != null) setState(() => _days = days);
          },
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _confirmed,
          title: const Text(
            'I verified these exact editions and have permission to distribute them.',
          ),
          onChanged:
              (confirmed) => setState(() => _confirmed = confirmed == true),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed:
            !_confirmed || _rights.text.trim().length < 3
                ? null
                : () => Navigator.pop(context, (_rights.text.trim(), _days)),
        child: const Text('Activate'),
      ),
    ],
  );
}
