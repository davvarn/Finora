import 'package:flutter/material.dart';

/// Admin-defined configuration served by the JellyEnhanced server plugin.
/// See docs/server-config-schema.md. Every field has a safe default so the
/// app works without the plugin installed.

T _get<T>(Map<String, dynamic>? j, String k, T def) {
  if (j == null) return def;
  dynamic v = j[k];
  if (v == null && k.isNotEmpty) {
    final altKey = k[0].toUpperCase() == k[0]
        ? '${k[0].toLowerCase()}${k.substring(1)}'
        : '${k[0].toUpperCase()}${k.substring(1)}';
    v = j[altKey];
  }
  if (v is T) return v;
  if (T == int && v is num) return v.toInt() as T;
  if (T == double && v is num) return v.toDouble() as T;
  return def;
}

Color parseHexColor(String? hex, Color fallback) {
  if (hex == null) return fallback;
  var h = hex.trim().replaceFirst('#', '');
  if (h.length == 6) h = 'FF$h';
  final v = int.tryParse(h, radix: 16);
  return v == null ? fallback : Color(v);
}

class BrandingConfig {
  final String appName;
  final String accentColor;
  final String logoUrl;
  final String loginBackdropUrl;
  const BrandingConfig({
    this.appName = 'Finora',
    this.accentColor = '#E50914',
    this.logoUrl = '',
    this.loginBackdropUrl = '',
  });
  factory BrandingConfig.fromJson(Map<String, dynamic>? j) => BrandingConfig(
        appName: _get(j, 'appName', 'Finora').trim().isEmpty
            ? 'Finora'
            : _get(j, 'appName', 'Finora'),
        accentColor: _get(j, 'accentColor', '#E50914'),
        logoUrl: _get(j, 'logoUrl', ''),
        loginBackdropUrl: _get(j, 'loginBackdropUrl', ''),
      );

  BrandingConfig copyWith({
    String? appName,
    String? accentColor,
    String? logoUrl,
    String? loginBackdropUrl,
  }) =>
      BrandingConfig(
        appName: appName ?? this.appName,
        accentColor: accentColor ?? this.accentColor,
        logoUrl: logoUrl ?? this.logoUrl,
        loginBackdropUrl: loginBackdropUrl ?? this.loginBackdropUrl,
      );

  Map<String, dynamic> toJson() => {
        'appName': appName,
        'accentColor': accentColor,
        'logoUrl': logoUrl,
        'loginBackdropUrl': loginBackdropUrl,
      };

  Color get accent => parseHexColor(accentColor, const Color(0xFFE50914));
}

class HomeRowConfig {
  final String id;
  final String type;
  final String title;
  final bool enabled;
  final String libraryId;
  final String collectionId;
  final String genre;
  final int limit;
  const HomeRowConfig({
    required this.id,
    required this.type,
    required this.title,
    this.enabled = true,
    this.libraryId = '',
    this.collectionId = '',
    this.genre = '',
    this.limit = 20,
  });
  factory HomeRowConfig.fromJson(Map<String, dynamic> j) => HomeRowConfig(
        id: _get(j, 'id', ''),
        type: _get(j, 'type', ''),
        title: _get(j, 'title', ''),
        enabled: _get(j, 'enabled', true),
        libraryId: _get(j, 'libraryId', ''),
        collectionId: _get(j, 'collectionId', ''),
        genre: _get(j, 'genre', ''),
        limit: _get(j, 'limit', 20).clamp(1, 100),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'title': title,
        'enabled': enabled,
        'libraryId': libraryId,
        'collectionId': collectionId,
        'genre': genre,
        'limit': limit,
      };
}

class HomeConfig {
  final bool showHero;
  final String heroSource;
  final String heroCollectionId;
  final int heroItemCount;
  final List<HomeRowConfig> rows;
  const HomeConfig({
    this.showHero = true,
    this.heroSource = 'latest',
    this.heroCollectionId = '',
    this.heroItemCount = 6,
    this.rows = defaultRows,
  });

