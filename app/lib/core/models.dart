// Lightweight models for the parts of the Jellyfin API the app uses.
// Only the fields we need are parsed; the raw JSON is kept for anything else.

int? _int(dynamic v) => v is int ? v : (v is num ? v.toInt() : int.tryParse('$v'));

class UserData {
  final double? playedPercentage;
  final int playbackPositionTicks;
  final bool played;
  final bool isFavorite;
  final int? unplayedItemCount;

  UserData({
    this.playedPercentage,
    this.playbackPositionTicks = 0,
    this.played = false,
    this.isFavorite = false,
    this.unplayedItemCount,
  });

  factory UserData.fromJson(Map<String, dynamic>? j) {
    if (j == null) return UserData();
    return UserData(
      playedPercentage: (j['PlayedPercentage'] as num?)?.toDouble(),
      playbackPositionTicks: _int(j['PlaybackPositionTicks']) ?? 0,
      played: j['Played'] == true,
      isFavorite: j['IsFavorite'] == true,
      unplayedItemCount: _int(j['UnplayedItemCount']),
    );
  }
}

class MediaStream {
  final int index;
  final String type; // Video, Audio, Subtitle, EmbeddedImage
  final String? codec;
  final String? language;
  final String? title;
  final String? displayTitle;
  final bool isDefault;
  final bool isForced;
  final bool isExternal;
  final bool isTextSubtitleStream;
  final bool? isHearingImpaired;
  final String? deliveryMethod;
  final String? deliveryUrl;
  final int? channels;
  final String? channelLayout;
  final int? width;
  final int? height;
  final String? videoRange;
  final int? bitRate;
  final String? profile;
  final String? averageFrameRate;
  final String? realFrameRate;
  final int? bitDepth;
  final int? sampleRate;
  final String? aspectRatio;

  MediaStream({
    required this.index,
    required this.type,
    this.codec,
    this.language,
    this.title,
    this.displayTitle,
    this.isDefault = false,
    this.isForced = false,
    this.isExternal = false,
    this.isTextSubtitleStream = false,
    this.isHearingImpaired,
    this.deliveryMethod,
    this.deliveryUrl,
    this.channels,
    this.channelLayout,
    this.width,
    this.height,
    this.videoRange,
    this.bitRate,
    this.profile,
    this.averageFrameRate,
    this.realFrameRate,
    this.bitDepth,
    this.sampleRate,
    this.aspectRatio,
  });

  factory MediaStream.fromJson(Map<String, dynamic> j) => MediaStream(
        index: _int(j['Index']) ?? 0,
        type: j['Type'] ?? '',
        codec: j['Codec'],
        language: j['Language'],
        title: j['Title'],
        displayTitle: j['DisplayTitle'],
        isDefault: j['IsDefault'] == true,
        isForced: j['IsForced'] == true,
        isExternal: j['IsExternal'] == true,
        isTextSubtitleStream: j['IsTextSubtitleStream'] == true,
        isHearingImpaired: j['IsHearingImpaired'] as bool?,
        deliveryMethod: j['DeliveryMethod'],
        deliveryUrl: j['DeliveryUrl'],
        channels: _int(j['Channels']),
        channelLayout: j['ChannelLayout'],
        width: _int(j['Width']),
        height: _int(j['Height']),
        videoRange: j['VideoRange'],
        bitRate: _int(j['BitRate']),
        profile: j['Profile']?.toString(),
        averageFrameRate: j['AverageFrameRate']?.toString(),
        realFrameRate: j['RealFrameRate']?.toString(),
        bitDepth: _int(j['BitDepth']),
        sampleRate: _int(j['SampleRate']),
        aspectRatio: j['AspectRatio']?.toString(),
      );

  bool get isAudio => type == 'Audio';
  bool get isSubtitle => type == 'Subtitle';
  bool get isVideo => type == 'Video';

