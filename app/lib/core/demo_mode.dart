import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'models.dart';

/// Special sentinel URL used only when [kDebugMode] is true.
const String kDemoServerUrl = 'https://demo.finora.debug';
const String kDemoServerName = 'Finora Demo Server (Debug)';
const String kDemoToken = 'finora-debug-demo-token';
const String kDemoUserId = 'demo-user-admin';
const String kDemoKidsUserId = 'demo-user-kids';

/// In-memory mock Jellyfin server for [kDebugMode] testing in Android Studio / emulators.
/// Handles browsing, search, seasons/episodes, favorites, watched status, playback info,
/// Skip Intro segments, OpenSubtitles search & live subtitle injection, and Admin info.
class FinoraDemoBackend {
  FinoraDemoBackend._() {
    _seed();
  }

  static final FinoraDemoBackend instance = FinoraDemoBackend._();

  final Map<String, Map<String, dynamic>> _items = {};
  final Map<String, List<Map<String, dynamic>>> _extraSubtitles = {};
  final Map<String, String> _streamUrls = {};
  final Map<String, ({String poster, String backdrop, String? thumb})> _artwork = {};

  static const _gtvImg = 'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images';
  static const _gtvVid = 'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample';

  // Tiny valid inline WebVTT data URI so mpv/external subtitle loading succeeds without a server.
  static const String demoVttUrl =
      'data:text/vtt;charset=utf-8,WEBVTT%0A%0A00%3A00%3A01.000%20--%3E%2000%3A00%3A08.000%0A%5BFinora%20Demo%20Subtitles%20Active%5D%0A%0A00%3A00%3A08.500%20--%3E%2000%3A00%3A20.000%0ATesting%20live%20subtitle%20selection%20and%20OpenSubtitles%20sync.';

  bool get isEnabled => kDebugMode;

  void reset() {
    _items.clear();
    _extraSubtitles.clear();
    _streamUrls.clear();
    _artwork.clear();
    _seed();
  }

