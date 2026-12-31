import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/download_service.dart';
import 'player_screen.dart';
import '../../core/external_metadata_service.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/syncplay.dart';
import '../../core/theme_song_service.dart';
import '../../core/track_selection.dart';
import '../navigation.dart';
import '../theme.dart';
import '../widgets/cards.dart';
import '../widgets/images.dart';
import '../widgets/server_offline_view.dart';
import '../widgets/subtitle_search_dialog.dart';
import '../widgets/syncplay_dialog.dart';
import '../widgets/track_picker.dart';
import 'library_screen.dart';

final itemProvider = FutureProvider.autoDispose.family<BaseItem, String>((ref, id) {
  ref.watch(dataVersionProvider);
  return ref.watch(apiProvider).item(id);
});

/// Media sources as resolved for *this user* (PlaybackInfo fills in the
/// server-side default audio/subtitle indices from the user's preferences).
final playbackSourcesProvider = FutureProvider.autoDispose.family<List<MediaSource>, String>((ref, id) async {
  ref.watch(dataVersionProvider);
  final api = ref.watch(apiProvider);
  try {
    final info = await api.playbackInfo(id);
    if (info.mediaSources.isNotEmpty) return info.mediaSources;
  } catch (_) {}
  return (await ref.watch(itemProvider(id).future)).mediaSources;
});

final similarProvider =
    FutureProvider.autoDispose.family<List<BaseItem>, String>((ref, id) => ref.watch(apiProvider).similar(id));
final seasonsProvider = FutureProvider.autoDispose.family<List<BaseItem>, String>((ref, id) {
  ref.watch(dataVersionProvider);
  return ref.watch(apiProvider).seasons(id);
});
final episodesProvider = FutureProvider.autoDispose.family<List<BaseItem>, (String, String)>((ref, a) {
  ref.watch(dataVersionProvider);
  return ref.watch(apiProvider).episodes(a.$1, seasonId: a.$2);
});
final seriesNextUpProvider = FutureProvider.autoDispose.family<BaseItem?, String>((ref, id) async {
  ref.watch(dataVersionProvider);
  return (await ref.watch(apiProvider).nextUp(seriesId: id, limit: 1)).firstOrNull;
});

/// Play an item immediately with automatically chosen tracks.
Future<void> quickPlay(BuildContext context, WidgetRef ref, BaseItem item) async {
  await ThemeSongService.instance.stop();
  var target = item;
  if (item.isSeries) {
    final api = ref.read(apiProvider);
    final next = (await api.nextUp(seriesId: item.id, limit: 1)).firstOrNull ??
        (await api.episodes(item.id)).firstOrNull;
    if (next == null || !context.mounted) return;
    target = next;
  }
  if (!context.mounted) return;
  await openPlayer(context, item: target, startTicks: target.userData.playbackPositionTicks);
  if (context.mounted) {
    final enabled = ref.read(localSettingsProvider).playThemeSongs;
    ThemeSongService.instance.playFor(
      api: ref.read(apiProvider),
      item: item,
      enabled: enabled,
    );
  }
}

class DetailsScreen extends ConsumerWidget {
  const DetailsScreen({super.key, required this.itemId, this.initialSeasonId});
  final String itemId;
  final String? initialSeasonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(itemProvider(itemId));
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        leading: IconButton(
          focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
          icon: const BackButtonIcon(),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        backgroundColor: Colors.transparent,
      ),
      body: item.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ServerOfflineView(
          error: e,
          onRetry: () => ref.invalidate(itemProvider(itemId)),
        ),
        data: (i) => _DetailsBody(item: i, initialSeasonId: initialSeasonId),
      ),
    );
  }
}

class _DetailsBody extends ConsumerStatefulWidget {
  const _DetailsBody({required this.item, this.initialSeasonId});
  final BaseItem item;
  final String? initialSeasonId;
  @override
  ConsumerState<_DetailsBody> createState() => _DetailsBodyState();
}

class _DetailsBodyState extends ConsumerState<_DetailsBody> {
  int _sourceIdx = 0;
  int? _audio;
  int _sub = -1;
  bool _tracksInitialised = false;
  List<MediaSource>? _liveSources;
  String? _seasonId;
  int? _overrideResumeTicks;
  late bool _fav = widget.item.userData.isFavorite;
  late bool _played = widget.item.userData.played;
  late final FocusNode _playFocusNode;
  late final ScrollController _scrollController;

  BaseItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    _playFocusNode = FocusNode(debugLabel: 'DetailsPlay');
    _scrollController = ScrollController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _playFocusNode.requestFocus();
        _startThemeSong();
      }
    });
  }

  void _startThemeSong() {
    final enabled = ref.read(localSettingsProvider).playThemeSongs;
    ThemeSongService.instance.playFor(
      api: ref.read(apiProvider),
      item: item,
      enabled: enabled,
    );
  }

  @override
  void didUpdateWidget(covariant _DetailsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.item.userData.playbackPositionTicks > 0) {
      _overrideResumeTicks = widget.item.userData.playbackPositionTicks;
    }
  }

  @override
  void dispose() {
    ThemeSongService.instance.stop();
    _playFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _initTracks(List<MediaSource> sources) {
    if (sources.isEmpty) return;
    final activeSrc = sources[_sourceIdx.clamp(0, sources.length - 1)];
    if (!_tracksInitialised) {
      _tracksInitialised = true;
      final mem = ref.read(trackMemoryProvider).get(trackMemoryKey(item));
      final choice = chooseTracks(activeSrc, ref.read(effectivePlaybackProvider), memory: mem);
      _audio = choice.audioIndex;
      _sub = choice.subtitleIndex;
    } else if (_sub >= 0 && !activeSrc.subtitleStreams.any((s) => s.index == _sub)) {
      final mem = ref.read(trackMemoryProvider).get(trackMemoryKey(item));
      final choice = chooseTracks(activeSrc, ref.read(effectivePlaybackProvider), memory: mem);
      _sub = choice.subtitleIndex;
    }
  }

  /// Queries fresh PlaybackInfo directly from the server so the subtitle list
  /// is always 100% up-to-date with server state.
  Future<List<MediaStream>?> _refreshLiveSubtitles() async {
    final api = ref.read(apiProvider);
    try {
      final info = await api.playbackInfo(item.id);
      if (info.mediaSources.isNotEmpty && mounted) {
        final idx = _sourceIdx.clamp(0, info.mediaSources.length - 1);
        final refreshedSrc = info.mediaSources[idx];
        setState(() {
          _liveSources = info.mediaSources;
          if (_sub >= 0 && !refreshedSrc.subtitleStreams.any((s) => s.index == _sub)) {
            final mem = ref.read(trackMemoryProvider).get(trackMemoryKey(item));
            _sub = chooseTracks(refreshedSrc, ref.read(effectivePlaybackProvider), memory: mem).subtitleIndex;
          }
        });
        return refreshedSrc.subtitleStreams;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _openOpenSubtitlesSearch(List<MediaSource> currentSources) async {
    final api = ref.read(apiProvider);
    BaseItem targetItem = item;
    if (item.isSeries) {
      final next = ref.read(seriesNextUpProvider(item.id)).value ??
          (await api.nextUp(seriesId: item.id, limit: 1)).firstOrNull ??
          (await api.episodes(item.id)).firstOrNull;
      if (next == null || !mounted) return;
      targetItem = next;
    }

    final activeSrc = currentSources.isEmpty
        ? null
        : currentSources[_sourceIdx.clamp(0, currentSources.length - 1)];
    final beforeIndices = activeSrc?.subtitleStreams.map((s) => s.index).toSet() ?? <int>{};

    final downloaded = await SubtitleSearchDialog.show(
      context,
      item: targetItem,
    );
    if (downloaded == null || !mounted) return;

    // Poll fresh PlaybackInfo from Jellyfin so the newly written .srt/.ass file is indexed
    List<MediaSource> freshSources = const [];
    for (final delayMs in [0, 450, 900, 1500]) {
      if (delayMs > 0) await Future.delayed(Duration(milliseconds: delayMs));
      try {
        final info = await api.playbackInfo(targetItem.id);
        if (info.mediaSources.isNotEmpty) {
          freshSources = info.mediaSources;
          final streams = freshSources.first.subtitleStreams;
          if (streams.any((s) => !beforeIndices.contains(s.index))) break;
        }
      } catch (_) {}
    }

    if (!mounted) return;

    if (targetItem.id == item.id && freshSources.isNotEmpty) {
      final idx = _sourceIdx.clamp(0, freshSources.length - 1);
      final src = freshSources[idx];
      final pickedIdx = findNewlyDownloadedSubtitleIndex(
        src.subtitleStreams,
        beforeIndices,
        downloadedLanguage: downloaded.threeLetterISOLanguageName,
      );
      setState(() {
        _liveSources = freshSources;
        if (pickedIdx != null) {
          _sub = pickedIdx;
          ref.read(trackMemoryProvider).remember(item, src, _audio, _sub);
        }
      });
    } else if (item.isSeries) {
      ref.read(trackMemoryProvider).set(
        trackMemoryKey(targetItem),
        subLang: downloaded.threeLetterISOLanguageName,
        subsOff: false,
      );
      if (_seasonId != null) {
        ref.invalidate(episodesProvider((item.id, _seasonId!)));
      }
    }

    ref.invalidate(playbackSourcesProvider(targetItem.id));
    ref.invalidate(itemProvider(targetItem.id));
  }

  void _play(List<MediaSource> sources, {bool restart = false}) {
    ThemeSongService.instance.stop();
    final src = sources.isEmpty ? null : sources[_sourceIdx.clamp(0, sources.length - 1)];
    if (src != null) ref.read(trackMemoryProvider).remember(item, src, _audio, _sub);
    final sp = ref.read(syncPlayProvider);
    if (sp.isInGroup) {
      ref.read(syncPlayProvider.notifier).setPlaylistItem(item.id);
    }
    final startPos = restart
        ? 0
        : ((_overrideResumeTicks != null && _overrideResumeTicks! > 0)
            ? _overrideResumeTicks!
            : item.userData.playbackPositionTicks);
    openPlayer(
      context,
      item: item,
      mediaSourceId: src?.id,
      audioIndex: _audio,
      subtitleIndex: _sub,
      startTicks: startPos,
    ).then((returnedTicks) {
      if (mounted) {
        _startThemeSong();
      }
      if (mounted) {
        setState(() {
          if (returnedTicks != null && returnedTicks > 0) {
            _overrideResumeTicks = returnedTicks;
          }
          _tracksInitialised = false;
          _liveSources = null;
        });
      }
      ref.invalidate(itemProvider(item.id));
      ref.invalidate(playbackSourcesProvider(item.id));
      if (item.seriesId != null) {
        ref.invalidate(seriesNextUpProvider(item.seriesId!));
        ref.invalidate(seasonsProvider(item.seriesId!));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _playFocusNode.requestFocus();
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(apiProvider);
    final cfg = ref.watch(configProvider);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 900;
    final pad = wide ? 48.0 : 16.0;
    final sources = item.isPlayable ? ref.watch(playbackSourcesProvider(item.id)) : const AsyncData(<MediaSource>[]);
    final srcList = _liveSources ?? sources.value ?? const <MediaSource>[];
    if (srcList.isNotEmpty) _initTracks(srcList);
    final src = srcList.isEmpty ? null : srcList[_sourceIdx.clamp(0, srcList.length - 1)];
    final logo = api.logoUrl(item);
    final resumeTicks = (_overrideResumeTicks != null && _overrideResumeTicks! > 0)
        ? _overrideResumeTicks!
        : item.userData.playbackPositionTicks;

    final rtData = !item.isEpisode ? ref.watch(mediaReviewsProvider(item)).value : null;
    final criticsScore = rtData?.tomatometerScore ?? item.criticRating?.round();
    final audienceScore = rtData?.audienceScore;
    final directors = item.people.where((p) => p.type == 'Director').toList();

    final meta = <String>[
      if (item.isEpisode && item.seriesName != null) item.seriesName!,
      if (item.episodeLabel != null) item.episodeLabel!,
      if (item.productionYear != null) '${item.productionYear}',
      if (item.officialRating != null) item.officialRating!,
      if (item.runtimeLabel != null && !item.isSeries) item.runtimeLabel!,
      if (item.isSeries && item.childCount != null)
        '${item.childCount} ${item.childCount == 1 ? tr(ref, 'season') : tr(ref, 'seasons')}',
    ];

    return Focus(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
          final curFocus = FocusManager.instance.primaryFocus;
          if (curFocus == _playFocusNode) {
            if (_scrollController.hasClients && _scrollController.offset > 4) {
              _scrollController.animateTo(
                0,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
              );
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          }
          final moved = curFocus?.focusInDirection(TraversalDirection.up) ?? false;
          if (moved) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  _playFocusNode.hasFocus &&
                  _scrollController.hasClients &&
                  _scrollController.offset > 4) {
                _scrollController.animateTo(
                  0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                );
              }
            });
            return KeyEventResult.handled;
          }
          if (_scrollController.hasClients && _scrollController.offset > 8) {
            if (_scrollController.offset <= 450) {
              _scrollController.animateTo(
                0,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
              );
              _playFocusNode.requestFocus();
            } else {
              final target = (_scrollController.offset - 400).clamp(0.0, _scrollController.position.maxScrollExtent);
              _scrollController.animateTo(
                target,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
              );
              if (target <= 60) {
                _playFocusNode.requestFocus();
              }
            }
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: CustomScrollView(
        controller: _scrollController,
        slivers: [
      // ------------------------------------------------ Backdrop + header
      SliverToBoxAdapter(
        child: Stack(children: [
          SizedBox(
            height: wide ? size.height * 0.62 : size.width * 0.75,
            width: double.infinity,
            child: NetImage(api.backdropUrl(item) ?? api.thumbUrl(item), alignment: Alignment.topCenter),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, 0.5, 1],
                  colors: [Colors.black45, Colors.transparent, Theme.of(context).scaffoldBackgroundColor],
                ),
              ),
            ),
          ),
          if (wide)
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    stops: [0, 0.55],
                    colors: [Color(0xEE0B0B0F), Colors.transparent],
                  ),
                ),
              ),
            ),
          Positioned(
            left: pad,
            right: wide ? size.width * 0.4 : pad,
            bottom: 8,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (item.isEpisode) ...[
                if (logo != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: wide ? 60 : 45, maxWidth: 350),
                      child: NetImage(
                        logo,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        transparentBackground: true,
                        fallbackWidget: (item.seriesName != null && item.seriesName!.isNotEmpty)
                            ? Text(
                                item.seriesName!,
                                style: (wide ? Theme.of(context).textTheme.titleLarge : Theme.of(context).textTheme.titleMedium)
                                    ?.copyWith(color: Colors.white70, fontWeight: FontWeight.bold),
                              )
                            : null,
                      ),
                    ),
                  )
                else if (item.seriesName != null && item.seriesName!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      item.seriesName!,
                      style: (wide ? Theme.of(context).textTheme.titleLarge : Theme.of(context).textTheme.titleMedium)
                          ?.copyWith(color: Colors.white70, fontWeight: FontWeight.bold),
                    ),
                  ),
                Text(
                  _formatEpisodeTitle(ref, item),
                  style: (wide ? Theme.of(context).textTheme.headlineMedium : Theme.of(context).textTheme.titleLarge)
                      ?.copyWith(fontWeight: FontWeight.w900),
                ),
              ] else ...[
                if (logo != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: wide ? 120 : 80, maxWidth: 400),
                    child: NetImage(
                      logo,
                      fit: BoxFit.contain,
                      alignment: Alignment.centerLeft,
                      transparentBackground: true,
                      fallbackWidget: Text(
                        item.name,
                        style: (wide ? Theme.of(context).textTheme.displaySmall : Theme.of(context).textTheme.headlineMedium)
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ),
                  )
                else
                  Text(
                    item.name,
                    style: (wide ? Theme.of(context).textTheme.displaySmall : Theme.of(context).textTheme.headlineMedium)
                        ?.copyWith(fontWeight: FontWeight.w900),
                  ),
              ],
            ]),
          ),
        ]),
      ),
      // ------------------------------------------------ Info
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        sliver: SliverToBoxAdapter(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (cfg.features.showRatings && item.communityRating != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.star_rounded, color: Colors.amber, size: 16),
                      const SizedBox(width: 4),
                      Text(
                        item.communityRating!.toStringAsFixed(1),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                    ]),
                  ),
                if (cfg.features.showRatings && criticsScore != null)
                  _RtScorePill(
                    emoji: criticsScore >= 60 ? '🍅' : '🟢',
                    score: '$criticsScore%',
                    label: rtData?.tomatometerCertified == true
                        ? tr(ref, 'certified_fresh')
                        : (criticsScore >= 60 ? tr(ref, 'fresh') : tr(ref, 'rotten')),
                    color: criticsScore >= 60 ? const Color(0xFFFA320A) : const Color(0xFF2ECC71),
                  ),
                if (cfg.features.showRatings && audienceScore != null)
                  _RtScorePill(
                    emoji: '🍿',
                    score: '$audienceScore%',
                    label: tr(ref, 'audience_score'),
                    color: audienceScore >= 60 ? const Color(0xFFF5A623) : Colors.white54,
                  ),
                if (cfg.features.showRatings && rtData?.metacriticScore != null)
                  _Pill('MC ${rtData!.metacriticScore}'),
                for (final m in meta) Text(m, style: const TextStyle(color: Colors.white70)),
                if ((item.runTimeTicks ?? 0) > 0 && !item.isSeries)
                  Builder(
                    builder: (context) {
                      final totalTicks = item.runTimeTicks ?? 0;
                      final remTicks = (totalTicks - resumeTicks).clamp(0, totalTicks);
                      final remMs = remTicks ~/ 10000;
                      if (remMs <= 60000) return const SizedBox.shrink();
                      final end = DateTime.now().add(Duration(milliseconds: remMs));
                      final hh = end.hour.toString().padLeft(2, '0');
                      final mm = end.minute.toString().padLeft(2, '0');
                      return _Pill(
                        tr(ref, 'ends_at_time').replaceAll('{time}', '$hh:$mm'),
                        icon: Icons.schedule_rounded,
                      );
                    },
                  ),
                if (src?.resolutionLabel != null) _Pill(src!.resolutionLabel!),
                if (src != null && src.subtitleStreams.isNotEmpty)
                  _Pill('CC ${src.subtitleStreams.length}', icon: Icons.closed_caption),
              ]),
              const SizedBox(height: 16),
              // ---------------- Action buttons
              Wrap(spacing: 10, runSpacing: 10, children: [
                if (item.isPlayable)
                  FilledButton.icon(
                    focusNode: _playFocusNode,
                    autofocus: true,
                    style: tvWhiteButtonStyle(Theme.of(context).colorScheme.primary),
                    onPressed: () => _play(srcList),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(resumeTicks > 0
                        ? '${tr(ref, 'resume_from')} ${_fmt(Duration(microseconds: resumeTicks ~/ 10))}'
                        : tr(ref, 'play')),
                  ),
                if (item.isPlayable && resumeTicks > 0)
                  _ExpandingTvActionButton(
                    icon: Icons.replay,
                    label: tr(ref, 'from_start'),
                    onPressed: () => _play(srcList, restart: true),
                  ),
                if (item.isSeries) _SeriesPlayButton(series: item, focusNode: _playFocusNode),
                if (cfg.features.showTrailers && (item.remoteTrailers.isNotEmpty || item.localTrailerCount > 0))
                  _ExpandingTvActionButton(
                    icon: Icons.movie_creation_outlined,
                    label: tr(ref, 'trailer'),
                    onPressed: () async {
                      if (item.localTrailerCount > 0) {
                        final t = await api.localTrailers(item.id);
                        if (t.isNotEmpty && context.mounted) {
                          openPlayer(context, item: t.first);
                          return;
                        }
                      }
                      if (item.remoteTrailers.isNotEmpty) {
                        launchUrl(Uri.parse(item.remoteTrailers.first), mode: LaunchMode.externalApplication);
                      }
                    },
                  ),
                if (item.isPlayable)
                  Builder(builder: (ctx) {
                    final syncPlay = ref.watch(syncPlayProvider);
                    return _ExpandingTvActionButton(
                      icon: syncPlay.isInGroup ? Icons.groups_rounded : Icons.group_add_outlined,
                      iconColor: syncPlay.isInGroup ? Theme.of(context).colorScheme.primary : null,
                      label: syncPlay.isInGroup
                          ? 'SyncPlay (${syncPlay.activeGroup!.groupName})'
                          : 'SyncPlay',
                      onPressed: () {
                        showSyncPlayDialog(context, defaultGroupName: 'Watch Party: ${item.name}');
                      },
                    );
                  }),
                _ExpandingTvActionButton(
                  icon: _fav ? Icons.favorite : Icons.favorite_border,
                  label: tr(ref, 'favorite'),
                  iconColor: _fav ? Theme.of(context).colorScheme.primary : null,
                  onPressed: () async {
                    setState(() => _fav = !_fav);
                    await api.setFavorite(item.id, _fav);
                  },
                ),
                _ExpandingTvActionButton(
                  icon: _played ? Icons.check_circle : Icons.check_circle_outline,
                  label: tr(ref, 'watched'),
                  iconColor: _played ? Theme.of(context).colorScheme.primary : null,
                  onPressed: () async {
                    setState(() => _played = !_played);
                    await api.setPlayed(item.id, _played);
                    if (_played) {
                      setState(() => _overrideResumeTicks = 0);
                    }
                  },
                ),
                if (item.isPlayable || item.isSeries)
                  _ExpandingTvActionButton(
                    icon: Icons.subtitles_rounded,
                    label: tr(ref, 'sub_search_btn'),
                    onPressed: () => _openOpenSubtitlesSearch(srcList),
                  ),
                if (item.isPlayable)
                  _DownloadActionButton(
                    item: item,
                    mediaSourceId: src?.id ?? (item.mediaSources.firstOrNull?.id ?? ''),
                  ),
              ]),
              // ---------------- Plex-style track pickers (live server-synced)
              if (item.isPlayable) ...[
                const SizedBox(height: 18),
                if (srcList.isNotEmpty)
                  TrackSelectorPanel(
                    sources: srcList,
                    sourceIndex: _sourceIdx,
                    audioIndex: _audio,
                    subtitleIndex: _sub,
                    onSourceChanged: (i) => setState(() {
                      _sourceIdx = i;
                      final c = chooseTracks(srcList[i], ref.read(effectivePlaybackProvider));
                      _audio = c.audioIndex;
                      _sub = c.subtitleIndex;
                    }),
                    onAudioChanged: (a) {
                      setState(() => _audio = a);
                      if (src != null) ref.read(trackMemoryProvider).remember(item, src, _audio, _sub);
                    },
                    onSubtitleChanged: (s) {
                      setState(() => _sub = s);
                      if (src != null) ref.read(trackMemoryProvider).remember(item, src, _audio, _sub);
                    },
                    onRefreshSubtitles: _refreshLiveSubtitles,
                    onSearchSubtitles: () => _openOpenSubtitlesSearch(srcList),
                  )
                else
                  sources.when(
                    loading: () => const LinearProgressIndicator(minHeight: 2),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (_) => const SizedBox.shrink(),
                  ),
              ],
              if (item.tagline != null) ...[
                const SizedBox(height: 18),
                Text(item.tagline!, style: const TextStyle(fontStyle: FontStyle.italic, color: Colors.white70)),
              ],
              if (item.overview != null) ...[
                const SizedBox(height: 12),
                Text(item.overview!, style: const TextStyle(height: 1.5, color: Colors.white)),
              ],
              const SizedBox(height: 14),
              if (item.genres.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${tr(ref, 'genres')}: ', style: const TextStyle(color: Colors.white54)),
                    for (final g in item.genres)
                      FocusableCard(
                        borderRadius: 16,
                        focusScale: 1.05,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => LibraryScreen(
                              title: g,
                              includeItemTypes: item.isSeries ? 'Series' : 'Movie',
                              genre: g,
                            ),
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(g, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              if (directors.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${tr(ref, 'director')}: ', style: const TextStyle(color: Colors.white54)),
                    for (final d in directors.take(3))
                      FocusableCard(
                        borderRadius: 16,
                        focusScale: 1.05,
                        onTap: () => openItem(
                          context,
                          BaseItem({'Id': d.id, 'Name': d.name, 'Type': 'Person'}),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(d.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              if (item.studios.isNotEmpty)
                Text.rich(TextSpan(children: [
                  TextSpan(text: '${tr(ref, 'studio')}: ', style: const TextStyle(color: Colors.white54)),
                  TextSpan(text: item.studios.take(3).join(', ')),
                ])),
              const SizedBox(height: 20),
            ]),
          ),
        ),
      ),
      // ------------------------------------------------ Seasons / episodes
      if (item.isSeries) ..._seasonSlivers(pad),
      // ------------------------------------------------ Cast
      if (cfg.features.showCastAndCrew && item.people.isNotEmpty)
        SliverToBoxAdapter(
          child: MediaRow(
            title: tr(ref, 'cast_crew'),
            height: 202,
            children: [
              for (final p in item.people.take(30))
                SizedBox(
                  width: 100,
                  child: Column(children: [
                    FocusableCard(
                      borderRadius: 60,
                      onTap: () => openItem(context, BaseItem({'Id': p.id, 'Name': p.name, 'Type': 'Person'})),
                      child: ClipOval(
                        child: SizedBox(
                          width: 90,
                          height: 90,
                          child: NetImage(
                            p.primaryImageTag == null
                                ? null
                                : api.imageUrl(p.id, 'Primary', tag: p.primaryImageTag, maxWidth: 200),
                            fallbackText: p.name.isEmpty ? '' : p.name[0],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(p.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    if (p.role != null && p.role!.isNotEmpty)
                      Text(p.role!, maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: Colors.white54)),
                  ]),
                ),
            ],
          ),
        ),
      // ------------------------------------------------ Rotten Tomatoes Reviews & Consensus
      if (rtData != null && (rtData.hasAnyScore || rtData.hasAnyReviews))
        SliverToBoxAdapter(
          child: _RottenTomatoesSection(
            data: rtData,
            itemTitle: item.name,
            pad: pad,
          ),
        ),
      // ------------------------------------------------ Similar
      if (!item.isEpisode)
        SliverToBoxAdapter(
          child: ref.watch(similarProvider(item.id)).maybeWhen(
                data: (rawList) {
                  final list = deduplicateMediaItems(rawList);
                  if (list.isEmpty) return const SizedBox.shrink();
                  return MediaRow(
                    title: tr(ref, 'more_like_this'),
                    height: (wide ? 160 : 120) * 1.5 + 60,
                    children: [for (final s in list) PosterCard(s, width: wide ? 160 : 120)],
                  );
                },
                orElse: () => const SizedBox.shrink(),
              ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 48)),
        ],
      ),
    );
  }

  List<Widget> _seasonSlivers(double pad) {
    final seasons = ref.watch(seasonsProvider(item.id));
    return seasons.when(
      loading: () => [const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator()))],
      error: (e, _) => [
        SliverToBoxAdapter(
          child: ServerOfflineView(
            error: e,
            compact: true,
            onRetry: () => ref.invalidate(seasonsProvider(item.id)),
          ),
        ),
      ],
      data: (list) {
        if (list.isEmpty) return [];
        _seasonId ??= widget.initialSeasonId ??
            list.firstWhere((s) => !s.userData.played, orElse: () => list.first).id;
        final episodes = ref.watch(episodesProvider((item.id, _seasonId!)));
        return [
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pad),
                children: [
                  for (final s in list)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: _SeasonPill(
                        label: _formatSeasonName(ref, s.name, s.indexNumber),
                        selected: s.id == _seasonId,
                        onTap: () => setState(() => _seasonId = s.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
          episodes.when(
            loading: () => const SliverToBoxAdapter(
                child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))),
            error: (e, _) => SliverToBoxAdapter(
              child: ServerOfflineView(
                error: e,
                compact: true,
                onRetry: () => ref.invalidate(episodesProvider((item.id, _seasonId!))),
              ),
            ),
            data: (eps) => SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 8),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (!ref.read(sessionProvider).isGuest && eps.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () {
                                final dl = ref.read(downloadsProvider.notifier);
                                final existingIds = ref.read(downloadsProvider).map((t) => t.itemId).toSet();
                                var queued = 0;
                                for (final ep in eps) {
                                  if (existingIds.contains(ep.id)) continue;
                                  dl.download(ep);
                                  queued++;
                                }
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      queued > 0
                                          ? tr(ref, 'dl_queued_count').replaceAll('{count}', '$queued')
                                          : tr(ref, 'dl_all_already_queued'),
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                              label: Text(tr(ref, 'dl_season')),
                            ),
                            OutlinedButton.icon(
                              onPressed: () {
                                final dl = ref.read(downloadsProvider.notifier);
                                final existingIds = ref.read(downloadsProvider).map((t) => t.itemId).toSet();
                                final unwatched = eps.where((e) => !e.userData.played && !existingIds.contains(e.id)).take(3).toList();
                                for (final ep in unwatched) {
                                  dl.download(ep);
                                }
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      unwatched.isNotEmpty
                                          ? tr(ref, 'dl_queued_count').replaceAll('{count}', '${unwatched.length}')
                                          : tr(ref, 'dl_all_already_queued'),
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.downloading_rounded, size: 18),
                              label: Text(tr(ref, 'dl_next_3')),
                            ),
                          ],
                        ),
                      ),
                    ),
                  SliverList.separated(
                    itemCount: eps.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, i) => EpisodeTile(eps[i]),
                  ),
                ],
              ),
            ),
          ),
        ];
      },
    );
  }
}

