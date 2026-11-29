import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'jellyfin_client.dart';
import 'models.dart';
import 'session.dart';

enum DownloadStatus { queued, downloading, paused, completed, failed }

/// A subtitle file stored next to an offline video.
class OfflineSubtitle {
  final int index; // Jellyfin stream index
  final String path;
  final String? language;
  final String? title;

  const OfflineSubtitle({required this.index, required this.path, this.language, this.title});

  Map<String, dynamic> toJson() => {'index': index, 'path': path, 'language': language, 'title': title};

  factory OfflineSubtitle.fromJson(Map<String, dynamic> j) => OfflineSubtitle(
        index: (j['index'] as num).toInt(),
        path: j['path'] as String,
        language: j['language'] as String?,
        title: j['title'] as String?,
      );
}

/// One offline download (movie or episode) including the server item metadata
/// so it can be browsed and played without any network connection.
class DownloadTask {
  final String itemId;
  final Map<String, dynamic> itemJson;
  final String mediaSourceId;
  final String dir;
  final String videoPath;
  final String? posterPath;
  final DownloadStatus status;
  final int receivedBytes;
  final int totalBytes;
  final List<OfflineSubtitle> subtitles;
  final int positionTicks; // local resume position
  final String? error;
  final DateTime createdAt;

  const DownloadTask({
    required this.itemId,
    required this.itemJson,
    required this.mediaSourceId,
    required this.dir,
    required this.videoPath,
    this.posterPath,
    this.status = DownloadStatus.queued,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.subtitles = const [],
    this.positionTicks = 0,
    this.error,
    required this.createdAt,
  });

  BaseItem get item => BaseItem(itemJson);
  MediaSource? get mediaSource =>
      item.mediaSources.where((s) => s.id == mediaSourceId).firstOrNull ?? item.mediaSources.firstOrNull;

  double get progress => totalBytes <= 0 ? 0 : (receivedBytes / totalBytes).clamp(0.0, 1.0);
  bool get isCompleted => status == DownloadStatus.completed;
  bool get isActive => status == DownloadStatus.downloading || status == DownloadStatus.queued;