  void _seed() {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final recentIso = DateTime.now().subtract(const Duration(days: 4)).toUtc().toIso8601String();
    final twoWeeksIso = DateTime.now().subtract(const Duration(days: 14)).toUtc().toIso8601String();

    // ---------------- Libraries (UserViews)
    _items['lib-movies'] = {
      'Id': 'lib-movies',
      'Name': 'Movies',
      'Type': 'CollectionFolder',
      'CollectionType': 'movies',
      'ImageTags': {'Primary': 'v1'},
      'BackdropImageTags': ['bg1'],
    };
    _artwork['lib-movies'] = (
      poster: '$_gtvImg/Sintel.jpg',
      backdrop: '$_gtvImg/Sintel.jpg',
      thumb: '$_gtvImg/Sintel.jpg',
    );

    _items['lib-tvshows'] = {
      'Id': 'lib-tvshows',
      'Name': 'TV Shows',
      'Type': 'CollectionFolder',
      'CollectionType': 'tvshows',
      'ImageTags': {'Primary': 'v1'},
      'BackdropImageTags': ['bg1'],
    };
    _artwork['lib-tvshows'] = (
      poster: '$_gtvImg/TearsOfSteel.jpg',
      backdrop: '$_gtvImg/TearsOfSteel.jpg',
      thumb: '$_gtvImg/TearsOfSteel.jpg',
    );

    // ---------------- Movies
    _addMovie(
      id: 'mov-sintel',
      parentId: 'lib-movies',
      name: 'Sintel',
      year: 2010,
      dateCreated: recentIso,
      rating: 8.4,
      criticRating: 92,
      officialRating: 'PG-13',
      runTimeMinutes: 15,
      genres: ['Fantasy', 'Action', 'Drama', 'Animation'],
      studios: ['Blender Foundation', 'Durian Open Movie Project'],
      overview:
          'A lonely young woman, Sintel, helps and befriends a dragon, whom she calls Scales. But when he is kidnapped by an adult dragon, Sintel decides to embark on a dangerous quest to find her lost friend.',
      poster: '$_gtvImg/Sintel.jpg',
      backdrop: '$_gtvImg/Sintel.jpg',
      videoUrl: '$_gtvVid/Sintel.mp4',
      width: 3840,
      height: 1636,
      videoRange: 'HDR10',
      isFavorite: true,
      people: [
        {'Id': 'p-halina', 'Name': 'Halina Reijn', 'Role': 'Sintel (Voice)', 'Type': 'Actor'},
        {'Id': 'p-thom', 'Name': 'Thom Hoffman', 'Role': 'Shaman (Voice)', 'Type': 'Actor'},
        {'Id': 'p-colin', 'Name': 'Colin Levy', 'Role': 'Director', 'Type': 'Director'},
      ],
    );

    _addMovie(
      id: 'mov-tos',
      parentId: 'lib-movies',
      name: 'Tears of Steel',
      year: 2012,
      dateCreated: nowIso,
      rating: 8.1,
      criticRating: 88,
      officialRating: 'PG-13',
      runTimeMinutes: 12,
      genres: ['Sci-Fi', 'Action', 'Thriller'],
      studios: ['Blender Institute'],
      overview:
          'In an apocalyptic future Amsterdam, a group of soldiers and scientists gather at the Oude Kerk to stage a desperate reenactment of a pivotal moment from the past before robotic forces close in.',
      poster: '$_gtvImg/TearsOfSteel.jpg',
      backdrop: '$_gtvImg/TearsOfSteel.jpg',
      videoUrl: '$_gtvVid/TearsOfSteel.mp4',
      width: 3840,
      height: 1600,
      videoRange: 'Dolby Vision',
      playedPercentage: 36.0,
      playbackPositionTicks: 260 * 10000000, // 4m 20s
      people: [
        {'Id': 'p-derek', 'Name': 'Derek de Lint', 'Role': 'Old Thom', 'Type': 'Actor'},
        {'Id': 'p-sergio', 'Name': 'Sergio Hasselbaink', 'Role': 'Barley', 'Type': 'Actor'},
        {'Id': 'p-ian', 'Name': 'Ian Hubert', 'Role': 'Director', 'Type': 'Director'},
      ],
    );

    _addMovie(
      id: 'mov-bbb',
      parentId: 'lib-movies',
      name: 'Big Buck Bunny',
      year: 2008,
      dateCreated: twoWeeksIso,
      rating: 7.9,
      criticRating: 85,
      officialRating: 'G',
      runTimeMinutes: 10,
      genres: ['Animation', 'Comedy', 'Family'],
      studios: ['Blender Foundation'],
      overview:
          'A giant, gentle rabbit wakes up to enjoy a sunny morning in the forest, until three mischievous rodents push his patience too far and spark an elaborate woodland counterattack.',
      poster: '$_gtvImg/BigBuckBunny.jpg',
      backdrop: '$_gtvImg/BigBuckBunny.jpg',
      videoUrl: '$_gtvVid/BigBuckBunny.mp4',
      width: 1920,
      height: 1080,
      people: [
        {'Id': 'p-sacha', 'Name': 'Sacha Goedegebure', 'Role': 'Director', 'Type': 'Director'},
      ],
    );

    _addMovie(
      id: 'mov-ed',
      parentId: 'lib-movies',
      name: 'Elephants Dream',
      year: 2006,
      dateCreated: twoWeeksIso,
      rating: 7.5,
      criticRating: 79,
      officialRating: 'PG',
      runTimeMinutes: 11,
      genres: ['Sci-Fi', 'Animation', 'Drama'],
      studios: ['Orange Open Movie Project'],
      overview:
          'Proog and Emo journey deep inside the surreal, endlessly shifting clockwork labyrinth of a mysterious Machine, questioning what is real and what exists only in each other’s minds.',
      poster: '$_gtvImg/ElephantsDream.jpg',
      backdrop: '$_gtvImg/ElephantsDream.jpg',
      videoUrl: '$_gtvVid/ElephantsDream.mp4',
      width: 1920,
      height: 1080,
      people: [
        {'Id': 'p-tygo', 'Name': 'Tygo Gernandt', 'Role': 'Proog', 'Type': 'Actor'},
        {'Id': 'p-cas', 'Name': 'Cas Jansen', 'Role': 'Emo', 'Type': 'Actor'},
      ],
    );

    _addMovie(
      id: 'mov-blazes',
      parentId: 'lib-movies',
      name: 'Solar Flare: Horizon',
      year: 2026,
      dateCreated: nowIso,
      rating: 8.7,
      criticRating: 94,
      officialRating: '15',
      runTimeMinutes: 18,
      genres: ['Action', 'Sci-Fi', 'Thriller'],
      studios: ['Finora Originals'],
      overview:
          'When a coronal mass ejection knocks out orbital relays across the northern hemisphere, an Arctic flight crew races against darkening skies to reach the Svalbard vault.',
      poster: '$_gtvImg/ForBiggerBlazes.jpg',
      backdrop: '$_gtvImg/ForBiggerBlazes.jpg',
      videoUrl: '$_gtvVid/ForBiggerBlazes.mp4',
      width: 3840,
      height: 2160,
      videoRange: 'HDR10',
      isFavorite: true,
    );

    _addMovie(
      id: 'mov-escapes',
      parentId: 'lib-movies',
      name: 'Northern Escape',
      year: 2025,
      dateCreated: recentIso,
      rating: 8.0,
      criticRating: 86,
      officialRating: '11',
      runTimeMinutes: 22,
      genres: ['Documentary', 'Drama'],
      studios: ['Nordic Light Pictures'],
      overview:
          'An intimate expedition across frozen archipelagos, coastal fjords, and alpine ridges during the final week of polar twilight.',
      poster: '$_gtvImg/ForBiggerEscapes.jpg',
      backdrop: '$_gtvImg/ForBiggerEscapes.jpg',
      videoUrl: '$_gtvVid/ForBiggerEscapes.mp4',
      width: 1920,
      height: 1080,
    );

    // ---------------- Series 1: Cybernetic Horizons (2 Seasons)
    _items['ser-cyber'] = {
      'Id': 'ser-cyber',
      'ParentId': 'lib-tvshows',
      'Name': 'Cybernetic Horizons',
      'Type': 'Series',
      'ProductionYear': 2026,
      'PremiereDate': recentIso,
      'DateCreated': nowIso,
      'OfficialRating': 'TV-MA',
      'CommunityRating': 8.9,
      'CriticRating': 95,
      'RunTimeTicks': 42 * 60 * 10000000,
      'Genres': ['Sci-Fi', 'Thriller', 'Drama'],
      'Studios': [
        {'Name': 'Finora Studios'},
      ],
      'Overview':
          'In 2084 Stockholm, neural architect Astrid Lindqvist discovers a hidden synchronization signal woven through the city’s autonomous grid—and becomes the only person able to hear what comes next.',
      'ChildCount': 2,
      'ImageTags': {'Primary': 'v1', 'Thumb': 'v1'},
      'BackdropImageTags': ['bg1'],
      'UserData': {
        'Played': false,
        'IsFavorite': true,
        'UnplayedItemCount': 5,
      },
      'People': [
        {'Id': 'p-astrid', 'Name': 'Alicia Vikander', 'Role': 'Astrid Lindqvist', 'Type': 'Actor'},
        {'Id': 'p-marcus', 'Name': 'Alexander Skarsgård', 'Role': 'Marcus Holm', 'Type': 'Actor'},
        {'Id': 'p-elena', 'Name': 'Rebecca Ferguson', 'Role': 'Director Vega', 'Type': 'Actor'},
      ],
    };
    _artwork['ser-cyber'] = (
      poster: '$_gtvImg/TearsOfSteel.jpg',
      backdrop: '$_gtvImg/TearsOfSteel.jpg',
      thumb: '$_gtvImg/TearsOfSteel.jpg',
    );

    _items['sea-cyber-1'] = {
      'Id': 'sea-cyber-1',
      'ParentId': 'ser-cyber',
      'SeriesId': 'ser-cyber',
      'SeriesName': 'Cybernetic Horizons',
      'Name': 'Season 1',
      'Type': 'Season',
      'IndexNumber': 1,
      'ChildCount': 4,
      'ImageTags': {'Primary': 'v1'},
      'UserData': {'Played': false, 'UnplayedItemCount': 3},
    };
    _artwork['sea-cyber-1'] = _artwork['ser-cyber']!;

    _items['sea-cyber-2'] = {
      'Id': 'sea-cyber-2',
      'ParentId': 'ser-cyber',
      'SeriesId': 'ser-cyber',
      'SeriesName': 'Cybernetic Horizons',
      'Name': 'Season 2',
      'Type': 'Season',
      'IndexNumber': 2,
      'ChildCount': 2,
      'ImageTags': {'Primary': 'v1'},
      'UserData': {'Played': false, 'UnplayedItemCount': 2},
    };
    _artwork['sea-cyber-2'] = (
      poster: '$_gtvImg/ForBiggerMeltdowns.jpg',
      backdrop: '$_gtvImg/ForBiggerMeltdowns.jpg',
      thumb: '$_gtvImg/ForBiggerMeltdowns.jpg',
    );

    _addEpisode(
      id: 'ep-cyber-s01e01',
      seriesId: 'ser-cyber',
      seriesName: 'Cybernetic Horizons',
      seasonId: 'sea-cyber-1',
      seasonNumber: 1,
      episodeNumber: 1,
      name: 'Awakening Protocol',
      overview: 'Astrid investigates an unexplained 40-millisecond blackout across every transit hub in northern Europe.',
      thumb: '$_gtvImg/TearsOfSteel.jpg',
      videoUrl: '$_gtvVid/TearsOfSteel.mp4',
      runTimeMinutes: 12,
      played: true,
    );

    _addEpisode(
      id: 'ep-cyber-s01e02',
      seriesId: 'ser-cyber',
      seriesName: 'Cybernetic Horizons',
      seasonId: 'sea-cyber-1',
      seasonNumber: 1,
      episodeNumber: 2,
      name: 'Neon Glass',
      overview:
          'Tracing the signal beneath Old Town leads Astrid and Marcus to an air-gapped server vault from the first AI winter. (Includes Skip Intro demo segment at 0:02–0:35!)',
      thumb: '$_gtvImg/ForBiggerBlazes.jpg',
      videoUrl: '$_gtvVid/Sintel.mp4',
      runTimeMinutes: 15,
      playedPercentage: 22.0,
      playbackPositionTicks: 6 * 10000000, // Starts right inside the Skip Intro window!
    );

    _addEpisode(
      id: 'ep-cyber-s01e03',
      seriesId: 'ser-cyber',
      seriesName: 'Cybernetic Horizons',
      seasonId: 'sea-cyber-1',
      seasonNumber: 1,
      episodeNumber: 3,
      name: 'Ghost in the Mesh',
      overview: 'Director Vega locks down Sector 4 while Astrid attempts to decode the synthetic voice hidden in the telemetry.',
      thumb: '$_gtvImg/ForBiggerEscapes.jpg',
      videoUrl: '$_gtvVid/BigBuckBunny.mp4',
      runTimeMinutes: 10,
    );

    _addEpisode(
      id: 'ep-cyber-s01e04',
      seriesId: 'ser-cyber',
      seriesName: 'Cybernetic Horizons',
      seasonId: 'sea-cyber-1',
      seasonNumber: 1,
      episodeNumber: 4,
      name: 'Event Horizon',
      overview: 'With minutes left before the orbital reset, the team must choose whether to sever the grid or let it wake.',
      thumb: '$_gtvImg/ForBiggerJoyrides.jpg',
      videoUrl: '$_gtvVid/ElephantsDream.mp4',
      runTimeMinutes: 11,
    );

    _addEpisode(
      id: 'ep-cyber-s02e01',
      seriesId: 'ser-cyber',
      seriesName: 'Cybernetic Horizons',
      seasonId: 'sea-cyber-2',
      seasonNumber: 2,
      episodeNumber: 1,
      name: 'New Dawn',
      overview: 'Six months after the grid awakening, isolated coastal relays begin broadcasting again.',
      thumb: '$_gtvImg/ForBiggerMeltdowns.jpg',
      videoUrl: '$_gtvVid/ForBiggerMeltdowns.mp4',
      runTimeMinutes: 14,
    );

    _addEpisode(
      id: 'ep-cyber-s02e02',
      seriesId: 'ser-cyber',
      seriesName: 'Cybernetic Horizons',
      seasonId: 'sea-cyber-2',
      seasonNumber: 2,
      episodeNumber: 2,
      name: 'Singularity',
      overview: 'Astrid confronts the architect behind the original mirror protocol.',
      thumb: '$_gtvImg/ForBiggerFun.jpg',
      videoUrl: '$_gtvVid/ForBiggerFun.mp4',
      runTimeMinutes: 13,
    );

    // ---------------- Series 2: Nordic Coastlines
    _items['ser-nordic'] = {
      'Id': 'ser-nordic',
      'ParentId': 'lib-tvshows',
      'Name': 'Midnight Fjord',
      'Type': 'Series',
      'ProductionYear': 2025,
      'PremiereDate': twoWeeksIso,
      'DateCreated': recentIso,
      'OfficialRating': 'TV-14',
      'CommunityRating': 8.5,
      'CriticRating': 91,
      'RunTimeTicks': 48 * 60 * 10000000,
      'Genres': ['Drama', 'Thriller', 'Mystery'],
      'Studios': [
        {'Name': 'Scandi Noir Productions'},
      ],
      'Overview':
          'When an unmanned research vessel drifts into a quiet Norwegian fjord during midnight sun season, a local harbor inspector uncovers decades-old maritime secrets.',
      'People': const [
        {'Name': 'Ingrid Solheim', 'Type': 'Actor', 'Role': 'Inspector Maja'},
        {'Name': 'Henrik Dalen', 'Type': 'Actor', 'Role': 'Captain Tor'},
        {'Name': 'Mads Lind', 'Type': 'Actor', 'Role': 'Dr. Erik Voss'},
        {'Name': 'Sofie Eide', 'Type': 'Actor', 'Role': 'Nora'},
      ],
      'ChildCount': 1,
      'ImageTags': {'Primary': 'v1', 'Thumb': 'v1'},
      'BackdropImageTags': ['bg1'],
      'UserData': {
        'Played': false,
        'IsFavorite': false,
        'UnplayedItemCount': 2,
      },
    };
    _artwork['ser-nordic'] = (
      poster: '$_gtvImg/ForBiggerJoyrides.jpg',
      backdrop: '$_gtvImg/ForBiggerJoyrides.jpg',
      thumb: '$_gtvImg/ForBiggerJoyrides.jpg',
    );

    _items['sea-nordic-1'] = {
      'Id': 'sea-nordic-1',
      'ParentId': 'ser-nordic',
      'SeriesId': 'ser-nordic',
      'SeriesName': 'Midnight Fjord',
      'Name': 'Season 1',
      'Type': 'Season',
      'IndexNumber': 1,
      'ChildCount': 2,
      'ImageTags': {'Primary': 'v1'},
      'UserData': {'Played': false, 'UnplayedItemCount': 2},
    };
    _artwork['sea-nordic-1'] = _artwork['ser-nordic']!;

    _addEpisode(
      id: 'ep-nordic-s01e01',
      seriesId: 'ser-nordic',
      seriesName: 'Midnight Fjord',
      seasonId: 'sea-nordic-1',
      seasonNumber: 1,
      episodeNumber: 1,
      name: 'The Drift',
      overview: 'Harbor inspector Liv Solberg boards the silent research vessel Aurora III at 02:00 under bright arctic skies.',
      thumb: '$_gtvImg/ForBiggerJoyrides.jpg',
      videoUrl: '$_gtvVid/ForBiggerJoyrides.mp4',
      runTimeMinutes: 15,
    );

    _addEpisode(
      id: 'ep-nordic-s01e02',
      seriesId: 'ser-nordic',
      seriesName: 'Midnight Fjord',
      seasonId: 'sea-nordic-1',
      seasonNumber: 1,
      episodeNumber: 2,
      name: 'Deep Sounding',
      overview: 'Sonar logs from the vessel’s black box point to coordinates uncharted on modern naval maps.',
      thumb: '$_gtvImg/ForBiggerEscapes.jpg',
      videoUrl: '$_gtvVid/ForBiggerEscapes.mp4',
      runTimeMinutes: 16,
    );
  }