String _formatEpisodeTitle(WidgetRef ref, BaseItem item) {
  var name = item.name.trim();
  final epMatch = RegExp(r'^Episode\s*(\d+)$', caseSensitive: false).firstMatch(name);
  if (epMatch != null) {
    name = '${tr(ref, 'episode')} ${epMatch.group(1)}';
  }
  return name;
}

String _formatSeasonName(WidgetRef ref, String name, [int? indexNumber]) {
  final trimmed = name.trim();
  final matchEn = RegExp(r'^Season\s*(\d+)$', caseSensitive: false).firstMatch(trimmed);
  if (matchEn != null) {
    return '${tr(ref, 'season')} ${matchEn.group(1)}';
  }
  final matchSv = RegExp(r'^Säsong\s*(\d+)$', caseSensitive: false).firstMatch(trimmed);
  if (matchSv != null) {
    return '${tr(ref, 'season')} ${matchSv.group(1)}';
  }
  if (trimmed.toLowerCase() == 'specials' || trimmed.toLowerCase() == 'specialer') {
    return tr(ref, 'specials');
  }
  if (indexNumber != null && (trimmed.isEmpty || trimmed.toLowerCase().startsWith('season'))) {
    return '${tr(ref, 'season')} $indexNumber';
  }
  return name;
}

