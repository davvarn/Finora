import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'jellyfin_client.dart';
import 'media_kit_init.dart';
import 'models.dart';

class ThemeSongService {
  ThemeSongService._();
  static final ThemeSongService instance = ThemeSongService._();

  Player? _player;
  String? _currentSeriesId;
  Timer? _fadeTimer;
  double _volume = 0.0;
  bool _isStopping = false;

  static const double maxVolume = 35.0; // Soft background ambience (0 - 100)

  Future<void> playFor({
    required JellyfinClient api,
    required BaseItem item,
    required bool enabled,
  }) async {
    if (!enabled) {
      await stop();
      return;
    }

    if (!item.isSeries && !item.isSeason && !item.isEpisode) {
      await stop();
      return;
    }

    final seriesId = item.isSeries
        ? item.id
        : (item.seriesId ?? item.parentId ?? item.id);

    // If already playing this series' theme, keep playing
    if (_player != null && _currentSeriesId == seriesId && !_isStopping) {
      return;
    }

    await stop();
    _currentSeriesId = seriesId;
    _isStopping = false;

    final url = await _resolveThemeUrl(api, seriesId, item);
    if (url == null || _currentSeriesId != seriesId || _isStopping) {
      return;
    }

    try {
      await ensureMediaKitReady();
      final player = Player(configuration: const PlayerConfiguration(title: 'ThemeSong'));
      _player = player;

      await player.setPlaylistMode(PlaylistMode.loop);
      await player.setVolume(0.0);

      player.stream.error.listen((err) {
        debugPrint('[ThemeSong] Playback error: $err');
      });

      final isServerUrl = url.contains('/JellyMeta/') || url.contains('/Items/');
      final media = Media(
        url,
        httpHeaders: isServerUrl ? api.authHeaders : null,
      );

      await player.open(media, play: true);
      _fadeIn();
    } catch (e) {
      debugPrint('[ThemeSong] Failed to start theme playback: $e');
      await stop();
    }
  }

  void _fadeIn() {
    _fadeTimer?.cancel();
    _volume = 0.0;
    _fadeTimer = Timer.periodic(const Duration(milliseconds: 70), (timer) {
      if (_player == null || _isStopping) {
        timer.cancel();
        return;
      }
      _volume = (_volume + 2.5).clamp(0.0, maxVolume);
      _player?.setVolume(_volume);
      if (_volume >= maxVolume) {
        timer.cancel();
      }
    });
  }

  Future<void> stop() async {
    _isStopping = true;
    _fadeTimer?.cancel();
    _currentSeriesId = null;

    final p = _player;
    _player = null;

    if (p != null) {
      try {
        await p.stop();
        await p.dispose();
      } catch (_) {}
    }
    _isStopping = false;
  }

  Future<String?> _resolveThemeUrl(JellyfinClient api, String seriesId, BaseItem item) async {
    if (api.isDemoMode) return null;
    final dio = Dio();

    // 1. Try JellyMeta plugin endpoint on the Jellyfin server
    try {
      final jmUrl = '${api.baseUrl}/JellyMeta/ThemeSong/$seriesId${api.token != null ? '?api_key=${api.token}' : ''}';
      final res = await dio.get(
        jmUrl,
        options: Options(
          headers: {...api.authHeaders, 'Range': 'bytes=0-100'},
          responseType: ResponseType.stream,
          validateStatus: (s) => s != null && s < 400,
          receiveTimeout: const Duration(seconds: 4),
          sendTimeout: const Duration(seconds: 4),
        ),
      );
      if (res.statusCode == 200 || res.statusCode == 206) {
        return jmUrl;
      }
    } catch (_) {}

    // 2. Direct fallback to Plex TV Themes CDN if TVDB ID is available
    String? tvdbId = item.providerIds['Tvdb'] ??
        item.providerIds['tvdb'] ??
        item.providerIds['TheTvdb'];

    // If current item is episode/season without providerIds, try fetching series providerIds
    if ((tvdbId == null || tvdbId.isEmpty) && !item.isSeries) {
      try {
        final seriesItem = await api.item(seriesId);
        tvdbId = seriesItem.providerIds['Tvdb'] ??
            seriesItem.providerIds['tvdb'] ??
            seriesItem.providerIds['TheTvdb'];
      } catch (_) {}
    }

    if (tvdbId != null && tvdbId.trim().isNotEmpty) {
      final plexUrl = 'https://tvthemes.plexapp.com/${tvdbId.trim()}.mp3';
      try {
        final res = await dio.get(
          plexUrl,
          options: Options(
            headers: {'Range': 'bytes=0-100'},
            responseType: ResponseType.stream,
            validateStatus: (s) => s != null && s < 400,
            receiveTimeout: const Duration(seconds: 4),
            sendTimeout: const Duration(seconds: 4),
          ),
        );
        if (res.statusCode == 200 || res.statusCode == 206) {
          return plexUrl;
        }
      } catch (_) {}
    }

    // 3. Fallback to native Jellyfin ThemeSongs endpoint
    try {
      final res = await dio.get(
        '${api.baseUrl}/Items/$seriesId/ThemeSongs',
        options: Options(
          headers: api.authHeaders,
          validateStatus: (s) => s != null && s < 400,
          receiveTimeout: const Duration(seconds: 3),
        ),
      );
      if (res.statusCode == 200 && res.data is Map) {
        final items = res.data['Items'] as List?;
        if (items != null && items.isNotEmpty) {
          final firstId = items.first['Id'];
          if (firstId != null) {
            return '${api.baseUrl}/Audio/$firstId/stream.mp3';
          }
        }
      }
    } catch (_) {}

    return null;
  }
}