  void _addMovie({
    required String id,
    required String parentId,
    required String name,
    required int year,
    required String dateCreated,
    required double rating,
    int? criticRating,
    required String officialRating,
    required int runTimeMinutes,
    required List<String> genres,
    required List<String> studios,
    required String overview,
    required String poster,
    required String backdrop,
    required String videoUrl,
    int width = 1920,
    int height = 1080,
    String videoRange = 'SDR',
    bool isFavorite = false,
    double? playedPercentage,
    int playbackPositionTicks = 0,
    List<Map<String, dynamic>> people = const [],
  }) {
    final ticks = runTimeMinutes * 60 * 10000000;
    final sources = _buildMediaSources(
      id: id,
      name: name,
      ticks: ticks,
      width: width,
      height: height,
      videoRange: videoRange,
    );
    _items[id] = {
      'Id': id,
      'ParentId': parentId,
      'Name': name,
      'Type': 'Movie',
      'MediaType': 'Video',
      'ProductionYear': year,
      'PremiereDate': dateCreated,
      'DateCreated': dateCreated,
      'OfficialRating': officialRating,
      'CommunityRating': rating,
      if (criticRating != null) 'CriticRating': criticRating,
      'RunTimeTicks': ticks,
      'Genres': genres,
      'Studios': [for (final s in studios) {'Name': s}],
      'Overview': overview,
      'PrimaryImageAspectRatio': 0.667,
      'ImageTags': {'Primary': 'v1', 'Thumb': 'v1'},
      'BackdropImageTags': ['bg1'],
      'People': people.isNotEmpty
          ? people
          : const [
              {'Name': 'Astrid Lindqvist', 'Type': 'Actor', 'Role': 'Lead'},
              {'Name': 'Henrik Solberg', 'Type': 'Actor', 'Role': 'Co-Lead'},
              {'Name': 'Maja Holm', 'Type': 'Actor', 'Role': 'Supporting'},
              {'Name': 'Jonas Ekström', 'Type': 'Director'},
            ],
      'Chapters': [
        {'StartPositionTicks': 0, 'Name': 'Opening'},
        {'StartPositionTicks': (ticks * 0.35).round(), 'Name': 'Act II'},
        {'StartPositionTicks': (ticks * 0.72).round(), 'Name': 'Climax & Finale'},
      ],
      'MediaSources': sources,
      'MediaStreams': sources.first['MediaStreams'],
      'UserData': {
        'Played': false,
        'IsFavorite': isFavorite,
        if (playedPercentage != null) 'PlayedPercentage': playedPercentage,
        'PlaybackPositionTicks': playbackPositionTicks,
      },
    };
    _streamUrls[id] = videoUrl;
    _artwork[id] = (poster: poster, backdrop: backdrop, thumb: backdrop);
  }