String _fmt(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}';
}

class _SeriesPlayButton extends ConsumerWidget {
  const _SeriesPlayButton({required this.series, this.focusNode});
  final BaseItem series;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = ref.watch(seriesNextUpProvider(series.id)).value;
    return FilledButton.icon(
      focusNode: focusNode,
      autofocus: true,
      style: tvWhiteButtonStyle(Theme.of(context).colorScheme.primary),
      onPressed: () => quickPlay(context, ref, series).then((_) {
        if (context.mounted && focusNode != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            focusNode!.requestFocus();
          });
        }
      }),
      icon: const Icon(Icons.play_arrow_rounded),
      label: Text(next == null
          ? tr(ref, 'play')
          : '${next.userData.playbackPositionTicks > 0 ? tr(ref, 'resume') : tr(ref, 'play')} ${next.episodeLabel ?? ''}'),
    );
  }
}

class EpisodeTile extends ConsumerWidget {
  const EpisodeTile(this.ep, {super.key});
  final BaseItem ep;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final wide = MediaQuery.sizeOf(context).width > 700;
    final subs = ep.mediaStreams.where((s) => s.isSubtitle).toList();
    final subLangs = subs.map((s) => s.language?.toUpperCase()).whereType<String>().toSet().take(4).join(' · ');
    return FocusableCard(
      focusScale: 1.02,
      onTap: () => openItem(context, ep),
      onLongPress: () => showItemQuickActions(context, ref, ep),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: wide ? 240 : 150,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  NetImage(api.thumbUrl(ep, width: 480), fallbackText: ep.name),
                  const Center(child: Icon(Icons.play_circle_outline, size: 40, color: Colors.white70)),
                  if ((ep.userData.playedPercentage ?? 0) > 0)
                    Positioned(left: 0, right: 0, bottom: 0, child: ProgressStrip(ep.userData.playedPercentage! / 100)),
                  if (ep.userData.played)
                    const Positioned(top: 6, right: 6, child: Icon(Icons.check_circle, size: 20)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${ep.indexNumber ?? ''}. ${ep.name}',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Row(children: [
                if (ep.runtimeLabel != null)
                  Text(ep.runtimeLabel!, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                if (subs.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  const Icon(Icons.closed_caption, size: 16, color: Colors.white54),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(subLangs.isEmpty ? '${subs.length}' : subLangs,
                        overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  ),
                ],
              ]),
              if (ep.overview != null) ...[
                const SizedBox(height: 6),
                Text(ep.overview!,
                    maxLines: wide ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.35)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _SeasonPill extends StatefulWidget {
  const _SeasonPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SeasonPill> createState() => _SeasonPillState();
}

class _SeasonPillState extends State<_SeasonPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Center(
      child: AnimatedScale(
        scale: _focused ? 1.06 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            onFocusChange: (f) {
              if (mounted && _focused != f) {
                setState(() => _focused = f);
              }
            },
            borderRadius: BorderRadius.circular(20),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: BoxDecoration(
                color: _focused
                    ? Colors.white
                    : (widget.selected ? accent.withValues(alpha: 0.24) : const Color(0xFF181A24)),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _focused
                      ? Colors.white
                      : (widget.selected ? accent : Colors.white12),
                  width: _focused || widget.selected ? 1.6 : 1.0,
                ),
                boxShadow: _focused
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.45),
                          blurRadius: 12,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: _focused || widget.selected ? FontWeight.w700 : FontWeight.w500,
                  color: _focused ? Colors.black : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.icon});
  final String text;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(border: Border.all(color: Colors.white38), borderRadius: BorderRadius.circular(4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: Colors.white70), const SizedBox(width: 3)],
          Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white70)),
        ]),
      );
}

