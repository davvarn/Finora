import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/jellyfin_client.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/server_config.dart';
import '../../core/session.dart';
import '../../core/syncplay.dart';
import '../navigation.dart';
import '../theme.dart';
import '../widgets/ambient_backdrop.dart';
import '../widgets/cards.dart';
import '../widgets/genre_picker_sheet.dart';
import '../widgets/images.dart';
import '../widgets/server_offline_view.dart';
import '../widgets/syncplay_dialog.dart';

enum SectionStyle { poster, landscape, library }

class HomeSection {
  final String title;
  final SectionStyle style;
  final List<BaseItem> items;
  final VoidCallback Function(BuildContext)? seeAll;
  final String? category; // 'movies', 'series', 'resume', etc.
  HomeSection(this.title, this.style, this.items, {this.seeAll, this.category});
}

class HomeData {
  final List<BaseItem> hero;
  final List<HomeSection> sections;
  final List<BaseItem> favorites;
  HomeData(this.hero, this.sections, {this.favorites = const []});
}

const _videoTypes = 'Movie,Series';

final homeDataProvider = FutureProvider.autoDispose<HomeData>((ref) async {
  ref.keepAlive();
  ref.watch(dataVersionProvider);
  final lang = ref.watch(appLocaleProvider);
  final api = ref.watch(apiProvider);
  final cfg = ref.watch(configProvider).home;

  final viewsFuture = ref.watch(userViewsProvider.future);

  Future<List<BaseItem>> safe(Future<List<BaseItem>> f) =>
      f.timeout(const Duration(seconds: 4), onTimeout: () => <BaseItem>[]).catchError((_) => <BaseItem>[]);

  String resolveTitle(HomeRowConfig r) {
    final lower = r.title.trim().toLowerCase();
    if (lang == 'sv') {
      if (r.type == 'continueWatching' || lower == 'continue watching' || lower.contains('continue watching')) {
        return trCode(lang, 'continue_watching');
      }
      if (r.type == 'nextUp' || lower == 'next up' || lower.contains('next up')) {
        return trCode(lang, 'next_up');
      }
      if (r.type == 'latestPerLibrary' || r.type == 'latest' || lower == 'recently added' || lower.contains('recently added') || lower.contains('latest added')) {
        return trCode(lang, 'recently_added');
      }
      if (r.type == 'libraries' || lower == 'libraries' || lower == 'my media') {
        return trCode(lang, 'nav_libraries');
      }
      if (r.type == 'favorites' || lower == 'favorites') {
        return trCode(lang, 'favorites');
      }
      if (lower == 'movies') {
        return trCode(lang, 'filter_movies');
      }
      if (lower == 'shows' || lower == 'series') {
        return trCode(lang, 'filter_shows');
      }
    }
    return r.title;
  }

  Future<List<BaseItem>> heroItems() async {
    if (!cfg.showHero) return [];
    final n = math.max(cfg.heroItemCount * 2, 16);
    List<BaseItem> list;
    switch (cfg.heroSource) {
      case 'resume':
        list = await safe(api.resume(limit: n));
      case 'favorites':
        list = (await safe(api.items(includeItemTypes: _videoTypes, isFavorite: true, sortBy: 'Random', limit: n).then((v) => v.items)));
      case 'random':
        list = (await safe(api.items(includeItemTypes: _videoTypes, sortBy: 'Random', limit: n).then((v) => v.items)));
      case 'collection' when cfg.heroCollectionId.isNotEmpty:
        list = (await safe(api.items(parentId: cfg.heroCollectionId, sortBy: 'Random', limit: n).then((v) => v.items)));
      default:
        // Interleave latest movies and series (alternating: movie, series, movie, series...)
        final fetchCount = math.max(cfg.heroItemCount, 10);
        final moviesF = safe(api.items(
          includeItemTypes: 'Movie',
          sortBy: 'DateCreated',
          sortOrder: 'Descending',
          limit: fetchCount,
        ).then((v) => v.items));

        final seriesF = safe(api.items(
          includeItemTypes: 'Series',
          sortBy: 'DateCreated',
          sortOrder: 'Descending',
          limit: fetchCount,
        ).then((v) => v.items));

        final results = await Future.wait([moviesF, seriesF]);
        final movies = results[0];
        final series = results[1];

        final interleaved = <BaseItem>[];
        final maxLen = math.max(movies.length, series.length);
        for (var i = 0; i < maxLen; i++) {
          if (i < movies.length) interleaved.add(movies[i]);
          if (i < series.length) interleaved.add(series[i]);
        }

        list = interleaved.isNotEmpty
            ? interleaved
            : await safe(api.items(
                includeItemTypes: _videoTypes,
                sortBy: 'DateCreated',
                sortOrder: 'Descending',
                limit: n,
              ).then((v) => v.items));
    }
    return list.where((i) => i.backdropTags.isNotEmpty || i.parentBackdropTags.isNotEmpty || i.imageTags.containsKey('Primary')).take(n).toList();
  }

  Future<List<HomeSection>> build(HomeRowConfig r) async {
    if (!r.enabled) return [];
    final title = resolveTitle(r);
    switch (r.type) {
      case 'continueWatching':
        return [
          HomeSection(
            title,
            SectionStyle.landscape,
            await safe(api.resume(limit: r.limit)),
            category: 'resume',
          )
        ];
      case 'nextUp':
        return [
          HomeSection(
            title,
            SectionStyle.landscape,
            await safe(api.nextUp(limit: r.limit)),
            category: 'series',
          )
        ];
      case 'libraries':
        final views = await viewsFuture;
        return [HomeSection(title, SectionStyle.library, views, category: 'libraries')];
      case 'latestPerLibrary':
        final views = await viewsFuture;
        final seenLibIds = <String>{};
        var libs = views
            .where((v) =>
                seenLibIds.add(v.id) &&
                const {'movies', 'tvshows', 'homevideos', 'musicvideos'}
                    .contains(v.collectionType?.toLowerCase()))
            .toList();
        if (libs.isEmpty) {
          libs = views
              .where((v) =>
                  v.collectionType == null &&
                  !v.name.toLowerCase().contains('boxset') &&
                  !v.name.toLowerCase().contains('collection') &&
                  !v.name.toLowerCase().contains('playlist'))
              .toList();
        }
        final results = await Future.wait(libs.map((v) async => HomeSection(
              '$title · ${v.name}',
              SectionStyle.poster,
              await safe(api.latest(parentId: v.id, limit: r.limit)),
              seeAll: (ctx) => () => openItem(ctx, v),
              category: v.collectionType?.toLowerCase() == 'tvshows' ? 'series' : 'movies',
            )));
        return results;
      case 'latest':
        return [
          HomeSection(
            title,
            SectionStyle.poster,
            await safe(api.latest(parentId: r.libraryId, limit: r.limit)),
          )
        ];
      case 'collection':
        if (r.collectionId.isEmpty) return [];
        return [
          HomeSection(
            r.title,
            SectionStyle.poster,
            await safe(api.items(parentId: r.collectionId, limit: r.limit).then((v) => v.items)),
            seeAll: (ctx) => () => openLibrary(ctx, parentId: r.collectionId, title: r.title),
          )
        ];
      case 'genre':
        if (r.genre.isEmpty) return [];
        return [
          HomeSection(
            r.title.isEmpty ? r.genre : r.title,
            SectionStyle.poster,
            await safe(api
                .items(
                    genres: r.genre,
                    includeItemTypes: _videoTypes,
                    parentId: r.libraryId,
                    sortBy: 'Random',
                    limit: r.limit)
                .then((v) => v.items)),
            seeAll: (ctx) => () => openLibrary(ctx, title: r.genre, genre: r.genre, parentId: r.libraryId, includeItemTypes: _videoTypes),
          )
        ];
      case 'favorites':
        return [
          HomeSection(
            r.title,
            SectionStyle.poster,
            await safe(api.items(isFavorite: true, includeItemTypes: '$_videoTypes,Episode', limit: r.limit).then((v) => v.items)),
            category: 'favorites',
          )
        ];
      case 'topRated':
        return [
          HomeSection(
            r.title,
            SectionStyle.poster,
            await safe(api
                .items(
                    includeItemTypes: _videoTypes,
                    parentId: r.libraryId,
                    sortBy: 'CommunityRating',
                    sortOrder: 'Descending',
                    limit: r.limit)
                .then((v) => v.items)),
          )
        ];
      case 'random':
        return [
          HomeSection(
            r.title,
            SectionStyle.poster,
            await safe(api
                .items(includeItemTypes: _videoTypes, parentId: r.libraryId, sortBy: 'Random', limit: r.limit)
                .then((v) => v.items)),
          )
        ];
    }
    return [];
  }

  final cleanRows = HomeConfig.deduplicateRows(cfg.rows);
  final heroF = heroItems().catchError((_) => <BaseItem>[]);
  final favsF = safe(api.items(isFavorite: true, includeItemTypes: 'Movie,Series', limit: 30).then((v) => v.items));
  final sectionsF = Future.wait(cleanRows.map(build));
  final res = await Future.wait([heroF, sectionsF, favsF]);
  final rawSections = (res[1] as List<List<HomeSection>>).expand((e) => e).toList();
  final seenSectionTitles = <String>{};
  final seenItemSets = <String>{};
  final dedupedSections = <HomeSection>[];
  for (final s in rawSections) {
    final cleanItems = s.style == SectionStyle.library ? s.items : deduplicateMediaItems(s.items);
    if (cleanItems.isEmpty) continue;
    final normTitle = s.title.trim().toLowerCase();
    if (!seenSectionTitles.add(normTitle)) continue;
    if (s.style != SectionStyle.library) {
      final fingerprint = '${s.style.name}:${cleanItems.map((i) => i.id).join(',')}';
      if (!seenItemSets.add(fingerprint)) continue;
    }
    dedupedSections.add(HomeSection(
      s.title,
      s.style,
      cleanItems,
      seeAll: s.seeAll,
      category: s.category,
    ));
  }
  return HomeData(
    deduplicateMediaItems(res[0] as List<BaseItem>),
    dedupedSections,
    favorites: deduplicateMediaItems(res[2] as List<BaseItem>),
  );
});

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with WidgetsBindingObserver {
  final _scrollController = ScrollController();
  final _heroCardFocusNode = FocusNode(debugLabel: 'HeroCardActive');
  final _heroPlayFocusNode = FocusNode(debugLabel: 'HeroPlayButton');
  final _syncPlayBannerFocusNode = FocusNode(debugLabel: 'SyncPlayBannerPrimary');
  bool _announcementChecked = false;
  String _selectedCategory = 'All';
  String? _selectedGenre;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(dataVersionProvider.notifier).increment();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.dispose();
    _heroCardFocusNode.dispose();
    _heroPlayFocusNode.dispose();
    _syncPlayBannerFocusNode.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _focusBelowPills() {
    final sp = ref.read(syncPlayProvider);
    final hasBanner = sp.isInGroup;
    if (hasBanner && _syncPlayBannerFocusNode.canRequestFocus) {
      _syncPlayBannerFocusNode.requestFocus();
    } else if (_heroCardFocusNode.canRequestFocus) {
      _heroCardFocusNode.requestFocus();
    } else if (_heroPlayFocusNode.canRequestFocus) {
      _heroPlayFocusNode.requestFocus();
    }
  }

  Future<void> _showGenrePicker(BuildContext context) async {
    final api = ref.read(apiProvider);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF14151F),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => GenrePickerSheet(
        api: api,
        currentGenre: _selectedGenre,
        accent: Theme.of(context).colorScheme.primary,
      ),
    );
    if (chosen != null) {
      setState(() {
        _selectedGenre = chosen.isEmpty ? null : chosen;
      });
      _scrollToTop();
    }
  }

  void _showRandomPickDialog(BuildContext context) {
    final api = ref.read(apiProvider);
    showDialog(
      context: context,
      builder: (ctx) => _RandomPickDialog(
        api: api,
        accent: Theme.of(context).colorScheme.primary,
        initialGenre: _selectedGenre,
      ),
    );
  }

  Widget _buildOfflineView(BuildContext context, dynamic error) {
    return ServerOfflineView(
      error: error,
      onRetry: () => ref.invalidate(homeDataProvider),
    );
  }

  void _maybeShowAnnouncement(EnhancedConfig cfg) {
    final a = cfg.announcement;
    if (_announcementChecked || !a.enabled || a.id.isEmpty) return;
    if (ref.read(localSettingsProvider).seenAnnouncements.contains(a.id)) return;
    _announcementChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (a.imageUrl.isNotEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(aspectRatio: 16 / 9, child: NetImage(a.imageUrl)),
                ),
              const SizedBox(height: 16),
              Text("WHAT'S NEW",
                  style: TextStyle(color: Theme.of(ctx).colorScheme.primary, fontWeight: FontWeight.w800, letterSpacing: 2)),
              const SizedBox(height: 6),
              Text(a.title, style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Text(a.message, style: const TextStyle(color: Colors.white70, height: 1.4)),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  autofocus: true,
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr(ref, 'got_it')),
                ),
              ),
            ]),
          ),
        ),
      ).whenComplete(() => ref.read(localSettingsProvider.notifier).markAnnouncementSeen(a.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(homeDataProvider);
    final cfg = ref.watch(configProvider);
    final accent = Theme.of(context).colorScheme.primary;
    final wide = MediaQuery.sizeOf(context).width > 900;
    _maybeShowAnnouncement(cfg);

    final ambientEnabled = ref.watch(localSettingsProvider).ambientBackdrop;

    return Scaffold(
      backgroundColor: ambientEnabled ? Colors.transparent : const Color(0xFF090A0F),
      body: data.when(
        loading: () => _HomeSkeletonLoadingView(accent: accent, wide: wide),
        error: (e, _) => _buildOfflineView(context, e),
        data: (d) {
          // 1. Filter Hero items according to category
          List<BaseItem> filteredHero;
          switch (_selectedCategory) {
            case 'Movies':
              filteredHero = d.hero.where((i) => i.isMovie).toList();
            case 'Series':
              filteredHero = d.hero.where((i) => i.isSeries || i.isEpisode).toList();
            case 'Favorites':
              final favInHero = d.hero.where((i) => i.userData.isFavorite).toList();
              filteredHero = favInHero.isNotEmpty ? favInHero : d.favorites;
            default:
              filteredHero = d.hero;
          }

          // 2. Filter Content Sections cleanly
          List<HomeSection> filteredSections = <HomeSection>[];
          if (_selectedCategory == 'Favorites') {
            if (d.favorites.isNotEmpty) {
              filteredSections.add(HomeSection(
                tr(ref, 'favorites'),
                SectionStyle.poster,
                d.favorites,
                category: 'favorites',
              ));
            }
            for (final s in d.sections) {
              final favItems = s.items.where((i) => i.userData.isFavorite).toList();
              if (favItems.isNotEmpty && s.category != 'favorites') {
                filteredSections.add(HomeSection(s.title, s.style, favItems, seeAll: s.seeAll, category: 'favorites'));
              }
            }
          } else {
            for (final s in d.sections) {
              if (_selectedCategory == 'All') {
                filteredSections.add(s);
              } else if (_selectedCategory == 'Movies') {
                if (s.category == 'movies') {
                  filteredSections.add(s);
                } else if (s.category == 'resume' || s.category == null) {
                  final movieItems = s.items.where((i) => i.isMovie).toList();
                  if (movieItems.isNotEmpty) {
                    filteredSections.add(HomeSection(s.title, s.style, movieItems, seeAll: s.seeAll, category: 'movies'));
                  }
                }
              } else if (_selectedCategory == 'Series') {
                if (s.category == 'series') {
                  filteredSections.add(s);
                } else if (s.category == 'resume' || s.category == null) {
                  final seriesItems = s.items.where((i) => i.isSeries || i.isEpisode).toList();
                  if (seriesItems.isNotEmpty) {
                    filteredSections.add(HomeSection(s.title, s.style, seriesItems, seeAll: s.seeAll, category: 'series'));
                  }
                }
              }
            }
          }

          // 3. Filter by Selected Genre / Category (if active)
          if (_selectedGenre != null && _selectedGenre!.isNotEmpty) {
            final targetGenre = _selectedGenre!.toLowerCase();
            final genreInHero = filteredHero.where((i) =>
              i.genres.any((g) => g.toLowerCase() == targetGenre)
            ).toList();

            final matchingSections = <HomeSection>[];
            for (final s in filteredSections) {
              final matching = s.items.where((i) =>
                i.genres.any((g) => g.toLowerCase() == targetGenre)
              ).toList();
              if (matching.isNotEmpty) {
                matchingSections.add(HomeSection(s.title, s.style, matching, seeAll: s.seeAll, category: s.category));
              }
            }
            filteredSections = matchingSections;

            if (genreInHero.isNotEmpty) {
              filteredHero = genreInHero;
            } else if (filteredSections.isNotEmpty) {
              final fromSections = filteredSections.expand((s) => s.items).toSet().toList();
              if (fromSections.isNotEmpty) {
                filteredHero = fromSections.take(10).toList();
              }
            }
          }

          return RefreshIndicator(
            onRefresh: () async {
              await ref.read(enhancedConfigProvider.notifier).refresh();
              ref.invalidate(homeDataProvider);
              await ref.read(homeDataProvider.future);
            },
            child: Stack(
              children: [
                CustomScrollView(
                  key: const PageStorageKey('home_custom_scroll_view'),
                  controller: _scrollController,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(800),
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 12)),

                    // Category Filter Pills (cleanly localized)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(wide ? 48 : 16, 8, 16, 14),
                        child: SizedBox(
                          height: 38,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            clipBehavior: Clip.none,
                            children: [
                              for (final cat in ['All', 'Movies', 'Series', 'Favorites'])
                                Padding(
                                  padding: const EdgeInsets.only(right: 10),
                                  child: _CategoryPill(
                                    label: cat == 'All'
                                        ? tr(ref, 'filter_all')
                                        : (cat == 'Movies'
                                            ? tr(ref, 'filter_movies')
                                            : (cat == 'Series'
                                                ? tr(ref, 'filter_shows')
                                                : tr(ref, 'favorites'))),
                                    selected: _selectedCategory == cat,
                                    accent: accent,
                                    onTap: () {
                                      setState(() => _selectedCategory = cat);
                                      _scrollToTop();
                                    },
                                    onFocused: _scrollToTop,
                                    onDown: _focusBelowPills,
                                  ),
                                ),

                              // Categories / Genres Pill
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: _CategoryPill(
                                  label: _selectedGenre != null ? _selectedGenre! : tr(ref, 'filter_genres'),
                                  icon: Icons.category_rounded,
                                  trailingIcon: _selectedGenre != null ? Icons.close_rounded : Icons.arrow_drop_down_rounded,
                                  selected: _selectedGenre != null,
                                  accent: accent,
                                  onTap: () {
                                    if (_selectedGenre != null) {
                                      setState(() => _selectedGenre = null);
                                      _scrollToTop();
                                    } else {
                                      _showGenrePicker(context);
                                    }
                                  },
                                  onFocused: _scrollToTop,
                                  onDown: _focusBelowPills,
                                ),
                              ),

                              // Surprise Me / Random Pick Pill
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: _CategoryPill(
                                  label: tr(ref, 'random_pick'),
                                  icon: Icons.casino_rounded,
                                  selected: false,
                                  accent: accent,
                                  onTap: () => _showRandomPickDialog(context),
                                  onFocused: _scrollToTop,
                                  onDown: _focusBelowPills,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Active Watch Party Banner (Join directly from Homescreen!)
                    SliverToBoxAdapter(
                      child: _HomeScreenSyncPlayBanner(
                        accent: accent,
                        playFocusNode: _syncPlayBannerFocusNode,
                        onFocused: _scrollToTop,
                        onWatchNow: (item, ticks) => openPlayer(
                          context,
                          item: item,
                          startTicks: ticks ?? 0,
                        ),
                      ),
                    ),

                    // Finora Hero Billboard Carousel (Spotlight Card + Upcoming Cards in the same row)
                    if (filteredHero.isNotEmpty)
                      SliverToBoxAdapter(
                        child: FinoraLatestHeroCarousel(
                          items: filteredHero,
                          playFocusNode: _heroPlayFocusNode,
                          cardFocusNode: _heroCardFocusNode,
                          onFocused: _scrollToTop,
                        ),
                      ),

                    const SliverToBoxAdapter(child: SizedBox(height: 12)),

                    // Content Rows
                    for (var i = 0; i < filteredSections.length; i++)
                      SliverToBoxAdapter(
                        child: i == 0
                            ? Focus(
                                onKeyEvent: (node, event) {
                                  if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                                    _scrollToTop();
                                    final sp = ref.read(syncPlayProvider);
                                    final hasBanner = sp.isInGroup;
                                    if (hasBanner &&
                                        _syncPlayBannerFocusNode.context != null &&
                                        _syncPlayBannerFocusNode.canRequestFocus) {
                                      _syncPlayBannerFocusNode.requestFocus();
                                      return KeyEventResult.handled;
                                    } else if (_heroPlayFocusNode.context != null &&
                                        _heroPlayFocusNode.canRequestFocus) {
                                      _heroPlayFocusNode.requestFocus();
                                      return KeyEventResult.handled;
                                    } else if (_heroCardFocusNode.context != null &&
                                        _heroCardFocusNode.canRequestFocus) {
                                      _heroCardFocusNode.requestFocus();
                                      return KeyEventResult.handled;
                                    }
                                  }
                                  return KeyEventResult.ignored;
                                },
                                child: _SectionView(filteredSections[i]),
                              )
                            : _SectionView(filteredSections[i]),
                      ),

                    if (filteredSections.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(child: Text(tr(ref, 'nothing_here'), style: const TextStyle(color: Colors.white54))),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 50)),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CategoryPill extends StatefulWidget {
  const _CategoryPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    required this.onFocused,
    this.icon,
    this.trailingIcon,
    this.onDown,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onFocused;
  final IconData? icon;
  final IconData? trailingIcon;
  final VoidCallback? onDown;

  @override
  State<_CategoryPill> createState() => _CategoryPillState();
}

class _CategoryPillState extends State<_CategoryPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected;
    final highlight = _focused || active;

    return Focus(
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f) widget.onFocused();
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
            if (widget.onDown != null) {
              widget.onDown!();
              return KeyEventResult.handled;
            }
          } else if (event.logicalKey == LogicalKeyboardKey.select ||
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter ||
              event.logicalKey == LogicalKeyboardKey.space ||
              event.logicalKey == LogicalKeyboardKey.gameButtonA) {
            widget.onTap();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.08 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: active
                ? widget.accent
                : (_focused ? Colors.white24 : Colors.white.withValues(alpha: 0.07)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _focused ? widget.accent : (active ? widget.accent : Colors.white12),
              width: _focused ? 2 : 1,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.45),
                      blurRadius: 14,
                      spreadRadius: 1,
                    )
                  ]
                : const [],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(20),
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(
                        widget.icon,
                        size: 15,
                        color: active ? Colors.black : Colors.white70,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
                        color: active ? Colors.black : Colors.white,
                      ),
                    ),
                    if (widget.trailingIcon != null) ...[
                      const SizedBox(width: 4),
                      Icon(
                        widget.trailingIcon,
                        size: 16,
                        color: active ? Colors.black : Colors.white70,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RandomPickDialog extends ConsumerStatefulWidget {
  const _RandomPickDialog({
    required this.api,
    required this.accent,
    this.initialGenre,
  });

  final JellyfinClient api;
  final Color accent;
  final String? initialGenre;

  @override
  ConsumerState<_RandomPickDialog> createState() => _RandomPickDialogState();
}

class _RandomPickDialogState extends ConsumerState<_RandomPickDialog> {
  String _type = 'all';
  BaseItem? _item;
  bool _loading = true;
  String? _error;
  final FocusNode _playBtnFocus = FocusNode(debugLabel: 'RandomPickPlay');

  @override
  void initState() {
    super.initState();
    _fetchRandom();
  }

  @override
  void dispose() {
    _playBtnFocus.dispose();
    super.dispose();
  }

  Future<void> _fetchRandom() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final includeType = _type == 'movies' ? 'Movie' : (_type == 'series' ? 'Series' : 'Movie,Series');
      final result = await widget.api.items(
        includeItemTypes: includeType,
        sortBy: 'Random',
        limit: 1,
        genres: widget.initialGenre,
        recursive: true,
      );

      if (!mounted) return;
      if (result.items.isNotEmpty) {
        setState(() {
          _item = result.items.first;
          _loading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _playBtnFocus.canRequestFocus) {
            _playBtnFocus.requestFocus();
          }
        });
      } else {
        setState(() {
          _error = tr(ref, 'nothing_here');
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 760;
    final item = _item;

    return Dialog(
      backgroundColor: const Color(0xFF0F101A),
      elevation: 24,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: widget.accent.withValues(alpha: 0.35), width: 1.5),
      ),
      child: Container(
        width: wide ? 620 : double.infinity,
        constraints: BoxConstraints(maxHeight: size.height * 0.88),
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: widget.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: widget.accent.withValues(alpha: 0.3)),
                  ),
                  child: Icon(Icons.casino_rounded, color: widget.accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(ref, 'random_pick'),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.2,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        tr(ref, 'random_pick_prompt'),
                        style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
                  icon: const Icon(Icons.close_rounded, color: Colors.white60),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Type Filter Selector Row with TV-focused glowing tabs
            Row(
              children: [
                _buildTypeTab('all', tr(ref, 'random_any'), Icons.shuffle_rounded),
                const SizedBox(width: 10),
                _buildTypeTab('movies', tr(ref, 'random_movie'), Icons.movie_outlined),
                const SizedBox(width: 10),
                _buildTypeTab('series', tr(ref, 'random_series'), Icons.tv_rounded),
              ],
            ),
            const SizedBox(height: 18),

            // Content Area
            Flexible(
              child: _loading
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 36,
                              height: 36,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: widget.accent,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              tr(ref, 'finding_random'),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 36),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.sentiment_dissatisfied_rounded, size: 40, color: Colors.white38),
                                const SizedBox(height: 12),
                                Text(_error!, style: const TextStyle(color: Colors.white60)),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _fetchRandom,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: Text(tr(ref, 'retry')),
                                ),
                              ],
                            ),
                          ),
                        )
                      : item == null
                          ? const SizedBox.shrink()
                          : SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Cinematic Backdrop Preview
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: AspectRatio(
                                      aspectRatio: 16 / 9,
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          NetImage(
                                            widget.api.backdropUrl(item) ??
                                                widget.api.thumbUrl(item) ??
                                                widget.api.posterUrl(item),
                                            fit: BoxFit.cover,
                                          ),
                                          const DecoratedBox(
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                begin: Alignment.topCenter,
                                                end: Alignment.bottomCenter,
                                                stops: [0.2, 0.7, 1.0],
                                                colors: [
                                                  Colors.black26,
                                                  Colors.transparent,
                                                  Color(0xF50F101A),
                                                ],
                                              ),
                                            ),
                                          ),
                                          // Type badge (MOVIE / SERIES)
                                          Positioned(
                                            top: 12,
                                            right: 12,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(alpha: 0.65),
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: widget.accent.withValues(alpha: 0.5)),
                                              ),
                                              child: Text(
                                                item.isMovie
                                                    ? tr(ref, 'filter_movies').toUpperCase()
                                                    : tr(ref, 'filter_shows').toUpperCase(),
                                                style: TextStyle(
                                                  color: widget.accent,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 1.0,
                                                ),
                                              ),
                                            ),
                                          ),
                                          // Title overlaid at bottom
                                          Positioned(
                                            left: 16,
                                            bottom: 14,
                                            right: 16,
                                            child: Text(
                                              item.name,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.w900,
                                                color: Colors.white,
                                                letterSpacing: -0.2,
                                                shadows: [
                                                  Shadow(color: Colors.black, blurRadius: 12),
                                                  Shadow(color: Colors.black87, blurRadius: 4),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),

                                  // Metadata Badges Row
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      if (item.communityRating != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                                          decoration: BoxDecoration(
                                            color: Colors.amber.withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.star_rounded, color: Colors.amber, size: 15),
                                              const SizedBox(width: 3),
                                              Text(
                                                item.communityRating!.toStringAsFixed(1),
                                                style: const TextStyle(
                                                  color: Colors.amber,
                                                  fontWeight: FontWeight.w900,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (item.officialRating != null && item.officialRating!.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                          decoration: BoxDecoration(
                                            border: Border.all(color: Colors.white30),
                                            borderRadius: BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            item.officialRating!,
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      if (item.productionYear != null)
                                        Text(
                                          '${item.productionYear}',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      if (item.runtimeLabel != null && !item.isSeries)
                                        Text(
                                          '•  ${item.runtimeLabel}',
                                          style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                                        ),
                                      if (item.genres.isNotEmpty)
                                        Text(
                                          '•  ${item.genres.take(3).join(', ')}',
                                          style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),

                                  // Overview summary
                                  if (item.overview != null && item.overview!.isNotEmpty)
                                    Text(
                                      item.overview!,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                        height: 1.4,
                                      ),
                                    ),
                                ],
                              ),
                            ),
            ),
            const SizedBox(height: 18),

            // Action Buttons
            if (!_loading && item != null)
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: FilledButton.icon(
                        focusNode: _playBtnFocus,
                        style: tvWhiteButtonStyle(widget.accent),
                        icon: const Icon(Icons.play_arrow_rounded, size: 22),
                        label: Text(
                          tr(ref, 'play_now'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                        ),
                        onPressed: () {
                          Navigator.pop(context);
                          openPlayer(context, item: item);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (wide)
                    SizedBox(
                      height: 46,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white30),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.casino_rounded, size: 18),
                        label: Text(
                          tr(ref, 'sort_random'),
                          maxLines: 1,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        onPressed: _fetchRandom,
                      ),
                    )
                  else
                    SizedBox(
                      width: 46,
                      height: 46,
                      child: IconButton.outlined(
                        tooltip: tr(ref, 'sort_random'),
                        style: IconButton.styleFrom(
                          side: const BorderSide(color: Colors.white30),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.casino_rounded, color: Colors.white, size: 20),
                        onPressed: _fetchRandom,
                      ),
                    ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 46,
                    height: 46,
                    child: IconButton.outlined(
                      tooltip: tr(ref, 'more_info'),
                      style: IconButton.styleFrom(
                        side: const BorderSide(color: Colors.white24),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.info_outline_rounded, color: Colors.white, size: 20),
                      onPressed: () {
                        Navigator.pop(context);
                        openItem(context, item);
                      },
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypeTab(String key, String label, IconData icon) {
    final active = _type == key;
    return Expanded(
      child: _TvTabButton(
        label: label,
        icon: icon,
        active: active,
        accent: widget.accent,
        onTap: () {
          if (_type != key) {
            setState(() => _type = key);
            _fetchRandom();
          }
        },
      ),
    );
  }
}

class _TvTabButton extends StatefulWidget {
  const _TvTabButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  State<_TvTabButton> createState() => _TvTabButtonState();
}

class _TvTabButtonState extends State<_TvTabButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final highlight = _focused || widget.active;
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.select ||
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter ||
              event.logicalKey == LogicalKeyboardKey.space ||
              event.logicalKey == LogicalKeyboardKey.gameButtonA) {
            widget.onTap();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.04 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: widget.active
                ? widget.accent.withValues(alpha: 0.22)
                : (_focused ? Colors.white24 : Colors.white.withValues(alpha: 0.05)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? widget.accent : (widget.active ? widget.accent : Colors.white12),
              width: _focused ? 2 : 1,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.4),
                      blurRadius: 10,
                      spreadRadius: 1,
                    )
                  ]
                : const [],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(10),
              onTap: widget.onTap,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    widget.icon,
                    size: 16,
                    color: widget.active ? widget.accent : (_focused ? Colors.white : Colors.white60),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: highlight ? FontWeight.w800 : FontWeight.w500,
                        color: widget.active ? Colors.white : (_focused ? Colors.white : Colors.white70),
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

class _SectionView extends StatelessWidget {
  const _SectionView(this.s);
  final HomeSection s;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 900;
    switch (s.style) {
      case SectionStyle.landscape:
        final w = wide ? 300.0 : 240.0;
        return MediaRow(
          title: s.title,
          height: w * 9 / 16 + 72,
          children: [for (final i in s.items) LandscapeCard(i, width: w)],
        );
      case SectionStyle.library:
        final w = wide ? 280.0 : 200.0;
        return MediaRow(
          title: s.title,
          height: w * 9 / 16 + 24,
          children: [for (final v in s.items) LibraryCard(v, width: w)],
        );
      case SectionStyle.poster:
        final w = wide ? 160.0 : 120.0;
        return MediaRow(
          title: s.title,
          height: w * 1.5 + 72,
          onSeeAll: s.seeAll?.call(context),
          children: [for (final i in s.items) PosterCard(i, width: w)],
        );
    }
  }
}

/// Finora Hero Carousel with Active Spotlight Card & Adjacent Cards in the same row
/// Matching exact design in reference screenshot (Black Mirror, YOU, Cobra Kai)
class FinoraLatestHeroCarousel extends ConsumerStatefulWidget {
  const FinoraLatestHeroCarousel({
    super.key,
    required this.items,
    this.playFocusNode,
    this.cardFocusNode,
    this.onFocused,
  });

  final List<BaseItem> items;
  final FocusNode? playFocusNode;
  final FocusNode? cardFocusNode;
  final VoidCallback? onFocused;

  @override
  ConsumerState<FinoraLatestHeroCarousel> createState() => _FinoraLatestHeroCarouselState();
}

class _FinoraLatestHeroCarouselState extends ConsumerState<FinoraLatestHeroCarousel> {
  int _index = 0;
  Timer? _autoScrollTimer;
  bool _hasFocus = false;
  final ScrollController _cardsScrollController = ScrollController();
  late final FocusNode _activeCardFocusNode = widget.cardFocusNode ?? FocusNode(debugLabel: 'HeroActiveCard');

  @override
  void initState() {
    super.initState();
    _activeCardFocusNode.addListener(_onCardFocus);
    _startTimer();
  }

  void _onCardFocus() {
    if (mounted) {
      setState(() => _hasFocus = _activeCardFocusNode.hasFocus);
    }
  }

  void _startTimer() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted || _hasFocus || widget.items.length < 2) return;
      final scrollable = Scrollable.maybeOf(context);
      if (scrollable != null && scrollable.position.hasPixels && scrollable.position.pixels > 250) {
        return;
      }
      setState(() {
        _index = (_index + 1) % widget.items.length;
      });
      _scrollToIndex(_index);
    });
  }

  void _scrollToIndex(int idx) {
    if (_cardsScrollController.hasClients) {
      final target = (idx * 174.0).clamp(0.0, _cardsScrollController.position.maxScrollExtent);
      _cardsScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _cardsScrollController.dispose();
    _activeCardFocusNode.removeListener(_onCardFocus);
    if (widget.cardFocusNode == null) {
      _activeCardFocusNode.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final wide = MediaQuery.sizeOf(context).width > 900;
    final safeIndex = _index.clamp(0, widget.items.length - 1);
    final activeItem = widget.items[safeIndex];
    final api = ref.watch(apiProvider);
    final accent = Theme.of(context).colorScheme.primary;

    if (ref.read(localSettingsProvider).ambientBackdrop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(activeAmbientItemProvider.notifier).setItem(activeItem);
        }
      });
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 48 : 16, 6, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Title ("Utvalt" / "Spotlight")
          Text(
            tr(ref, 'spotlight'),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),

          // 1. Unified Horizontal Cards Row (Height: 240px)
          // Card at safeIndex is 16:9 spotlight, adjacent cards are 2:3 posters
          SizedBox(
            height: 240,
            child: ListView.separated(
              controller: _cardsScrollController,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: widget.items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (ctx, i) {
                final itm = widget.items[i];
                final isCurrent = i == safeIndex;

                if (isCurrent) {
                  return _HeroSpotlightCard(
                    key: const ValueKey('hero_spotlight_active_card'),
                    item: itm,
                    accent: accent,
                    api: api,
                    focusNode: _activeCardFocusNode,
                    playFocusNode: widget.playFocusNode,
                    canGoLeft: safeIndex > 0,
                    canGoRight: safeIndex < widget.items.length - 1,
                    onLongPress: () => showItemQuickActions(context, ref, itm),
                    onLeft: () {
                      if (safeIndex > 0) {
                        setState(() => _index = safeIndex - 1);
                        _scrollToIndex(safeIndex - 1);
                        widget.onFocused?.call();
                      }
                    },
                    onRight: () {
                      if (safeIndex < widget.items.length - 1) {
                        setState(() => _index = safeIndex + 1);
                        _scrollToIndex(safeIndex + 1);
                        widget.onFocused?.call();
                      }
                    },
                    onFocused: () {
                      setState(() {
                        _index = i;
                        _hasFocus = true;
                      });
                      widget.onFocused?.call();
                    },
                    onFocusChange: (f) {
                      setState(() => _hasFocus = f);
                      if (f) widget.onFocused?.call();
                    },
                    onDown: () {
                      if (widget.playFocusNode != null && widget.playFocusNode!.canRequestFocus) {
                        widget.playFocusNode!.requestFocus();
                      }
                    },
                  );
                } else {
                  return _HeroAdjacentCard(
                    key: ValueKey('adjacent_${itm.id}'),
                    item: itm,
                    isCurrent: false,
                    accent: accent,
                    api: api,
                    onTap: () {
                      setState(() => _index = i);
                      _scrollToIndex(i);
                      _activeCardFocusNode.requestFocus();
                    },
                  );
                }
              },
            ),
          ),

          const SizedBox(height: 14),

          // 2. Details Column directly beneath the active card (matching Finora spotlight layout)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 560 : double.infinity),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Metadata line: [TV-MA] • 2011 • 7 Säsonger • TV Dramas • ★ 8.7
                _buildMetadataRow(activeItem),
                const SizedBox(height: 8),

                // Overview (2 lines)
                if (activeItem.overview != null && activeItem.overview!.isNotEmpty)
                  Text(
                    activeItem.overview!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                const SizedBox(height: 14),

                // Action Buttons: Play + More Info
                Row(
                  children: [
                    _FinoraPillButton(
                      focusNode: widget.playFocusNode,
                      isPrimary: true,
                      icon: Icons.play_arrow_rounded,
                      label: activeItem.userData.playbackPositionTicks > 0
                          ? tr(ref, 'resume')
                          : tr(ref, 'play'),
                      accent: accent,
                      onPressed: () => openItem(context, activeItem),
                      onUp: () => _activeCardFocusNode.requestFocus(),
                    ),
                    const SizedBox(width: 10),
                    _FinoraPillButton(
                      isPrimary: false,
                      icon: Icons.info_outline_rounded,
                      label: tr(ref, 'more_info'),
                      accent: accent,
                      onPressed: () => openItem(context, activeItem),
                      onUp: () => _activeCardFocusNode.requestFocus(),
                    ),
                    if (activeItem.isEpisode && (activeItem.seriesId?.isNotEmpty ?? false)) ...[
                      const SizedBox(width: 10),
                      _FinoraPillButton(
                        isPrimary: false,
                        icon: Icons.video_library_outlined,
                        label: tr(ref, 'go_to_series'),
                        accent: accent,
                        onPressed: () async {
                          final series = await api.item(activeItem.seriesId!);
                          if (context.mounted) openItem(context, series);
                        },
                        onUp: () => _activeCardFocusNode.requestFocus(),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetadataRow(BaseItem item) {
    final seasonOrRuntime = item.isSeries && (item.childCount ?? 0) > 0
        ? '${item.childCount} ${item.childCount == 1 ? tr(ref, 'season') : tr(ref, 'seasons')}'
        : item.runtimeLabel;

    final parts = <Widget>[
      if (item.officialRating != null && item.officialRating!.isNotEmpty)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white38, width: 1),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            item.officialRating!,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
      if (item.productionYear != null)
        Text(
          '${item.productionYear}',
          style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      if (seasonOrRuntime != null)
        Text(
          seasonOrRuntime,
          style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      if (item.genres.isNotEmpty)
        Text(
          item.genres.first,
          style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      if (item.communityRating != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star_rounded, color: Colors.amber, size: 16),
            const SizedBox(width: 3),
            Text(
              item.communityRating!.toStringAsFixed(1),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: Colors.white),
            ),
          ],
        ),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          parts[i],
          if (i < parts.length - 1 && !(i == 0 && item.officialRating != null && item.officialRating!.isNotEmpty))
            const Text('•', style: TextStyle(color: Colors.white38)),
        ],
      ],
    );
  }
}

class _HeroSpotlightCard extends StatefulWidget {
  const _HeroSpotlightCard({
    super.key,
    required this.item,
    required this.accent,
    required this.api,
    this.focusNode,
    this.playFocusNode,
    required this.onFocused,
    required this.onFocusChange,
    this.onDown,
    this.onLeft,
    this.onRight,
    this.canGoLeft = false,
    this.canGoRight = false,
    this.onLongPress,
  });

  final BaseItem item;
  final Color accent;
  final JellyfinClient api;
  final FocusNode? focusNode;
  final FocusNode? playFocusNode;
  final VoidCallback onFocused;
  final ValueChanged<bool> onFocusChange;
  final VoidCallback? onDown;
  final VoidCallback? onLeft;
  final VoidCallback? onRight;
  final bool canGoLeft;
  final bool canGoRight;
  final VoidCallback? onLongPress;

  @override
  State<_HeroSpotlightCard> createState() => _HeroSpotlightCardState();
}

class _HeroSpotlightCardState extends State<_HeroSpotlightCard> {
  bool _focused = false;
  Timer? _longPressTimer;
  bool _longPressTriggered = false;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final backdropUrl = widget.api.backdropUrl(item) ?? widget.api.thumbUrl(item) ?? widget.api.posterUrl(item);
    final logoUrl = widget.api.logoUrl(item);
    final wide = MediaQuery.sizeOf(context).width > 900;
    final cardWidth = wide ? 426.0 : (MediaQuery.sizeOf(context).width - 32).clamp(280.0, 440.0);

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) {
        setState(() => _focused = f);
        widget.onFocusChange(f);
        if (f) {
          widget.onFocused();
        } else {
          _longPressTimer?.cancel();
          _longPressTimer = null;
          _longPressTriggered = false;
        }
      },
      onKeyEvent: (node, event) {
        final isEnter = event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter ||
            event.logicalKey == LogicalKeyboardKey.space ||
            event.logicalKey == LogicalKeyboardKey.gameButtonA;

        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
            if (widget.onDown != null) {
              widget.onDown!();
              return KeyEventResult.handled;
            }
          } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            if (widget.canGoRight && widget.onRight != null) {
              widget.onRight!();
              return KeyEventResult.handled;
            }
          } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            if (widget.canGoLeft && widget.onLeft != null) {
              widget.onLeft!();
              return KeyEventResult.handled;
            }
          } else if (isEnter) {
            if (_longPressTimer == null && !_longPressTriggered && widget.onLongPress != null) {
              _longPressTimer = Timer(const Duration(milliseconds: 600), () {
                _longPressTriggered = true;
                HapticFeedback.heavyImpact();
                widget.onLongPress?.call();
              });
            }
          }
        } else if (event is KeyUpEvent && isEnter) {
          _longPressTimer?.cancel();
          _longPressTimer = null;
          if (_longPressTriggered) {
            _longPressTriggered = false;
            return KeyEventResult.handled;
          }
          openItem(context, item);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.02 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: cardWidth,
          height: 240,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _focused ? widget.accent : Colors.white24,
              width: _focused ? 2.5 : 1.5,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.65),
                      blurRadius: 22,
                      spreadRadius: 2,
                    ),
                    const BoxShadow(
                      color: Colors.white24,
                      blurRadius: 10,
                    ),
                  ]
                : const [],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Material(
              color: const Color(0xFF14141E),
              child: InkWell(
                canRequestFocus: false,
                onTap: () => openItem(context, item),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Backdrop image
                    NetImage(backdropUrl, fit: BoxFit.cover, alignment: Alignment.topCenter),

                    // Cinematic Gradient overlays
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.2, 0.65, 1.0],
                          colors: [
                            Colors.transparent,
                            Color(0x88000000),
                            Color(0xF005060A),
                          ],
                        ),
                      ),
                    ),

                    // Logo or Title text at bottom left + truthful badges at bottom right
                    Positioned.fill(
                      child: Builder(builder: (context) {
                        final now = DateTime.now();
                        final isRecent = (item.dateCreated != null && now.difference(item.dateCreated!).inDays <= 45) ||
                            (item.productionYear != null && item.productionYear! >= now.year);
                        final showHighRating = (item.communityRating ?? 0) >= 7.8;
                        final hasBadges = isRecent || showHighRating;
                        final rightReserve = hasBadges ? (wide ? 165.0 : 120.0) : 18.0;

                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned(
                              left: 18,
                              bottom: 14,
                              right: rightReserve,
                              child: logoUrl != null
                                  ? ConstrainedBox(
                                      constraints: const BoxConstraints(maxHeight: 50, maxWidth: 220),
                                      child: NetImage(
                                        logoUrl,
                                        fit: BoxFit.contain,
                                        alignment: Alignment.bottomLeft,
                                        transparentBackground: true,
                                        fallbackWidget: Text(
                                          item.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 22,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.4,
                                            color: Colors.white,
                                            shadows: [
                                              Shadow(color: Colors.black, blurRadius: 10),
                                              Shadow(color: Colors.black, blurRadius: 20),
                                            ],
                                          ),
                                        ),
                                      ),
                                    )
                                  : Text(
                                      item.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.4,
                                        color: Colors.white,
                                        shadows: [
                                          Shadow(color: Colors.black, blurRadius: 10),
                                          Shadow(color: Colors.black, blurRadius: 20),
                                        ],
                                      ),
                                    ),
                            ),
                            if (hasBadges)
                              Positioned(
                                right: 14,
                                bottom: 14,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (isRecent)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context).colorScheme.primary,
                                          borderRadius: BorderRadius.circular(4),
                                          boxShadow: const [
                                            BoxShadow(color: Colors.black54, blurRadius: 4),
                                          ],
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.fiber_new_rounded, color: Colors.white, size: 14),
                                            const SizedBox(width: 3),
                                            Consumer(builder: (context, ref, _) {
                                              return Text(
                                                tr(ref, item.isMovie ? 'new_movie' : 'new_season'),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: 0.2,
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                      ),
                                    if (isRecent && showHighRating) const SizedBox(width: 6),
                                    if (showHighRating)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.8),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: Colors.amber.withValues(alpha: 0.7), width: 1.2),
                                          boxShadow: const [
                                            BoxShadow(color: Colors.black54, blurRadius: 4),
                                          ],
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.star_rounded, color: Colors.amber, size: 12),
                                            const SizedBox(width: 2),
                                            Text(
                                              item.communityRating!.toStringAsFixed(1),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroAdjacentCard extends StatelessWidget {
  const _HeroAdjacentCard({
    super.key,
    required this.item,
    required this.isCurrent,
    required this.accent,
    required this.api,
    required this.onTap,
  });

  final BaseItem item;
  final bool isCurrent;
  final Color accent;
  final JellyfinClient api;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final posterUrl = api.posterUrl(item);
    final wide = MediaQuery.sizeOf(context).width > 900;
    final cardWidth = wide ? 160.0 : 120.0;

    return Focus(
      canRequestFocus: false,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: cardWidth,
        height: 240,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white12,
            width: 1.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Material(
            color: const Color(0xFF14141E),
            child: InkWell(
              canRequestFocus: false,
              onTap: onTap,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(posterUrl, fit: BoxFit.cover),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.6, 1.0],
                        colors: [Colors.transparent, Color(0xDD000000)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 8,
                    child: Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        shadows: [Shadow(color: Colors.black, blurRadius: 6)],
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

class _FinoraPillButton extends StatefulWidget {
  const _FinoraPillButton({
    required this.isPrimary,
    required this.icon,
    required this.label,
    required this.accent,
    required this.onPressed,
    this.focusNode,
    this.onUp,
  });

  final bool isPrimary;
  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final VoidCallback? onUp;

  @override
  State<_FinoraPillButton> createState() => _FinoraPillButtonState();
}

class _FinoraPillButtonState extends State<_FinoraPillButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
            if (widget.onUp != null) {
              widget.onUp!();
              return KeyEventResult.handled;
            }
          } else if (event.logicalKey == LogicalKeyboardKey.select ||
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter ||
              event.logicalKey == LogicalKeyboardKey.space ||
              event.logicalKey == LogicalKeyboardKey.gameButtonA) {
            widget.onPressed();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.06 : 1.0,
        duration: const Duration(milliseconds: 85),
        curve: Curves.easeOutQuad,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 85),
          curve: Curves.easeOutQuad,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: widget.isPrimary
                ? (_focused ? Colors.white : Colors.white.withValues(alpha: 0.95))
                : (_focused ? Colors.white24 : Colors.white.withValues(alpha: 0.12)),
            border: Border.all(
              color: _focused
                  ? (widget.isPrimary ? widget.accent : Colors.white)
                  : (widget.isPrimary ? Colors.transparent : Colors.white24),
              width: _focused ? 2.5 : 1.0,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.6),
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
                  ]
                : const [],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(20),
              onTap: widget.onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.icon,
                      size: 20,
                      color: widget.isPrimary ? Colors.black : Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: widget.isPrimary ? Colors.black : Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _HomeScreenSyncPlayBanner extends ConsumerStatefulWidget {
  final Color accent;
  final FocusNode? playFocusNode;
  final VoidCallback? onFocused;
  final void Function(BaseItem item, int? ticks) onWatchNow;

  const _HomeScreenSyncPlayBanner({
    required this.accent,
    this.playFocusNode,
    this.onFocused,
    required this.onWatchNow,
  });

  @override
  ConsumerState<_HomeScreenSyncPlayBanner> createState() => _HomeScreenSyncPlayBannerState();
}

class _HomeScreenSyncPlayBannerState extends ConsumerState<_HomeScreenSyncPlayBanner> {
  bool _isJoining = false;
  bool _isBannerFocused = false;

  @override
  void initState() {
    super.initState();
    widget.playFocusNode?.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(covariant _HomeScreenSyncPlayBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playFocusNode != widget.playFocusNode) {
      oldWidget.playFocusNode?.removeListener(_onFocusChange);
      widget.playFocusNode?.addListener(_onFocusChange);
    }
  }

  @override
  void dispose() {
    widget.playFocusNode?.removeListener(_onFocusChange);
    super.dispose();
  }

  void _onFocusChange() {
    final hasFocus = widget.playFocusNode?.hasFocus ?? false;
    if (hasFocus != _isBannerFocused) {
      setState(() => _isBannerFocused = hasFocus);
      if (hasFocus) widget.onFocused?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sp = ref.watch(syncPlayProvider);
    final wide = MediaQuery.sizeOf(context).width > 900;

    final primaryGroup = sp.activeGroup;

    if (primaryGroup == null) {
      return const SizedBox.shrink();
    }

    final isAlreadyInGroup = sp.activeGroup != null && sp.activeGroup!.groupId == primaryGroup.groupId;
    final hasItemPlaying = (primaryGroup.playingItemId != null && primaryGroup.playingItemId!.isNotEmpty) ||
        (sp.lastCommand?.playlistItemId != null && sp.lastCommand!.playlistItemId!.isNotEmpty);
    final itemName = primaryGroup.playingItemName ?? (hasItemPlaying ? 'Active Stream' : null);
    final participantCount = primaryGroup.participants.length;
    final participantNames = primaryGroup.participants.map((p) => p.userName).where((n) => n.isNotEmpty).join(', ');

    final infoWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          primaryGroup.groupName,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 6),
        if (itemName != null)
          Row(
            children: [
              const Icon(Icons.movie_outlined, size: 18, color: Colors.amberAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Now Playing: $itemName',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Icon(Icons.people_alt_outlined, size: 16, color: Colors.white54),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                participantCount > 0
                    ? '$participantCount ${tr(ref, 'syncplay_watching')}: $participantNames'
                    : 'No other members connected yet',
                style: const TextStyle(fontSize: 13, color: Colors.white70),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );

    final actionsWidget = Wrap(
      spacing: 12,
      runSpacing: 10,
      children: [
        FilledButton.icon(
          focusNode: widget.playFocusNode,
          style: FilledButton.styleFrom(
            backgroundColor: isAlreadyInGroup ? const Color(0xFF10B981) : widget.accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          ),
          onPressed: _isJoining
              ? null
              : () async {
                  final messenger = ScaffoldMessenger.of(context);
                  setState(() => _isJoining = true);
                  try {
                    if (!isAlreadyInGroup) {
                      final ok = await ref.read(syncPlayProvider.notifier).joinGroup(primaryGroup.groupId);
                      if (!ok) {
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(content: Text(tr(ref, 'failed_join_party'))),
                          );
                        }
                        return;
                      }
                    }

                    // Refresh groups and active sessions from server
                    await ref.read(syncPlayProvider.notifier).refreshGroups();
                    final latestSp = ref.read(syncPlayProvider);
                    final currentGroup = latestSp.activeGroup ?? primaryGroup;

                    final targetItemId = currentGroup.playingItemId ?? latestSp.lastCommand?.mediaItemId;
                    final targetTicks = currentGroup.positionTicks ?? latestSp.lastCommand?.positionTicks;

                    if (targetItemId != null && targetItemId.isNotEmpty) {
                      try {
                        var item = await ref.read(apiProvider).item(targetItemId);
                        if (item.isSeries) {
                          final api = ref.read(apiProvider);
                          final next = (await api.nextUp(seriesId: item.id, limit: 1)).firstOrNull ??
                              (await api.episodes(item.id)).firstOrNull;
                          if (next != null) item = next;
                        } else if (item.isSeason) {
                          final api = ref.read(apiProvider);
                          final eps = await api.episodes(item.seriesId ?? item.parentId ?? item.id, seasonId: item.id);
                          if (eps.isNotEmpty) item = eps.first;
                        }
                        if (mounted) {
                          widget.onWatchNow(item, targetTicks);
                        }
                      } catch (e) {
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(content: Text('${tr(ref, 'could_not_load_media')}: $e')),
                          );
                        }
                      }
                    } else {
                      if (mounted) {
                        messenger.showSnackBar(
                          SnackBar(
                            content: Text('${tr(ref, 'syncplay_connected_to')} "${currentGroup.groupName}".'),
                          ),
                        );
                      }
                    }
                  } finally {
                    if (mounted) setState(() => _isJoining = false);
                  }
                },
          icon: _isJoining
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Icon(hasItemPlaying ? Icons.play_arrow_rounded : Icons.login_rounded),
          label: Text(
            isAlreadyInGroup
                ? (hasItemPlaying ? tr(ref, 'watch_now') : tr(ref, 'syncplay_in_party'))
                : tr(ref, 'syncplay_join'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          ),
          onPressed: () => showSyncPlayDialog(context),
          icon: const Icon(Icons.settings_outlined, size: 18),
          label: Text(tr(ref, 'manage')),
        ),
        if (isAlreadyInGroup)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFEF4444),
              side: const BorderSide(color: Color(0xFFEF4444), width: 1.5),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
            onPressed: () => ref.read(syncPlayProvider.notifier).leaveGroup(),
            icon: const Icon(Icons.exit_to_app_rounded, size: 18),
            label: Text(tr(ref, 'syncplay_leave')),
          ),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 48 : 16, 0, wide ? 48 : 16, 18),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF0C1924),
              Color(0xFF141525),
            ],
          ),
          border: Border.all(
            color: _isBannerFocused
                ? widget.accent
                : (isAlreadyInGroup ? const Color(0xFF10B981) : widget.accent.withValues(alpha: 0.6)),
            width: _isBannerFocused ? 2.5 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: (_isBannerFocused ? widget.accent : (isAlreadyInGroup ? const Color(0xFF10B981) : widget.accent))
                  .withValues(alpha: _isBannerFocused ? 0.35 : 0.15),
              blurRadius: _isBannerFocused ? 22 : 18,
              spreadRadius: 1,
            ),
          ],
        ),
        padding: EdgeInsets.all(wide ? 24 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Live indicator badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (isAlreadyInGroup ? const Color(0xFF10B981) : const Color(0xFFEF4444)).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isAlreadyInGroup ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isAlreadyInGroup ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isAlreadyInGroup ? 'ACTIVE WATCH PARTY' : 'LIVE WATCH PARTY DETECTED',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: isAlreadyInGroup ? const Color(0xFF34D399) : const Color(0xFFFCA5A5),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                if (sp.availableGroups.length > 1)
                  Text(
                    '+${sp.availableGroups.length - 1} other party',
                    style: const TextStyle(fontSize: 12, color: Colors.white54),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            infoWidget,
            const SizedBox(height: 16),
            actionsWidget,
          ],
        ),
      ),
    );
  }
}

