class MayaAnnouncementFeed {
  static const lifetime = Duration(hours: 24);
  static final _groupId = RegExp(r'^[a-f0-9]{64}$');
  static final _thumbnailId = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
  static final _versionName = RegExp(r'^\d+\.\d+\.\d+$');
  static final _digest = RegExp(r'^[a-f0-9]{64}$', caseSensitive: false);
  static const _categories = {
    'movies': ('movie', 'फ़िल्म'),
    'series': ('web series', 'वेब सीरीज़'),
    'anime': ('anime', 'ऐनिमे'),
  };

  static int timeOf(Map<String, dynamic> notice) {
    final time = notice['time'];
    return time is num && time.isFinite ? time.toInt() : 0;
  }

  static bool isRecent(Map<String, dynamic> notice, DateTime now) {
    final time = timeOf(notice);
    return time > 0 && time > now.subtract(lifetime).millisecondsSinceEpoch;
  }

  static List<Map<String, dynamic>> applyInboxReadThrough(
    List<Map<String, dynamic>> notices,
    int seenThrough,
  ) => [
    for (final notice in notices)
      if (notice['read'] != true && timeOf(notice) <= seenThrough)
        {...notice, 'read': true}
      else
        notice,
  ];

  static List<Map<String, dynamic>> premiere(
    Map<String, dynamic> result,
    DateTime now,
  ) {
    if (result['success'] != true || result['items'] is! List) return [];
    final latest = now.millisecondsSinceEpoch;
    final earliest = now.subtract(lifetime).millisecondsSinceEpoch;
    final notices = <String, Map<String, dynamic>>{};
    for (final row in (result['items'] as List).whereType<Map>()) {
      final group = row['premiereGroup'], category = row['category'];
      final title = row['title'];
      final time = row['firstPublishedAt'] ?? row['publishedAt'];
      final kind = _categories[category];
      if (row['playbackAvailable'] != true ||
          row['draft'] == true ||
          group is! String ||
          !_groupId.hasMatch(group) ||
          kind == null ||
          title is! String ||
          title.trim().isEmpty ||
          time is! int ||
          time <= earliest ||
          time > latest)
        continue;
      final id = 'maya_premiere_$group';
      final thumbnail = row['id'];
      notices.putIfAbsent(
        id,
        () => {
          'id': id,
          'type': 'premiere',
          'title': title.trim(),
          'titleHi': title.trim(),
          'time': time,
          'message': 'New ' + kind.$1 + ' on MayaJaal Premiere.',
          'messageHi': 'MayaJaal Premiere पर नई ' + kind.$2 + ' उपलब्ध है।',
          'poster': row['editorialPoster'],
          if (thumbnail is String && _thumbnailId.hasMatch(thumbnail))
            'thumbnailId': thumbnail,
          'thumbnailAvailable': row['thumbnailAvailable'] == true,
          'thumbnailVersion': row['thumbnailVersion'],
          'data': {
            'maya_broadcast': 'premiere',
            'premiere_group': group,
            'premiere_category': category,
          },
        },
      );
    }
    return notices.values.toList()
      ..sort((a, b) => (b['time'] as int).compareTo(a['time'] as int));
  }

  static Map<String, dynamic>? update(
    Map<String, dynamic> result, {
    required int installedBuild,
    required DateTime now,
  }) {
    final build = result['latestVersionCode'];
    final version = result['latestVersionName'];
    final digest = result['sha256'];
    final bytes = result['apkSize'];
    if (build is! int ||
        build <= installedBuild ||
        build > 2100000000 ||
        version is! String ||
        !_versionName.hasMatch(version) ||
        digest is! String ||
        !_digest.hasMatch(digest) ||
        bytes is! int ||
        bytes < 1 ||
        bytes > 1073741824)
      return null;
    final tag = 'v$version-$build';
    if (result['updateUrl'] !=
        'https://github.com/MayaJaal1/MayaJaal-Downloads/releases/download/$tag/MayaJaal.apk') {
      return null;
    }
    final publishedAt = result['publishedAt'];
    final latest = now.millisecondsSinceEpoch;
    if (publishedAt is int &&
        publishedAt > 0 &&
        publishedAt <= now.subtract(lifetime).millisecondsSinceEpoch) {
      return null;
    }
    return {
      'id': 'maya_updates_build_$build',
      'type': 'update',
      'title': 'MayaJaal $version is ready',
      'titleHi': 'MayaJaal $version उपलब्ध है',
      'message': 'Build $build is ready. Open MayaJaal to update.',
      'messageHi': 'बिल्ड $build उपलब्ध है। MayaJaal खोलकर अपडेट करें।',
      'time': publishedAt is int && publishedAt > 0 && publishedAt <= latest
          ? publishedAt
          : latest,
      'data': {'maya_broadcast': 'update', 'release_build': '$build'},
    };
  }
}