  /// Human friendly label, e.g. "English (SRT) · Forced".
  String get label {
    final base = displayTitle ?? title ?? language ?? 'Track ${index + 1}';
    final extras = <String>[];
    if (isSubtitle && isExternal && !base.toLowerCase().contains('external')) extras.add('External');
    if (isSubtitle && isHearingImpaired == true && !base.contains('SDH')) extras.add('SDH');
    return extras.isEmpty ? base : '$base · ${extras.join(' · ')}';
  }
}

class MediaSource {
  final String id;
  final String? name;
  final String? container;
  final int? size;
  final int? bitrate;
  final int? runTimeTicks;
  final List<MediaStream> streams;
  final int? defaultAudioStreamIndex;
  final int? defaultSubtitleStreamIndex;
  final bool supportsDirectPlay;
  final bool supportsDirectStream;
  final bool supportsTranscoding;
  final String? transcodingUrl;
  final String? eTag;

  MediaSource({
    required this.id,
    this.name,
    this.container,
    this.size,
    this.bitrate,
    this.runTimeTicks,
    this.streams = const [],
    this.defaultAudioStreamIndex,
    this.defaultSubtitleStreamIndex,
    this.supportsDirectPlay = true,
    this.supportsDirectStream = true,
    this.supportsTranscoding = true,
    this.transcodingUrl,
    this.eTag,
  });

  factory MediaSource.fromJson(Map<String, dynamic> j) => MediaSource(
        id: j['Id'] ?? '',
        name: j['Name'],
        container: j['Container'],
        size: _int(j['Size']),
        bitrate: _int(j['Bitrate']),
        runTimeTicks: _int(j['RunTimeTicks']),
        streams: ((j['MediaStreams'] as List?) ?? [])
            .map((e) => MediaStream.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        defaultAudioStreamIndex: _int(j['DefaultAudioStreamIndex']),
        defaultSubtitleStreamIndex: _int(j['DefaultSubtitleStreamIndex']),
        supportsDirectPlay: j['SupportsDirectPlay'] != false,
        supportsDirectStream: j['SupportsDirectStream'] != false,
        supportsTranscoding: j['SupportsTranscoding'] != false,
        transcodingUrl: j['TranscodingUrl'],
        eTag: j['ETag'],
      );

  List<MediaStream> get audioStreams => streams.where((s) => s.isAudio).toList();
  List<MediaStream> get subtitleStreams => streams.where((s) => s.isSubtitle).toList();
  List<MediaStream> get videoStreams => streams.where((s) => s.isVideo).toList();
  MediaStream? get videoStream => streams.where((s) => s.isVideo).firstOrNull;
  int? get width => videoStream?.width;
  int? get height => videoStream?.height;

  /// "4K HDR", "1080p", ...
  String? get resolutionLabel {
    final v = videoStream;
    if (v == null || v.width == null) return null;
    final w = v.width!;
    final res = w >= 3800
        ? '4K'
        : w >= 1900
            ? '1080p'
            : w >= 1260
                ? '720p'
                : 'SD';
    final hdr = (v.videoRange != null && v.videoRange != 'SDR') ? ' ${v.videoRange}' : '';
    return '$res$hdr';
  }
}

class Person {
  final String id;
  final String name;
  final String? role;
  final String? type;
  final String? primaryImageTag;
  Person({required this.id, required this.name, this.role, this.type, this.primaryImageTag});
  factory Person.fromJson(Map<String, dynamic> j) => Person(
        id: j['Id'] ?? '',
        name: j['Name'] ?? '',
        role: j['Role'],
        type: j['Type'],
        primaryImageTag: j['PrimaryImageTag'],
      );
}

class ChapterInfo {
  final int index;
  final String name;
  final int startPositionTicks;
  final String? imageTag;

  ChapterInfo({
    required this.index,
    required this.name,
    required this.startPositionTicks,
    this.imageTag,
  });

  Duration get startPosition => Duration(microseconds: startPositionTicks ~/ 10);