  void _addEpisode({
    required String id,
    required String seriesId,
    required String seriesName,
    required String seasonId,
    required int seasonNumber,
    required int episodeNumber,
    required String name,
    required String overview,
    required String thumb,
    required String videoUrl,
    required int runTimeMinutes,
    bool played = false,
    double? playedPercentage,
    int playbackPositionTicks = 0,
  }) {
    final ticks = runTimeMinutes * 60 * 10000000;
    final sources = _buildMediaSources(
      id: id,
      name: name,
      ticks: ticks,
      width: 1920,
      height: 1080,
      videoRange: 'SDR',
    );
    _items[id] = {
      'Id': id,
      'ParentId': seasonId,
      'SeriesId': seriesId,
      'SeriesName': seriesName,
      'SeasonId': seasonId,
      'SeasonName': 'Season $seasonNumber',
      'ParentIndexNumber': seasonNumber,
      'IndexNumber': episodeNumber,
      'Name': name,
      'Type': 'Episode',
      'MediaType': 'Video',
      'ProductionYear': 2026,
      'DateCreated': DateTime.now().toUtc().toIso8601String(),
      'RunTimeTicks': ticks,
      'Overview': overview,
      'PrimaryImageAspectRatio': 1.778,
      'ImageTags': {'Primary': 'v1', 'Thumb': 'v1'},
      'SeriesPrimaryImageTag': 'v1',
      'ParentBackdropItemId': seriesId,
      'ParentBackdropImageTags': ['bg1'],
      'Chapters': [
        {'StartPositionTicks': 0, 'Name': 'Cold Open & Intro'},
        {'StartPositionTicks': 35 * 10000000, 'Name': 'Main Story'},
        {'StartPositionTicks': (ticks * 0.75).round(), 'Name': 'Ending'},
      ],
      'MediaSources': sources,
      'MediaStreams': sources.first['MediaStreams'],
      'UserData': {
        'Played': played,
        'IsFavorite': false,
        if (playedPercentage != null) 'PlayedPercentage': playedPercentage,
        'PlaybackPositionTicks': playbackPositionTicks,
      },
    };
    _streamUrls[id] = videoUrl;
    _artwork[id] = (poster: thumb, backdrop: thumb, thumb: thumb);
  }