class _ExpandingTvActionButton extends StatefulWidget {
  const _ExpandingTvActionButton({
    this.icon,
    this.iconWidget,
    required this.label,
    required this.onPressed,
    this.iconColor,
  }) : assert(icon != null || iconWidget != null);

  final IconData? icon;
  final Widget? iconWidget;
  final String label;
  final VoidCallback onPressed;
  final Color? iconColor;

  @override
  State<_ExpandingTvActionButton> createState() => _ExpandingTvActionButtonState();
}

class _ExpandingTvActionButtonState extends State<_ExpandingTvActionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      child: Tooltip(
        message: widget.label,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: _focused ? accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color: _focused ? accent : Colors.white30,
              width: _focused ? 2.5 : 1.2,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.45),
                      blurRadius: 10,
                      spreadRadius: 1,
                    )
                  ]
                : null,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(30),
            onTap: widget.onPressed,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: _focused ? 16 : 14,
                vertical: 12,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  widget.iconWidget ??
                      Icon(
                        widget.icon,
                        size: 20,
                        color: widget.iconColor ?? (_focused ? Colors.white : Colors.white70),
                      ),
                  ClipRect(
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: _focused
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(width: 8),
                                Text(
                                  widget.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            )
                          : const SizedBox.shrink(),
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

class _RtScorePill extends StatelessWidget {
  const _RtScorePill({
    required this.emoji,
    required this.score,
    required this.label,
    required this.color,
  });

  final String emoji;
  final String score;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 4),
          Text(
            score,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Colors.white),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white70),
          ),
        ],
      ),
    );
  }
}