  factory ChapterInfo.fromJson(Map<String, dynamic> j, int index) => ChapterInfo(
        index: index,
        name: (j['Name'] ?? 'Chapter ${index + 1}') as String,
        startPositionTicks: _int(j['StartPositionTicks']) ?? 0,
        imageTag: j['ImageTag'] as String?,
      );
}

class BaseItem {
  final Map<String, dynamic> raw;
  BaseItem(this.raw);

  String get id => raw['Id'] ?? '';
  String get name => raw['Name'] ?? '';
  String get type => raw['Type'] ?? '';
  String? get collectionType => raw['CollectionType'];
  String? get overview {
    final v = raw['Overview']?.toString().trim();
    if (v == null ||
        v.isEmpty ||
        v.toUpperCase() == 'NULL' ||
        v.toLowerCase() == 'none' ||
        v == 'null') {
      return null;
    }
    return v;
  }
  String? get seriesName => raw['SeriesName'];
  String? get seriesId => raw['SeriesId'];
  String? get seasonId => raw['SeasonId'];
  String? get parentId => raw['ParentId'];
  int? get indexNumber => _int(raw['IndexNumber']);
  int? get parentIndexNumber => _int(raw['ParentIndexNumber']);
  int? get productionYear => _int(raw['ProductionYear']);
  int? get runTimeTicks => _int(raw['RunTimeTicks']);
  double? get communityRating => (raw['CommunityRating'] as num?)?.toDouble();
  double? get criticRating => (raw['CriticRating'] as num?)?.toDouble();
  String? get officialRating {
    final r = raw['OfficialRating']?.toString().trim();
    if (r == null || r.isEmpty || r.toUpperCase() == 'NULL') return null;
    return r;
  }
  String? get tagline {
    final t = (raw['Taglines'] as List?)?.cast<String>().firstOrNull?.trim();
    if (t == null ||
        t.isEmpty ||
        t.toUpperCase() == 'NULL' ||
        t.toLowerCase() == 'none' ||
        t == 'null') {
      return null;
    }
    return t;
  }
  List<String> get genres => ((raw['Genres'] as List?) ?? []).cast<String>();
  List<String> get studios =>
      ((raw['Studios'] as List?) ?? []).map((e) => (e['Name'] ?? '') as String).toList();
  bool get isFolder => raw['IsFolder'] == true;
  int? get childCount => _int(raw['ChildCount']);
  String? get mediaType => raw['MediaType'];

  Map<String, String> get imageTags =>
      Map<String, String>.from((raw['ImageTags'] as Map?) ?? const {});
  List<String> get backdropTags => ((raw['BackdropImageTags'] as List?) ?? []).cast<String>();
  List<String> get parentBackdropTags =>
      ((raw['ParentBackdropImageTags'] as List?) ?? []).cast<String>();
  String? get parentBackdropItemId => raw['ParentBackdropItemId'];
  String? get parentLogoItemId => raw['ParentLogoItemId'];
  String? get parentLogoImageTag => raw['ParentLogoImageTag'];
  String? get parentThumbItemId => raw['ParentThumbItemId'];
  String? get parentThumbImageTag => raw['ParentThumbImageTag'];
  String? get seriesPrimaryImageTag => raw['SeriesPrimaryImageTag'];
  double? get primaryImageAspectRatio => (raw['PrimaryImageAspectRatio'] as num?)?.toDouble();

  UserData get userData => UserData.fromJson(raw['UserData']);

  List<ChapterInfo> get chapters {
    final list = raw['Chapters'] as List?;
    if (list == null || list.isEmpty) return const [];
    final res = <ChapterInfo>[];
    for (var i = 0; i < list.length; i++) {
      if (list[i] is Map) {
        res.add(ChapterInfo.fromJson(Map<String, dynamic>.from(list[i]), i));
      }
    }
    return res;
  }