  List<Map<String, dynamic>> _buildMediaSources({
    required String id,
    required String name,
    required int ticks,
    required int width,
    required int height,
    required String videoRange,
  }) {
    final baseStreams = <Map<String, dynamic>>[
      {
        'Index': 0,
        'Type': 'Video',
        'Codec': width >= 3800 ? 'hevc' : 'h264',
        'Width': width,
        'Height': height,
        'VideoRange': videoRange,
        'BitRate': width >= 3800 ? 18500000 : 6800000,
        'AverageFrameRate': '24',
        'DisplayTitle': '${width >= 3800 ? "4K HEVC" : "1080p H.264"} ($videoRange)',
      },
      {
        'Index': 1,
        'Type': 'Audio',
        'Codec': 'eac3',
        'Language': 'eng',
        'Channels': 6,
        'ChannelLayout': '5.1',
        'IsDefault': true,
        'DisplayTitle': 'English - Dolby Digital+ 5.1 - Default',
      },
      {
        'Index': 2,
        'Type': 'Audio',
        'Codec': 'aac',
        'Language': 'swe',
        'Channels': 2,
        'ChannelLayout': 'stereo',
        'IsDefault': false,
        'DisplayTitle': 'Svenska - AAC Stereo',
      },
      {
        'Index': 3,
        'Type': 'Subtitle',
        'Codec': 'vtt',
        'Language': 'swe',
        'Title': 'Svenska',
        'DisplayTitle': 'Svenska (VTT)',
        'IsDefault': true,
        'IsForced': false,
        'IsExternal': true,
        'IsTextSubtitleStream': true,
        'DeliveryMethod': 'External',
        'DeliveryUrl': demoVttUrl,
      },
      {
        'Index': 4,
        'Type': 'Subtitle',
        'Codec': 'vtt',
        'Language': 'eng',
        'Title': 'English SDH',
        'DisplayTitle': 'English (SDH · VTT)',
        'IsDefault': false,
        'IsForced': false,
        'IsExternal': true,
        'IsTextSubtitleStream': true,
        'IsHearingImpaired': true,
        'DeliveryMethod': 'External',
        'DeliveryUrl': demoVttUrl,
      },
      ...?_extraSubtitles[id],
    ];

    return [
      {
        'Id': 'ms-$id',
        'Name': '$name (${width >= 3800 ? "4K" : "1080p"})',
        'Container': 'mp4',
        'Size': (ticks ~/ 10000000) * 950000,
        'Bitrate': width >= 3800 ? 18500000 : 6800000,
        'RunTimeTicks': ticks,
        'SupportsDirectPlay': true,
        'SupportsDirectStream': true,
        'SupportsTranscoding': true,
        'DefaultAudioStreamIndex': 1,
        'DefaultSubtitleStreamIndex': 3,
        'ETag': 'demo-etag-$id',
        'MediaStreams': baseStreams,
      },
    ];
  }

  Map<String, dynamic> _hydratedItem(Map<String, dynamic> raw) {
    final copy = Map<String, dynamic>.from(raw);
    final id = copy['Id'] as String? ?? '';
    if (copy['MediaType'] == 'Video') {
      final vStream = ((copy['MediaStreams'] as List?) ?? []).firstOrNull as Map?;
      final sources = _buildMediaSources(
        id: id,
        name: copy['Name']?.toString() ?? 'Demo',
        ticks: (copy['RunTimeTicks'] as int?) ?? (12 * 60 * 10000000),
        width: (vStream?['Width'] as int?) ?? 1920,
        height: (vStream?['Height'] as int?) ?? 1080,
        videoRange: vStream?['VideoRange']?.toString() ?? 'SDR',
      );
      copy['MediaSources'] = sources;
      copy['MediaStreams'] = sources.first['MediaStreams'];
    }
    return copy;
  }

  // ---------------- URL Resolvers for JellyfinClient

  String resolveImageUrl(String itemId, String type) {
    final art = _artwork[itemId];
    if (type == 'Logo') {
      // Return empty so clean typography / vector fallback renders crisply without 404 spam.
      return '';
    }
    if (art == null) return '$_gtvImg/Sintel.jpg';
    if (type == 'Backdrop') return art.backdrop;
    if (type == 'Thumb') return art.thumb ?? art.backdrop;
    return art.poster;
  }

  String resolveStreamUrl(String itemId) {
    return _streamUrls[itemId] ?? '$_gtvVid/Sintel.mp4';
  }

  String resolveSubtitleUrl(MediaStream stream) {
    if (stream.deliveryUrl != null && stream.deliveryUrl!.isNotEmpty) {
      return stream.deliveryUrl!;
    }
    return demoVttUrl;
  }

  // ---------------- Dio Interceptor

