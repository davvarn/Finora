import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'dart:io';

import '../../core/download_service.dart';
import '../../core/jellyfin_client.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/syncplay.dart';
import '../../core/track_selection.dart';
import '../../core/localization.dart';
import '../widgets/subtitle_search_dialog.dart';
import '../widgets/syncplay_dialog.dart';
import '../widgets/track_picker.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.item,
    this.mediaSourceId,
    this.audioIndex,
    this.subtitleIndex,
    this.startTicks,
    this.offlineTask,
  });

  final BaseItem item;
  final String? mediaSourceId;

  /// null = choose automatically (server defaults + preferences + memory).
  final int? audioIndex;
  final int? subtitleIndex;
  final int? startTicks;
  final DownloadTask? offlineTask;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final Player _player = Player(configuration: const PlayerConfiguration(title: 'Finora'));
  late final VideoController _video = VideoController(
    _player,
    configuration: const VideoControllerConfiguration(
      enableHardwareAcceleration: true,
      hwdec: 'auto-safe',
      androidAttachSurfaceAfterVideoParameters: false,
    ),
  );
  late final JellyfinClient _api = ref.read(apiProvider);
  final _focus = FocusNode(debugLabel: 'PlayerBackground');
  final _playPauseFocusNode = FocusNode(debugLabel: 'PlayPauseButton');
  final _rewindFocusNode = FocusNode(debugLabel: 'RewindButton');
  final _forwardFocusNode = FocusNode(debugLabel: 'ForwardButton');
  final _backFocusNode = FocusNode(debugLabel: 'BackButton');
  final _syncPlayFocusNode = FocusNode(debugLabel: 'SyncPlayButton');
  final _chaptersFocusNode = FocusNode(debugLabel: 'ChaptersButton');
  final _subtitleFocusNode = FocusNode(debugLabel: 'SubtitleButton');
  final _nextEpFocusNode = FocusNode(debugLabel: 'NextEpButton');
  final _skipIntroFocusNode = FocusNode(debugLabel: 'SkipIntroButton');
  final _scrubberFocusNode = FocusNode(debugLabel: 'ScrubberFocusNode');
  final _settingsFocusNode = FocusNode(debugLabel: 'SettingsButton');
  bool _showStatsForNerds = false;
  bool _isSheetOpen = false;
  final List<StreamSubscription> _subs = [];
  ProviderSubscription<SyncPlayState>? _syncPlaySub;
  SyncPlayCommand? _lastHandledCommand;
  bool _isSyncActing = false;

  BaseItem get item => _current;
  late BaseItem _current = widget.item;

  MediaSource? _src;
  String? _playSessionId;
  bool _transcoding = false;
  int? _audio;
  int _sub = -1;
  String? _error;
  bool _loading = true;

  bool _controlsVisible = true;
  Timer? _hideTimer;
  Timer? _progressTimer;
  Timer? _syncDriftTimer;
  Timer? _clockTimer;

  int? _seekDelta;
  Timer? _seekDeltaTimer;

  bool _isScrubbing = false;
  Duration? _scrubPos;
  Timer? _remoteScrubDebounce;

  List<MediaSegment> _segments = [];
  MediaSegment? _activeSegment;
  Timer? _skipButtonFadeTimer;
  bool _skipButtonVisible = true;
  BaseItem? _nextEpisode;
  int? _countdown;
  Timer? _countdownTimer;
  bool _countdownCancelled = false;

  Duration _pos = Duration.zero;
  Duration _lastValidPos = Duration.zero;
  Duration _dur = Duration.zero;
  bool _playing = false;
  bool _buffering = true;
  bool _exiting = false;
  bool _isGuest = false;
  double _playbackSpeed = 1.0;
  double _subtitleDelaySec = 0.0;
  BoxFit _videoFit = BoxFit.contain;
  DateTime? _sleepEndTime;
  bool _sleepEndOfItem = false;
  bool _touchLocked = false;
  bool _showLockedHint = false;
  Timer? _lockedHintTimer;
  bool _holding2xSpeed = false;

  static const _playerUtilsChannel = MethodChannel('davvarn.finora/player_utils');
  double _playerVolume = 100.0;
  double _screenBrightness = 0.6;
  String? _gestureKind; // 'brightness' | 'volume'
  double _gestureValue = 0.0;
  Timer? _gestureTimer;

  int get _currentPositionTicks {
    final pos = _pos > Duration.zero ? _pos : _lastValidPos;
    return pos.inMicroseconds * 10;
  }

  @override
  void initState() {
    super.initState();
    _isGuest = ref.read(sessionProvider).isGuest;
    _lastValidPos = Duration(microseconds: (widget.startTicks ?? 0) ~/ 10);
    HardwareKeyboard.instance.addHandler(_handleGlobalKey);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!ref.read(appEnvProvider).isTv) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    }
    _syncPlaySub = ref.listenManual<SyncPlayState>(syncPlayProvider, (prev, next) {
      final cmd = next.lastCommand;
      if (cmd != null && cmd.id != _lastHandledCommand?.id) {
        _lastHandledCommand = cmd;
        _handleSyncPlayCommand(cmd);
      }
      final groupItemId = next.activeGroup?.playingItemId;
      if (groupItemId != null &&
          groupItemId.isNotEmpty &&
          groupItemId != item.id &&
          groupItemId != prev?.activeGroup?.playingItemId) {
        _switchToSyncPlayItem(groupItemId);
      }
    });
    _subs.addAll([
      _player.stream.position.listen((p) {
        _pos = p;
        if (p > Duration.zero && !_exiting) {
          _lastValidPos = p;
        }
        _onPosition(p);
        if (mounted) setState(() {});
      }),
      _player.stream.duration.listen((d) => setState(() => _dur = d)),
      _player.stream.playing.listen((p) {
        setState(() => _playing = p);
        _report('/Progress');
      }),
      _player.stream.buffering.listen((b) {
        setState(() => _buffering = b);
        final sp = ref.read(syncPlayProvider);
        if (sp.isInGroup && !_isSyncActing) {
          if (b) {
            ref.read(syncPlayProvider.notifier).sendBuffering(item.id, _pos, _playing);
          } else {
            ref.read(syncPlayProvider.notifier).sendReady(_pos, _playing, itemId: item.id);
          }
        }
      }),
      _player.stream.completed.listen((c) {
        if (c) _onCompleted();
      }),
      _player.stream.error.listen((e) => debugPrint('mpv: $e')),
    ]);

    // Drift correction and ping timer for SyncPlay
    _syncDriftTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      final sp = ref.read(syncPlayProvider);
      if (!sp.isInGroup || _isSyncActing || _buffering) return;

      ref.read(syncPlayProvider.notifier).sendPing();

      final ag = sp.activeGroup;
      if (ag == null) return;

      if (ag.state.toLowerCase() == 'paused' && _playing) {
        _isSyncActing = true;
        _player.pause();
        _isSyncActing = false;
        if (ag.positionTicks != null) {
          final target = Duration(microseconds: ag.positionTicks! ~/ 10);
          if ((_pos - target).abs() > const Duration(seconds: 2)) {
            _player.seek(target);
          }
        }
      }
    });

    _scrubberFocusNode.addListener(_onScrubberFocusChange);
    _start(
      sourceId: widget.mediaSourceId,
      audio: widget.audioIndex,
      sub: widget.subtitleIndex,
      start: Duration(microseconds: (widget.startTicks ?? 0) ~/ 10),
      auto: widget.audioIndex == null && widget.subtitleIndex == null,
    );
    _scheduleHide();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_sleepEndTime != null && DateTime.now().isAfter(_sleepEndTime!)) {
        _sleepEndTime = null;
        _stopAndExit();
        return;
      }
      if (!_playing || _controlsVisible || _sleepEndTime != null) {
        setState(() {});
      }
    });
  }

  void _handleSyncPlayCommand(SyncPlayCommand cmd) {
    if (!mounted) return;

    // If watch party explicitly switched to another media item
    final targetMediaId = cmd.mediaItemId;
    if (targetMediaId != null &&
        targetMediaId.isNotEmpty &&
        targetMediaId != item.id) {
      _switchToSyncPlayItem(targetMediaId, startTicks: cmd.positionTicks);
      return;
    }

    switch (cmd.command) {
      case 'Pause':
        if (cmd.positionTicks != null) {
          final target = Duration(microseconds: cmd.positionTicks! ~/ 10);
          if ((_pos - target).abs() > const Duration(milliseconds: 1500)) {
            _isSyncActing = true;
            _player.seek(target);
            _isSyncActing = false;
          }
        }
        if (_playing) {
          _isSyncActing = true;
          _player.pause();
          _isSyncActing = false;
        }
        break;
      case 'Play':
      case 'Unpause':
        if (cmd.positionTicks != null) {
          final elapsed = DateTime.now().toUtc().difference(cmd.when.toUtc());
          var ticks = cmd.positionTicks!;
          if (!elapsed.isNegative && elapsed.inSeconds < 30) {
            ticks += elapsed.inMicroseconds * 10;
          }
          final target = Duration(microseconds: ticks ~/ 10);
          if ((_pos - target).abs() > const Duration(milliseconds: 1500)) {
            _isSyncActing = true;
            _player.seek(target);
            _isSyncActing = false;
          }
        }
        if (!_playing) {
          _isSyncActing = true;
          _player.play();
          _isSyncActing = false;
        }
        break;
      case 'Seek':
        if (cmd.positionTicks != null) {
          final target = Duration(microseconds: cmd.positionTicks! ~/ 10);
          if ((_pos - target).abs() > const Duration(milliseconds: 1000)) {
            _isSyncActing = true;
            _player.seek(target);
            _isSyncActing = false;
          }
        }
        break;
      case 'Stop':
        _isSyncActing = true;
        _player.pause();
        _isSyncActing = false;
        break;
    }
  }

  Future<void> _switchToSyncPlayItem(String itemId, {int? startTicks}) async {
    try {
      final newItem = await _api.item(itemId);
      if (!mounted) return;
      setState(() {
        _current = newItem;
        _nextEpisode = null;
        _countdown = null;
        _countdownCancelled = false;
        _segments = [];
        _activeSegment = null;
        _pos = Duration.zero;
      });
      final start = startTicks != null && startTicks > 0
          ? Duration(microseconds: startTicks ~/ 10)
          : Duration.zero;
      await _start(start: start, auto: true);
    } catch (e) {
      debugPrint('Failed to switch to SyncPlay item $itemId: $e');
    }
  }

  // ------------------------------------------------------------------ Loading

  int? get _maxBitrate {
    final mbps = ref.read(effectivePlaybackProvider).maxStreamingBitrateMbps;
    return mbps <= 0 ? null : mbps * 1000000;
  }

  Future<void> _start({String? sourceId, int? audio, int? sub, Duration start = Duration.zero, bool auto = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (widget.offlineTask != null) {
        final task = widget.offlineTask!;
        _src = task.mediaSource ?? (item.mediaSources.isNotEmpty ? item.mediaSources.first : null);
        try {
          await _player.open(Media(task.videoPath, start: start), play: true);
          if (task.subtitles.isNotEmpty) {
            for (final s in task.subtitles) {
              try {
                final subUri = Uri.file(s.path).toString();
                await _player.setSubtitleTrack(SubtitleTrack.uri(
                  subUri,
                  title: s.title ?? s.language ?? 'Subtitle',
                  language: s.language,
                ));
              } catch (e) {
                debugPrint('Failed to load offline subtitle track: $e');
              }
            }
          }
        } catch (e) {
          _error = 'Offline playback failed: $e';
        }
        if (mounted) setState(() => _loading = false);
        return;
      }

      // 1. Resolve Series or Season to an episode if needed
      if (_current.isSeries) {
        final next = (await _api.nextUp(seriesId: _current.id, limit: 1)).firstOrNull ??
            (await _api.episodes(_current.id)).firstOrNull;
        if (next != null) _current = next;
      } else if (_current.isSeason) {
        final eps = await _api.episodes(_current.seriesId ?? _current.parentId ?? _current.id, seasonId: _current.id);
        if (eps.isNotEmpty) _current = eps.first;
      }

      try {
        final fullItem = await _api.item(_current.id);
        _current = fullItem;
      } catch (_) {}

      if (!_current.isPlayable && !_current.isEpisode && !_current.isMovie) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = 'Item is not playable';
          });
        }
        return;
      }

      final ticks = start.inMicroseconds * 10;
      PlaybackInfo info;
      try {
        info = await _api.playbackInfo(item.id,
            mediaSourceId: sourceId,
            audioStreamIndex: audio,
            subtitleStreamIndex: sub,
            startTimeTicks: ticks,
            maxBitrate: _maxBitrate);
      } on DioException catch (dioErr) {
        debugPrint('PlaybackInfo initial call failed: ${dioErr.message} (status: ${dioErr.response?.statusCode}). Retrying with fallback...');
        try {
          info = await _api.playbackInfo(item.id);
        } catch (_) {
          if (item.mediaSources.isNotEmpty) {
            info = PlaybackInfo('', item.mediaSources);
          } else {
            rethrow;
          }
        }
      }
      var src = info.mediaSources.firstWhere((s) => s.id == sourceId, orElse: () => info.mediaSources.first);

      if (auto) {
        final mem = ref.read(trackMemoryProvider).get(trackMemoryKey(item));
        final c = chooseTracks(src, ref.read(effectivePlaybackProvider), memory: mem);
        audio = c.audioIndex;
        sub = c.subtitleIndex;
        // Ask again so the server can decide whether the chosen tracks need transcoding.
        try {
          info = await _api.playbackInfo(item.id,
              mediaSourceId: src.id,
              audioStreamIndex: audio,
              subtitleStreamIndex: sub,
              startTimeTicks: ticks,
              maxBitrate: _maxBitrate);
          src = info.mediaSources.firstWhere((s) => s.id == src.id, orElse: () => info.mediaSources.first);
        } catch (_) {}
      }

      _src = src;
      _playSessionId = info.playSessionId;
      _audio = audio ?? src.defaultAudioStreamIndex;
      _sub = sub ?? src.defaultSubtitleStreamIndex ?? -1;
      _transcoding = !(src.supportsDirectPlay || src.supportsDirectStream) && src.transcodingUrl != null;

      final sp = ref.read(syncPlayProvider);
      if (sp.isInGroup) {
        if (sp.activeGroup?.playingItemId != item.id) {
          try {
            await ref.read(syncPlayProvider.notifier).setPlaylistItem(item.id, start: start);
          } catch (_) {}
        }
        ref.read(syncPlayProvider.notifier).sendBuffering(item.id, start, false);
      }

      final url = _transcoding ? _api.absolute(src.transcodingUrl!) : _api.directStreamUrl(item.id, src, info.playSessionId);
      await _player.open(
        Media(url, httpHeaders: _api.isDemoMode ? null : _api.authHeaders, start: start),
        play: true,
      );
      if (sp.isInGroup) {
        ref.read(syncPlayProvider.notifier).sendReady(start, true, itemId: item.id);
        ref.read(syncPlayProvider.notifier).sendPlay();
      }
      await _applyTracks();
      _report('');
      _progressTimer?.cancel();
      _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) => _report('/Progress'));
      final segs = List<MediaSegment>.from(await _api.mediaSegments(item.id));
      if (!segs.any((s) => s.type == 'Intro')) {
        for (var i = 0; i < _current.chapters.length; i++) {
          final ch = _current.chapters[i];
          final name = ch.name.toLowerCase();
          if (name.contains('intro') || name.contains('opening') || name == 'op') {
            final start = ch.startPosition;
            final end = (i + 1 < _current.chapters.length)
                ? _current.chapters[i + 1].startPosition
                : start + const Duration(seconds: 90);
            segs.add(MediaSegment('Intro', start, end));
            break;
          }
        }
      }
      if (mounted) {
        setState(() => _segments = segs);
        _onPosition(_pos);
      }
      _loadNextEpisode();
    } catch (e) {
      if (e is DioException) {
        final code = e.response?.statusCode;
        _error = 'Playback failed: Server returned ${code != null ? 'HTTP $code' : 'network error'}.';
      } else {
        _error = 'Playback failed: $e';
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Waits for mpv to expose the container's tracks, then maps the chosen
  /// Jellyfin stream indices onto mpv tracks.
  Future<void> _applyTracks() async {
    final src = _src!;
    Tracks tracks = _player.state.tracks;
    bool ready(Tracks t) => t.video.length > 2 || t.audio.length > 2;
    if (!ready(tracks)) {
      try {
        tracks = await _player.stream.tracks.firstWhere(ready).timeout(const Duration(seconds: 8));
      } catch (_) {
        tracks = _player.state.tracks;
      }
    }
    List<T> real<T>(List<T> l) =>
        l.where((t) => (t as dynamic).id != 'auto' && (t as dynamic).id != 'no' && (t as dynamic).uri != true).toList();

    // ---- audio (in direct play mpv sees all audio tracks in container order)
    if (!_transcoding && _audio != null) {
      final embedded = src.audioStreams.where((s) => !s.isExternal).toList();
      final k = embedded.indexWhere((s) => s.index == _audio);
      final mpvAudio = real(tracks.audio);
      if (k >= 0 && k < mpvAudio.length) await _player.setAudioTrack(mpvAudio[k]);
    }

    // ---- subtitles
    if (_sub < 0) {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    final stream = src.subtitleStreams.where((s) => s.index == _sub).firstOrNull;
    if (stream == null) {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      return;
    }
    final external = stream.isExternal || stream.deliveryMethod == 'External';
    if (external) {
      var subUri = _api.subtitleUrl(item.id, src.id, stream);
      if (_api.isDemoMode) {
        try {
          final langCode = (stream.language ?? 'sub').toLowerCase();
          final isSv = langCode.startsWith('sv') || langCode.startsWith('swe');
          final vttFile = File('${Directory.systemTemp.path}/finora_demo_${item.id}_${stream.index}.vtt');
          final vttBody = isSv
              ? 'WEBVTT\n\n00:00:01.000 --> 00:00:10.000\n[Finora Demoläge · ${stream.label}]\n\n00:00:10.500 --> 00:00:35.000\nLive-synkad undertext visas direkt i videospelaren.\n'
              : 'WEBVTT\n\n00:00:01.000 --> 00:00:10.000\n[Finora Demo Mode · ${stream.label}]\n\n00:00:10.500 --> 00:00:35.000\nLive-synced subtitle rendering inside the player.\n';
          await vttFile.writeAsString(vttBody);
          subUri = vttFile.uri.toString();
        } catch (_) {}
      }
      await _player.setSubtitleTrack(SubtitleTrack.uri(
        subUri,
        title: stream.label,
        language: stream.language,
      ));
    } else if (_transcoding) {
      // Burned in by the server (Encode) – nothing to select client-side.
      await _player.setSubtitleTrack(SubtitleTrack.no());
    } else {
      final embedded = src.subtitleStreams.where((s) => !s.isExternal).toList();
      final k = embedded.indexWhere((s) => s.index == _sub);
      final mpvSubs = real(tracks.subtitle);
      if (k >= 0 && k < mpvSubs.length) {
        await _player.setSubtitleTrack(mpvSubs[k]);
      }
    }
  }

  /// Switching to an image-based subtitle in direct play, or changing anything
  /// while transcoding, requires a new stream from the server.
  bool _needsRestartFor({int? audio, int? sub}) {
    if (_transcoding) return true;
    if (sub != null && sub >= 0) {
      final s = _src!.subtitleStreams.where((x) => x.index == sub).firstOrNull;
      if (s != null && !s.isTextSubtitleStream && !s.isExternal) return true;
    }
    return false;
  }

  Future<void> _changeTracks({int? audio, int? sub}) async {
    final newAudio = audio ?? _audio;
    final newSub = sub ?? _sub;
    ref.read(trackMemoryProvider).remember(item, _src!, newAudio, newSub);
    if (_needsRestartFor(audio: audio, sub: sub)) {
      final at = _pos;
      await _report('/Stopped');
      if (_playSessionId != null) await _api.stopTranscode(_playSessionId!);
      await _start(sourceId: _src!.id, audio: newAudio, sub: newSub, start: at);
    } else {
      _audio = newAudio;
      _sub = newSub;
      await _applyTracks();
      _report('/Progress');
    }
    setState(() {});
  }

  // ------------------------------------------------------------------ Reporting

  Future<void> _report(String endpoint, {int? positionTicks, bool? forcePaused}) async {
    final ticks = positionTicks ?? _currentPositionTicks;
    if (widget.offlineTask != null) {
      try {
        ref.read(downloadsProvider.notifier).updatePosition(widget.offlineTask!.itemId, ticks);
      } catch (_) {}
      return;
    }
    if (_src == null || _playSessionId == null || _isGuest) return;
    try {
      await _api.reportPlayback(endpoint, {
        'ItemId': item.id,
        'MediaSourceId': _src!.id,
        'PlaySessionId': _playSessionId,
        'PositionTicks': ticks,
        'IsPaused': forcePaused ?? !_playing,
        'CanSeek': true,
        'PlayMethod': _transcoding ? 'Transcode' : 'DirectPlay',
        'AudioStreamIndex': _audio,
        'SubtitleStreamIndex': _sub,
      });
    } catch (e) {
      debugPrint('Playback report ($endpoint) failed: $e');
    }
  }

  // ------------------------------------------------------------------ Segments / next episode

  void _skipActiveSegment() {
    final seg = _activeSegment;
    if (seg == null) return;
    final sp = ref.read(syncPlayProvider);
    if (sp.isInGroup && !_isSyncActing) {
      ref.read(syncPlayProvider.notifier).sendSeek(seg.end);
    }
    _player.seek(seg.end);
    _skipButtonFadeTimer?.cancel();
    setState(() {
      _skipButtonVisible = false;
      _activeSegment = null;
    });
    if (_controlsVisible) {
      _playPauseFocusNode.requestFocus();
    } else {
      _focus.requestFocus();
    }
  }

  void _onPosition(Duration p) {
    final seg = _segments
        .where((s) => p >= s.start && p < s.end - const Duration(seconds: 1) && s.type != 'Unknown')
        .firstOrNull;
    if (seg?.type != _activeSegment?.type || seg?.start != _activeSegment?.start) {
      final isNewValidSkip = seg != null &&
          (seg.type == 'Intro' || seg.type == 'Recap' || seg.type == 'Preview') &&
          ref.read(effectivePlaybackProvider).showSkipIntro;

      setState(() {
        _activeSegment = seg;
        _skipButtonVisible = true;
      });
      _skipButtonFadeTimer?.cancel();
      if (seg != null) {
        // Auto-select and focus immediately so the user can just press OK/Select on the TV remote
        if (isNewValidSkip) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _activeSegment != null && _skipIntroFocusNode.canRequestFocus) {
              _skipIntroFocusNode.requestFocus();
            }
          });
        }
        _skipButtonFadeTimer = Timer(const Duration(seconds: 9), () {
          if (mounted) {
            setState(() => _skipButtonVisible = false);
            if (_skipIntroFocusNode.hasFocus) {
              if (_controlsVisible) {
                _playPauseFocusNode.requestFocus();
              } else {
                _focus.requestFocus();
              }
            }
          }
        });
      }
    }
    final cfg = ref.read(effectivePlaybackProvider);
    // Start the "next episode" countdown during the credits (unless sleep-at-end is active).
    if (!_sleepEndOfItem &&
        _nextEpisode != null &&
        cfg.autoPlayNextEpisode &&
        !_countdownCancelled &&
        _countdown == null &&
        _dur > Duration.zero) {
      final outro = _segments.where((s) => s.type == 'Outro').firstOrNull;
      final creditsAt = outro?.start ?? _dur - const Duration(seconds: 25);
      if (p >= creditsAt && p < _dur) _startCountdown(cfg.nextEpisodeCountdownSeconds);
    }
  }

  Future<void> _loadNextEpisode() async {
    if (!item.isEpisode || item.seriesId == null) return;
    try {
      final eps = await _api.episodes(item.seriesId!);
      final i = eps.indexWhere((e) => e.id == item.id);
      if (i >= 0 && i + 1 < eps.length) setState(() => _nextEpisode = eps[i + 1]);
    } catch (_) {}
  }

  void _startCountdown(int seconds) {
    setState(() => _countdown = seconds);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_countdown! <= 1) {
        t.cancel();
        _playNext();
      } else {
        setState(() => _countdown = _countdown! - 1);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    setState(() {
      _countdown = null;
      _countdownCancelled = true;
    });
  }

  Future<void> _playNext() async {
    final next = _nextEpisode;
    if (next == null) return;
    _countdownTimer?.cancel();
    await _report('/Stopped', positionTicks: _currentPositionTicks, forcePaused: true);
    if (_transcoding && _playSessionId != null) await _api.stopTranscode(_playSessionId!);
    setState(() {
      _current = next;
      _nextEpisode = null;
      _countdown = null;
      _countdownCancelled = false;
      _segments = [];
      _activeSegment = null;
      _pos = Duration.zero;
      _lastValidPos = Duration.zero;
    });
    await _start(auto: true);
  }

  bool _shouldAutoMarkWatched({bool completed = false}) {
    if (completed) return true;
    if (_dur <= Duration.zero) return false;
    final remaining = _dur - _pos;
    final frac = _pos.inMilliseconds / _dur.inMilliseconds;
    // Mark as watched when exiting during end credits:
    // - <= 3 minutes remaining and >= 88% watched (movies / standard episodes)
    // - <= 45 seconds remaining and >= 80% watched (shorter clips / mini-episodes)
    if (remaining <= const Duration(minutes: 3) && frac >= 0.88) return true;
    if (remaining <= const Duration(seconds: 45) && frac >= 0.80) return true;
    return false;
  }

  Future<void> _stopAndExit({bool completed = false}) async {
    if (_exiting) return;
    _exiting = true;
    _progressTimer?.cancel();
    _hideTimer?.cancel();
    final markWatched = _shouldAutoMarkWatched(completed: completed);
    final finalTicks = markWatched && _dur > Duration.zero
        ? (_dur.inMicroseconds * 10)
        : _currentPositionTicks;
    try {
      await _player.pause();
    } catch (_) {}
    await _report('/Progress', positionTicks: finalTicks, forcePaused: true);
    await _report('/Stopped', positionTicks: finalTicks, forcePaused: true);
    if (markWatched && widget.offlineTask == null && !_isGuest) {
      try {
        await _api.setPlayed(item.id, true);
      } catch (_) {}
    }
    try {
      ref.read(dataVersionProvider.notifier).increment();
    } catch (_) {}
    try {
      await _player.stop();
    } catch (_) {}
    if (mounted) {
      Navigator.of(context).pop(finalTicks);
    }
  }

  void _onCompleted() {
    if (!_sleepEndOfItem &&
        _nextEpisode != null &&
        ref.read(effectivePlaybackProvider).autoPlayNextEpisode &&
        !_countdownCancelled) {
      _playNext();
    } else {
      _stopAndExit(completed: true);
    }
  }

  // ------------------------------------------------------------------ Controls

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing) _hideControls();
    });
  }

  void _togglePlayPause() {
    final sp = ref.read(syncPlayProvider);
    if (_playing) {
      if (sp.isInGroup && !_isSyncActing) {
        ref.read(syncPlayProvider.notifier).sendPause();
      }
      _player.pause();
      _showControls();
    } else {
      if (sp.isInGroup && !_isSyncActing) {
        ref.read(syncPlayProvider.notifier).sendPlay();
      }
      _player.play();
      _showControls();
      _scheduleHide();
    }
  }

  void _onScrubberFocusChange() {
    if (mounted) setState(() {});
  }

  void _showControls({bool forceRefocus = false}) {
    final wasVisible = _controlsVisible;
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controlsVisible && !_isSheetOpen) {
        final focused = FocusManager.instance.primaryFocus;
        final hasControlFocus = focused != null &&
            focused != _focus &&
            (_isNonPlayAction(focused) || focused == _playPauseFocusNode);
        if (!wasVisible || forceRefocus || !hasControlFocus) {
          _playPauseFocusNode.requestFocus();
        }
      }
    });
    _scheduleHide();
  }

  void _hideControls() {
    if (_controlsVisible) {
      setState(() => _controlsVisible = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_controlsVisible) {
          _focus.requestFocus();
        }
      });
    }
    _hideTimer?.cancel();
  }

  void _seekBy(int seconds) {
    final t = _pos + Duration(seconds: seconds);
    final clamped = t < Duration.zero ? Duration.zero : (t > _dur ? _dur : t);
    final sp = ref.read(syncPlayProvider);
    if (sp.isInGroup && !_isSyncActing) {
      ref.read(syncPlayProvider.notifier).sendSeek(clamped);
    }
    _player.seek(clamped);
    setState(() {
      _seekDelta = (_seekDelta ?? 0) + seconds;
    });
    _seekDeltaTimer?.cancel();
    _seekDeltaTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _seekDelta = null);
    });
    _showControls();
  }

  bool _isNonPlayAction(FocusNode node) {
    return node == _backFocusNode ||
        node == _rewindFocusNode ||
        node == _forwardFocusNode ||
        node == _syncPlayFocusNode ||
        node == _chaptersFocusNode ||
        node == _subtitleFocusNode ||
        node == _nextEpFocusNode ||
        node == _skipIntroFocusNode ||
        node == _settingsFocusNode ||
        node == _scrubberFocusNode;
  }

  ChapterInfo? _findChapter(Duration pos) {
    if (_current.chapters.isEmpty) return null;
    final ticks = pos.inMicroseconds * 10;
    ChapterInfo? match;
    for (final ch in _current.chapters) {
      if (ch.startPositionTicks <= ticks) {
        match = ch;
      } else {
        break;
      }
    }
    return match;
  }

  int _scrubRepeatCount = 0;
  Timer? _scrubResetTimer;

  void _scrubTimelineBy(int direction) {
    _showControls();
    _scrubResetTimer?.cancel();
    _scrubResetTimer = Timer(const Duration(milliseconds: 600), () {
      _scrubRepeatCount = 0;
    });
    _scrubRepeatCount++;
    int stepSeconds = 5;
    if (_scrubRepeatCount > 15) {
      stepSeconds = 30;
    } else if (_scrubRepeatCount > 6) {
      stepSeconds = 15;
    } else if (_scrubRepeatCount > 2) {
      stepSeconds = 10;
    }
    final seconds = direction > 0 ? stepSeconds : -stepSeconds;

    final base = _isScrubbing && _scrubPos != null ? _scrubPos! : _pos;
    final maxMs = _dur.inMilliseconds;
    if (maxMs <= 0) return;
    final targetMs = (base.inMilliseconds + seconds * 1000).clamp(0, maxMs);
    final target = Duration(milliseconds: targetMs);

    setState(() {
      _isScrubbing = true;
      _scrubPos = target;
    });

    _remoteScrubDebounce?.cancel();
    _remoteScrubDebounce = Timer(const Duration(milliseconds: 1200), () {
      if (mounted && _isScrubbing) {
        _commitScrub();
      }
    });
  }

  void _commitScrub() {
    _remoteScrubDebounce?.cancel();
    if (_scrubPos != null) {
      final target = _scrubPos!;
      setState(() {
        _isScrubbing = false;
        _scrubPos = null;
      });
      _performSeek(target);
    } else {
      setState(() => _isScrubbing = false);
    }
  }

  void _performSeek(Duration target) {
    final spGroup = ref.read(syncPlayProvider);
    if (spGroup.isInGroup && !_isSyncActing) {
      ref.read(syncPlayProvider.notifier).sendSeek(target);
    }
    _player.seek(target);
    _showControls();
  }

  Widget _buildMiniatureImage(Duration pos, double width, double height) {
    if (widget.offlineTask?.posterPath != null) {
      final file = File(widget.offlineTask!.posterPath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          width: width,
          height: height,
        );
      }
    }

    final client = ref.watch(clientProvider);
    if (client == null) {
      return Container(
        color: const Color(0xFF14141E),
        alignment: Alignment.center,
        child: const Icon(Icons.movie_outlined, color: Colors.white38, size: 28),
      );
    }

    final ch = _findChapter(pos);
    String? url;
    if (ch != null && (ch.imageTag != null || _current.chapters.isNotEmpty)) {
      url = client.chapterImageUrl(_current.id, ch.index, tag: ch.imageTag, maxWidth: 360);
    } else if (_current.backdropTags.isNotEmpty) {
      url = client.imageUrl(_current.id, 'Backdrop', tag: _current.backdropTags.first, maxWidth: 360);
    } else if (_current.imageTags.containsKey('Primary')) {
      url = client.imageUrl(_current.id, 'Primary', tag: _current.imageTags['Primary'], maxWidth: 360);
    }

    if (url == null || url.isEmpty) {
      return Container(
        color: const Color(0xFF14141E),
        alignment: Alignment.center,
        child: const Icon(Icons.movie_outlined, color: Colors.white38, size: 28),
      );
    }

    return Image.network(
      url,
      fit: BoxFit.cover,
      width: width,
      height: height,
      errorBuilder: (context, error, stackTrace) {
        final fallbackUrl = _current.backdropTags.isNotEmpty
            ? client.imageUrl(_current.id, 'Backdrop', tag: _current.backdropTags.first, maxWidth: 360)
            : (_current.imageTags.containsKey('Primary')
                ? client.imageUrl(_current.id, 'Primary', tag: _current.imageTags['Primary'], maxWidth: 360)
                : null);
        if (fallbackUrl != null && fallbackUrl != url) {
          return Image.network(
            fallbackUrl,
            fit: BoxFit.cover,
            width: width,
            height: height,
            errorBuilder: (c, e, s) => Container(
              color: const Color(0xFF14141E),
              alignment: Alignment.center,
              child: const Icon(Icons.movie_outlined, color: Colors.white38, size: 28),
            ),
          );
        }
        return Container(
          color: const Color(0xFF14141E),
          alignment: Alignment.center,
          child: const Icon(Icons.movie_outlined, color: Colors.white38, size: 28),
        );
      },
    );
  }

  bool _handleGlobalKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final k = event.logicalKey;

    if (_isSheetOpen) return false;

    // Dedicated media keys & controller start
    if (k == LogicalKeyboardKey.mediaPlayPause ||
        k == LogicalKeyboardKey.space ||
        k == LogicalKeyboardKey.gameButtonStart) {
      _togglePlayPause();
      return true;
    }
    if (k == LogicalKeyboardKey.mediaPause) {
      final sp = ref.read(syncPlayProvider);
      if (sp.isInGroup && !_isSyncActing) {
        ref.read(syncPlayProvider.notifier).sendPause();
      }
      _player.pause();
      _showControls();
      return true;
    }
    if (k == LogicalKeyboardKey.mediaPlay) {
      final sp = ref.read(syncPlayProvider);
      if (sp.isInGroup && !_isSyncActing) {
        ref.read(syncPlayProvider.notifier).sendPlay();
      }
      _player.play();
      _showControls();
      _scheduleHide();
      return true;
    }

    // When controls are hidden: any middle/action button on remote or controller
    // ALWAYS toggles play/pause!
    if (!_controlsVisible) {
      if (k == LogicalKeyboardKey.select ||
          k == LogicalKeyboardKey.enter ||
          k == LogicalKeyboardKey.numpadEnter ||
          k == LogicalKeyboardKey.gameButtonA ||
          k == LogicalKeyboardKey.gameButtonSelect ||
          k == LogicalKeyboardKey.gameButtonMode) {
        _togglePlayPause();
        return true;
      }
    }
    return false;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (_isSheetOpen) return KeyEventResult.ignored;
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;

    // 1. Dedicated media keys on TV remotes & spacebar
    if (k == LogicalKeyboardKey.mediaPlayPause ||
        k == LogicalKeyboardKey.mediaPlay ||
        k == LogicalKeyboardKey.mediaPause ||
        k == LogicalKeyboardKey.space) {
      if (k == LogicalKeyboardKey.mediaPause) {
        _player.pause();
      } else if (k == LogicalKeyboardKey.mediaPlay) {
        _player.play();
      } else {
        _player.playOrPause();
      }
      _showControls();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaStop) {
      _stopAndExit();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaFastForward) {
      _seekBy(30);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaRewind) {
      _seekBy(-10);
      return KeyEventResult.handled;
    }

    // 2. Middle button / Controller A / Select / Enter / Mode
    final isMiddleButton = k == LogicalKeyboardKey.select ||
        k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.gameButtonA ||
        k == LogicalKeyboardKey.gameButtonSelect ||
        k == LogicalKeyboardKey.gameButtonMode;

    final isSkipButtonActive = _skipButtonVisible &&
        _activeSegment != null &&
        (_activeSegment!.type == 'Intro' || _activeSegment!.type == 'Recap' || _activeSegment!.type == 'Preview') &&
        ref.read(effectivePlaybackProvider).showSkipIntro;

    if (isMiddleButton) {
      // 1. If Skip Intro button is focused OR active, skip immediately!
      if (_skipIntroFocusNode.hasFocus || (isSkipButtonActive && !_controlsVisible)) {
        _skipActiveSegment();
        return KeyEventResult.handled;
      }

      if (!_controlsVisible) {
        _togglePlayPause();
        return KeyEventResult.handled;
      }

      // If controls are visible: check currently focused element
      final focused = FocusManager.instance.primaryFocus;
      if (_scrubberFocusNode.hasFocus && _isScrubbing && _scrubPos != null) {
        _commitScrub();
        return KeyEventResult.handled;
      }

      final isOtherAction = focused != null &&
          focused != _focus &&
          focused != _playPauseFocusNode &&
          _isNonPlayAction(focused);

      if (isOtherAction) {
        return KeyEventResult.ignored; // Let the specific button handle it
      }

      // Otherwise, default to toggle play/pause!
      _togglePlayPause();
      return KeyEventResult.handled;
    }

    // Helper direction checks covering remote, keyboard, and controller navigation
    final isLeft = k == LogicalKeyboardKey.arrowLeft;
    final isRight = k == LogicalKeyboardKey.arrowRight;
    final isUp = k == LogicalKeyboardKey.arrowUp;
    final isDown = k == LogicalKeyboardKey.arrowDown;

    // 3. Navigation
    if (!_controlsVisible) {
      if (isRight) {
        _seekBy(10);
        return KeyEventResult.handled;
      }
      if (isLeft) {
        _seekBy(-10);
        return KeyEventResult.handled;
      }
      if (isUp || isDown) {
        _showControls(forceRefocus: true);
        return KeyEventResult.handled;
      }
    } else {
      _scheduleHide();

      // Escape / Back key
      if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
        if (_isScrubbing) {
          _commitScrub();
        }
        _hideControls();
        _report('/Progress');
        return KeyEventResult.handled;
      }

      // If focus is lost or on root background: recover immediately to play/pause
      final focused = FocusManager.instance.primaryFocus;
      final hasControlFocus = focused != null &&
          focused != _focus &&
          (_isNonPlayAction(focused) || focused == _playPauseFocusNode);

      if (!hasControlFocus && (isLeft || isRight || isUp || isDown)) {
        _playPauseFocusNode.requestFocus();
        return KeyEventResult.handled;
      }

      // Scrubber navigation
      if (_scrubberFocusNode.hasFocus) {
        if (isRight) {
          _scrubTimelineBy(1);
          return KeyEventResult.handled;
        }
        if (isLeft) {
          _scrubTimelineBy(-1);
          return KeyEventResult.handled;
        }
        if (isDown) {
          if (_isScrubbing) {
            _commitScrub();
          }
          _playPauseFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (isUp) {
          if (_isScrubbing) {
            _commitScrub();
          }
          _backFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
      }

      // Top Back button navigation
      if (_backFocusNode.hasFocus) {
        if (isDown) {
          _scrubberFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (isUp) {
          return KeyEventResult.handled;
        }
      }

      // Bottom Action Buttons: Up navigation -> Go to Scrubber
      if (isUp) {
        if (_rewindFocusNode.hasFocus ||
            _playPauseFocusNode.hasFocus ||
            _forwardFocusNode.hasFocus ||
            _nextEpFocusNode.hasFocus ||
            _chaptersFocusNode.hasFocus ||
            _subtitleFocusNode.hasFocus ||
            _syncPlayFocusNode.hasFocus ||
            _settingsFocusNode.hasFocus) {
          _scrubberFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
      }

      // Bottom Action Buttons: Down navigation -> Absorb (stay at bottom deck)
      if (isDown) {
        if (_rewindFocusNode.hasFocus ||
            _playPauseFocusNode.hasFocus ||
            _forwardFocusNode.hasFocus ||
            _nextEpFocusNode.hasFocus ||
            _chaptersFocusNode.hasFocus ||
            _subtitleFocusNode.hasFocus ||
            _syncPlayFocusNode.hasFocus ||
            _settingsFocusNode.hasFocus) {
          return KeyEventResult.handled;
        }
      }

      // Bottom Action Buttons: Right navigation -> Step across to the right
      if (isRight) {
        if (_rewindFocusNode.hasFocus) {
          _playPauseFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_playPauseFocusNode.hasFocus) {
          _forwardFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_forwardFocusNode.hasFocus) {
          if (_nextEpisode != null) {
            _nextEpFocusNode.requestFocus();
          } else if (_current.chapters.isNotEmpty) {
            _chaptersFocusNode.requestFocus();
          } else {
            _subtitleFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (_nextEpFocusNode.hasFocus) {
          if (_current.chapters.isNotEmpty) {
            _chaptersFocusNode.requestFocus();
          } else {
            _subtitleFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (_chaptersFocusNode.hasFocus) {
          _subtitleFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_subtitleFocusNode.hasFocus) {
          _syncPlayFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_syncPlayFocusNode.hasFocus) {
          _settingsFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_settingsFocusNode.hasFocus) {
          if (isSkipButtonActive) {
            _skipIntroFocusNode.requestFocus();
            return KeyEventResult.handled;
          }
          return KeyEventResult.handled;
        }
      }

      // Bottom Action Buttons: Left navigation -> Step backward to the left
      if (isLeft) {
        if (_settingsFocusNode.hasFocus) {
          _syncPlayFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_syncPlayFocusNode.hasFocus) {
          _subtitleFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_subtitleFocusNode.hasFocus) {
          if (_current.chapters.isNotEmpty) {
            _chaptersFocusNode.requestFocus();
          } else if (_nextEpisode != null) {
            _nextEpFocusNode.requestFocus();
          } else {
            _forwardFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (_chaptersFocusNode.hasFocus) {
          if (_nextEpisode != null) {
            _nextEpFocusNode.requestFocus();
          } else {
            _forwardFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (_nextEpFocusNode.hasFocus) {
          _forwardFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_forwardFocusNode.hasFocus) {
          _playPauseFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_playPauseFocusNode.hasFocus) {
          _rewindFocusNode.requestFocus();
          return KeyEventResult.handled;
        }
        if (_rewindFocusNode.hasFocus) {
          return KeyEventResult.handled;
        }
      }

      // Skip Intro button navigation
      if (_skipIntroFocusNode.hasFocus) {
        if (isDown || isLeft) {
          if (!_controlsVisible) {
            _showControls(forceRefocus: true);
          } else {
            _playPauseFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
        if (isUp) {
          if (!_controlsVisible) {
            _showControls(forceRefocus: true);
          } else {
            _backFocusNode.requestFocus();
          }
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  String? get _activeSubCode {
    if (_sub < 0 || _src == null) return null;
    final s = _src!.subtitleStreams.where((st) => st.index == _sub).firstOrNull;
    if (s == null) return null;
    return s.language?.toUpperCase() ?? s.title ?? 'SUB';
  }

  /// Re-fetches PlaybackInfo live from the Jellyfin server so `_src.subtitleStreams`
  /// always reflects external subtitles added or modified on the server.
  Future<MediaSource?> _refreshLiveMediaSource() async {
    if (widget.offlineTask != null) return _src;
    final curSrc = _src;
    if (curSrc == null) return null;
    try {
      final info = await _api.playbackInfo(
        item.id,
        mediaSourceId: curSrc.id,
        audioStreamIndex: _audio,
        subtitleStreamIndex: _sub >= 0 ? _sub : null,
        maxBitrate: _maxBitrate,
      );
      if (info.mediaSources.isNotEmpty) {
        final refreshed = info.mediaSources.firstWhere(
          (s) => s.id == curSrc.id,
          orElse: () => info.mediaSources.first,
        );
        if (mounted) {
          setState(() {
            _src = refreshed;
          });
        }
        return refreshed;
      }
    } catch (_) {}
    return _src;
  }

  Future<void> _openSubtitleSearchFromPlayer() async {
    if (widget.offlineTask != null) return;
    final wasPlaying = _playing;
    if (wasPlaying) {
      await _player.pause();
    }
    final beforeIndices = _src?.subtitleStreams.map((s) => s.index).toSet() ?? <int>{};
    try {
      if (!mounted) return;
      final downloaded = await SubtitleSearchDialog.show(context, item: item);
      if (downloaded != null && mounted) {
        MediaSource? freshSrc;
        for (final delayMs in [0, 450, 900, 1500]) {
          if (delayMs > 0) await Future.delayed(Duration(milliseconds: delayMs));
          freshSrc = await _refreshLiveMediaSource();
          if (freshSrc != null &&
              freshSrc.subtitleStreams.any((s) => !beforeIndices.contains(s.index))) {
            break;
          }
        }
        final activeSrc = freshSrc ?? _src;
        if (activeSrc != null && mounted) {
          final newSubIdx = findNewlyDownloadedSubtitleIndex(
            activeSrc.subtitleStreams,
            beforeIndices,
            downloadedLanguage: downloaded.threeLetterISOLanguageName,
          );
          if (newSubIdx != null) {
            await _changeTracks(sub: newSubIdx);
          }
        }
      }
    } finally {
      if (wasPlaying && mounted) {
        await _player.play();
      }
    }
  }

  Future<void> _openSubtitlePicker() async {
    if (_src == null) return;
    _hideTimer?.cancel();
    _isSheetOpen = true;
    bool openSearchAfterPop = false;
    try {
      final liveSrc = (await _refreshLiveMediaSource()) ?? _src;
      if (liveSrc == null || !mounted) return;
      final s = await pickSubtitle(
        context,
        liveSrc.subtitleStreams,
        _sub,
        onSearch: widget.offlineTask == null ? () => openSearchAfterPop = true : null,
        lang: ref.read(appLocaleProvider),
      );
      if (openSearchAfterPop && mounted) {
        await _openSubtitleSearchFromPlayer();
      } else if (s != null && s != _sub) {
        await _changeTracks(sub: s);
      }
    } finally {
      _isSheetOpen = false;
      if (mounted) {
        _showControls(forceRefocus: false);
        _subtitleFocusNode.requestFocus();
      }
    }
  }

  String _localizedChapterName(ChapterInfo ch) {
    final prefix = tr(ref, 'chapter_prefix');
    final raw = ch.name.trim();
    if (raw.isEmpty) return '$prefix ${ch.index + 1}';
    final m = RegExp(r'^chapter\s+(\d+)$', caseSensitive: false).firstMatch(raw);
    if (m != null) {
      return '$prefix ${m.group(1)}';
    }
    return raw;
  }

  Future<void> _openChaptersSheet() async {
    if (_current.chapters.isEmpty) return;
    _isSheetOpen = true;
    _hideTimer?.cancel();
    try {
      final currentCh = _findChapter(_pos);
      final client = ref.read(clientProvider);
      final chosenIdx = await showDialog<int>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.78),
        builder: (ctx) => _ChaptersGridDialog(
          title: tr(ref, 'chapters'),
          chapters: _current.chapters,
          currentIndex: currentCh?.index ?? 0,
          itemId: _current.id,
          client: client,
          nameResolver: _localizedChapterName,
        ),
      );
      if (chosenIdx != null && chosenIdx >= 0 && chosenIdx < _current.chapters.length) {
        _performSeek(_current.chapters[chosenIdx].startPosition);
      }
    } finally {
      _isSheetOpen = false;
      _scheduleHide();
      if (mounted && _controlsVisible) {
        _chaptersFocusNode.requestFocus();
      }
    }
  }

  Future<void> _openPlaybackSettingsSheet() async {
    final src = _src;
    if (src == null) return;
    _hideTimer?.cancel();
    _isSheetOpen = true;
    try {
      final lang = ref.read(appLocaleProvider);
      final isSv = lang == 'sv';
      final activeAudio = src.audioStreams.where((s) => s.index == _audio).firstOrNull;
      final subScale = ref.read(localSettingsProvider).subtitleScale;
      final speedLabel = _playbackSpeed == 1.0 ? '1.0x (${tr(ref, 'normal_speed')})' : '${_playbackSpeed}x';
      final audioDisplay = activeAudio != null
          ? localizeMediaLabel(activeAudio.label, lang)
          : tr(ref, 'default_label');
      final subDelayLabel = _subtitleDelaySec == 0.0
          ? '0.0s'
          : '${_subtitleDelaySec > 0 ? "+" : ""}${_subtitleDelaySec.toStringAsFixed(2)}s';
      final sleepLabel = _sleepEndOfItem
          ? tr(ref, 'sleep_timer_end_of_item')
          : (_sleepEndTime != null
              ? '${(_sleepEndTime!.difference(DateTime.now()).inMinutes + 1).clamp(1, 999)} min'
              : tr(ref, 'sleep_timer_off'));
      final fitLabel = switch (_videoFit) {
        BoxFit.cover => tr(ref, 'video_fit_cover'),
        BoxFit.fill => tr(ref, 'video_fit_fill'),
        _ => tr(ref, 'video_fit_contain'),
      };

      final choice = await showOptionSheet<String>(
        context,
        title: tr(ref, 'settings'),
        selected: 'audio',
        options: [
          ('audio', tr(ref, 'audio'), audioDisplay),
          if (widget.offlineTask == null)
            ('search_subs', tr(ref, 'sub_search_title'), 'OpenSubtitles'),
          ('sub_sync', tr(ref, 'sub_sync_offset'), subDelayLabel),
          ('sub_size', tr(ref, 'subtitle_size'), '${(subScale * 100).round()}%'),
          ('speed', tr(ref, 'playback_speed'), speedLabel),
          ('video_fit', tr(ref, 'video_fit'), fitLabel),
          if (item.chapters.isNotEmpty)
            ('chapters', tr(ref, 'chapters'), '${item.chapters.length}'),
          ('sleep', tr(ref, 'sleep_timer'), sleepLabel),
          (
            'quality',
            tr(ref, 'player_quality'),
            '${_transcoding ? tr(ref, 'player_transcoding') : tr(ref, 'player_direct_play')} · ${src.resolutionLabel}',
          ),
          (
            'stats',
            tr(ref, 'stats_for_nerds'),
            _showStatsForNerds ? (isSv ? 'PÅ' : 'ON') : (isSv ? 'AV' : 'OFF'),
          ),
        ],
      );
      if (!mounted || choice == null) return;
      if (choice == 'search_subs') {
        await _openSubtitleSearchFromPlayer();
      } else if (choice == 'sub_sync') {
        await _openSubtitleSyncDialog();
      } else if (choice == 'video_fit') {
        final chosenFit = await showOptionSheet<BoxFit>(
          context,
          title: tr(ref, 'video_fit'),
          selected: _videoFit,
          options: [
            (BoxFit.contain, tr(ref, 'video_fit_contain'), null),
            (BoxFit.cover, tr(ref, 'video_fit_cover'), '20:9 / 21:9'),
            (BoxFit.fill, tr(ref, 'video_fit_fill'), null),
          ],
        );
        if (chosenFit != null && mounted) {
          setState(() => _videoFit = chosenFit);
        }
      } else if (choice == 'chapters') {
        await _openChaptersSheet();
      } else if (choice == 'sleep') {
        final picked = await showOptionSheet<int>(
          context,
          title: tr(ref, 'sleep_timer'),
          selected: _sleepEndOfItem ? -1 : (_sleepEndTime == null ? 0 : -99),
          options: [
            (0, tr(ref, 'sleep_timer_off'), null),
            (-1, tr(ref, 'sleep_timer_end_of_item'), null),
            for (final m in [15, 30, 45, 60, 90])
              (m, tr(ref, 'sleep_timer_min').replaceAll('{min}', '$m'), null),
          ],
        );
        if (picked != null && mounted) {
          setState(() {
            if (picked == 0) {
              _sleepEndTime = null;
              _sleepEndOfItem = false;
            } else if (picked == -1) {
              _sleepEndTime = null;
              _sleepEndOfItem = true;
            } else {
              _sleepEndOfItem = false;
              _sleepEndTime = DateTime.now().add(Duration(minutes: picked));
            }
          });
        }
      } else if (choice == 'audio') {
        final a = await showOptionSheet<int>(
          context,
          title: tr(ref, 'audio'),
          selected: _audio ?? -99,
          options: [
            for (final a in src.audioStreams)
              (a.index, localizeMediaLabel(a.label, lang), a.codec?.toUpperCase()),
          ],
        );
        if (a != null && a != _audio) await _changeTracks(audio: a);
      } else if (choice == 'speed') {
        final spd = await showOptionSheet<double>(
          context,
          title: tr(ref, 'playback_speed'),
          selected: _playbackSpeed,
          options: [
            (0.75, '0.75x', null),
            (1.0, '1.0x (${tr(ref, 'normal_speed')})', null),
            (1.25, '1.25x', null),
            (1.5, '1.5x', null),
            (2.0, '2.0x', null),
          ],
        );
        if (spd != null && spd != _playbackSpeed) {
          setState(() => _playbackSpeed = spd);
          await _player.setRate(spd);
        }
      } else if (choice == 'sub_size') {
        final scale = await showOptionSheet<double>(
          context,
          title: tr(ref, 'subtitle_size'),
          selected: subScale,
          options: [
            (0.8, isSv ? '80% (Liten)' : '80% (Small)', null),
            (1.0, isSv ? '100% (Normal)' : '100% (Normal)', null),
            (1.25, isSv ? '125% (Stor)' : '125% (Large)', null),
            (1.5, isSv ? '150% (Extra stor)' : '150% (Extra Large)', null),
          ],
        );
        if (scale != null) {
          ref.read(localSettingsProvider.notifier).update({'subtitleScale': scale});
        }
      } else if (choice == 'quality') {
        final mbps = ref.read(effectivePlaybackProvider).maxStreamingBitrateMbps;
        if (mounted) {
          final maxLabel = isSv ? 'Max (Obegränsad)' : 'Max';
          final limitLabel = isSv ? 'Bithastighetsgräns' : 'Bitrate limit';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${_transcoding ? tr(ref, 'player_transcoding') : tr(ref, 'player_direct_play')} · Container: ${src.container?.toUpperCase()} · $limitLabel: ${mbps <= 0 ? maxLabel : "${mbps}Mbps"}',
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
      } else if (choice == 'stats') {
        setState(() => _showStatsForNerds = !_showStatsForNerds);
      }
    } finally {
      _isSheetOpen = false;
      if (mounted) {
        _showControls(forceRefocus: false);
        _settingsFocusNode.requestFocus();
      }
    }
  }

  Future<void> _applySubtitleDelay(double seconds) async {
    final clamped = (seconds * 4).round() / 4.0;
    final bounded = clamped.clamp(-10.0, 10.0);
    setState(() => _subtitleDelaySec = bounded);
    try {
      await (_player.platform as dynamic).setProperty('sub-delay', bounded.toStringAsFixed(2));
    } catch (_) {}
  }

  Future<void> _openSubtitleSyncDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final sign = _subtitleDelaySec > 0 ? '+' : '';
          return AlertDialog(
            backgroundColor: const Color(0xFF151722),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text(tr(ref, 'sub_sync_offset')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr(ref, 'sub_sync_desc'),
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                Text(
                  '$sign${_subtitleDelaySec.toStringAsFixed(2)}s',
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: () async {
                        await _applySubtitleDelay(_subtitleDelaySec - 0.50);
                        setDlgState(() {});
                      },
                      child: const Text('-0.5s'),
                    ),
                    OutlinedButton(
                      autofocus: true,
                      onPressed: () async {
                        await _applySubtitleDelay(_subtitleDelaySec - 0.25);
                        setDlgState(() {});
                      },
                      child: const Text('-0.25s'),
                    ),
                    FilledButton.tonal(
                      onPressed: () async {
                        await _applySubtitleDelay(0.0);
                        setDlgState(() {});
                      },
                      child: Text(tr(ref, 'sub_sync_reset')),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        await _applySubtitleDelay(_subtitleDelaySec + 0.25);
                        setDlgState(() {});
                      },
                      child: const Text('+0.25s'),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        await _applySubtitleDelay(_subtitleDelaySec + 0.50);
                        setDlgState(() {});
                      },
                      child: const Text('+0.5s'),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr(ref, 'done')),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _lockedHintTimer?.cancel();
    _gestureTimer?.cancel();
    if (!kIsWeb && Platform.isAndroid) {
      _playerUtilsChannel.invokeMethod('setBrightness', {'brightness': -1.0}).catchError((_) {});
    }
    _hideTimer?.cancel();
    _progressTimer?.cancel();
    _syncDriftTimer?.cancel();
    _countdownTimer?.cancel();
    _seekDeltaTimer?.cancel();
    _remoteScrubDebounce?.cancel();
    _clockTimer?.cancel();

    HardwareKeyboard.instance.removeHandler(_handleGlobalKey);
    if (!_exiting) {
      final markWatched = _shouldAutoMarkWatched();
      final finalTicks = markWatched && _dur > Duration.zero
          ? (_dur.inMicroseconds * 10)
          : _currentPositionTicks;
      _player.pause();
      _report('/Progress', positionTicks: finalTicks, forcePaused: true);
      _report('/Stopped', positionTicks: finalTicks, forcePaused: true);
      if (markWatched && widget.offlineTask == null && !_isGuest) {
        _api.setPlayed(item.id, true).catchError((_) {});
      }
      _player.stop();
    }
    try {
      if (_src != null) ref.read(trackMemoryProvider).remember(item, _src!, _audio, _sub);
    } catch (_) {}
    if (_transcoding && _playSessionId != null) _api.stopTranscode(_playSessionId!);
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _syncPlaySub?.close();
    _focus.dispose();
    _playPauseFocusNode.dispose();
    _rewindFocusNode.dispose();
    _forwardFocusNode.dispose();
    _backFocusNode.dispose();
    _syncPlayFocusNode.dispose();
    _chaptersFocusNode.dispose();
    _subtitleFocusNode.dispose();
    _nextEpFocusNode.dispose();
    _skipIntroFocusNode.dispose();
    _skipButtonFadeTimer?.cancel();
    _scrubberFocusNode.removeListener(_onScrubberFocusChange);
    _scrubberFocusNode.dispose();
    _settingsFocusNode.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([]);
    // Update data version so Home Screen Continue Watching updates immediately
    try {
      ref.read(dataVersionProvider.notifier).increment();
    } catch (_) {}
    super.dispose();
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final local = ref.watch(localSettingsProvider);
    final accent = Theme.of(context).colorScheme.primary;
    final title = item.isEpisode ? (item.seriesName ?? '') : item.name;
    final subtitle = item.isEpisode ? '${item.episodeLabel ?? ''}  ${item.name}' : null;
    final skipIntro = ref.watch(effectivePlaybackProvider).showSkipIntro;
    final seg = _activeSegment;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_controlsVisible) {
          if (_isScrubbing) _commitScrub();
          _hideControls();
          _report('/Progress');
        } else {
          _stopAndExit();
        }
      },
      child: Shortcuts(
        shortcuts: <ShortcutActivator, Intent>{
          LogicalKeySet(LogicalKeyboardKey.select): const ActivateIntent(),
          LogicalKeySet(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
          LogicalKeySet(LogicalKeyboardKey.gameButtonStart): const ActivateIntent(),
          LogicalKeySet(LogicalKeyboardKey.enter): const ActivateIntent(),
          LogicalKeySet(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
          LogicalKeySet(LogicalKeyboardKey.space): const ActivateIntent(),
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_touchLocked) {
                setState(() => _showLockedHint = true);
                _lockedHintTimer?.cancel();
                _lockedHintTimer = Timer(const Duration(seconds: 3), () {
                  if (mounted) setState(() => _showLockedHint = false);
                });
                return;
              }
              _controlsVisible ? _hideControls() : _showControls();
            },
            onDoubleTapDown: (d) {
              if (_touchLocked) return;
              final w = MediaQuery.sizeOf(context).width;
              _seekBy(d.localPosition.dx < w / 2 ? -10 : 10);
            },
            onLongPressStart: (_) {
              if (_touchLocked || ref.read(appEnvProvider).isTv || !_playing) return;
              HapticFeedback.selectionClick();
              setState(() => _holding2xSpeed = true);
              _player.setRate(2.0);
            },
            onLongPressEnd: (_) {
              if (!_holding2xSpeed) return;
              setState(() => _holding2xSpeed = false);
              _player.setRate(_playbackSpeed);
            },
            onVerticalDragStart: (d) {
              if (_touchLocked || ref.read(appEnvProvider).isTv) return;
              final w = MediaQuery.sizeOf(context).width;
              _gestureTimer?.cancel();
              setState(() {
                _gestureKind = d.localPosition.dx < w / 2 ? 'brightness' : 'volume';
                _gestureValue = _gestureKind == 'brightness' ? _screenBrightness : (_playerVolume / 100.0);
              });
            },
            onVerticalDragUpdate: (d) {
              if (_touchLocked || ref.read(appEnvProvider).isTv || _gestureKind == null) return;
              final h = MediaQuery.sizeOf(context).height;
              final delta = -d.delta.dy / (h * 0.55);
              if (_gestureKind == 'brightness') {
                _screenBrightness = (_screenBrightness + delta).clamp(0.05, 1.0);
                _gestureValue = _screenBrightness;
                if (!kIsWeb && Platform.isAndroid) {
                  _playerUtilsChannel.invokeMethod('setBrightness', {'brightness': _screenBrightness}).catchError((_) {});
                }
              } else {
                _playerVolume = (_playerVolume + delta * 100.0).clamp(0.0, 100.0);
                _gestureValue = _playerVolume / 100.0;
                _player.setVolume(_playerVolume);
              }
              setState(() {});
            },
            onVerticalDragEnd: (_) {
              if (_gestureKind == null) return;
              _gestureTimer?.cancel();
              _gestureTimer = Timer(const Duration(milliseconds: 700), () {
                if (mounted) setState(() => _gestureKind = null);
              });
            },
            child: Stack(fit: StackFit.expand, children: [
              Video(
                controller: _video,
                controls: NoVideoControls,
                fit: _videoFit,
                subtitleViewConfiguration: SubtitleViewConfiguration(
                  style: TextStyle(
                    height: 1.4,
                    fontSize: 32 * local.subtitleScale,
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    backgroundColor: local.subtitleBackground ? const Color(0xAA000000) : null,
                    shadows: local.subtitleBackground
                        ? null
                        : const [Shadow(blurRadius: 4, color: Colors.black), Shadow(blurRadius: 8, color: Colors.black)],
                  ),
                  padding: EdgeInsets.fromLTRB(24, 0, 24, _controlsVisible ? 110 : 36),
                ),
              ),
              if (_loading || _buffering)
                Center(child: CircularProgressIndicator(color: accent)),
              if (_error != null)
                Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 520),
                    margin: const EdgeInsets.all(24),
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14141E),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12),
                      boxShadow: const [
                        BoxShadow(color: Colors.black87, blurRadius: 28, spreadRadius: 4),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isServerOffline(_error)
                              ? Icons.cloud_off_rounded
                              : Icons.error_outline_rounded,
                          size: 52,
                          color: isServerOffline(_error) ? Colors.orangeAccent : Colors.redAccent,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          isServerOffline(_error)
                              ? tr(ref, 'server_offline_title')
                              : tr(ref, 'player_playback_failed'),
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          serverErrorMessage(_error),
                          style: const TextStyle(fontSize: 14, color: Colors.white70, height: 1.4),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            FilledButton.icon(
                              autofocus: true,
                              onPressed: () {
                                setState(() {
                                  _error = null;
                                  _loading = true;
                                });
                                _start(
                                  sourceId: widget.mediaSourceId,
                                  audio: _audio,
                                  sub: _sub,
                                  start: _pos,
                                );
                              },
                              icon: const Icon(Icons.refresh),
                              label: Text(tr(ref, 'retry')),
                            ),
                            const SizedBox(width: 14),
                            OutlinedButton.icon(
                              onPressed: _stopAndExit,
                              icon: const Icon(Icons.arrow_back),
                              label: Text(tr(ref, 'back')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              // ---- controls
              IgnorePointer(
                ignoring: !_controlsVisible || _touchLocked,
                child: ExcludeFocus(
                  excluding: !_controlsVisible || _touchLocked,
                  child: AnimatedOpacity(
                    opacity: (_controlsVisible && !_touchLocked) ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: _controls(title, subtitle, accent),
                  ),
                ),
              ),
              // ---- hold-for-2x speed indicator
              if (_holding2xSpeed)
                Positioned(
                  top: 28,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: accent.withValues(alpha: 0.7)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.bolt_rounded, color: accent, size: 18),
                          const SizedBox(width: 6),
                          Text(
                            tr(ref, 'speed_boost_2x'),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // ---- touch lock floating unlock pill
              if (_touchLocked && _showLockedHint)
                Positioned(
                  top: 28,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xDD141622),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      ),
                      onPressed: () {
                        _lockedHintTimer?.cancel();
                        setState(() {
                          _touchLocked = false;
                          _showLockedHint = false;
                        });
                        _showControls();
                      },
                      icon: const Icon(Icons.lock_open_rounded, size: 18),
                      label: Text(tr(ref, 'tap_to_unlock')),
                    ),
                  ),
                ),
              // ---- brightness / volume gesture feedback badge
              if (_gestureKind != null)
                Center(
                  child: Container(
                    width: 170,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _gestureKind == 'brightness'
                              ? Icons.brightness_6_rounded
                              : (_gestureValue <= 0.01 ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                          color: Colors.white,
                          size: 28,
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: _gestureValue.clamp(0.0, 1.0),
                            minHeight: 6,
                            backgroundColor: Colors.white24,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${(_gestureValue * 100).round()}%',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              // ---- scrub feedback badge
              if (_seekDelta != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    decoration: BoxDecoration(
                      color: Colors.black87,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _seekDelta! > 0 ? Icons.fast_forward : Icons.fast_rewind,
                          color: Colors.white,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${_seekDelta! > 0 ? "+$_seekDelta" : "$_seekDelta"}s',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              // ---- next episode prompt when time is left (or outro active)
              if ((_countdown == null &&
                      _nextEpisode != null &&
                      !_countdownCancelled &&
                      _dur > const Duration(seconds: 45) &&
                      (_dur - _pos) > Duration.zero &&
                      (_dur - _pos) <= const Duration(seconds: 75)) ||
                  (_countdown == null && _nextEpisode != null && !_countdownCancelled && seg?.type == 'Outro'))
                Positioned(
                  right: 32,
                  bottom: _controlsVisible ? 120 : 48,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      focusNode: _nextEpFocusNode,
                      autofocus: !_controlsVisible,
                      borderRadius: BorderRadius.circular(24),
                      onTap: _playNext,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xEE14151F),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: _nextEpFocusNode.hasFocus ? accent : Colors.white30,
                            width: _nextEpFocusNode.hasFocus ? 2.5 : 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: (_nextEpFocusNode.hasFocus ? accent : Colors.black).withValues(alpha: 0.55),
                              blurRadius: 16,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.skip_next_rounded, color: Colors.white, size: 22),
                            const SizedBox(width: 8),
                            Text(
                              '${tr(ref, 'player_next_episode')}: ${_nextEpisode!.name}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // ---- skip intro / recap / preview with translation, TV-focused high-contrast styling and auto-fade
              if (skipIntro && seg != null && (seg.type == 'Intro' || seg.type == 'Recap' || seg.type == 'Preview'))
                Positioned(
                  right: 36,
                  bottom: _controlsVisible ? 124 : ((_nextEpisode != null && (_dur - _pos) <= const Duration(seconds: 75)) ? 108 : 52),
                  child: AnimatedOpacity(
                    opacity: (_skipButtonVisible || _skipIntroFocusNode.hasFocus) ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 300),
                    child: IgnorePointer(
                      ignoring: !(_skipButtonVisible || _skipIntroFocusNode.hasFocus),
                      child: _TvSkipIntroButton(
                        focusNode: _skipIntroFocusNode,
                        label: seg.type == 'Intro'
                            ? tr(ref, 'player_skip_intro')
                            : (seg.type == 'Recap'
                                ? tr(ref, 'player_skip_recap')
                                : tr(ref, 'player_skip_preview')),
                        onPressed: _skipActiveSegment,
                        onDismiss: () {
                          setState(() => _skipButtonVisible = false);
                          if (_controlsVisible) {
                            _playPauseFocusNode.requestFocus();
                          } else {
                            _focus.requestFocus();
                          }
                        },
                      ),
                    ),
                  ),
                ),
              // ---- next episode countdown
              if (_countdown != null && _nextEpisode != null)
                Positioned(
                  right: 32,
                  bottom: _controlsVisible ? 120 : 48,
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(10)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text('${tr(ref, 'player_next_episode')} ($_countdown)', style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 4),
                      Text('${_nextEpisode!.episodeLabel ?? ''}  ${_nextEpisode!.name}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        FilledButton(autofocus: true, onPressed: _playNext, child: Text(tr(ref, 'play_now'))),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: _cancelCountdown, child: Text(tr(ref, 'cancel'))),
                      ]),
                    ]),
                  ),
                ),
              // ---- stats for nerds overlay
              if (_showStatsForNerds)
                Positioned(
                  top: 36,
                  left: 36,
                  child: _buildStatsForNerdsOverlay(),
                ),
              // ---- paused floating time badge (when controls are hidden while paused)
              if (!_playing && !_controlsVisible)
                Positioned(
                  top: 24,
                  right: 28,
                  child: _buildTopRightTimeBadge(accent),
                ),
            ]),
          ),
        ),
      ),
      ),
    );
  }

  String _formatTimeHM(BuildContext context, DateTime dt) {
    final is24 = MediaQuery.maybeOf(context)?.alwaysUse24HourFormat ?? true;
    if (is24) {
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '$h:$m';
    } else {
      final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final m = dt.minute.toString().padLeft(2, '0');
      final ampm = dt.hour >= 12 ? 'PM' : 'AM';
      return '$hour:$m $ampm';
    }
  }

  Widget _buildTopRightTimeBadge(Color accent) {
    final now = DateTime.now();
    final currentPos = _isScrubbing && _scrubPos != null ? _scrubPos! : _pos;
    final hasDuration = _dur > Duration.zero;
    final remaining = hasDuration && _dur > currentPos ? (_dur - currentPos) : Duration.zero;
    final finishTime = now.add(remaining);
    final isPaused = !_playing;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.70),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isPaused ? accent.withValues(alpha: 0.65) : Colors.white24,
          width: isPaused ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: isPaused ? accent.withValues(alpha: 0.28) : Colors.black45,
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isPaused ? Icons.pause_circle_outline_rounded : Icons.access_time_filled_rounded,
            size: 16,
            color: isPaused ? accent : Colors.white70,
          ),
          const SizedBox(width: 7),
          Text(
            _formatTimeHM(context, now),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          if (hasDuration && remaining.inSeconds > 0) ...[
            Container(
              height: 13,
              width: 1,
              margin: const EdgeInsets.symmetric(horizontal: 10),
              color: Colors.white24,
            ),
            Text(
              '${tr(ref, 'ends_at')} ${_formatTimeHM(context, finishTime)}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: isPaused ? Colors.white : Colors.white70,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _controls(String title, String? subtitle, Color accent) {
    String fmt(Duration d) {
      final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
      final mm = m.toString().padLeft(2, '0'), ss = s.toString().padLeft(2, '0');
      return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
    }

    final maxMs = _dur.inMilliseconds.toDouble();
    final sp = ref.watch(syncPlayProvider);
    final src = _src;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.22, 0.55, 1],
          colors: [
            Color(0xD9000000),
            Color(0x66000000),
            Color(0x88000000),
            Color(0xF505060A),
          ],
        ),
      ),
      child: SafeArea(
        child: FocusTraversalGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 24, 0),
                child: Row(
                  children: [
                    _TvPlayerButton(
                      focusNode: _backFocusNode,
                      icon: Icons.arrow_back,
                      iconSize: 22,
                      onPressed: _stopAndExit,
                      tooltip: tr(ref, 'back'),
                    ),
                    if (!ref.read(appEnvProvider).isTv && !kIsWeb && Platform.isAndroid) ...[
                      const SizedBox(width: 8),
                      _TvPlayerButton(
                        icon: Icons.picture_in_picture_alt_rounded,
                        iconSize: 20,
                        tooltip: 'Picture-in-Picture',
                        onPressed: () {
                          _hideControls();
                          _playerUtilsChannel.invokeMethod('enterPip').catchError((_) {});
                        },
                      ),
                    ],
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                              if (src != null) ...[
                                const SizedBox(width: 12),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.white12,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: Colors.white24),
                                  ),
                                  child: Text(
                                    src.resolutionLabel ?? (src.container?.toUpperCase() ?? 'HD'),
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white70),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white70, fontSize: 13),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (sp.isInGroup) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: accent.withValues(alpha: 0.7)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.groups_rounded, size: 16, color: accent),
                            const SizedBox(width: 8),
                            Text(
                              '${sp.activeGroup!.groupName} (${sp.activeGroup!.participants.length})',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: accent),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    if (_sleepEndTime != null || _sleepEndOfItem) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.indigoAccent.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.indigoAccent.withValues(alpha: 0.6)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.bedtime_rounded, size: 14, color: Colors.amberAccent),
                            const SizedBox(width: 5),
                            Text(
                              _sleepEndOfItem
                                  ? 'END'
                                  : '${(_sleepEndTime!.difference(DateTime.now()).inMinutes + 1).clamp(1, 999)}m',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    if (!ref.watch(appEnvProvider).isTv) ...[
                      IconButton(
                        tooltip: tr(ref, 'screen_lock'),
                        icon: const Icon(Icons.lock_outline_rounded, color: Colors.white70, size: 20),
                        onPressed: () {
                          setState(() {
                            _touchLocked = true;
                            _showLockedHint = true;
                          });
                          _lockedHintTimer?.cancel();
                          _lockedHintTimer = Timer(const Duration(seconds: 2), () {
                            if (mounted) setState(() => _showLockedHint = false);
                          });
                        },
                      ),
                      const SizedBox(width: 4),
                    ],
                    _buildTopRightTimeBadge(accent),
                  ],
                ),
              ),

              // Middle: completely clean & unobstructed
              const Spacer(),

              // Bottom Deck: Cinematic player controls
              Builder(
                builder: (context) {
                  final compact = MediaQuery.sizeOf(context).width < 900;
                  final hPad = compact ? 14.0 : 28.0;
                  final btnGap = compact ? 8.0 : 14.0;
                  return Container(
                    padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // 1. Scrubber Row with Timeline Preview
                        Builder(
                          builder: (context) {
                            final displayPos = _isScrubbing && _scrubPos != null ? _scrubPos! : _pos;
                            final fraction = maxMs <= 0 ? 0.0 : (displayPos.inMilliseconds / maxMs).clamp(0.0, 1.0);
                            final showPreviewPic = ref.watch(localSettingsProvider).showTimelinePreview;

                            return Row(
                              children: [
                            Text(
                              fmt(displayPos),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.white70,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final totalWidth = constraints.maxWidth;
                                  final thumbX = totalWidth * fraction;
                                  final previewWidth = showPreviewPic ? 160.0 : 92.0;
                                  final previewLeft = (thumbX - previewWidth / 2).clamp(0.0, totalWidth - previewWidth);
                                  final ch = _findChapter(displayPos);

                                  return Listener(
                                    onPointerSignal: (pointerSignal) {
                                      if (pointerSignal is PointerScrollEvent) {
                                        final delta = pointerSignal.scrollDelta.dy != 0
                                            ? (pointerSignal.scrollDelta.dy < 0 ? 10 : -10)
                                            : (pointerSignal.scrollDelta.dx > 0 ? 10 : -10);
                                        _scrubTimelineBy(delta);
                                      }
                                    },
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      alignment: Alignment.centerLeft,
                                      children: [
                                        // Floating Miniature Scene Preview
                                        if ((_isScrubbing || _scrubberFocusNode.hasFocus) && maxMs > 0)
                                          Positioned(
                                            left: previewLeft,
                                            bottom: 34,
                                            child: Container(
                                              width: previewWidth,
                                              padding: const EdgeInsets.all(5),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF14141E),
                                                borderRadius: BorderRadius.circular(10),
                                                border: Border.all(color: accent, width: 1.5),
                                                boxShadow: const [
                                                  BoxShadow(color: Colors.black87, blurRadius: 18, offset: Offset(0, 4)),
                                                ],
                                              ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (showPreviewPic) ...[
                                                    ClipRRect(
                                                      borderRadius: BorderRadius.circular(6),
                                                      child: SizedBox(
                                                        width: previewWidth - 10,
                                                        height: 84,
                                                        child: _buildMiniatureImage(displayPos, previewWidth - 10, 84),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 5),
                                                  ],
                                                  Text(
                                                    fmt(displayPos),
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.bold,
                                                      color: Colors.white,
                                                      fontFeatures: [FontFeature.tabularFigures()],
                                                    ),
                                                  ),
                                                  if (ch != null) ...[
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      _localizedChapterName(ch),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white70),
                                                      textAlign: TextAlign.center,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                          ),

                                        Focus(
                                          focusNode: _scrubberFocusNode,
                                          onKeyEvent: (node, event) {
                                            if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                                              return KeyEventResult.ignored;
                                            }
                                            final k = event.logicalKey;
                                            if (k == LogicalKeyboardKey.arrowUp) {
                                              if (_isScrubbing) _commitScrub();
                                              _backFocusNode.requestFocus();
                                              return KeyEventResult.handled;
                                            }
                                            if (k == LogicalKeyboardKey.arrowDown) {
                                              if (_isScrubbing) _commitScrub();
                                              _playPauseFocusNode.requestFocus();
                                              return KeyEventResult.handled;
                                            }
                                            if (k == LogicalKeyboardKey.arrowLeft) {
                                              _scrubTimelineBy(-1);
                                              return KeyEventResult.handled;
                                            }
                                            if (k == LogicalKeyboardKey.arrowRight) {
                                              _scrubTimelineBy(1);
                                              return KeyEventResult.handled;
                                            }
                                            if (k == LogicalKeyboardKey.select ||
                                                k == LogicalKeyboardKey.enter ||
                                                k == LogicalKeyboardKey.numpadEnter ||
                                                k == LogicalKeyboardKey.gameButtonA ||
                                                k == LogicalKeyboardKey.space) {
                                              if (_isScrubbing) {
                                                _commitScrub();
                                              } else {
                                                _togglePlayPause();
                                              }
                                              return KeyEventResult.handled;
                                            }
                                            return KeyEventResult.ignored;
                                          },
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 150),
                                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                            decoration: BoxDecoration(
                                              borderRadius: BorderRadius.circular(8),
                                              color: Colors.transparent,
                                            ),
                                            child: SliderTheme(
                                              data: SliderTheme.of(context).copyWith(
                                                trackHeight: _scrubberFocusNode.hasFocus ? 5 : 4,
                                                thumbShape: RoundSliderThumbShape(
                                                  enabledThumbRadius: _scrubberFocusNode.hasFocus ? 7 : 5,
                                                  elevation: 0,
                                                  pressedElevation: 0,
                                                ),
                                                activeTrackColor: accent,
                                                thumbColor: _scrubberFocusNode.hasFocus ? Colors.white : accent,
                                                inactiveTrackColor: Colors.white24,
                                                overlayColor: Colors.transparent,
                                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 0),
                                              ),
                                              child: Stack(
                                                alignment: Alignment.center,
                                                children: [
                                                  if (_current.chapters.isNotEmpty && maxMs > 0)
                                                    Positioned.fill(
                                                      child: IgnorePointer(
                                                        child: CustomPaint(
                                                          painter: _ChapterTicksPainter(
                                                            chapters: _current.chapters,
                                                            totalMs: maxMs,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  Focus(
                                                    canRequestFocus: false,
                                                    descendantsAreFocusable: false,
                                                    skipTraversal: true,
                                                    child: Slider(
                                                      focusNode: null,
                                                      value: maxMs <= 0
                                                          ? 0
                                                          : displayPos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble(),
                                                      max: maxMs <= 0 ? 1 : maxMs,
                                                      onChangeStart: (v) {
                                                        _remoteScrubDebounce?.cancel();
                                                        setState(() {
                                                          _isScrubbing = true;
                                                          _scrubPos = Duration(milliseconds: v.toInt());
                                                        });
                                                        _showControls();
                                                      },
                                                      onChanged: (v) {
                                                        setState(() {
                                                          _isScrubbing = true;
                                                          _scrubPos = Duration(milliseconds: v.toInt());
                                                        });
                                                        _showControls();
                                                      },
                                                      onChangeEnd: (v) {
                                                        final target = Duration(milliseconds: v.toInt());
                                                        setState(() {
                                                          _isScrubbing = false;
                                                          _scrubPos = null;
                                                        });
                                                        _performSeek(target);
                                                      },
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '-${fmt(_dur - displayPos)}',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.white70,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 12),

                    // 2. Action Buttons Row
                    Row(
                      children: [
                        // Left group: Transport
                        _TvPlayerButton(
                          focusNode: _rewindFocusNode,
                          iconSize: compact ? 24 : 26,
                          icon: Icons.replay_10,
                          onPressed: () => _seekBy(-10),
                          tooltip: tr(ref, 'player_rewind_10'),
                        ),
                        SizedBox(width: btnGap),
                        _TvPlayerButton(
                          focusNode: _playPauseFocusNode,
                          autofocus: true,
                          iconSize: compact ? 30 : 34,
                          icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          onPressed: _togglePlayPause,
                          tooltip: _playing ? 'Pause' : 'Play',
                        ),
                        SizedBox(width: btnGap),
                        _TvPlayerButton(
                          focusNode: _forwardFocusNode,
                          iconSize: compact ? 24 : 26,
                          icon: Icons.forward_10,
                          onPressed: () => _seekBy(10),
                          tooltip: tr(ref, 'player_forward_10'),
                        ),
                        if (_nextEpisode != null) ...[
                          SizedBox(width: btnGap),
                          _TvPlayerPillButton(
                            focusNode: _nextEpFocusNode,
                            icon: Icons.skip_next_rounded,
                            label: compact ? '' : tr(ref, 'player_next_episode'),
                            onPressed: _playNext,
                          ),
                        ],

                        const Spacer(),

                        // Right group: Media utilities
                        if (item.chapters.isNotEmpty) ...[
                          _TvPlayerPillButton(
                            focusNode: _chaptersFocusNode,
                            icon: Icons.bookmarks_outlined,
                            label: compact ? '' : tr(ref, 'chapters'),
                            onPressed: _openChaptersSheet,
                          ),
                          SizedBox(width: compact ? 6 : 10),
                        ],
                        _TvPlayerPillButton(
                          focusNode: _subtitleFocusNode,
                          icon: Icons.closed_caption_outlined,
                          label: compact
                              ? (_sub < 0 ? '' : (_activeSubCode ?? ''))
                              : (_sub < 0 ? tr(ref, 'subtitles') : (_activeSubCode ?? tr(ref, 'subtitles'))),
                          onPressed: _openSubtitlePicker,
                        ),
                        SizedBox(width: compact ? 6 : 10),
                        _TvPlayerPillButton(
                          focusNode: _syncPlayFocusNode,
                          icon: Icons.groups_rounded,
                          isActive: sp.isInGroup,
                          label: compact
                              ? (sp.isInGroup ? '${sp.activeGroup!.participants.length}' : '')
                              : (sp.isInGroup
                                  ? '${sp.activeGroup!.groupName} (${sp.activeGroup!.participants.length})'
                                  : tr(ref, 'syncplay_title')),
                          onPressed: () {
                            showSyncPlayDialog(context, defaultGroupName: 'Watch Party: ${item.name}');
                          },
                        ),
                        SizedBox(width: compact ? 6 : 10),
                        _TvPlayerPillButton(
                          focusNode: _settingsFocusNode,
                          icon: Icons.settings_outlined,
                          label: compact ? '' : tr(ref, 'settings_title'),
                          onPressed: _openPlaybackSettingsSheet,
                        ),
                      ],
                    ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatsForNerdsOverlay() {
    final src = _src;

    final activeAudio = src?.audioStreams.where((s) => s.index == _audio).firstOrNull;
    final activeSub = src?.subtitleStreams.where((s) => s.index == _sub).firstOrNull;
    final vStream = src?.videoStreams.firstOrNull;
    final sp = ref.watch(syncPlayProvider);

    String formatBitrate(int? br) {
      if (br == null || br <= 0) return 'N/A';
      if (br >= 1000000) return '${(br / 1000000).toStringAsFixed(2)} Mbps';
      return '${(br / 1000).round()} kbps';
    }

    Widget row(String label, String value, {Color? valueColor}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 125,
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            Flexible(
              child: Text(
                value,
                style: TextStyle(
                  color: valueColor ?? Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Focus(
      canRequestFocus: false,
      descendantsAreFocusable: false,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 370,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xEE0A0C14),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.5), width: 1.5),
            boxShadow: const [
              BoxShadow(color: Colors.black87, blurRadius: 18, spreadRadius: 4),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.query_stats_rounded, color: Colors.cyanAccent, size: 16),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'STATISTIK FÖR NÖRDAR',
                      style: TextStyle(
                        color: Colors.cyanAccent,
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _showStatsForNerds = false),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, color: Colors.white70, size: 16),
                    ),
                  ),
                ],
              ),
              const Divider(height: 12, color: Colors.white12),
              row('Play Method:', _transcoding ? 'Transcode' : 'DirectPlay',
                  valueColor: _transcoding ? Colors.orangeAccent : Colors.greenAccent),
              row('Resolution:', '${vStream?.width ?? src?.width ?? 0}x${vStream?.height ?? src?.height ?? 0} (${src?.resolutionLabel ?? "HD"})'),
              row('Video Codec:', '${vStream?.codec?.toUpperCase() ?? 'N/A'}${vStream?.profile != null ? " (${vStream!.profile})" : ""}'),
              row('Video Bitrate:', formatBitrate(vStream?.bitRate ?? src?.bitrate)),
              row('Framerate:', '${vStream?.averageFrameRate ?? vStream?.realFrameRate ?? '24'} fps'),
              if (vStream?.videoRange != null && vStream!.videoRange!.isNotEmpty)
                row('Color Range:', '${vStream.videoRange} (${vStream.bitDepth ?? 8}-bit)'),
              row('Audio Track:', '${activeAudio?.label ?? "Default"} (${activeAudio?.codec?.toUpperCase() ?? "N/A"})'),
              row('Audio Layout:', '${activeAudio?.channelLayout ?? "${activeAudio?.channels ?? 2} ch"} · ${formatBitrate(activeAudio?.bitRate)}'),
              row('Subtitles:', _sub < 0 ? 'Off' : (activeSub?.label ?? 'Active')),
              row('Container:', src?.container?.toUpperCase() ?? 'MKV'),
              row('Decoder:', 'auto-safe (hwdec active)'),
              row('Buffer State:', _buffering ? 'Buffering...' : 'Healthy (Playing)',
                  valueColor: _buffering ? Colors.amberAccent : Colors.cyanAccent),
              row('SyncPlay:', sp.isInGroup ? 'Active (${sp.activeGroup?.groupName})' : 'Inactive'),
            ],
          ),
        ),
      ),
    );
  }
}

class _TvPlayerButton extends StatefulWidget {
  const _TvPlayerButton({
    required this.icon,
    required this.iconSize,
    required this.onPressed,
    this.focusNode,
    this.autofocus = false,
    this.tooltip,
  });

  final IconData icon;
  final double iconSize;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final bool autofocus;
  final String? tooltip;

  @override
  State<_TvPlayerButton> createState() => _TvPlayerButtonState();
}

class _TvPlayerButtonState extends State<_TvPlayerButton> {
  bool _focused = false;
  FocusNode? _internalNode;
  FocusNode get _effectiveNode => widget.focusNode ?? (_internalNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveNode.addListener(_onFocusChange);
    _focused = _effectiveNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant _TvPlayerButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalNode)?.removeListener(_onFocusChange);
      _effectiveNode.addListener(_onFocusChange);
      _focused = _effectiveNode.hasFocus;
    }
  }

  @override
  void dispose() {
    _effectiveNode.removeListener(_onFocusChange);
    _internalNode?.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted && _focused != _effectiveNode.hasFocus) {
      setState(() => _focused = _effectiveNode.hasFocus);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnimatedScale(
      scale: _focused ? 1.1 : 1.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _focused ? accent.withValues(alpha: 0.45) : Colors.black45,
          border: Border.all(
            color: _focused ? Colors.white : Colors.white24,
            width: 2.0,
          ),
          boxShadow: _focused
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.7),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            focusNode: _effectiveNode,
            autofocus: widget.autofocus,
            customBorder: const CircleBorder(),
            focusColor: Colors.transparent,
            onFocusChange: (f) {
              if (mounted && _focused != f) {
                setState(() => _focused = f);
              }
            },
            onTap: widget.onPressed,
            child: Tooltip(
              message: widget.tooltip ?? '',
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  widget.icon,
                  size: widget.iconSize,
                  color: _focused ? Colors.white : Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TvPlayerPillButton extends StatefulWidget {
  const _TvPlayerPillButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.focusNode,
    this.isActive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final bool isActive;

  @override
  State<_TvPlayerPillButton> createState() => _TvPlayerPillButtonState();
}

class _TvPlayerPillButtonState extends State<_TvPlayerPillButton> {
  bool _focused = false;
  FocusNode? _internalNode;
  FocusNode get _effectiveNode => widget.focusNode ?? (_internalNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _effectiveNode.addListener(_onFocusChange);
    _focused = _effectiveNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant _TvPlayerPillButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _internalNode)?.removeListener(_onFocusChange);
      _effectiveNode.addListener(_onFocusChange);
      _focused = _effectiveNode.hasFocus;
    }
  }

  @override
  void dispose() {
    _effectiveNode.removeListener(_onFocusChange);
    _internalNode?.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted && _focused != _effectiveNode.hasFocus) {
      setState(() => _focused = _effectiveNode.hasFocus);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final activeColor = widget.isActive ? Colors.greenAccent : accent;
    return AnimatedScale(
      scale: _focused ? 1.05 : 1.0,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: _focused
              ? activeColor.withValues(alpha: 0.35)
              : (widget.isActive ? Colors.greenAccent.withValues(alpha: 0.18) : Colors.black54),
          border: Border.all(
            color: _focused ? Colors.white : (widget.isActive ? Colors.greenAccent : Colors.white24),
            width: 1.5,
          ),
          boxShadow: _focused
              ? [
                  BoxShadow(
                    color: activeColor.withValues(alpha: 0.7),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            focusNode: _effectiveNode,
            borderRadius: BorderRadius.circular(24),
            focusColor: Colors.transparent,
            onFocusChange: (f) {
              if (mounted && _focused != f) {
                setState(() => _focused = f);
              }
            },
            onTap: widget.onPressed,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: widget.label.isEmpty ? 11 : 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.icon,
                    size: 18,
                    color: _focused
                        ? Colors.white
                        : (widget.isActive ? Colors.greenAccent : Colors.white.withValues(alpha: 0.85)),
                  ),
                  if (widget.label.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _focused || widget.isActive ? FontWeight.w700 : FontWeight.w500,
                        color: _focused
                            ? Colors.white
                            : (widget.isActive ? Colors.greenAccent : Colors.white.withValues(alpha: 0.85)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cinematic high-visibility TV Skip Intro button.
/// Auto-focuses, renders high-contrast white card when selected,
/// and responds to TV remote Select/OK/Enter/Space/Gamepad keys.
class _TvSkipIntroButton extends StatefulWidget {
  const _TvSkipIntroButton({
    required this.focusNode,
    required this.label,
    required this.onPressed,
    required this.onDismiss,
  });

  final FocusNode focusNode;
  final String label;
  final VoidCallback onPressed;
  final VoidCallback onDismiss;

  @override
  State<_TvSkipIntroButton> createState() => _TvSkipIntroButtonState();
}

class _TvSkipIntroButtonState extends State<_TvSkipIntroButton> {
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
    _isFocused = widget.focusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant _TvSkipIntroButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
      _isFocused = widget.focusNode.hasFocus;
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocusChange);
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted && _isFocused != widget.focusNode.hasFocus) {
      setState(() => _isFocused = widget.focusNode.hasFocus);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return Focus(
      focusNode: widget.focusNode,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final k = event.logicalKey;
          if (k == LogicalKeyboardKey.select ||
              k == LogicalKeyboardKey.enter ||
              k == LogicalKeyboardKey.space ||
              k == LogicalKeyboardKey.numpadEnter ||
              k == LogicalKeyboardKey.gameButtonA) {
            widget.onPressed();
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
            widget.onDismiss();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _isFocused ? 1.08 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            decoration: BoxDecoration(
              color: _isFocused ? Colors.white : const Color(0xDD181824),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: _isFocused ? accent : Colors.white30,
                width: _isFocused ? 3.5 : 1.5,
              ),
              boxShadow: _isFocused
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.8),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                      const BoxShadow(
                        color: Colors.white38,
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ]
                  : [
                      const BoxShadow(
                        color: Colors.black54,
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.fast_forward_rounded,
                  color: _isFocused ? Colors.black : Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Text(
                  widget.label,
                  style: TextStyle(
                    color: _isFocused ? Colors.black : Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChapterTicksPainter extends CustomPainter {
  const _ChapterTicksPainter({required this.chapters, required this.totalMs});

  final List<ChapterInfo> chapters;
  final double totalMs;

  @override
  void paint(Canvas canvas, Size size) {
    if (totalMs <= 0 || chapters.isEmpty) return;
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final cy = size.height / 2;
    for (final ch in chapters) {
      final ms = ch.startPosition.inMilliseconds;
      if (ms <= 1000) continue;
      final frac = (ms / totalMs).clamp(0.0, 1.0);
      final x = frac * size.width;
      canvas.drawLine(Offset(x, cy - 4.5), Offset(x, cy + 4.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChapterTicksPainter oldDelegate) =>
      oldDelegate.totalMs != totalMs || oldDelegate.chapters != chapters;
}

class _ChaptersGridDialog extends StatelessWidget {
  const _ChaptersGridDialog({
    required this.title,
    required this.chapters,
    required this.currentIndex,
    required this.itemId,
    required this.client,
    required this.nameResolver,
  });

  final String title;
  final List<ChapterInfo> chapters;
  final int currentIndex;
  final String itemId;
  final JellyfinClient? client;
  final String Function(ChapterInfo) nameResolver;

  String _fmt(Duration d) {
    final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
    final mm = m.toString().padLeft(2, '0'), ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final cols = size.width >= 760 ? 4 : (size.width >= 520 ? 3 : 2);
    final accent = Theme.of(context).colorScheme.primary;

    return FocusScope(
      autofocus: true,
      child: Dialog(
        backgroundColor: const Color(0xFF12131C),
        insetPadding: EdgeInsets.symmetric(
          horizontal: size.width < 600 ? 14 : 36,
          vertical: size.width < 600 ? 18 : 28,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 960,
            maxHeight: (size.height - 80).clamp(320.0, 620.0),
          ),
          child: Padding(
            padding: EdgeInsets.all(size.width < 600 ? 16 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.bookmarks_rounded, color: accent, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$title (${chapters.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, color: Colors.white12),
                const SizedBox(height: 14),
                Expanded(
                  child: GridView.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 16 / 11.2,
                    ),
                    itemCount: chapters.length,
                    itemBuilder: (ctx, i) {
                      final ch = chapters[i];
                      final isCurrent = ch.index == currentIndex;
                      final thumbUrl = (client != null && ch.imageTag != null && ch.imageTag!.isNotEmpty)
                          ? client!.chapterImageUrl(itemId, ch.index, tag: ch.imageTag, maxWidth: 360)
                          : null;
                      return _ChapterGridCard(
                        index: ch.index,
                        label: nameResolver(ch),
                        timestamp: _fmt(ch.startPosition),
                        thumbUrl: thumbUrl,
                        isCurrent: isCurrent,
                        autofocus: isCurrent || (i == 0 && currentIndex < 0),
                        accent: accent,
                        onSelect: () => Navigator.of(context).pop(i),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChapterGridCard extends StatefulWidget {
  const _ChapterGridCard({
    required this.index,
    required this.label,
    required this.timestamp,
    required this.thumbUrl,
    required this.isCurrent,
    required this.autofocus,
    required this.accent,
    required this.onSelect,
  });

  final int index;
  final String label;
  final String timestamp;
  final String? thumbUrl;
  final bool isCurrent;
  final bool autofocus;
  final Color accent;
  final VoidCallback onSelect;

  @override
  State<_ChapterGridCard> createState() => _ChapterGridCardState();
}

class _ChapterGridCardState extends State<_ChapterGridCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        if (mounted && _focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onSelect();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onSelect,
        child: AnimatedScale(
          scale: _focused ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 85),
          curve: Curves.easeOutQuad,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 85),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1C28),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _focused
                    ? Colors.white
                    : (widget.isCurrent ? widget.accent : Colors.white.withValues(alpha: 0.10)),
                width: 2.0,
              ),
              boxShadow: _focused
                  ? [BoxShadow(color: widget.accent.withValues(alpha: 0.5), blurRadius: 12)]
                  : const [],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                widget.accent.withValues(alpha: 0.16),
                                const Color(0xFF141622),
                              ],
                            ),
                          ),
                          child: Center(
                            child: Text(
                              '${widget.index + 1}',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                color: Colors.white.withValues(alpha: 0.18),
                              ),
                            ),
                          ),
                        ),
                        if (widget.thumbUrl != null)
                          Image.network(
                            widget.thumbUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        Positioned(
                          right: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              widget.timestamp,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    color: _focused
                        ? widget.accent.withValues(alpha: 0.28)
                        : const Color(0xFF141620),
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: _focused || widget.isCurrent ? FontWeight.w800 : FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