  static const defaultRows = [
    HomeRowConfig(id: 'r1', type: 'continueWatching', title: 'Continue Watching'),
    HomeRowConfig(id: 'r2', type: 'nextUp', title: 'Next Up'),
    HomeRowConfig(id: 'r4', type: 'latestPerLibrary', title: 'Recently Added'),
  ];

  static List<HomeRowConfig> deduplicateRows(List<HomeRowConfig> input) {
    const singletonTypes = {
      'continueWatching',
      'nextUp',
      'libraries',
      'latestPerLibrary',
      'favorites',
    };
    final seenKeys = <String>{};
    final result = <HomeRowConfig>[];
    final hasLatestPerLib = input.any((r) => r.enabled && r.type == 'latestPerLibrary');

    for (final r in input) {
      if (r.type.trim().isEmpty) continue;
      // Skip redundant global 'latest' row if 'latestPerLibrary' is already active
      if (hasLatestPerLib && r.type == 'latest' && r.libraryId.trim().isEmpty) {
        continue;
      }
      final key = singletonTypes.contains(r.type)
          ? 'singleton:${r.type}'
          : 'row:${r.type}|${r.libraryId.trim()}|${r.collectionId.trim()}|${r.genre.trim().toLowerCase()}|${r.title.trim().toLowerCase()}';
      if (seenKeys.add(key)) {
        result.add(r);
      }
    }
    return result;
  }

  factory HomeConfig.fromJson(Map<String, dynamic>? j) {
    final parsed = (j?['rows'] as List?)
        ?.whereType<Map>()
        .map((e) => HomeRowConfig.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final deduped = parsed == null ? null : deduplicateRows(parsed);
    return HomeConfig(
      showHero: _get(j, 'showHero', true),
      heroSource: _get(j, 'heroSource', 'latest'),
      heroCollectionId: _get(j, 'heroCollectionId', ''),
      heroItemCount: _get(j, 'heroItemCount', 6).clamp(1, 20),
      rows: (deduped == null || deduped.isEmpty) ? defaultRows : deduped,
    );
  }

  Map<String, dynamic> toJson() => {
        'showHero': showHero,
        'heroSource': heroSource,
        'heroCollectionId': heroCollectionId,
        'heroItemCount': heroItemCount,
        'rows': rows.map((r) => r.toJson()).toList(),
      };
}

class PlaybackConfig {
  final String subtitleMode; // default | always | onlyForced | none | smart
  final String preferredAudioLanguage;
  final String preferredSubtitleLanguage;
  final bool autoPlayNextEpisode;
  final int nextEpisodeCountdownSeconds;
  final int maxStreamingBitrateMbps;
  final bool showSkipIntro;
  const PlaybackConfig({
    this.subtitleMode = 'default',
    this.preferredAudioLanguage = '',
    this.preferredSubtitleLanguage = '',
    this.autoPlayNextEpisode = true,
    this.nextEpisodeCountdownSeconds = 10,
    this.maxStreamingBitrateMbps = 0,
    this.showSkipIntro = true,
  });
  factory PlaybackConfig.fromJson(Map<String, dynamic>? j) => PlaybackConfig(
        subtitleMode: _get(j, 'subtitleMode', 'default'),
        preferredAudioLanguage: _get(j, 'preferredAudioLanguage', ''),
        preferredSubtitleLanguage: _get(j, 'preferredSubtitleLanguage', ''),
        autoPlayNextEpisode: _get(j, 'autoPlayNextEpisode', true),
        nextEpisodeCountdownSeconds: _get(j, 'nextEpisodeCountdownSeconds', 10).clamp(3, 60),
        maxStreamingBitrateMbps: _get(j, 'maxStreamingBitrateMbps', 0),
        showSkipIntro: _get(j, 'showSkipIntro', true),
      );

  PlaybackConfig copyWith({
    String? subtitleMode,
    String? preferredAudioLanguage,
    String? preferredSubtitleLanguage,
    bool? autoPlayNextEpisode,
    int? maxStreamingBitrateMbps,
    bool? showSkipIntro,
  }) =>
      PlaybackConfig(
        subtitleMode: subtitleMode ?? this.subtitleMode,
        preferredAudioLanguage: preferredAudioLanguage ?? this.preferredAudioLanguage,
        preferredSubtitleLanguage: preferredSubtitleLanguage ?? this.preferredSubtitleLanguage,
        autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
        nextEpisodeCountdownSeconds: nextEpisodeCountdownSeconds,
        maxStreamingBitrateMbps: maxStreamingBitrateMbps ?? this.maxStreamingBitrateMbps,
        showSkipIntro: showSkipIntro ?? this.showSkipIntro,
      );