  List<MediaSource> get mediaSources => ((raw['MediaSources'] as List?) ?? [])
      .map((e) => MediaSource.fromJson(Map<String, dynamic>.from(e)))
      .toList();

  List<MediaStream> get mediaStreams => ((raw['MediaStreams'] as List?) ?? [])
      .map((e) => MediaStream.fromJson(Map<String, dynamic>.from(e)))
      .toList();

  List<Person> get people => ((raw['People'] as List?) ?? [])
      .map((e) => Person.fromJson(Map<String, dynamic>.from(e)))
      .toList();

  List<String> get remoteTrailers => ((raw['RemoteTrailers'] as List?) ?? [])
      .map((e) => (e['Url'] ?? '') as String)
      .where((e) => e.isNotEmpty)
      .toList();

  int get localTrailerCount => _int(raw['LocalTrailerCount']) ?? 0;

  bool get isPlayable =>
      const {'Movie', 'Episode', 'Video', 'MusicVideo', 'Trailer', 'Audio'}.contains(type) ||
      (mediaType == 'Video' && !isFolder) ||
      (mediaType == 'Audio' && !isFolder);
  bool get isMovie => type == 'Movie';
  bool get isSeries => type == 'Series';
  bool get isSeason => type == 'Season';
  bool get isEpisode => type == 'Episode';
  bool get isAudio => type == 'Audio';
  bool get isMusicAlbum => type == 'MusicAlbum';
  bool get isMusicArtist => type == 'MusicArtist';
  bool get isCollectionFolder => type == 'CollectionFolder' || type == 'UserView';

  String? get album => raw['Album']?.toString();
  String? get albumArtist => raw['AlbumArtist']?.toString();
  List<String> get artists =>
      ((raw['Artists'] as List?) ?? []).map((e) => e.toString()).toList();

  /// "S1:E3"
  String? get episodeLabel {
    if (!isEpisode) return null;
    final s = parentIndexNumber, e = indexNumber;
    if (s == null && e == null) return null;
    return 'S${s ?? '?'}:E${e ?? '?'}';
  }

  Map<String, String> get providerIds {
    final map = raw['ProviderIds'] as Map?;
    if (map == null) return const {};
    return {
      for (final e in map.entries)
        if (e.value != null) e.key.toString(): e.value.toString(),
    };
  }

  DateTime? get premiereDate =>
      raw['PremiereDate'] != null ? DateTime.tryParse(raw['PremiereDate'].toString()) : null;

  DateTime? get dateCreated =>
      raw['DateCreated'] != null ? DateTime.tryParse(raw['DateCreated'].toString()) : null;

  DateTime? get endDate =>
      raw['EndDate'] != null ? DateTime.tryParse(raw['EndDate'].toString()) : null;

  List<String> get productionLocations =>
      ((raw['ProductionLocations'] as List?) ?? []).map((e) => e.toString()).toList();

  Duration? get runtime => runTimeTicks == null ? null : Duration(microseconds: runTimeTicks! ~/ 10);

