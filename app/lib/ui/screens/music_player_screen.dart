import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';

/// Parsed synchronized lyric line
class LyricLine {
  final Duration timestamp;
  final String text;

  const LyricLine({required this.timestamp, required this.text});
}

/// TV-first immersive Music Player with built-in Equalizer, Synchronized Lyrics,
/// dynamic backdrop, and album playlist queue.
class MusicPlayerScreen extends ConsumerStatefulWidget {
  const MusicPlayerScreen({
    super.key,
    required this.item,
    this.playlist = const [],
    this.initialIndex = 0,
  });

  final BaseItem item;
  final List<BaseItem> playlist;
  final int initialIndex;

  @override
  ConsumerState<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends ConsumerState<MusicPlayerScreen> {
  late final Player _player;
  late List<BaseItem> _queue;
  late int _currentIndex;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _buffering = false;

  bool _shuffle = false;
  bool _repeat = false;
  bool _showLyrics = false;
  bool _showQueue = false;

  // Equalizer
  String _activeEqPreset = 'Flat';
  final Map<String, double> _eqBands = {
    '60Hz': 0.0,
    '230Hz': 0.0,
    '910Hz': 0.0,
    '4kHz': 0.0,
    '14kHz': 0.0,
  };

  // Lyrics
  List<LyricLine> _lyrics = [];
  bool _loadingLyrics = false;
  final ScrollController _lyricsScrollCtrl = ScrollController();
  int _activeLyricIndex = -1;

  StreamSubscription? _posSub;
  StreamSubscription? _durSub;
  StreamSubscription? _playSub;
  StreamSubscription? _bufSub;
  StreamSubscription? _compSub;

  BaseItem get _currentItem => _queue.isNotEmpty ? _queue[_currentIndex] : widget.item;

  @override
  void initState() {
    super.initState();
    _queue = widget.playlist.isNotEmpty ? List.from(widget.playlist) : [widget.item];
    _currentIndex = widget.initialIndex.clamp(0, _queue.length - 1);

    _player = Player();
    _initPlayerListeners();
    _loadTrack(_currentItem);
    _populateAlbumQueue();
  }

  void _initPlayerListeners() {
    _posSub = _player.stream.position.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
      _updateActiveLyric(pos);
    });