  Map<String, dynamic> toJson() => {
        'subtitleMode': subtitleMode,
        'preferredAudioLanguage': preferredAudioLanguage,
        'preferredSubtitleLanguage': preferredSubtitleLanguage,
        'autoPlayNextEpisode': autoPlayNextEpisode,
        'nextEpisodeCountdownSeconds': nextEpisodeCountdownSeconds,
        'maxStreamingBitrateMbps': maxStreamingBitrateMbps,
        'showSkipIntro': showSkipIntro,
      };
}

class FeaturesConfig {
  final bool allowUserOverrides;
  final bool showRatings;
  final bool showTrailers;
  final bool showCastAndCrew;
  const FeaturesConfig({
    this.allowUserOverrides = true,
    this.showRatings = true,
    this.showTrailers = true,
    this.showCastAndCrew = true,
  });
  factory FeaturesConfig.fromJson(Map<String, dynamic>? j) => FeaturesConfig(
        allowUserOverrides: _get(j, 'allowUserOverrides', true),
        showRatings: _get(j, 'showRatings', true),
        showTrailers: _get(j, 'showTrailers', true),
        showCastAndCrew: _get(j, 'showCastAndCrew', true),
      );

  Map<String, dynamic> toJson() => {
        'allowUserOverrides': allowUserOverrides,
        'showRatings': showRatings,
        'showTrailers': showTrailers,
        'showCastAndCrew': showCastAndCrew,
      };
}

class AnnouncementConfig {
  final bool enabled;
  final String id;
  final String title;
  final String message;
  final String imageUrl;
  const AnnouncementConfig({
    this.enabled = false,
    this.id = '',
    this.title = '',
    this.message = '',
    this.imageUrl = '',
  });
  factory AnnouncementConfig.fromJson(Map<String, dynamic>? j) => AnnouncementConfig(
        enabled: _get(j, 'enabled', false),
        id: _get(j, 'id', ''),
        title: _get(j, 'title', ''),
        message: _get(j, 'message', ''),
        imageUrl: _get(j, 'imageUrl', ''),
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'id': id,
        'title': title,
        'message': message,
        'imageUrl': imageUrl,
      };
}

class EnhancedConfig {
  final bool fromServer;
  final int revision;
  final BrandingConfig branding;
  final HomeConfig home;
  final PlaybackConfig playback;
  final FeaturesConfig features;
  final AnnouncementConfig announcement;

  const EnhancedConfig({
    this.fromServer = false,
    this.revision = 0,
    this.branding = const BrandingConfig(),
    this.home = const HomeConfig(),
    this.playback = const PlaybackConfig(),
    this.features = const FeaturesConfig(),
    this.announcement = const AnnouncementConfig(),
  });

  factory EnhancedConfig.fromJson(Map<String, dynamic> j) => EnhancedConfig(
        fromServer: true,
        revision: _get(j, 'revision', 0),
        branding: BrandingConfig.fromJson((j['branding'] ?? j['Branding']) as Map<String, dynamic>?),
        home: HomeConfig.fromJson((j['home'] ?? j['Home']) as Map<String, dynamic>?),
        playback: PlaybackConfig.fromJson((j['playback'] ?? j['Playback']) as Map<String, dynamic>?),
        features: FeaturesConfig.fromJson((j['features'] ?? j['Features']) as Map<String, dynamic>?),
        announcement: AnnouncementConfig.fromJson((j['announcement'] ?? j['Announcement']) as Map<String, dynamic>?),
      );

  Map<String, dynamic> toJson() => {
        'configVersion': 1,
        'revision': revision,
        'branding': branding.toJson(),
        'home': home.toJson(),
        'playback': playback.toJson(),
        'features': features.toJson(),
        'announcement': announcement.toJson(),
      };
}