class _PulsingSkeleton extends StatefulWidget {
  final double? width;
  final double? height;
  final double borderRadius;
  const _PulsingSkeleton({this.width, this.height, this.borderRadius = 8});

  @override
  State<_PulsingSkeleton> createState() => _PulsingSkeletonState();
}

class _PulsingSkeletonState extends State<_PulsingSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.05, end: 0.16).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: _animation.value),
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

class _HomeSkeletonLoadingView extends StatelessWidget {
  const _HomeSkeletonLoadingView({required this.accent, required this.wide});
  final Color accent;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final pad = wide ? 48.0 : 16.0;
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          // Category pills skeleton
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 8, 16, 14),
            child: Row(
              children: [
                for (final w in [54.0, 76.0, 70.0, 88.0]) ...[
                  _PulsingSkeleton(width: w, height: 34, borderRadius: 20),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          // Hero banner skeleton
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Container(
              height: wide ? 320 : 220,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: const Color(0xFF12141D),
                border: Border.all(color: Colors.white.withValues(alpha: 0.04)),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 28,
                    bottom: 28,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _PulsingSkeleton(width: wide ? 280 : 180, height: 26, borderRadius: 6),
                        const SizedBox(height: 10),
                        _PulsingSkeleton(width: wide ? 420 : 240, height: 14, borderRadius: 4),
                        const SizedBox(height: 6),
                        _PulsingSkeleton(width: wide ? 320 : 180, height: 14, borderRadius: 4),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            const _PulsingSkeleton(width: 110, height: 40, borderRadius: 8),
                            const SizedBox(width: 12),
                            const _PulsingSkeleton(width: 100, height: 40, borderRadius: 8),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          // Row 1 (landscape cards)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: const _PulsingSkeleton(width: 160, height: 18, borderRadius: 4),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: wide ? 130 : 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: 6,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => const AspectRatio(
                aspectRatio: 16 / 9,
                child: _PulsingSkeleton(borderRadius: 10),
              ),
            ),
          ),
          const SizedBox(height: 28),
          // Row 2 (poster cards)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: const _PulsingSkeleton(width: 140, height: 18, borderRadius: 4),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: wide ? 210 : 160,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: pad),
              itemCount: 8,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, _) => const AspectRatio(
                aspectRatio: 2 / 3,
                child: _PulsingSkeleton(borderRadius: 10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