    _durSub = _player.stream.duration.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur);
    });

    _playSub = _player.stream.playing.listen((p) {
      if (!mounted) return;
      setState(() => _playing = p);
    });

    _bufSub = _player.stream.buffering.listen((b) {
      if (!mounted) return;
      setState(() => _buffering = b);
    });

    _compSub = _player.stream.completed.listen((c) {
      if (c && mounted) {
        _onTrackCompleted();
      }
    });
  }

  Future<void> _populateAlbumQueue() async {
    // If playlist only has 1 item, try to fetch all songs in the same album/folder
    if (_queue.length <= 1 && _currentItem.parentId != null) {
      try {
        final api = ref.read(apiProvider);
        final res = await api.items(
          parentId: _currentItem.parentId,
          includeItemTypes: 'Audio',
          sortBy: 'ParentIndexNumber,IndexNumber,SortName',
        );
        if (res.items.isNotEmpty && mounted) {
          final foundIndex = res.items.indexWhere((it) => it.id == _currentItem.id);
          setState(() {
            _queue = res.items;
            _currentIndex = foundIndex >= 0 ? foundIndex : 0;
          });
        }
      } catch (_) {}
    }
  }

  Future<void> _loadTrack(BaseItem item) async {
    final client = ref.read(clientProvider);
    if (client == null) return;

    // Build audio streaming URL
    final audioUrl = '${client.baseUrl}/Audio/${item.id}/universal?UserId=${client.userId}&DeviceId=${client.deviceId}&api_key=${client.token}';

    await _player.open(Media(audioUrl));
    _fetchLyrics(item);
  }

  Future<void> _fetchLyrics(BaseItem item) async {
    setState(() {
      _lyrics = [];
      _loadingLyrics = true;
      _activeLyricIndex = -1;
    });

    // 1. Try Jellyfin's internal lyrics endpoint
    try {
      final client = ref.read(clientProvider);
      final jfLyrics = await client?.getLyrics(item.id);
      if (jfLyrics != null && jfLyrics['Lyrics'] is List) {
        final list = (jfLyrics['Lyrics'] as List).map((l) {
          final ticks = l['Start'] as int? ?? 0;
          final dur = Duration(microseconds: ticks ~/ 10);
          final txt = (l['Text'] ?? '') as String;
          return LyricLine(timestamp: dur, text: txt);
        }).where((l) => l.text.trim().isNotEmpty).toList();

        if (list.isNotEmpty && mounted) {
          setState(() {
            _lyrics = list;
            _loadingLyrics = false;
          });
          return;
        }
      }
    } catch (_) {}

    // 2. Fallback to open LRCLIB database (no API key required)
    try {
      final artist = item.artists.firstOrNull ?? item.albumArtist ?? '';
      final title = item.name;
      final album = item.album ?? '';

      final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 4), receiveTimeout: const Duration(seconds: 5)));
      final res = await dio.get('https://lrclib.net/api/get', queryParameters: {
        'artist_name': artist,
        'track_name': title,
        if (album.isNotEmpty) 'album_name': album,
      });

      if (res.data is Map) {
        final synced = res.data['syncedLyrics'] as String?;
        final plain = res.data['plainLyrics'] as String?;

        if (synced != null && synced.isNotEmpty) {
          final parsed = _parseLrc(synced);
          if (parsed.isNotEmpty && mounted) {
            setState(() {
              _lyrics = parsed;
              _loadingLyrics = false;
            });
            return;
          }
        } else if (plain != null && plain.isNotEmpty && mounted) {
          final lines = plain.split('\n').map((l) => LyricLine(timestamp: Duration.zero, text: l.trim())).toList();
          setState(() {
            _lyrics = lines;
            _loadingLyrics = false;
          });
          return;
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _loadingLyrics = false);
    }
  }

  List<LyricLine> _parseLrc(String lrc) {
    final lines = <LyricLine>[];
    final reg = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2,3})\](.*)');
    for (final raw in const LineSplitter().convert(lrc)) {
      final m = reg.firstMatch(raw.trim());
      if (m != null) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        final msStr = m.group(3)!;
        final ms = int.parse(msStr.padRight(3, '0').substring(0, 3));
        final text = m.group(4)!.trim();
        lines.add(LyricLine(
          timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
          text: text,
        ));
      }
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }

  void _updateActiveLyric(Duration pos) {
    if (_lyrics.isEmpty || !_showLyrics) return;
    int index = -1;
    for (int i = 0; i < _lyrics.length; i++) {
      if (_lyrics[i].timestamp <= pos) {
        index = i;
      } else {
        break;
      }
    }

    if (index != _activeLyricIndex && mounted) {
      setState(() => _activeLyricIndex = index);
      if (index >= 0 && _lyricsScrollCtrl.hasClients) {
        _lyricsScrollCtrl.animateTo(
          index * 48.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  void _playNext() {
    if (_queue.isEmpty) return;
    int next = _currentIndex + 1;
    if (next >= _queue.length) {
      if (_repeat) {
        next = 0;
      } else {
        return;
      }
    }
    setState(() => _currentIndex = next);
    _loadTrack(_currentItem);
  }

  void _playPrev() {
    if (_queue.isEmpty) return;
    if (_position.inSeconds > 4) {
      _player.seek(Duration.zero);
      return;
    }
    int prev = _currentIndex - 1;
    if (prev < 0) prev = _queue.length - 1;
    setState(() => _currentIndex = prev);
    _loadTrack(_currentItem);
  }

  void _onTrackCompleted() {
    if (_repeat && _queue.length == 1) {
      _player.seek(Duration.zero);
      _player.play();
    } else {
      _playNext();
    }
  }

  // ---------------------------------------------------------------- Equalizer
  void _applyEqPreset(String name) {
    setState(() => _activeEqPreset = name);

    switch (name) {
      case 'Bass Boost':
        _setBands({'60Hz': 6.0, '230Hz': 4.0, '910Hz': 0.0, '4kHz': 0.0, '14kHz': 0.0});
        break;
      case 'Vocal Clarity':
        _setBands({'60Hz': -2.0, '230Hz': 1.0, '910Hz': 5.0, '4kHz': 3.0, '14kHz': 1.0});
        break;
      case 'Treble Boost':
        _setBands({'60Hz': 0.0, '230Hz': 0.0, '910Hz': 1.0, '4kHz': 4.0, '14kHz': 6.0});
        break;
      case 'Rock':
        _setBands({'60Hz': 4.5, '230Hz': 2.0, '910Hz': -1.0, '4kHz': 3.0, '14kHz': 4.0});
        break;
      case 'Pop':
        _setBands({'60Hz': 2.0, '230Hz': 3.0, '910Hz': 1.5, '4kHz': 2.5, '14kHz': 2.0});
        break;
      case 'Electronic':
        _setBands({'60Hz': 6.0, '230Hz': 3.5, '910Hz': 0.0, '4kHz': 2.0, '14kHz': 4.0});
        break;
      case 'Acoustic':
        _setBands({'60Hz': 2.5, '230Hz': 2.0, '910Hz': 3.0, '4kHz': 2.5, '14kHz': 2.0});
        break;
      case 'Flat':
      default:
        _setBands({'60Hz': 0.0, '230Hz': 0.0, '910Hz': 0.0, '4kHz': 0.0, '14kHz': 0.0});
        break;
    }
  }

  void _setBands(Map<String, double> bands) {
    setState(() => _eqBands.addAll(bands));
    _updateMpvEqualizer();
  }

  void _updateMpvEqualizer() {
    try {
      final b60 = _eqBands['60Hz'] ?? 0.0;
      final b230 = _eqBands['230Hz'] ?? 0.0;
      final b910 = _eqBands['910Hz'] ?? 0.0;
      final b4k = _eqBands['4kHz'] ?? 0.0;
      final b14k = _eqBands['14kHz'] ?? 0.0;

      final isFlat = b60 == 0 && b230 == 0 && b910 == 0 && b4k == 0 && b14k == 0;
      final dynamic plat = _player.platform;
      if (isFlat) {
        plat?.setProperty('af', '');
      } else {
        // Build mpv equalizer filter chain
        final filter = 'firequalizer=gain=\'if(lt(f,100),$b60,if(lt(f,500),$b230,if(lt(f,2000),$b910,if(lt(f,8000),$b4k,$b14k))))\'';
        plat?.setProperty('af', filter);
      }
    } catch (_) {}
  }

  void _openEqualizerDialog() {
    final presets = [
      ('Flat', tr(ref, 'equalizer_preset_flat')),
      ('Bass Boost', tr(ref, 'equalizer_preset_bass')),
      ('Vocal Clarity', tr(ref, 'equalizer_preset_vocal')),
      ('Treble Boost', tr(ref, 'equalizer_preset_treble')),
      ('Rock', tr(ref, 'equalizer_preset_rock')),
      ('Pop', tr(ref, 'equalizer_preset_pop')),
      ('Electronic', tr(ref, 'equalizer_preset_electronic')),
      ('Acoustic', tr(ref, 'equalizer_preset_acoustic')),
    ];

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final accent = Theme.of(context).colorScheme.primary;

          return AlertDialog(
            backgroundColor: const Color(0xFF141721),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                const Icon(Icons.equalizer_rounded, color: Colors.cyanAccent),
                const SizedBox(width: 12),
                Text(tr(ref, 'equalizer')),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('PRESETS', style: TextStyle(fontSize: 12, color: Colors.white54, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presets.map((p) {
                      final active = _activeEqPreset == p.$1;
                      return ChoiceChip(
                        label: Text(p.$2),
                        selected: active,
                        selectedColor: accent.withValues(alpha: 0.35),
                        backgroundColor: const Color(0xFF222634),
                        onSelected: (_) {
                          _applyEqPreset(p.$1);
                          setDlgState(() {});
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 24),
                  const Text('FREKVENSER (EQ BANDS)', style: TextStyle(fontSize: 12, color: Colors.white54, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: _eqBands.entries.map((entry) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${entry.value > 0 ? '+' : ''}${entry.value.toStringAsFixed(1)} dB', style: const TextStyle(fontSize: 11, color: Colors.white70)),
                          SizedBox(
                            height: 140,
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                value: entry.value,
                                min: -10.0,
                                max: 10.0,
                                divisions: 20,
                                activeColor: accent,
                                onChanged: (v) {
                                  setDlgState(() {
                                    _eqBands[entry.key] = v;
                                    _activeEqPreset = 'Custom';
                                  });
                                  _updateMpvEqualizer();
                                },
                              ),
                            ),
                          ),
                          Text(entry.key, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        ],
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr(ref, 'close')),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _playSub?.cancel();
    _bufSub?.cancel();
    _compSub?.cancel();
    _lyricsScrollCtrl.dispose();
    _player.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.watch(clientProvider);
    final accent = Theme.of(context).colorScheme.primary;

    final coverUrl = client?.imageUrl(_currentItem.id, 'Primary', maxWidth: 800);

    final artistName = _currentItem.artists.isNotEmpty
        ? _currentItem.artists.join(', ')
        : (_currentItem.albumArtist ?? 'Okänd artist');

    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      body: Stack(
        children: [
          // 1. Dynamic blurred backdrop
          if (coverUrl != null)
            Positioned.fill(
              child: Opacity(
                opacity: 0.28,
                child: CachedNetworkImage(
                  imageUrl: coverUrl,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => const SizedBox(),
                ),
              ),
            ),
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 70, sigmaY: 70),
              child: Container(color: const Color(0xCC090A0F)),
            ),
          ),

          // 2. Main Content
          SafeArea(
            child: Column(
              children: [
                // Top Header Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 18),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 28),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr(ref, 'music_player').toUpperCase(),
                            style: const TextStyle(
                              fontSize: 12,
                              letterSpacing: 1.3,
                              fontWeight: FontWeight.bold,
                              color: Colors.white54,
                            ),
                          ),
                          Text(
                            _currentItem.album ?? 'Jellyfin Music',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      const Spacer(),
                      // Equalizer Button
                      _TvControlIconButton(
                        icon: Icons.equalizer_rounded,
                        tooltip: tr(ref, 'equalizer'),
                        accent: accent,
                        isActive: _activeEqPreset != 'Flat',
                        onTap: _openEqualizerDialog,
                      ),
                      const SizedBox(width: 10),
                      // Lyrics Toggle Button
                      _TvControlIconButton(
                        icon: Icons.lyrics_rounded,
                        tooltip: tr(ref, 'lyrics'),
                        accent: accent,
                        isActive: _showLyrics,
                        onTap: () => setState(() => _showLyrics = !_showLyrics),
                      ),
                      const SizedBox(width: 10),
                      // Queue Toggle Button
                      _TvControlIconButton(
                        icon: Icons.queue_music_rounded,
                        tooltip: tr(ref, 'queue'),
                        accent: accent,
                        isActive: _showQueue,
                        onTap: () => setState(() => _showQueue = !_showQueue),
                      ),
                    ],
                  ),
                ),

                // Center Stage: Album Art or Synchronized Lyrics or Queue
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 48),
                    child: Row(
                      children: [
                        // Left / Center Album Artwork
                        Expanded(
                          flex: 5,
                          child: Center(
                            child: AnimatedScale(
                              scale: _playing ? 1.0 : 0.94,
                              duration: const Duration(milliseconds: 350),
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 380, maxHeight: 380),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color: accent.withValues(alpha: 0.35),
                                      blurRadius: 36,
                                      spreadRadius: 4,
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(20),
                                  child: coverUrl != null
                                      ? CachedNetworkImage(
                                          imageUrl: coverUrl,
                                          fit: BoxFit.cover,
                                          errorWidget: (context, url, error) => _buildAlbumFallback(accent),
                                        )
                                      : _buildAlbumFallback(accent),
                                ),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(width: 36),

                        // Right Pane: Synchronized Lyrics or Queue or Track Info
                        Expanded(
                          flex: 6,
                          child: _showLyrics
                              ? _buildLyricsPane(accent)
                              : (_showQueue ? _buildQueuePane(accent) : _buildTrackMetaPane(artistName, accent)),
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom Player Controls (Timeline, Play/Pause, Skip)
                _buildBottomControls(accent),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumFallback(Color accent) {
    return Container(
      color: const Color(0xFF1B1E2B),
      child: Center(
        child: Icon(Icons.album_rounded, size: 120, color: accent.withValues(alpha: 0.5)),
      ),
    );
  }

  Widget _buildTrackMetaPane(String artistName, Color accent) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _currentItem.name,
          style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 10),
        Text(
          artistName,
          style: TextStyle(fontSize: 20, color: accent, fontWeight: FontWeight.w600),
        ),
        if (_currentItem.album != null) ...[
          const SizedBox(height: 6),
          Text(
            _currentItem.album!,
            style: const TextStyle(fontSize: 15, color: Colors.white60),
          ),
        ],
        const SizedBox(height: 20),
        // Track specs chip (Year, Codec, Preset)
        Wrap(
          spacing: 10,
          children: [
            if (_currentItem.productionYear != null)
              _SpecChip(label: '${_currentItem.productionYear}'),
            if (_activeEqPreset != 'Flat')
              _SpecChip(label: 'EQ: $_activeEqPreset', highlight: true, accent: accent),
          ],
        ),
      ],
    );
  }

  Widget _buildLyricsPane(Color accent) {
    if (_loadingLyrics) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_lyrics.isEmpty) {
      return Center(
        child: Text(
          tr(ref, 'no_lyrics_found'),
          style: const TextStyle(color: Colors.white54, fontSize: 16),
        ),
      );
    }

    return ListView.builder(
      controller: _lyricsScrollCtrl,
      padding: const EdgeInsets.symmetric(vertical: 80),
      itemCount: _lyrics.length,
      itemBuilder: (ctx, i) {
        final line = _lyrics[i];
        final isActive = i == _activeLyricIndex;

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 250),
            style: TextStyle(
              fontSize: isActive ? 24 : 17,
              fontWeight: isActive ? FontWeight.w900 : FontWeight.w500,
              color: isActive ? Colors.white : Colors.white30,
              height: 1.4,
            ),
            child: Text(line.text),
          ),
        );
      },
    );
  }

  Widget _buildQueuePane(Color accent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${tr(ref, 'queue').toUpperCase()} (${_queue.length} låtar)',
          style: const TextStyle(fontSize: 13, letterSpacing: 1.2, fontWeight: FontWeight.bold, color: Colors.white54),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.builder(
            itemCount: _queue.length,
            itemBuilder: (ctx, i) {
              final track = _queue[i];
              final isCurrent = i == _currentIndex;

              return ListTile(
                selected: isCurrent,
                selectedTileColor: accent.withValues(alpha: 0.15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                leading: Icon(
                  isCurrent ? Icons.play_arrow_rounded : Icons.music_note_rounded,
                  color: isCurrent ? accent : Colors.white54,
                ),
                title: Text(
                  track.name,
                  style: TextStyle(
                    fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                    color: isCurrent ? Colors.white : Colors.white70,
                  ),
                ),
                subtitle: Text(
                  track.artists.firstOrNull ?? track.albumArtist ?? '',
                  style: const TextStyle(fontSize: 12, color: Colors.white38),
                ),
                onTap: () {
                  setState(() => _currentIndex = i);
                  _loadTrack(_currentItem);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBottomControls(Color accent) {
    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 20),
      child: Column(
        children: [
          // Scrub Timeline
          Row(
            children: [
              Text(_formatDuration(_position), style: const TextStyle(color: Colors.white60, fontSize: 13)),
              const SizedBox(width: 12),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    activeTrackColor: accent,
                    inactiveTrackColor: Colors.white24,
                    thumbColor: accent,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    trackHeight: 4,
                  ),
                  child: Slider(
                    value: progress,
                    onChanged: (v) {
                      final targetMs = (v * _duration.inMilliseconds).toInt();
                      _player.seek(Duration(milliseconds: targetMs));
                    },
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(_formatDuration(_duration), style: const TextStyle(color: Colors.white60, fontSize: 13)),
            ],
          ),

          const SizedBox(height: 10),

          // Action Buttons: Shuffle, Prev, Play/Pause, Next, Repeat
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Shuffle
              IconButton(
                icon: Icon(Icons.shuffle_rounded, color: _shuffle ? accent : Colors.white38),
                onPressed: () => setState(() => _shuffle = !_shuffle),
              ),
              const SizedBox(width: 20),

              // Prev
              _TvControlIconButton(
                icon: Icons.skip_previous_rounded,
                size: 32,
                accent: accent,
                onTap: _playPrev,
              ),
              const SizedBox(width: 24),

              // Big Play / Pause Button
              Focus(
                autofocus: true,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent &&
                      (event.logicalKey == LogicalKeyboardKey.select ||
                       event.logicalKey == LogicalKeyboardKey.enter ||
                       event.logicalKey == LogicalKeyboardKey.space)) {
                    _player.playOrPause();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: Builder(
                  builder: (ctx) {
                    final focused = Focus.of(ctx).hasFocus;
                    return AnimatedScale(
                      scale: focused ? 1.15 : 1.0,
                      duration: const Duration(milliseconds: 140),
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent,
                          boxShadow: focused
                              ? [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.7),
                                    blurRadius: 20,
                                    spreadRadius: 3,
                                  ),
                                ]
                              : const [],
                        ),
                        child: IconButton(
                          iconSize: 36,
                          icon: _buffering
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(color: Colors.black, strokeWidth: 3),
                                )
                              : Icon(
                                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: Colors.black,
                                ),
                          onPressed: () => _player.playOrPause(),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 24),

              // Next
              _TvControlIconButton(
                icon: Icons.skip_next_rounded,
                size: 32,
                accent: accent,
                onTap: _playNext,
              ),
              const SizedBox(width: 20),

              // Repeat
              IconButton(
                icon: Icon(Icons.repeat_rounded, color: _repeat ? accent : Colors.white38),
                onPressed: () => setState(() => _repeat = !_repeat),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpecChip extends StatelessWidget {
  const _SpecChip({required this.label, this.highlight = false, this.accent});

  final String label;
  final bool highlight;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: highlight && accent != null ? accent!.withValues(alpha: 0.2) : const Color(0xFF1B1E28),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlight && accent != null ? accent! : const Color(0x22FFFFFF),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: highlight && accent != null ? accent! : Colors.white70,
        ),
      ),
    );
  }
}

class _TvControlIconButton extends StatefulWidget {
  const _TvControlIconButton({
    required this.icon,
    this.tooltip,
    required this.accent,
    this.isActive = false,
    this.size = 24,
    required this.onTap,
  });

  final IconData icon;
  final String? tooltip;
  final Color accent;
  final bool isActive;
  final double size;
  final VoidCallback onTap;

  @override
  State<_TvControlIconButton> createState() => _TvControlIconButtonState();
}

class _TvControlIconButtonState extends State<_TvControlIconButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.space)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.15 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: Container(
          decoration: BoxDecoration(
            color: _focused
                ? widget.accent.withValues(alpha: 0.25)
                : (widget.isActive ? widget.accent.withValues(alpha: 0.15) : Colors.transparent),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? widget.accent : (widget.isActive ? widget.accent : Colors.transparent),
              width: 1.5,
            ),
          ),
          child: IconButton(
            tooltip: widget.tooltip,
            iconSize: widget.size,
            icon: Icon(
              widget.icon,
              color: _focused || widget.isActive ? widget.accent : Colors.white70,
            ),
            onPressed: widget.onTap,
          ),
        ),
      ),
    );
  }
}