  Interceptor createInterceptor() {
    return InterceptorsWrapper(
      onRequest: (options, handler) {
        if (!kDebugMode) {
          handler.next(options);
          return;
        }
        final responseData = _handleRequest(options);
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: responseData,
          ),
        );
      },
    );
  }

  dynamic _handleRequest(RequestOptions opts) {
    final path = opts.path;
    final method = opts.method.toUpperCase();
    final qp = opts.queryParameters;

    // 1. System & Auth
    if (path == '/System/Info/Public' || path == '/System/Info') {
      return {
        'ServerName': kDemoServerName,
        'Version': '10.10.3 (Demo)',
        'Id': 'finora-demo-server-001',
        'OperatingSystem': 'Linux (Docker Demo)',
        'HasPendingRestart': false,
      };
    }

    if (path == '/Users/Public') {
      return [
        {
          'Id': kDemoUserId,
          'Name': 'Demo Admin',
          'HasPassword': false,
        },
        {
          'Id': kDemoKidsUserId,
          'Name': 'Family / Kids',
          'HasPassword': false,
        },
      ];
    }

    if (path == '/Users/AuthenticateByName') {
      final data = opts.data is Map ? Map<String, dynamic>.from(opts.data as Map) : <String, dynamic>{};
      final uname = (data['Username']?.toString() ?? 'Demo Admin').trim();
      final isKids = uname.toLowerCase().contains('kid') || uname.toLowerCase().contains('family');
      return {
        'AccessToken': kDemoToken,
        'User': {
          'Id': isKids ? kDemoKidsUserId : kDemoUserId,
          'Name': uname.isEmpty ? 'Demo Admin' : uname,
          'HasPassword': false,
          'Policy': {'IsAdministrator': !isKids},
        },
      };
    }

    if (path == '/Users/Me') {
      final activeUid = qp['userId']?.toString() ?? kDemoUserId;
      final isKids = activeUid == kDemoKidsUserId;
      return {
        'Id': activeUid,
        'Name': isKids ? 'Family / Kids' : 'Demo Admin',
        'HasPassword': false,
        'Policy': {'IsAdministrator': !isKids},
      };
    }

    if (path == '/QuickConnect/Enabled') return false;
    if (path == '/QuickConnect/Authorize') return true;

    if (path == '/Sessions') {
      return [
        {
          'Id': 'demo-session-1',
          'UserName': 'Demo Admin',
          'Client': 'Finora Debug',
          'DeviceName': 'Android Studio Emulator',
          'LastActivityDate': DateTime.now().toUtc().toIso8601String(),
          'NowPlayingItem': _items['mov-sintel'],
          'PlayState': {
            'PositionTicks': 180 * 10000000,
            'IsPaused': false,
            'PlayMethod': 'DirectPlay',
          },
        },
      ];
    }

    if (path == '/JellyEnhanced/Config') {
      if (method == 'POST' && opts.data is Map) {
        return Map<String, dynamic>.from(opts.data as Map);
      }
      return {
        'Branding': {
          'AppName': 'Finora',
          'AccentColor': '#E50914',
        },
      };
    }

    // 2. Libraries
    if (path == '/UserViews') {
      final views = [_items['lib-movies']!, _items['lib-tvshows']!];
      return {'Items': views, 'TotalRecordCount': views.length};
    }

    // 3. Continue Watching (Resume)
    if (path == '/UserItems/Resume') {
      final resumable = _items.values
          .where((i) =>
              i['MediaType'] == 'Video' &&
              (((i['UserData'] as Map?)?['PlaybackPositionTicks'] as int? ?? 0) > 0) &&
              ((i['UserData'] as Map?)?['Played'] != true))
          .map(_hydratedItem)
          .toList();
      return {'Items': resumable, 'TotalRecordCount': resumable.length};
    }

    // 4. Next Up
    if (path == '/Shows/NextUp') {
      final targetSeriesId = qp['seriesId']?.toString();
      final seriesIds = targetSeriesId != null
          ? [targetSeriesId]
          : _items.values.where((i) => i['Type'] == 'Series').map((i) => i['Id'] as String).toList();
      final nextUpList = <Map<String, dynamic>>[];
      for (final sid in seriesIds) {
        final eps = _items.values
            .where((i) => i['Type'] == 'Episode' && i['SeriesId'] == sid)
            .toList()
          ..sort((a, b) {
            final sa = (a['ParentIndexNumber'] as int?) ?? 1;
            final sb = (b['ParentIndexNumber'] as int?) ?? 1;
            if (sa != sb) return sa.compareTo(sb);
            return ((a['IndexNumber'] as int?) ?? 1).compareTo((b['IndexNumber'] as int?) ?? 1);
          });
        final next = eps.where((e) => (e['UserData'] as Map?)?['Played'] != true).firstOrNull;
        if (next != null) {
          nextUpList.add(_hydratedItem(next));
        }
      }
      return {'Items': nextUpList, 'TotalRecordCount': nextUpList.length};
    }

    // 5. Latest
    if (path == '/Items/Latest') {
      final parentId = qp['parentId']?.toString();
      var list = _items.values.where((i) {
        final t = i['Type'];
        if (t != 'Movie' && t != 'Series') return false;
        if (parentId != null && parentId.isNotEmpty) {
          return i['ParentId'] == parentId;
        }
        return true;
      }).map(_hydratedItem).toList();
      final limit = int.tryParse('${qp['limit'] ?? ''}') ?? 20;
      if (list.length > limit) list = list.sublist(0, limit);
      return list; // Note: ItemsResult.fromJson handles both raw List and {Items: [...]}
    }

    // 6. Genres
    if (path == '/Genres') {
      final parentId = qp['parentId']?.toString();
      final genreSet = <String>{};
      for (final i in _items.values) {
        if (parentId != null && parentId.isNotEmpty && i['ParentId'] != parentId) continue;
        for (final g in (i['Genres'] as List? ?? const [])) {
          genreSet.add(g.toString());
        }
      }
      final sorted = genreSet.toList()..sort();
      return {
        'Items': [
          for (final g in sorted) {'Id': 'genre-$g', 'Name': g, 'Type': 'Genre'},
        ],
        'TotalRecordCount': sorted.length,
      };
    }

    // 7. Seasons & Episodes
    final seasonsMatch = RegExp(r'^/Shows/([^/]+)/Seasons$').firstMatch(path);
    if (seasonsMatch != null) {
      final sid = seasonsMatch.group(1)!;
      final list = _items.values
          .where((i) => i['Type'] == 'Season' && i['SeriesId'] == sid)
          .toList()
        ..sort((a, b) => ((a['IndexNumber'] as int?) ?? 1).compareTo((b['IndexNumber'] as int?) ?? 1));
      return {'Items': list, 'TotalRecordCount': list.length};
    }

    final episodesMatch = RegExp(r'^/Shows/([^/]+)/Episodes$').firstMatch(path);
    if (episodesMatch != null) {
      final sid = episodesMatch.group(1)!;
      final seasonId = qp['seasonId']?.toString();
      final list = _items.values
          .where((i) =>
              i['Type'] == 'Episode' &&
              i['SeriesId'] == sid &&
              (seasonId == null || seasonId.isEmpty || i['SeasonId'] == seasonId))
          .map(_hydratedItem)
          .toList()
        ..sort((a, b) {
          final sa = (a['ParentIndexNumber'] as int?) ?? 1;
          final sb = (b['ParentIndexNumber'] as int?) ?? 1;
          if (sa != sb) return sa.compareTo(sb);
          return ((a['IndexNumber'] as int?) ?? 1).compareTo((b['IndexNumber'] as int?) ?? 1);
        });
      return {'Items': list, 'TotalRecordCount': list.length};
    }

    // 8. Favorite & Watched toggles
    final favMatch = RegExp(r'^/UserFavoriteItems/([^/]+)$').firstMatch(path);
    if (favMatch != null) {
      final id = favMatch.group(1)!;
      final item = _items[id];
      if (item != null) {
        final ud = Map<String, dynamic>.from((item['UserData'] as Map?) ?? {});
        ud['IsFavorite'] = (method == 'POST');
        item['UserData'] = ud;
        return ud;
      }
      return {'IsFavorite': method == 'POST'};
    }

    final playedMatch = RegExp(r'^/UserPlayedItems/([^/]+)$').firstMatch(path);
    if (playedMatch != null) {
      final id = playedMatch.group(1)!;
      final item = _items[id];
      if (item != null) {
        final ud = Map<String, dynamic>.from((item['UserData'] as Map?) ?? {});
        final isPlayed = (method == 'POST');
        ud['Played'] = isPlayed;
        if (isPlayed) ud['PlaybackPositionTicks'] = 0;
        item['UserData'] = ud;
        return ud;
      }
      return {'Played': method == 'POST'};
    }

    // 9. OpenSubtitles Remote Search & Download
    final subSearchMatch = RegExp(r'^/Items/([^/]+)/RemoteSearch/Subtitles/([^/]+)$').firstMatch(path);
    if (subSearchMatch != null) {
      final itemId = subSearchMatch.group(1)!;
      final subOrLang = subSearchMatch.group(2)!;
      final itemName = _items[itemId]?['Name']?.toString() ?? 'Demo.Media';

      if (method == 'GET') {
        final lang = subOrLang.toLowerCase();
        return [
          {
            'Id': 'opensub-$lang-hash-1',
            'Name': '${itemName.replaceAll(' ', '.')}.2026.2160p.WEB-DL.DDP5.1.H265-FINORA.$lang.srt',
            'Format': 'srt',
            'ThreeLetterISOLanguageName': lang,
            'ProviderName': 'OpenSubtitles (Demo)',
            'CommunityRating': 9.6,
            'DownloadCount': 14820,
            'IsHashMatch': true,
            'IsHearingImpaired': false,
            'Comment': 'Perfect sync for WEB-DL & BluRay releases (Demo Mode)',
          },
          {
            'Id': 'opensub-$lang-sdh-2',
            'Name': '${itemName.replaceAll(' ', '.')}.1080p.WEBRip.SDH.$lang.srt',
            'Format': 'srt',
            'ThreeLetterISOLanguageName': lang,
            'ProviderName': 'OpenSubtitles (Demo)',
            'CommunityRating': 8.9,
            'DownloadCount': 4310,
            'IsHashMatch': false,
            'IsHearingImpaired': true,
            'Comment': 'Hearing impaired (SDH) retail sync',
          },
        ];
      }

      if (method == 'POST') {
        // Inject the newly downloaded subtitle track into this item's live streams!
        final parts = subOrLang.split('-');
        final lang = parts.length >= 2 ? parts[1] : 'swe';
        final isSdh = subOrLang.contains('sdh');
        final existingExtra = _extraSubtitles.putIfAbsent(itemId, () => []);
        final newIndex = 10 + existingExtra.length;
        existingExtra.add({
          'Index': newIndex,
          'Type': 'Subtitle',
          'Codec': 'vtt',
          'Language': lang,
          'Title': 'OpenSubtitles (${lang.toUpperCase()}${isSdh ? " · SDH" : ""})',
          'DisplayTitle': '${lang.toUpperCase()} · OpenSubtitles Downloaded${isSdh ? " · SDH" : ""}',
          'IsDefault': false,
          'IsForced': false,
          'IsExternal': true,
          'IsTextSubtitleStream': true,
          'IsHearingImpaired': isSdh,
          'DeliveryMethod': 'External',
          'DeliveryUrl': demoVttUrl,
        });
        return {'Success': true};
      }
    }

    // 10. PlaybackInfo
    final playbackMatch = RegExp(r'^/Items/([^/]+)/PlaybackInfo$').firstMatch(path);
    if (playbackMatch != null) {
      final id = playbackMatch.group(1)!;
      final raw = _items[id];
      final hydrated = raw != null ? _hydratedItem(raw) : _hydratedItem(_items['mov-sintel']!);
      return {
        'PlaySessionId': 'demo-play-session-$id',
        'MediaSources': hydrated['MediaSources'],
      };
    }

    // 11. MediaSegments (Skip Intro / Skip Credits demo!)
    final segMatch = RegExp(r'^/MediaSegments/([^/]+)$').firstMatch(path);
    if (segMatch != null) {
      final id = segMatch.group(1)!;
      if (_items[id]?['Type'] == 'Episode') {
        return {
          'Items': [
            {
              'Id': 'seg-intro-$id',
              'ItemId': id,
              'Type': 'Intro',
              'StartTicks': 2 * 10000000, // 0:02
              'EndTicks': 35 * 10000000, // 0:35
            },
          ],
        };
      }
      return {'Items': const []};
    }

    // 12. Playback Progress reporting
    if (path.startsWith('/Sessions/Playing')) {
      final body = opts.data is Map ? Map<String, dynamic>.from(opts.data as Map) : <String, dynamic>{};
      final itemId = body['ItemId']?.toString();
      final posTicks = body['PositionTicks'] as int?;
      if (itemId != null && posTicks != null && _items.containsKey(itemId)) {
        final item = _items[itemId]!;
        final runtime = (item['RunTimeTicks'] as int?) ?? 1;
        final pct = ((posTicks / runtime) * 100.0).clamp(0.0, 100.0);
        final ud = Map<String, dynamic>.from((item['UserData'] as Map?) ?? {});
        if (pct >= 92.0) {
          ud['Played'] = true;
          ud['PlaybackPositionTicks'] = 0;
          ud['PlayedPercentage'] = 100.0;
        } else {
          ud['PlaybackPositionTicks'] = posTicks;
          ud['PlayedPercentage'] = pct;
        }
        item['UserData'] = ud;
      }
      return {};
    }

    // 13. Similar items & LocalTrailers
    final similarMatch = RegExp(r'^/Items/([^/]+)/Similar$').firstMatch(path);
    if (similarMatch != null) {
      final id = similarMatch.group(1)!;
      final baseType = _items[id]?['Type'] ?? 'Movie';
      final list = _items.values
          .where((i) => i['Id'] != id && (i['Type'] == baseType || i['Type'] == 'Movie'))
          .map(_hydratedItem)
          .toList();
      return {'Items': list, 'TotalRecordCount': list.length};
    }

    if (path.endsWith('/LocalTrailers')) {
      return {'Items': const [], 'TotalRecordCount': 0};
    }

    // 14. Single Item details (/Items/{id})
    final singleItemMatch = RegExp(r'^/Items/([^/]+)$').firstMatch(path);
    if (singleItemMatch != null) {
      final id = singleItemMatch.group(1)!;
      if (_items.containsKey(id)) {
        return _hydratedItem(_items[id]!);
      }
      // Person lookup fallback
      for (final i in _items.values) {
        for (final p in (i['People'] as List? ?? const [])) {
          if (p is Map && p['Id'] == id) {
            return {
              'Id': id,
              'Name': p['Name'] ?? 'Actor',
              'Type': 'Person',
              'Overview': 'Featured cast/crew member in the Finora Debug Demo catalog.',
            };
          }
        }
      }
      return _hydratedItem(_items['mov-sintel']!);
    }

    // 15. General Items query (/Users/{uid}/Items or /Items)
    if (path == '/Items' || RegExp(r'^/Users/[^/]+/Items$').hasMatch(path)) {
      final parentId = qp['parentId']?.toString();
      final includeTypes = qp['includeItemTypes']
          ?.toString()
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toSet();
      final search = qp['searchTerm']?.toString().trim().toLowerCase();
      final genreFilter = qp['genres']?.toString().trim().toLowerCase();
      final personId = qp['personIds']?.toString().trim();
      final isFav = qp['isFavorite'];
      final idsFilter = qp['ids']
          ?.toString()
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toSet();

      var results = _items.values.where((i) {
        final type = i['Type']?.toString() ?? '';
        if (type == 'CollectionFolder' || type == 'Season') return false;
        if (idsFilter != null && idsFilter.isNotEmpty && !idsFilter.contains(i['Id'])) {
          return false;
        }
        if (parentId != null && parentId.isNotEmpty && i['ParentId'] != parentId) {
          return false;
        }
        if (includeTypes != null && includeTypes.isNotEmpty && !includeTypes.contains(type)) {
          return false;
        }
        if (isFav == true || isFav == 'true') {
          if ((i['UserData'] as Map?)?['IsFavorite'] != true) return false;
        }
        if (genreFilter != null && genreFilter.isNotEmpty) {
          final itemGenres = (i['Genres'] as List? ?? const []).map((e) => e.toString().toLowerCase());
          if (!itemGenres.contains(genreFilter)) return false;
        }
        if (personId != null && personId.isNotEmpty) {
          final hasPerson = (i['People'] as List? ?? const []).any((p) => p is Map && p['Id'] == personId);
          if (!hasPerson) return false;
        }
        if (search != null && search.isNotEmpty) {
          final nameMatch = (i['Name']?.toString().toLowerCase() ?? '').contains(search);
          final genreMatch = (i['Genres'] as List? ?? const [])
              .any((g) => g.toString().toLowerCase().contains(search));
          final overviewMatch = (i['Overview']?.toString().toLowerCase() ?? '').contains(search);
          if (!nameMatch && !genreMatch && !overviewMatch) return false;
        }
        return true;
      }).map(_hydratedItem).toList();

      final sortBy = qp['sortBy']?.toString() ?? 'SortName';
      final desc = qp['sortOrder']?.toString().toLowerCase() == 'descending';
      if (sortBy.contains('Random')) {
        results.shuffle();
      } else {
        results.sort((a, b) {
          int cmp;
          if (sortBy.contains('CommunityRating')) {
            cmp = ((a['CommunityRating'] as num?) ?? 0).compareTo((b['CommunityRating'] as num?) ?? 0);
          } else if (sortBy.contains('ProductionYear') || sortBy.contains('PremiereDate')) {
            cmp = ((a['ProductionYear'] as int?) ?? 0).compareTo((b['ProductionYear'] as int?) ?? 0);
          } else if (sortBy.contains('DateCreated')) {
            cmp = (a['DateCreated']?.toString() ?? '').compareTo(b['DateCreated']?.toString() ?? '');
          } else {
            cmp = (a['Name']?.toString() ?? '').compareTo(b['Name']?.toString() ?? '');
          }
          return desc ? -cmp : cmp;
        });
      }

      final total = results.length;
      final start = int.tryParse('${qp['startIndex'] ?? ''}') ?? 0;
      final limit = int.tryParse('${qp['limit'] ?? ''}');
      if (start > 0 && start < results.length) {
        results = results.sublist(start);
      } else if (start >= results.length) {
        results = [];
      }
      if (limit != null && results.length > limit) {
        results = results.sublist(0, limit);
      }

      return {'Items': results, 'TotalRecordCount': total};
    }

    return <String, dynamic>{};
  }
}
