import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'demo_mode.dart';
import 'models.dart';

/// Minimal, typed Jellyfin REST client (targets Jellyfin 10.9+ endpoints).
class JellyfinClient {
  JellyfinClient({
    required this.baseUrl,
    required this.deviceId,
    required this.deviceName,
    required this.appVersion,
    this.token,
    this.userId,
    this.clientName = defaultClientName,
  }) {
    _dio = Dio(BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: const Duration(seconds: 4),
      receiveTimeout: const Duration(seconds: 15),
      listFormat: ListFormat.multi,
      headers: {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 11; SHIELD Android TV Build/R33A) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 $clientName/$appVersion',
        'Accept': 'application/json, text/plain, */*',
      },
    ));
    _dio.interceptors.add(InterceptorsWrapper(onRequest: (o, h) {
      o.headers['Authorization'] = authHeader;
      o.headers['X-Emby-Authorization'] = authHeader;
      if (token != null && token!.isNotEmpty) o.headers['X-Emby-Token'] = token!;
      o.headers['User-Agent'] = 'Mozilla/5.0 (Linux; Android 11; SHIELD Android TV Build/R33A) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 $clientName/$appVersion';
      h.next(o);
    }));
    if (isDemoMode) {
      _dio.interceptors.add(FinoraDemoBackend.instance.createInterceptor());
    }
  }

  static const defaultClientName = 'Finora';
  String clientName;

  bool get isDemoMode => kDebugMode && baseUrl == kDemoServerUrl;

  final String baseUrl;
  final String deviceId;
  final String deviceName;
  final String appVersion;
  String? token;
  String? userId;
  late final Dio _dio;

  String get authHeader {
    final parts = [
      'Client="$clientName"',
      'Device="${deviceName.replaceAll('"', '')}"',
      'DeviceId="$deviceId"',
      'Version="$appVersion"',
      if (token != null) 'Token="$token"',
    ];
    return 'MediaBrowser ${parts.join(', ')}';
  }

  Map<String, String> get authHeaders => {
        'Authorization': authHeader,
        'X-Emby-Authorization': authHeader,
        if (token != null && token!.isNotEmpty) 'X-Emby-Token': token!,
        'User-Agent': 'Mozilla/5.0 (Linux; Android 11; SHIELD Android TV Build/R33A) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 Finora/$appVersion',
      };

  /// Normalises user input like "192.168.1.5:8096" into "http://192.168.1.5:8096",
  /// or "media.example.com" into "https://media.example.com".
  static String normalizeUrl(String input) {
    var u = input.trim();
    if (u.isEmpty) return u;
    if (!u.startsWith(RegExp(r'https?://', caseSensitive: false))) {
      final hostPart = u.split('/')[0].split(':')[0];
      final isIp = RegExp(r'^\d+\.\d+\.\d+\.\d+$').hasMatch(hostPart);
      if (!isIp && hostPart != 'localhost') {
        u = 'https://$u';
      } else {
        u = 'http://$u';
      }
    }
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  static const _commonFields =
      'PrimaryImageAspectRatio,Overview,Genres,ProductionYear,OfficialRating,CommunityRating,CriticRating,'
      'ProviderIds,PremiereDate,DateCreated,EndDate,ProductionLocations,ParentId,ChildCount,MediaSourceCount';

  // ---------------------------------------------------------------- System / auth

  Future<Map<String, dynamic>> publicSystemInfo({Duration? timeout}) async {
    final opts = timeout != null
        ? Options(sendTimeout: timeout, receiveTimeout: timeout)
        : null;
    final res = await _dio.get('/System/Info/Public', options: opts);
    return Map<String, dynamic>.from(res.data);
  }

  Future<List<PublicUser>> publicUsers() async {
    final r = await _dio.get('/Users/Public');
    return (r.data as List).map((e) => PublicUser.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<void> authenticate(String username, String password) async {
    final r = await _dio.post('/Users/AuthenticateByName', data: {'Username': username, 'Pw': password});
    token = r.data['AccessToken'];
    userId = r.data['User']['Id'];
  }

  Future<bool> quickConnectEnabled() async {
    try {
      final r = await _dio.get('/QuickConnect/Enabled');
      return r.data == true;
    } catch (_) {
      return false;
    }
  }

  /// Returns {Secret, Code}.
  Future<Map<String, dynamic>> quickConnectInitiate() async =>
      Map<String, dynamic>.from((await _dio.post('/QuickConnect/Initiate')).data);

  Future<bool> quickConnectPoll(String secret) async {
    final r = await _dio.get('/QuickConnect/Connect', queryParameters: {'secret': secret});
    return r.data['Authenticated'] == true;
  }

  Future<void> quickConnectAuthenticate(String secret) async {
    final r = await _dio.post('/Users/AuthenticateWithQuickConnect', data: {'Secret': secret});
    token = r.data['AccessToken'];
    userId = r.data['User']['Id'];
  }

  /// Authorize a pending Quick Connect code from an already authenticated session.
  Future<bool> quickConnectAuthorize(String code) async {
    final cleaned = code.trim();
    if (cleaned.isEmpty) return false;
    final r = await _dio.post(
      '/QuickConnect/Authorize',
      queryParameters: {
        'code': cleaned,
        if (userId != null && userId!.isNotEmpty) 'userId': userId,
      },
    );
    return r.data == true;
  }

  Future<Map<String, dynamic>> currentUser() async =>
      Map<String, dynamic>.from(
        (await _dio.get(
          '/Users/Me',
          queryParameters: {if (userId != null && userId!.isNotEmpty) 'userId': userId},
        )).data,
      );

  /// Check whether the currently authenticated user has administrator privileges
  Future<bool> checkIsAdmin() async {
    try {
      final me = await currentUser();
      final policy = me['Policy'];
      if (policy is Map && policy['IsAdministrator'] == true) return true;
    } catch (_) {}
    return false;
  }

  /// Create a new user on the Jellyfin server (requires admin permissions)
  Future<Map<String, dynamic>> createUser(String name, {String password = ''}) async {
    final r = await _dio.post('/Users/New', data: {
      'Name': name,
      'Password': password,
    });
    return Map<String, dynamic>.from(r.data);
  }

  /// Triggers a full library scan/sync on the Jellyfin server (requires admin permissions)
  Future<void> refreshLibrary() async {
    await _dio.post('/Library/Refresh');
  }

  /// Get active sessions and current playbacks across the server (admin)
  Future<List<Map<String, dynamic>>> getActiveSessions() async {
    try {
      final r = await _dio.get('/Sessions');
      if (r.data is List) {
        return (r.data as List).map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Get detailed server system information (admin)
  Future<Map<String, dynamic>?> getSystemInfo() async {
    try {
      final r = await _dio.get('/System/Info');
      if (r.data is Map) return Map<String, dynamic>.from(r.data);
    } catch (_) {}
    return null;
  }

  /// Fetch lyrics for an audio track (Jellyfin 10.9+ endpoint)
  Future<Map<String, dynamic>?> getLyrics(String itemId) async {
    try {
      final r = await _dio.get('/Audio/$itemId/Lyrics');
      if (r.data is Map) return Map<String, dynamic>.from(r.data);
    } catch (_) {}
    return null;
  }

  Future<void> logout() async {
    try {
      await _dio.post('/Sessions/Logout');
    } catch (_) {}
  }

  // ---------------------------------------------------------------- Finora plugin

  /// Returns null when the companion plugin is not installed.
  Future<Map<String, dynamic>?> enhancedConfig() async {
    try {
      final r = await _dio.get('/JellyEnhanced/Config');
      if (r.data is Map) return Map<String, dynamic>.from(r.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
    return null;
  }

  /// Updates configuration on the Finora server plugin.
  /// Requires administrator privileges on the server.
  Future<Map<String, dynamic>?> updateEnhancedConfig(Map<String, dynamic> config) async {
    try {
      final r = await _dio.post('/JellyEnhanced/Config', data: config);
      if (r.data is Map) return Map<String, dynamic>.from(r.data);
    } on DioException catch (e) {
      debugPrint('Failed to update Finora server config: $e');
      rethrow;
    }
    return null;
  }

  // ---------------------------------------------------------------- Browsing

  Future<List<BaseItem>> userViews() async {
    final r = await _dio.get('/UserViews', queryParameters: {'userId': userId});
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<BaseItem>> resume({int limit = 20}) async {
    final r = await _dio.get('/UserItems/Resume', queryParameters: {
      'userId': userId,
      'limit': limit,
      'mediaTypes': 'Video',
      'fields': _commonFields,
      'enableImageTypes': 'Primary,Backdrop,Thumb,Logo',
    });
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<BaseItem>> nextUp({int limit = 20, String? seriesId}) async {
    final r = await _dio.get('/Shows/NextUp', queryParameters: {
      'userId': userId,
      'limit': limit,
      'fields': _commonFields,
      if (seriesId != null) 'seriesId': seriesId,
      'enableResumable': false,
    });
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<BaseItem>> latest({String? parentId, int limit = 20}) async {
    final r = await _dio.get('/Items/Latest', queryParameters: {
      'userId': userId,
      'limit': limit,
      if (parentId != null && parentId.isNotEmpty) 'parentId': parentId,
      'fields': _commonFields,
      'groupItems': true,
    });
    return ItemsResult.fromJson(r.data).items;
  }

  Future<ItemsResult> items({
    String? parentId,
    String? includeItemTypes,
    bool recursive = true,
    String sortBy = 'SortName',
    String sortOrder = 'Ascending',
    String? genres,
    String? filters,
    String? searchTerm,
    String? personIds,
    int? startIndex,
    int? limit,
    String? fields,
    bool? isFavorite,
    String? ids,
    bool? collapseBoxSetItems = false,
  }) async {
    final endpoint = (userId != null && userId!.isNotEmpty) ? '/Users/$userId/Items' : '/Items';
    final r = await _dio.get(endpoint, queryParameters: {
      if (userId != null && userId!.isNotEmpty) 'userId': userId,
      if (parentId != null && parentId.isNotEmpty) 'parentId': parentId,
      if (includeItemTypes != null && includeItemTypes.isNotEmpty) 'includeItemTypes': includeItemTypes,
      'recursive': recursive,
      'sortBy': sortBy,
      'sortOrder': sortOrder,
      if (genres != null) 'genres': genres,
      if (filters != null) 'filters': filters,
      if (searchTerm != null) 'searchTerm': searchTerm,
      if (personIds != null) 'personIds': personIds,
      if (startIndex != null) 'startIndex': startIndex,
      if (limit != null) 'limit': limit,
      if (isFavorite != null) 'isFavorite': isFavorite,
      if (ids != null) 'ids': ids,
      if (collapseBoxSetItems != null) 'collapseBoxSetItems': collapseBoxSetItems,
      'fields': fields ?? _commonFields,
      'enableTotalRecordCount': true,
    });
    return ItemsResult.fromJson(r.data);
  }

  Future<BaseItem> item(String id) async {
    final r = await _dio.get('/Items/$id', queryParameters: {'userId': userId});
    return BaseItem(Map<String, dynamic>.from(r.data));
  }

  Future<List<BaseItem>> seasons(String seriesId) async {
    final r = await _dio.get('/Shows/$seriesId/Seasons', queryParameters: {
      'userId': userId,
      'fields': 'PrimaryImageAspectRatio,ChildCount',
    });
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<BaseItem>> episodes(String seriesId, {String? seasonId}) async {
    final r = await _dio.get('/Shows/$seriesId/Episodes', queryParameters: {
      'userId': userId,
      if (seasonId != null) 'seasonId': seasonId,
      'fields': 'Overview,PrimaryImageAspectRatio,MediaSources,MediaStreams',
    });
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<BaseItem>> similar(String id, {int limit = 12}) async {
    final r = await _dio.get('/Items/$id/Similar', queryParameters: {
      'userId': userId,
      'limit': limit,
      'fields': _commonFields,
    });
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<BaseItem>> localTrailers(String id) async {
    final r = await _dio.get('/Items/$id/LocalTrailers', queryParameters: {'userId': userId});
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<BaseItem>> liveTvChannels() async {
    final r = await _dio.get('/LiveTv/Channels', queryParameters: {
      'userId': userId,
      'fields': 'PrimaryImageAspectRatio,ChannelInfo,CurrentProgram',
      'enableUserData': true,
      'enableImages': true,
    });
    return ItemsResult.fromJson(r.data).items;
  }

  Future<List<String>> genres({String? parentId}) async {
    final r = await _dio.get('/Genres', queryParameters: {
      'userId': userId,
      if (parentId != null) 'parentId': parentId,
      'sortBy': 'SortName',
    });
    return ItemsResult.fromJson(r.data).items.map((e) => e.name).toList();
  }

  Future<void> setFavorite(String itemId, bool fav) async {
    if (fav) {
      await _dio.post('/UserFavoriteItems/$itemId', queryParameters: {'userId': userId});
    } else {
      await _dio.delete('/UserFavoriteItems/$itemId', queryParameters: {'userId': userId});
    }
  }

  Future<void> setPlayed(String itemId, bool played) async {
    if (played) {
      await _dio.post('/UserPlayedItems/$itemId', queryParameters: {'userId': userId});
    } else {
      await _dio.delete('/UserPlayedItems/$itemId', queryParameters: {'userId': userId});
    }
  }

  // ---------------------------------------------------------------- Subtitles (OpenSubtitles)

  Future<List<RemoteSubtitleInfo>> searchRemoteSubtitles(
    String itemId, {
    required String language,
    bool? isPerfectMatch,
  }) async {
    final r = await _dio.get(
      '/Items/$itemId/RemoteSearch/Subtitles/$language',
      queryParameters: {
        if (isPerfectMatch != null) 'isPerfectMatch': isPerfectMatch,
      },
      options: Options(receiveTimeout: const Duration(seconds: 30)),
    );
    final list = (r.data as List?) ?? [];
    return list.map((e) => RemoteSubtitleInfo.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<void> downloadRemoteSubtitle(String itemId, String subtitleId) async {
    await _dio.post(
      '/Items/$itemId/RemoteSearch/Subtitles/$subtitleId',
      options: Options(receiveTimeout: const Duration(seconds: 30)),
    );
  }

  // ---------------------------------------------------------------- Images

  String imageUrl(String itemId, String type, {String? tag, int? maxWidth, int index = 0}) {
    if (isDemoMode) return FinoraDemoBackend.instance.resolveImageUrl(itemId, type);
    final q = <String>[
      if (tag != null) 'tag=$tag',
      if (maxWidth != null) 'fillWidth=$maxWidth',
      'quality=90',
    ].join('&');
    final idx = type == 'Backdrop' ? '/$index' : '';
    return '$baseUrl/Items/$itemId/Images/$type$idx?$q';
  }

  String userImageUrl(String userId, String? tag) {
    if (isDemoMode) return '';
    return '$baseUrl/Users/$userId/Images/Primary?quality=90${tag != null ? '&tag=$tag' : ''}';
  }

  String chapterImageUrl(String itemId, int chapterIndex, {String? tag, int? maxWidth}) {
    if (isDemoMode) return FinoraDemoBackend.instance.resolveImageUrl(itemId, 'Thumb');
    final q = <String>[
      if (tag != null) 'tag=$tag',
      if (maxWidth != null) 'fillWidth=$maxWidth',
      'quality=85',
    ].join('&');
    return '$baseUrl/Items/$itemId/Images/Chapter/$chapterIndex?$q';
  }

  // ---------------------------------------------------------------- Playback

  /// Device profile that tells the server we (libmpv) can direct play almost
  /// anything. Image-based subtitles (PGS/VobSub) are not listed so the server
  /// burns them in when selected (the Flutter subtitle renderer is text-only).
  static Map<String, dynamic> deviceProfile({int? maxBitrate, String? clientName}) => {
        'Name': '${clientName ?? defaultClientName} (mpv)',
        'MaxStreamingBitrate': maxBitrate ?? 200000000,
        'MaxStaticBitrate': maxBitrate ?? 200000000,
        'DirectPlayProfiles': [
          {'Type': 'Video'},
          {'Type': 'Audio'},
        ],
        'TranscodingProfiles': [
          {
            'Container': 'ts',
            'Type': 'Video',
            'VideoCodec': 'h264,hevc',
            'AudioCodec': 'aac,mp3,ac3,eac3,opus',
            'Context': 'Streaming',
            'Protocol': 'hls',
            'MaxAudioChannels': '6',
            'MinSegments': 1,
            'BreakOnNonKeyFrames': true,
          },
        ],
        'ContainerProfiles': [],
        'CodecProfiles': [],
        'SubtitleProfiles': [
          for (final f in ['srt', 'subrip', 'ass', 'ssa', 'vtt', 'webvtt', 'ttml', 'mov_text'])
            {'Format': f, 'Method': 'Embed'},
          for (final f in ['srt', 'subrip', 'ass', 'ssa', 'vtt', 'webvtt'])
            {'Format': f, 'Method': 'External'},
        ],
      };

  Future<PlaybackInfo> playbackInfo(
    String itemId, {
    String? mediaSourceId,
    int? audioStreamIndex,
    int? subtitleStreamIndex,
    int? startTimeTicks,
    int? maxBitrate,
  }) async {
    final validTicks = (startTimeTicks != null && startTimeTicks > 0) ? startTimeTicks : null;
    try {
      final r = await _dio.post('/Items/$itemId/PlaybackInfo', queryParameters: {
        if (userId != null && userId!.isNotEmpty) 'userId': userId,
        if (validTicks != null) 'startTimeTicks': validTicks,
      }, data: {
        if (userId != null && userId!.isNotEmpty) 'UserId': userId,
        'DeviceProfile': deviceProfile(maxBitrate: maxBitrate, clientName: clientName),
        if (maxBitrate != null) 'MaxStreamingBitrate': maxBitrate,
        if (mediaSourceId != null) 'MediaSourceId': mediaSourceId,
        if (audioStreamIndex != null) 'AudioStreamIndex': audioStreamIndex,
        if (subtitleStreamIndex != null) 'SubtitleStreamIndex': subtitleStreamIndex,
        if (validTicks != null) 'StartTimeTicks': validTicks,
        'EnableDirectPlay': true,
        'EnableDirectStream': true,
        'EnableTranscoding': true,
        'AllowVideoStreamCopy': true,
        'AllowAudioStreamCopy': true,
        'AutoOpenLiveStream': true,
      });
      final sources = ((r.data['MediaSources'] as List?) ?? [])
          .map((e) => MediaSource.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      return PlaybackInfo(r.data['PlaySessionId']?.toString() ?? '', sources);
    } on DioException catch (dioErr) {
      if (dioErr.response?.statusCode == 400) {
        // Fallback: minimal request without DeviceProfile (bypasses server profile parsing errors)
        try {
          final r = await _dio.post('/Items/$itemId/PlaybackInfo', queryParameters: {
            if (userId != null && userId!.isNotEmpty) 'userId': userId,
          }, data: <String, dynamic>{});
          final sources = ((r.data['MediaSources'] as List?) ?? [])
              .map((e) => MediaSource.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          return PlaybackInfo(r.data['PlaySessionId']?.toString() ?? '', sources);
        } catch (_) {
          rethrow;
        }
      }
      rethrow;
    }
  }

  String directStreamUrl(String itemId, MediaSource src, [String? playSessionId]) {
    if (isDemoMode) return FinoraDemoBackend.instance.resolveStreamUrl(itemId);
    final q = {
      'static': 'true',
      'mediaSourceId': src.id,
      'deviceId': deviceId,
      if (playSessionId != null && playSessionId.isNotEmpty) 'playSessionId': playSessionId,
      if (src.eTag != null) 'Tag': src.eTag!,
      'ApiKey': token ?? '',
    };
    return '$baseUrl/Videos/$itemId/stream${src.container != null ? '.${src.container!.split(',').first}' : ''}'
        '?${Uri(queryParameters: q).query}';
  }

  String absolute(String relative) {
    final sep = relative.contains('?') ? '&' : '?';
    final url = relative.startsWith('http') ? relative : '$baseUrl$relative';
    return url.contains('ApiKey=') || url.contains('api_key=') ? url : '$url${sep}ApiKey=$token';
  }

  String subtitleUrl(String itemId, String mediaSourceId, MediaStream s) {
    if (isDemoMode) return FinoraDemoBackend.instance.resolveSubtitleUrl(s);
    if (s.deliveryUrl != null && s.deliveryUrl!.isNotEmpty) return absolute(s.deliveryUrl!);
    final rawCodec = s.codec?.toLowerCase();
    final fmt = switch (rawCodec) {
      'ass' => 'ass',
      'ssa' => 'ssa',
      'vtt' || 'webvtt' => 'vtt',
      _ => 'srt',
    };
    return absolute('/Videos/$itemId/$mediaSourceId/Subtitles/${s.index}/0/Stream.$fmt');
  }

  Future<List<MediaSegment>> mediaSegments(String itemId) async {
    try {
      final r = await _dio.get('/MediaSegments/$itemId');
      return ((r.data['Items'] as List?) ?? [])
          .map((e) => MediaSegment.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> reportPlayback(String endpoint, Map<String, dynamic> body) async {
    try {
      await _dio.post('/Sessions/Playing$endpoint', data: body);
    } catch (_) {}
  }

  Future<void> stopTranscode(String playSessionId) async {
    try {
      await _dio.delete('/Videos/ActiveEncodings',
          queryParameters: {'deviceId': deviceId, 'playSessionId': playSessionId});
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> sessions() async {
    try {
      final r = await _dio.get('/Sessions');
      if (r.data is List) {
        return (r.data as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  // ---------------------------------------------------------------- SyncPlay

  Future<List<SyncPlayGroup>> syncPlayList() async {
    try {
      final r = await _dio.get('/SyncPlay/List');
      if (r.data is List) {
        return (r.data as List)
            .map((e) => SyncPlayGroup.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<SyncPlayGroup?> syncPlayNew({String? groupName}) async {
    try {
      final r = await _dio.post('/SyncPlay/New', data: {
        'GroupName': groupName ?? 'Watch Party',
      });
      if (r.data is Map) {
        return SyncPlayGroup.fromJson(Map<String, dynamic>.from(r.data as Map));
      }
    } catch (e) {
      debugPrint('SyncPlay new failed: $e');
    }
    return null;
  }

  Future<void> syncPlayJoin(String groupId) async {
    await _dio.post('/SyncPlay/Join', data: {
      'GroupId': groupId,
    });
  }

  Future<void> syncPlayLeave() async {
    try {
      await _dio.post('/SyncPlay/Leave', data: {});
    } catch (_) {
      try {
        await _dio.post('/SyncPlay/Leave');
      } catch (_) {}
    }
  }

  Future<void> syncPlayPause() async {
    try {
      await _dio.post('/SyncPlay/Pause');
    } catch (_) {}
  }

  Future<void> syncPlayUnpause() async {
    try {
      await _dio.post('/SyncPlay/Unpause');
    } catch (_) {}
  }

  Future<void> syncPlaySeek(int positionTicks) async {
    try {
      await _dio.post('/SyncPlay/Seek', data: {
        'PositionTicks': positionTicks,
      });
    } catch (_) {}
  }

  Future<void> syncPlayBuffering(String playlistItemId, int positionTicks, bool isPlaying) async {
    try {
      final safeId = playlistItemId.length >= 32 ? playlistItemId : '00000000-0000-0000-0000-000000000000';
      await _dio.post('/SyncPlay/Buffering', data: {
        'When': DateTime.now().toUtc().toIso8601String(),
        'PositionTicks': positionTicks,
        'IsPlaying': isPlaying,
        'PlaylistItemId': safeId,
      });
    } catch (_) {}
  }

  Future<void> syncPlayReady(int positionTicks, bool isPlaying, {String? playlistItemId}) async {
    try {
      final safeId = (playlistItemId != null && playlistItemId.length >= 32)
          ? playlistItemId
          : '00000000-0000-0000-0000-000000000000';
      await _dio.post('/SyncPlay/Ready', data: {
        'When': DateTime.now().toUtc().toIso8601String(),
        'PositionTicks': positionTicks,
        'IsPlaying': isPlaying,
        'PlaylistItemId': safeId,
      });
    } catch (_) {}
  }

  Future<void> syncPlaySetNewQueue(List<String> itemIds, {int startPositionTicks = 0}) async {
    try {
      await _dio.post('/SyncPlay/SetNewQueue', data: {
        'PlayingQueue': itemIds,
        'ItemIds': itemIds,
        'PlayingItemPosition': 0,
        'StartPositionTicks': startPositionTicks,
      });
    } catch (_) {}
  }

  Future<void> syncPlayQueue(List<String> itemIds, {String mode = 'Queue'}) async {
    try {
      await _dio.post('/SyncPlay/Queue', data: {
        'ItemIds': itemIds,
        'Mode': mode,
      });
    } catch (_) {}
  }

  Future<void> syncPlaySetPlaylistItem(String itemId) async {
    try {
      await _dio.post('/SyncPlay/SetPlaylistItem', data: {
        'PlaylistItemId': itemId,
      });
    } catch (_) {}
  }

  Future<void> syncPlayPing(int pingMs) async {
    try {
      await _dio.post('/SyncPlay/Ping', data: {
        'Ping': pingMs,
      });
    } catch (_) {}
  }
}

class PlaybackInfo {
  final String playSessionId;
  final List<MediaSource> mediaSources;
  PlaybackInfo(this.playSessionId, this.mediaSources);
}

/// Checks whether an error indicates the server is offline or unreachable
bool isServerOffline(dynamic error) {
  if (error == null) return false;
  if (error is DioException) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError) {
      return true;
    }
    final code = error.response?.statusCode;
    if (code == 502 || code == 503 || code == 504 || code == 521 || code == 522 || code == 523) {
      return true;
    }
    if (code != null) return false;
  }
  final str = error.toString().toLowerCase();
  return str.contains('socketexception') ||
      str.contains('connection refused') ||
      str.contains('connection error') ||
      str.contains('cannot be solved by the library') ||
      str.contains('network is unreachable') ||
      str.contains('failed host lookup') ||
      str.contains('timed out') ||
      str.contains('timeout') ||
      str.contains('connection reset') ||
      str.contains('connection closed') ||
      str.contains('failed to connect') ||
      str.contains('handshakeexception') ||
      str.contains('certificate_verify_failed') ||
      str.contains('no route to host') ||
      str.contains('cleartypetext not permitted') ||
      str.contains('errno = 111') ||
      str.contains('errno = 113') ||
      str.contains('errno = 110') ||
      str.contains('offline');
}

/// Provides a user-friendly error message, highlighting when the server is offline
String serverErrorMessage(dynamic error) {
  if (isServerOffline(error)) {
    return 'The Jellyfin server appears to be offline or unreachable. Please verify that your server is running and accessible.';
  }
  if (error is DioException) {
    final code = error.response?.statusCode;
    if (code == 401) return 'Session expired or invalid login. Please sign in again.';
    if (code == 403) return 'Access denied by server.';
    if (code == 404) return 'Requested item was not found on server.';
    if (code != null) return 'Server returned HTTP $code.';
    if (error.message != null && error.message!.isNotEmpty) {
      final msg = error.message!.toLowerCase();
      if (msg.contains('connection error') || msg.contains('cannot be solved')) {
        return 'Server appears to be offline or network connection was lost.';
      }
    }
  }
  final str = error.toString();
  if (str.toLowerCase().contains('dioexception') ||
      str.toLowerCase().contains('cannot be solved by the library') ||
      str.toLowerCase().contains('connection error')) {
    return 'The Jellyfin server appears to be offline or unreachable.';
  }
  return str;
}