  String? get runtimeLabel {
    final r = runtime;
    if (r == null) return null;
    final h = r.inHours, m = r.inMinutes % 60;
    return h > 0 ? '${h}h ${m}m' : '${m}m';
  }
}

/// Normalizes a media title for deduplication and matching.
String normalizeMediaTitle(String title) {
  return title
      .toLowerCase()
      .replaceAll(RegExp(r'\(\d{4}\)'), '')
      .replaceAll(RegExp(r'\[.*?\]'), '')
      .replaceAll(RegExp(r'[^a-z0-9\u00C0-\u017F]+'), ' ')
      .trim();
}

/// Deduplicates a list of BaseItems (e.g. when a server has multiple copies/versions
/// of the same movie across folders/resolutions). Prefers items with active playback
/// progress, favorites, or higher mediaSource count.
List<BaseItem> deduplicateMediaItems(List<BaseItem> items) {
  if (items.length <= 1) return items;
  final byKey = <String, BaseItem>{};
  final order = <String>[];

  int score(BaseItem item) {
    var s = 0;
    if (item.userData.playbackPositionTicks > 0) s += 1000;
    if (item.userData.isFavorite) s += 500;
    if (item.userData.played) s += 100;
    if (item.imageTags.containsKey('Primary')) s += 50;
    if (item.backdropTags.isNotEmpty) s += 20;
    return s;
  }

  for (final item in items) {
    // Only deduplicate Movie and Series items; keep Episodes/Folders distinct by ID
    if (!item.isMovie && !item.isSeries) {
      final k = 'id:${item.id}';
      if (!byKey.containsKey(k)) {
        byKey[k] = item;
        order.add(k);
      }
      continue;
    }

    final tmdb = item.providerIds['Tmdb'] ?? item.providerIds['tmdb'];
    final imdb = item.providerIds['Imdb'] ?? item.providerIds['imdb'];
    final normName = normalizeMediaTitle(item.name);
    final yr = item.productionYear ?? '';

    final key = (tmdb != null && tmdb.isNotEmpty)
        ? '${item.type}:tmdb:$tmdb'
        : (imdb != null && imdb.isNotEmpty)
            ? '${item.type}:imdb:$imdb'
            : '${item.type}:name:$normName:$yr';

    final existing = byKey[key];
    if (existing == null) {
      byKey[key] = item;
      order.add(key);
    } else if (score(item) > score(existing)) {
      byKey[key] = item;
    }
  }

  return [for (final k in order) byKey[k]!];
}

class ItemsResult {
  final List<BaseItem> items;
  final int total;
  ItemsResult(this.items, this.total);
  factory ItemsResult.fromJson(dynamic j) {
    if (j is List) {
      return ItemsResult(j.map((e) => BaseItem(Map<String, dynamic>.from(e))).toList(), j.length);
    }
    final items = ((j['Items'] as List?) ?? [])
        .map((e) => BaseItem(Map<String, dynamic>.from(e)))
        .toList();
    return ItemsResult(items, _int(j['TotalRecordCount']) ?? items.length);
  }
}

class MediaSegment {
  final String type; // Intro, Outro, Recap, Preview, Commercial
  final Duration start;
  final Duration end;
  MediaSegment(this.type, this.start, this.end);
  factory MediaSegment.fromJson(Map<String, dynamic> j) => MediaSegment(
        j['Type'] ?? '',
        Duration(microseconds: (_int(j['StartTicks']) ?? 0) ~/ 10),
        Duration(microseconds: (_int(j['EndTicks']) ?? 0) ~/ 10),
      );
}

class PublicUser {
  final String id;
  final String name;
  final String? primaryImageTag;
  final bool hasPassword;
  PublicUser(this.id, this.name, this.primaryImageTag, this.hasPassword);
  factory PublicUser.fromJson(Map<String, dynamic> j) => PublicUser(
        j['Id'] ?? '',
        j['Name'] ?? '',
        j['PrimaryImageTag'],
        j['HasPassword'] != false,
      );
}

class RemoteSubtitleInfo {
  final String id;
  final String name;
  final String? providerName;
  final String? format;
  final String? author;
  final String? comment;
  final double? communityRating;
  final int? downloadCount;
  final bool isHashMatch;
  final bool isHearingImpaired;
  final String? threeLetterISOLanguageName;

  RemoteSubtitleInfo({
    required this.id,
    required this.name,
    this.providerName,
    this.format,
    this.author,
    this.comment,
    this.communityRating,
    this.downloadCount,
    this.isHashMatch = false,
    this.isHearingImpaired = false,
    this.threeLetterISOLanguageName,
  });