class _RottenTomatoesSection extends ConsumerWidget {
  const _RottenTomatoesSection({
    required this.data,
    required this.itemTitle,
    required this.pad,
  });

  final ExternalMediaReviews data;
  final String itemTitle;
  final double pad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allReviews = [...data.criticReviews, ...data.audienceReviews];

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Wrap(
              spacing: 16,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('🍅', style: TextStyle(fontSize: 20)),
                    const SizedBox(width: 8),
                    Text(
                      tr(ref, 'reviews_and_ratings'),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                    ),
                  ],
                ),
                if (data.tomatometerScore != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1B26),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: data.tomatometerScore! >= 60
                            ? const Color(0xFFFA320A).withValues(alpha: 0.45)
                            : const Color(0xFF2ECC71).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(data.tomatometerScore! >= 60 ? '🍅' : '🟢', style: const TextStyle(fontSize: 16)),
                        const SizedBox(width: 6),
                        Text(
                          '${data.tomatometerScore}%',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${tr(ref, 'tomatometer')}${data.criticReviewCount != null ? ' (${data.criticReviewCount})' : ''}',
                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                if (data.audienceScore != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1B26),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFF5A623).withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('🍿', style: TextStyle(fontSize: 16)),
                        const SizedBox(width: 6),
                        Text(
                          '${data.audienceScore}%',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${tr(ref, 'audience_score')}${data.audienceRatingCount != null ? ' (${data.audienceRatingCount})' : ''}',
                          style: const TextStyle(fontSize: 12, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (data.criticsConsensus != null && data.criticsConsensus!.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 12, pad, 4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141622),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.format_quote_rounded, color: Color(0xFFFA320A), size: 24),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(ref, 'critics_consensus').toUpperCase(),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: Color(0xFFFA320A),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              data.criticsConsensus!,
                              style: const TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                                color: Colors.white,
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (allReviews.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 175,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pad, vertical: 6),
                itemCount: allReviews.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (ctx, idx) {
                  final rev = allReviews[idx];
                  return _ReviewCard(
                    review: rev,
                    onTap: () => showDialog(
                      context: context,
                      builder: (_) => _ReviewReaderDialog(
                        reviews: allReviews,
                        initialIndex: idx,
                        itemTitle: itemTitle,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReviewCard extends ConsumerWidget {
  const _ReviewCard({required this.review, required this.onTap});
  final ExternalReviewItem review;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCritic = review.isCritic;
    final badgeEmoji = isCritic ? (review.isPositive ? '🍅' : '🟢') : '🍿';
    final badgeColor = isCritic
        ? (review.isPositive ? const Color(0xFFFA320A) : const Color(0xFF2ECC71))
        : const Color(0xFFF5A623);
    final scoreLabel = review.starScore != null
        ? '★ ${review.starScore!.toStringAsFixed(1)}/5'
        : (isCritic ? (review.isPositive ? tr(ref, 'fresh') : tr(ref, 'rotten')) : tr(ref, 'audience_reviews'));

    return SizedBox(
      width: 310,
      child: FocusableCard(
        borderRadius: 12,
        focusScale: 1.03,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF151722),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      '$badgeEmoji $scoreLabel',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      review.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                    ),
                  ),
                  if (review.isTopCritic)
                    const Icon(Icons.verified_rounded, size: 15, color: Colors.amber),
                ],
              ),
              if (review.publication != null && review.publication!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  review.publication!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.white54),
                ),
              ],
              const SizedBox(height: 8),
              Expanded(
                child: Text(
                  review.quote,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, height: 1.38, color: Colors.white70),
                ),
              ),
              if (review.date != null && review.date!.isNotEmpty)
                Align(
                  alignment: Alignment.bottomRight,
                  child: Text(
                    review.date!,
                    style: const TextStyle(fontSize: 10.5, color: Colors.white38),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewReaderDialog extends ConsumerStatefulWidget {
  const _ReviewReaderDialog({
    required this.reviews,
    required this.initialIndex,
    required this.itemTitle,
  });

  final List<ExternalReviewItem> reviews;
  final int initialIndex;
  final String itemTitle;

  @override
  ConsumerState<_ReviewReaderDialog> createState() => _ReviewReaderDialogState();
}

class _ReviewReaderDialogState extends ConsumerState<_ReviewReaderDialog> {
  late int _idx = widget.initialIndex;

  @override
  Widget build(BuildContext context) {
    final rev = widget.reviews[_idx];
    final isCritic = rev.isCritic;
    final emoji = isCritic ? (rev.isPositive ? '🍅' : '🟢') : '🍿';

    return Dialog(
      backgroundColor: const Color(0xFF151722),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Colors.white24),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 24)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rev.author,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                        if (rev.publication != null && rev.publication!.isNotEmpty)
                          Text(
                            rev.publication!,
                            style: const TextStyle(fontSize: 13, color: Colors.white60),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    '${_idx + 1} / ${widget.reviews.length}',
                    style: const TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Flexible(
                child: SingleChildScrollView(
                  child: Text(
                    '"${rev.quote}"',
                    style: const TextStyle(fontSize: 15, height: 1.55, color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (rev.starScore != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '★ ${rev.starScore!.toStringAsFixed(1)}/5',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  if (rev.date != null) ...[
                    const SizedBox(width: 10),
                    Text(rev.date!, style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  ],
                  const Spacer(),
                  if (widget.reviews.length > 1) ...[
                    OutlinedButton(
                      onPressed: _idx > 0 ? () => setState(() => _idx--) : null,
                      child: const Icon(Icons.chevron_left_rounded),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _idx < widget.reviews.length - 1 ? () => setState(() => _idx++) : null,
                      child: const Icon(Icons.chevron_right_rounded),
                    ),
                    const SizedBox(width: 12),
                  ],
                  FilledButton(
                    autofocus: true,
                    style: tvWhiteButtonStyle(Theme.of(context).colorScheme.primary),
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr(ref, 'close')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}




class _DownloadActionButton extends ConsumerWidget {
  const _DownloadActionButton({required this.item, required this.mediaSourceId});
  final BaseItem item;
  final String? mediaSourceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(downloadTaskProvider(item.id));
    final notifier = ref.read(downloadsProvider.notifier);

    if (task == null) {
      return _ExpandingTvActionButton(
        icon: Icons.file_download_outlined,
        label: tr(ref, 'download'),
        onPressed: () {
          notifier.download(item, mediaSourceId: mediaSourceId);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${tr(ref, 'downloading')} ${item.name}'),
              duration: const Duration(seconds: 2),
            ),
          );
        },
      );
    }

    if (task.isCompleted) {
      return _ExpandingTvActionButton(
        icon: Icons.download_done_rounded,
        iconColor: Colors.greenAccent,
        label: tr(ref, 'downloaded'),
        onPressed: () {
          Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
            builder: (_) => PlayerScreen(
              item: task.item,
              mediaSourceId: task.mediaSourceId,
              startTicks: task.positionTicks,
              offlineTask: task,
            ),
          ));
        },
      );
    }

    if (task.status == DownloadStatus.downloading) {
      final pct = (task.progress * 100).toInt();
      return _ExpandingTvActionButton(
        iconWidget: const SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
        label: '${tr(ref, 'downloads_status_downloading')} $pct%',
        onPressed: () => notifier.pause(item.id),
      );
    }

    if (task.status == DownloadStatus.paused) {
      return _ExpandingTvActionButton(
        icon: Icons.play_arrow_rounded,
        label: tr(ref, 'downloads_resume'),
        onPressed: () => notifier.resume(item.id),
      );
    }

    return _ExpandingTvActionButton(
      icon: Icons.refresh_rounded,
      label: task.status == DownloadStatus.failed ? tr(ref, 'retry') : tr(ref, 'downloads_status_queued'),
      onPressed: () => notifier.resume(item.id),
    );
  }
}