  DownloadTask copyWith({
    DownloadStatus? status,
    int? receivedBytes,
    int? totalBytes,
    List<OfflineSubtitle>? subtitles,
    int? positionTicks,
    String? posterPath,
    String? error,
    bool clearError = false,
  }) =>
      DownloadTask(
        itemId: itemId,
        itemJson: itemJson,
        mediaSourceId: mediaSourceId,
        dir: dir,
        videoPath: videoPath,
        posterPath: posterPath ?? this.posterPath,
        status: status ?? this.status,
        receivedBytes: receivedBytes ?? this.receivedBytes,
        totalBytes: totalBytes ?? this.totalBytes,
        subtitles: subtitles ?? this.subtitles,
        positionTicks: positionTicks ?? this.positionTicks,
        error: clearError ? null : (error ?? this.error),
        createdAt: createdAt,
      );

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'item': itemJson,
        'mediaSourceId': mediaSourceId,
        'dir': dir,
        'videoPath': videoPath,
        'posterPath': posterPath,
        'status': status.name,
        'received': receivedBytes,
        'total': totalBytes,
        'subtitles': subtitles.map((s) => s.toJson()).toList(),
        'position': positionTicks,
        'error': error,
        'createdAt': createdAt.toIso8601String(),
      };

  factory DownloadTask.fromJson(Map<String, dynamic> j) {
    var status = DownloadStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => DownloadStatus.failed);
    // A download that was running when the app was closed is resumable.
    if (status == DownloadStatus.downloading || status == DownloadStatus.queued) status = DownloadStatus.paused;
    return DownloadTask(
      itemId: j['itemId'] as String,
      itemJson: Map<String, dynamic>.from(j['item'] as Map),
      mediaSourceId: j['mediaSourceId'] as String? ?? '',
      dir: j['dir'] as String,
      videoPath: j['videoPath'] as String,
      posterPath: j['posterPath'] as String?,
      status: status,
      receivedBytes: (j['received'] as num?)?.toInt() ?? 0,
      totalBytes: (j['total'] as num?)?.toInt() ?? 0,
      subtitles: ((j['subtitles'] as List?) ?? [])
          .map((e) => OfflineSubtitle.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      positionTicks: (j['position'] as num?)?.toInt() ?? 0,
      error: j['error'] as String?,
      createdAt: DateTime.tryParse(j['createdAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

/// Manages offline downloads: queueing, progress, pause/resume (HTTP range),
/// subtitles + poster download and on-disk persistence.
class DownloadsNotifier extends Notifier<List<DownloadTask>> {
  static const _prefsKey = 'downloads.v1';
  final Map<String, CancelToken> _tokens = {};
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(minutes: 5),
  ));
  DateTime _lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  List<DownloadTask> build() {
    final raw = ref.read(appEnvProvider).prefs.getString(_prefsKey);
    if (raw == null) return const [];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => DownloadTask.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void _persist() {
    ref.read(appEnvProvider).prefs.setString(_prefsKey, jsonEncode(state.map((t) => t.toJson()).toList()));
  }

  void _update(String itemId, DownloadTask Function(DownloadTask) fn, {bool persist = true}) {
    state = [for (final t in state) t.itemId == itemId ? fn(t) : t];
    if (persist) _persist();
  }

  DownloadTask? taskFor(String itemId) => state.where((t) => t.itemId == itemId).firstOrNull;

  Future<Directory> _rootDir() async {
    Directory? base;
    if (Platform.isAndroid) {
      try {
        base = await getExternalStorageDirectory();
      } catch (_) {}
    }
    base ??= await getApplicationSupportDirectory();
    final d = Directory('${base.path}${Platform.pathSeparator}downloads');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Queue an item (movie or episode) for offline use.
  Future<void> download(BaseItem item, {String? mediaSourceId}) async {
    if (taskFor(item.id) != null) {
      final t = taskFor(item.id)!;
      if (!t.isCompleted && !t.isActive) await resume(item.id);
      return;
    }
    final api = ref.read(apiProvider);
    // Full item json (incl. MediaSources/MediaStreams/Chapters) for offline use.
    BaseItem full = item;
    try {
      full = await api.item(item.id);
    } catch (_) {}
    final src = full.mediaSources.where((s) => s.id == mediaSourceId).firstOrNull ?? full.mediaSources.firstOrNull;
    final root = await _rootDir();
    final dir = Directory('${root.path}${Platform.pathSeparator}${item.id}');
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = (src?.container ?? 'mkv').split(',').first.trim();
    final task = DownloadTask(
      itemId: item.id,
      itemJson: full.raw,
      mediaSourceId: src?.id ?? item.id,
      dir: dir.path,
      videoPath: '${dir.path}${Platform.pathSeparator}video.$ext',
      status: DownloadStatus.queued,
      totalBytes: src?.size ?? 0,
      createdAt: DateTime.now(),
    );
    state = [task, ...state];
    _persist();
    unawaited(_run(item.id));
  }

  Future<void> pause(String itemId) async {
    _tokens.remove(itemId)?.cancel('paused');
    _update(itemId, (t) => t.copyWith(status: DownloadStatus.paused));
    _syncWakelock();
  }

  Future<void> resume(String itemId) async {
    final t = taskFor(itemId);
    if (t == null || t.isCompleted || _tokens.containsKey(itemId)) return;
    _update(itemId, (t) => t.copyWith(status: DownloadStatus.queued, clearError: true));
    unawaited(_run(itemId));
  }

  Future<void> delete(String itemId) async {
    _tokens.remove(itemId)?.cancel('deleted');
    final t = taskFor(itemId);
    state = state.where((x) => x.itemId != itemId).toList();
    _persist();
    _syncWakelock();
    if (t != null) {
      try {
        final d = Directory(t.dir);
        if (await d.exists()) await d.delete(recursive: true);
      } catch (_) {}
    }
  }

  void savePosition(String itemId, int ticks) {
    if (taskFor(itemId) == null) return;
    _update(itemId, (t) => t.copyWith(positionTicks: ticks));
  }

  void updatePosition(String itemId, int ticks) => savePosition(itemId, ticks);

  int get usedBytes => state.fold(0, (sum, t) => sum + (t.isCompleted ? t.totalBytes : t.receivedBytes));

  void _syncWakelock() {
    final active = state.any((t) => t.status == DownloadStatus.downloading);
    try {
      if (active) {
        WakelockPlus.enable();
      } else {
        WakelockPlus.disable();
      }
    } catch (_) {}
  }

  Future<void> _run(String itemId) async {
    final task = taskFor(itemId);
    if (task == null || _tokens.containsKey(itemId)) return;
    final JellyfinClient api = ref.read(apiProvider);
    final token = CancelToken();
    _tokens[itemId] = token;
    _update(itemId, (t) => t.copyWith(status: DownloadStatus.downloading, clearError: true));
    _syncWakelock();

    try {
      // Poster (small, for the downloads list when offline).
      if (task.posterPath == null) {
        final it = task.item;
        final tag = it.imageTags['Primary'];
        final posterId = tag != null ? it.id : (it.seriesId ?? it.id);
        final posterFile = '${task.dir}${Platform.pathSeparator}poster.jpg';
        try {
          await _dio.download(
            api.imageUrl(posterId, 'Primary', tag: tag, maxWidth: 400),
            posterFile,
            options: Options(headers: api.authHeaders),
          );
          _update(itemId, (t) => t.copyWith(posterPath: posterFile));
        } catch (_) {}
      }

      // Video (original file), resumable via HTTP Range.
      final file = File(task.videoPath);
      var existing = await file.exists() ? await file.length() : 0;
      final src = task.mediaSource;
      final urls = [
        api.absolute('/Items/$itemId/Download'),
        if (src != null) api.directStreamUrl(itemId, src),
      ];
      DioException? lastErr;
      var done = false;
      for (final url in urls) {
        try {
          await _dio.download(
            url,
            task.videoPath,
            cancelToken: token,
            deleteOnError: false,
            fileAccessMode: existing > 0 ? FileAccessMode.append : FileAccessMode.write,
            options: Options(headers: {
              ...api.authHeaders,
              if (existing > 0) 'Range': 'bytes=$existing-',
            }),
            onReceiveProgress: (rec, total) {
              final received = existing + rec;
              final full = total > 0 ? existing + total : (task.totalBytes > 0 ? task.totalBytes : 0);
              final now = DateTime.now();
              if (now.difference(_lastEmit).inMilliseconds > 400) {
                _lastEmit = now;
                _update(itemId, (t) => t.copyWith(receivedBytes: received, totalBytes: full), persist: false);
              }
            },
          );
          done = true;
          break;
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) rethrow;
          lastErr = e;
          // 416 = range not satisfiable -> file already complete.
          if (e.response?.statusCode == 416) {
            done = true;
            break;
          }
          // Try next URL from scratch.
          if (await file.exists()) await file.delete();
          existing = 0;
        }
      }
      if (!done) throw lastErr ?? Exception('Download failed');

      final size = await file.length();

      // Text subtitles as separate .srt files (embedded ones stay in the file too).
      final subs = <OfflineSubtitle>[];
      if (src != null) {
        for (final s in src.subtitleStreams.where((s) => s.isTextSubtitleStream || s.isExternal)) {
          if (token.isCancelled) break;
          final path = '${task.dir}${Platform.pathSeparator}sub_${s.index}.srt';
          try {
            await _dio.download(
              api.absolute('/Videos/$itemId/${src.id}/Subtitles/${s.index}/0/Stream.srt'),
              path,
              cancelToken: token,
              options: Options(headers: api.authHeaders, receiveTimeout: const Duration(minutes: 3)),
            );
            subs.add(OfflineSubtitle(index: s.index, path: path, language: s.language, title: s.label));
          } catch (e) {
            if (e is DioException && CancelToken.isCancel(e)) rethrow;
            debugPrint('Subtitle ${s.index} download failed: $e');
          }
        }
      }

      _update(itemId, (t) => t.copyWith(
            status: DownloadStatus.completed,
            receivedBytes: size,
            totalBytes: size,
            subtitles: subs,
          ));
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        // paused or deleted – state already updated by caller
      } else {
        final code = e.response?.statusCode;
        _update(itemId, (t) => t.copyWith(
              status: DownloadStatus.failed,
              error: code == 403
                  ? 'HTTP 403 – download permission missing for this user'
                  : (code != null ? 'HTTP $code' : (e.message ?? 'Network error')),
            ));
      }
    } catch (e) {
      _update(itemId, (t) => t.copyWith(status: DownloadStatus.failed, error: '$e'));
    } finally {
      _tokens.remove(itemId);
      _persist();
      _syncWakelock();
    }
  }
}

final downloadsProvider = NotifierProvider<DownloadsNotifier, List<DownloadTask>>(DownloadsNotifier.new);

/// Watch a single item's download task (null when not downloaded).
final downloadTaskProvider = Provider.family<DownloadTask?, String>(
  (ref, itemId) => ref.watch(downloadsProvider).where((t) => t.itemId == itemId).firstOrNull,
);

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
  return '${(bytes / mb).toStringAsFixed(0)} MB';
}