  factory RemoteSubtitleInfo.fromJson(Map<String, dynamic> j) => RemoteSubtitleInfo(
        id: (j['Id'] ?? '').toString(),
        name: (j['Name'] ?? 'Subtitle').toString(),
        providerName: j['ProviderName']?.toString(),
        format: j['Format']?.toString(),
        author: j['Author']?.toString(),
        comment: j['Comment']?.toString(),
        communityRating: (j['CommunityRating'] as num?)?.toDouble(),
        downloadCount: _int(j['DownloadCount']),
        isHashMatch: j['IsHashMatch'] == true,
        isHearingImpaired: j['HearingImpaired'] == true || j['IsHearingImpaired'] == true,
        threeLetterISOLanguageName: j['ThreeLetterISOLanguageName']?.toString(),
      );
}

class SyncPlayUser {
  final String userId;
  final String userName;

  SyncPlayUser({required this.userId, required this.userName});

  factory SyncPlayUser.fromJson(dynamic j) {
    if (j is String) {
      return SyncPlayUser(userId: j, userName: j);
    }
    if (j is Map) {
      return SyncPlayUser(
        userId: (j['UserId'] ?? j['Id'] ?? '').toString(),
        userName: (j['UserName'] ?? j['Name'] ?? 'User').toString(),
      );
    }
    return SyncPlayUser(userId: '', userName: '$j');
  }
}

class SyncPlayGroup {
  final String groupId;
  final String groupName;
  final String state; // Playing, Paused, Idle, Waiting
  final List<SyncPlayUser> participants;
  final String? playingItemId;
  final String? playlistItemId;
  final String? playingItemName;
  final int? positionTicks;

  SyncPlayGroup({
    required this.groupId,
    required this.groupName,
    this.state = 'Idle',
    this.participants = const [],
    this.playingItemId,
    this.playlistItemId,
    this.playingItemName,
    this.positionTicks,
  });

  factory SyncPlayGroup.fromJson(Map<String, dynamic> j) {
    final rawParticipants = j['Participants'] as List? ?? [];
    return SyncPlayGroup(
      groupId: (j['GroupId'] ?? '').toString(),
      groupName: (j['GroupName'] ?? 'SyncPlay Group').toString(),
      state: (j['State'] ?? 'Idle').toString(),
      participants: rawParticipants.map((p) => SyncPlayUser.fromJson(p)).toList(),
      playingItemId: j['PlayingItemId']?.toString(),
      playlistItemId: j['PlaylistItemId']?.toString(),
      playingItemName: j['PlayingItemName']?.toString(),
      positionTicks: _int(j['PositionTicks']),
    );
  }
}

class SyncPlayCommand {
  final String id;
  final String command; // Play, Pause, Seek, Prepare, Stop
  final int? positionTicks;
  final String? playlistItemId;
  final String? mediaItemId;
  final DateTime when;

  SyncPlayCommand({
    String? id,
    required this.command,
    this.positionTicks,
    this.playlistItemId,
    this.mediaItemId,
    DateTime? when,
  })  : id = id ?? '${DateTime.now().microsecondsSinceEpoch}',
        when = when ?? DateTime.now();

  factory SyncPlayCommand.fromJson(Map<String, dynamic> j) {
    final raw = (j['Command'] ?? '').toString().trim();
    String normalized;
    switch (raw.toLowerCase()) {
      case '0':
      case 'unpause':
      case 'play':
        normalized = 'Unpause';
        break;
      case '1':
      case 'pause':
        normalized = 'Pause';
        break;
      case '2':
      case 'stop':
        normalized = 'Stop';
        break;
      case '3':
      case 'seek':
        normalized = 'Seek';
        break;
      default:
        normalized = raw.isNotEmpty ? raw : 'Unknown';
    }

    return SyncPlayCommand(
      id: '${DateTime.now().microsecondsSinceEpoch}',
      command: normalized,
      positionTicks: _int(j['PositionTicks']),
      playlistItemId: j['PlaylistItemId']?.toString(),
      mediaItemId: j['ItemId']?.toString(),
      when: j['When'] != null ? DateTime.tryParse(j['When'].toString()) ?? DateTime.now() : DateTime.now(),
    );
  }
}

