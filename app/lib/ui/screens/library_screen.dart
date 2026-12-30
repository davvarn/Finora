import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/pro_service.dart';
import '../../core/session.dart';
import '../widgets/bookcase_view.dart';
import '../widgets/cards.dart';
import '../widgets/genre_picker_sheet.dart';
import '../widgets/pro_and_kofi_widgets.dart';
import '../widgets/reorder_libraries_dialog.dart';
import '../widgets/server_offline_view.dart';
import '../widgets/track_picker.dart';
import 'live_tv_screen.dart';

/// Fetches and caches all items across all libraries for global sorting, deduplication, and pagination.
final allLibraryMediaProvider = FutureProvider.autoDispose.family<List<BaseItem>, ({
  String? genre,
  String? includeItemTypes,
  String sortBy,
  String sortOrder,
})>((ref, arg) async {
  ref.keepAlive();
  final api = ref.watch(apiProvider);
  final isMovie = arg.includeItemTypes == 'Movie';
  final isSeries = arg.includeItemTypes == 'Series';

  List<BaseItem> allItems = [];

  if (isMovie) {
    final res = await api.items(
      genres: arg.genre,
      includeItemTypes: 'Movie',
      recursive: true,
      collapseBoxSetItems: false,
      limit: 10000,
    );
    allItems = res.items;
  } else if (isSeries) {
    final res = await api.items(
      genres: arg.genre,
      includeItemTypes: 'Series',
      recursive: true,
      collapseBoxSetItems: false,
      limit: 10000,
    );
    allItems = res.items;
  } else {
    // Both Movies and Series: fetch in parallel
    final results = await Future.wait([
      api.items(
        genres: arg.genre,
        includeItemTypes: 'Movie',
        recursive: true,
        collapseBoxSetItems: false,
        limit: 10000,
      ).then((r) => r.items).catchError((_) => <BaseItem>[]),
      api.items(
        genres: arg.genre,
        includeItemTypes: 'Series',
        recursive: true,
        collapseBoxSetItems: false,
        limit: 10000,
      ).then((r) => r.items).catchError((_) => <BaseItem>[]),
    ]);
    allItems = [...results[0], ...results[1]];
  }

  // Deduplicate items across libraries/boxsets
  final deduped = deduplicateMediaItems(allItems);

  // Global sorting across all media
  final isAsc = arg.sortOrder == 'Ascending';
  deduped.sort((a, b) {
    int cmp = 0;
    switch (arg.sortBy) {
      case 'DateCreated':
        final da = a.dateCreated ?? DateTime.fromMillisecondsSinceEpoch(0);
        final db = b.dateCreated ?? DateTime.fromMillisecondsSinceEpoch(0);
        cmp = da.compareTo(db);
        break;
      case 'PremiereDate':
        final pa = a.premiereDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final pb = b.premiereDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        cmp = pa.compareTo(pb);
        break;
      case 'CommunityRating':
        final ra = a.communityRating ?? 0.0;
        final rb = b.communityRating ?? 0.0;
        cmp = ra.compareTo(rb);
        break;
      case 'Random':
        cmp = 0;
        break;
      case 'SortName':
      default:
        final nameA = (a.isSeries && (a.seriesName?.isNotEmpty ?? false)) ? a.seriesName! : a.name;
        final nameB = (b.isSeries && (b.seriesName?.isNotEmpty ?? false)) ? b.seriesName! : b.name;
        cmp = nameA.toLowerCase().compareTo(nameB.toLowerCase());
        break;
    }
    return isAsc ? cmp : -cmp;
  });

  return deduped;
});

final libraryItemsProvider = FutureProvider.autoDispose.family<ItemsResult, ({
  String? parentId,
  String? personId,
  String? genre,
  String? includeItemTypes,
  String sortBy,
  String sortOrder,
  int startIndex,
  int limit,
})>((ref, arg) async {
  // If querying a specific library (parentId) or a person, use direct server pagination
  if (arg.parentId != null || arg.personId != null) {
    final api = ref.watch(apiProvider);
    return api.items(
      parentId: arg.parentId,
      personIds: arg.personId,
      genres: arg.genre,
      includeItemTypes: arg.includeItemTypes,
      sortBy: arg.sortBy,
      sortOrder: arg.sortOrder,
      collapseBoxSetItems: false,
      startIndex: arg.startIndex,
      limit: arg.limit,
    );
  }

  // When parentId == null (the combined "Bibliotek" tab or root "Filmer"/"Serier" tabs):
  // Retrieve the full deduplicated and globally sorted media list (593 movies + 21 series),
  // then slice it for the requested page.
  final all = await ref.watch(allLibraryMediaProvider((
    genre: arg.genre,
    includeItemTypes: arg.includeItemTypes,
    sortBy: arg.sortBy,
    sortOrder: arg.sortOrder,
  )).future);

  final total = all.length;
  final start = arg.startIndex.clamp(0, total);
  final end = (start + arg.limit).clamp(0, total);
  final paged = (start < total) ? all.sublist(start, end) : <BaseItem>[];
  return ItemsResult(paged, total);
});

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({
    super.key,
    this.parentId,
    this.personId,
    this.genre,
    this.collectionType,
    this.includeItemTypes,
    this.titleKey,
    this.title = '',
  });

  final String? parentId;
  final String? personId;
  final String? genre;
  final String? collectionType;
  final String? includeItemTypes;
  final String? titleKey;
  final String title;

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final ScrollController _scrollController = ScrollController();
  String _sortBy = 'SortName';
  String _sortOrder = 'Ascending';
  int _page = 0;
  String? _selectedGenre;
  bool _bookcaseMode = false;
  static const int _pageSize = 100;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  String _displayTitle(WidgetRef ref) {
    if (widget.titleKey != null) {
      return tr(ref, widget.titleKey!);
    }
    return widget.title;
  }

  String get _libraryKey =>
      widget.parentId ?? widget.collectionType ?? widget.includeItemTypes ?? widget.titleKey ?? widget.title;

  Future<void> _showGenreDialog() async {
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
        currentGenre: _selectedGenre ?? widget.genre,
        accent: Theme.of(context).colorScheme.primary,
        parentId: widget.parentId,
      ),
    );
    if (chosen != null) {
      setState(() {
        _selectedGenre = chosen.isEmpty ? null : chosen;
        _page = 0;
      });
    }
  }

  Future<void> _showItemsPerRowDialog(int currentCount, {required bool isPhone}) async {
    final choices = isPhone ? const [2, 3, 4] : const [4, 5, 6, 7, 8, 9, 10];
    final defaultChoice = isPhone ? 3 : 7;
    final storageKey = isPhone ? '${_libraryKey}_phone' : _libraryKey;
    final picked = await showOptionSheet<int>(
      context,
      title: tr(ref, 'items_per_row'),
      selected: currentCount,
      options: [
        for (final n in choices)
          (n, '$n ${tr(ref, 'items_per_row_short')}', n == defaultChoice ? tr(ref, 'default_label') : null),
      ],
    );
    if (picked != null && mounted) {
      final local = ref.read(localSettingsProvider);
      final nextMap = {...local.libraryItemsPerRow, storageKey: picked};
      ref.read(localSettingsProvider.notifier).update({'libraryItemsPerRow': nextMap});
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveGenre = _selectedGenre ?? widget.genre;
    final isLibrariesTabScreen = (widget.titleKey == 'nav_libraries' || widget.title.toLowerCase() == 'libraries') &&
        widget.parentId == null;
    final effectiveIncludeItemTypes = widget.includeItemTypes ??
        (isLibrariesTabScreen
            ? 'Movie,Series'
            : (widget.collectionType == 'tvshows'
                ? 'Series'
                : (widget.collectionType == 'movies' ? 'Movie' : null)));

    final query = (
      parentId: widget.parentId,
      personId: widget.personId,
      genre: effectiveGenre,
      includeItemTypes: effectiveIncludeItemTypes,
      sortBy: _sortBy,
      sortOrder: _sortOrder,
      startIndex: _page * _pageSize,
      limit: _pageSize,
    );

    final asyncItems = ref.watch(libraryItemsProvider(query));
    final isPro = ref.watch(isFinoraProProvider);
    // Open Beta testers get free preview access to the 3D Bookcase; set to false for full Pro gating post-beta.
    final bookcaseBetaPreview = DateTime.now().year >= 0; // true during Open Beta
    final canUseBookcase = isPro || bookcaseBetaPreview;
    final local = ref.watch(localSettingsProvider);
    final itemsPerRow = local.itemsPerRowFor(_libraryKey);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 900;
    final isPhone = size.width < 600;
    final pad = wide ? 36.0 : 16.0;
    final phoneCols = (local.libraryItemsPerRow['${_libraryKey}_phone'] ?? 3).clamp(2, 4);
    final cols = wide ? itemsPerRow : (isPhone ? phoneCols : (itemsPerRow / 2).ceil().clamp(2, 5));
    final displayedPerRow = isPhone ? cols : itemsPerRow;

    return Scaffold(
      backgroundColor: local.ambientBackdrop ? Colors.transparent : null,
      appBar: AppBar(
        title: Text(_displayTitle(ref), style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          if (isLibrariesTabScreen)
            Padding(
              padding: const EdgeInsets.only(right: 24),
              child: FilledButton.tonalIcon(
                onPressed: () => ReorderLibrariesDialog.show(context),
                icon: const Icon(Icons.swap_vert, size: 16),
                label: Text(tr(ref, 'settings_reorder_libraries')),
              ),
            ),
        ],
      ),
      body: asyncItems.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => ServerOfflineView(
           error: err,
          onRetry: () => ref.invalidate(libraryItemsProvider),
        ),
        data: (result) {
          final items = (widget.parentId == null)
              ? result.items
              : deduplicateMediaItems(result.items.where((it) {
                  if (effectiveIncludeItemTypes == 'Movie,Series') {
                    return it.isMovie || it.isSeries;
                  }
                  if (effectiveIncludeItemTypes == 'Series') {
                    return it.isSeries;
                  }
                  if (effectiveIncludeItemTypes == 'Movie') {
                    return it.isMovie;
                  }
                  return true;
                }).toList());

          if (widget.parentId != null && _sortBy == 'SortName') {
            items.sort((a, b) {
              final nameA = (a.isSeries && (a.seriesName?.isNotEmpty ?? false)) ? a.seriesName! : a.name;
              final nameB = (b.isSeries && (b.seriesName?.isNotEmpty ?? false)) ? b.seriesName! : b.name;
              final cmp = nameA.toLowerCase().compareTo(nameB.toLowerCase());
              return _sortOrder == 'Ascending' ? cmp : -cmp;
            });
          }

          final isLibrariesTab = (widget.titleKey == 'nav_libraries' || widget.title.toLowerCase() == 'libraries') &&
              widget.parentId == null &&
              widget.genre == null &&
              widget.personId == null;
          return CustomScrollView(
            controller: _scrollController,
            slivers: [
              if (isLibrariesTab)
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(pad, 8, pad, 6),
                        child: Text(
                          tr(ref, 'my_list').toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      Consumer(
                        builder: (context, ref, _) {
                          final viewsAsync = ref.watch(userViewsProvider);
                          return SizedBox(
                            height: 110,
                            child: viewsAsync.when(
                              loading: () => const Center(child: CircularProgressIndicator()),
                              error: (err, st) => const SizedBox.shrink(),
                              data: (views) => ListView.separated(
                                padding: EdgeInsets.symmetric(horizontal: pad),
                                scrollDirection: Axis.horizontal,
                                itemCount: views.length,
                                separatorBuilder: (ctx, idx) => const SizedBox(width: 14),
                                itemBuilder: (ctx, i) => LibraryCard(views[i], width: 180),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: Colors.white12),
                    ],
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(pad, isPhone ? 8 : 14, pad, 6),
                  child: isPhone
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.parentId == null
                                  ? tr(ref, 'all_media').toUpperCase()
                                  : _displayTitle(ref).toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                    onPressed: _showGenreDialog,
                                    icon: Icon(
                                      Icons.category_rounded,
                                      size: 15,
                                      color: effectiveGenre != null ? Theme.of(context).colorScheme.primary : null,
                                    ),
                                    label: Text(effectiveGenre ?? tr(ref, 'all_categories'), style: const TextStyle(fontSize: 12.5)),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isLibrariesTab) ...[
                                    FilledButton.tonalIcon(
                                      style: FilledButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      ),
                                      onPressed: () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(builder: (_) => const LiveTvScreen()),
                                        );
                                      },
                                      icon: const Icon(Icons.live_tv_rounded, size: 15),
                                      label: Text(tr(ref, 'live_tv_title'), style: const TextStyle(fontSize: 12.5)),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                    onPressed: _showSortDialog,
                                    icon: Icon(
                                      _sortOrder == 'Ascending' ? Icons.arrow_upward : Icons.arrow_downward,
                                      size: 15,
                                    ),
                                    label: Text(_sortLabel(_sortBy), style: const TextStyle(fontSize: 12.5)),
                                  ),
                                  const SizedBox(width: 8),
                                  if (isLibrariesTab) ...[
                                    FilledButton.tonalIcon(
                                      style: FilledButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      ),
                                      onPressed: () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(builder: (_) => const LiveTvScreen()),
                                        );
                                      },
                                      icon: const Icon(Icons.live_tv_rounded, size: 15),
                                      label: Text(tr(ref, 'live_tv_title'), style: const TextStyle(fontSize: 12.5)),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    ),
                                    onPressed: () => _showItemsPerRowDialog(displayedPerRow, isPhone: true),
                                    icon: const Icon(Icons.grid_view_rounded, size: 15),
                                    label: Text('$displayedPerRow ${tr(ref, 'items_per_row_short')}', style: const TextStyle(fontSize: 12.5)),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      backgroundColor: (_bookcaseMode && canUseBookcase) ? Theme.of(context).colorScheme.primary : null,
                                      foregroundColor: (_bookcaseMode && canUseBookcase) ? Colors.white : null,
                                    ),
                                    onPressed: () {
                                      if (!canUseBookcase) {
                                        FinoraProDialog.show(context);
                                        return;
                                      }
                                      setState(() => _bookcaseMode = !_bookcaseMode);
                                    },
                                    icon: Icon(
                                      (_bookcaseMode && canUseBookcase)
                                          ? Icons.grid_view_rounded
                                          : (canUseBookcase ? Icons.shelves : Icons.workspace_premium_rounded),
                                      size: 15,
                                      color: !canUseBookcase ? const Color(0xFFFFC83D) : null,
                                    ),
                                    label: Text(
                                      (_bookcaseMode && canUseBookcase)
                                          ? tr(ref, 'view_grid')
                                          : (isPro
                                              ? tr(ref, 'view_bookcase')
                                              : (canUseBookcase
                                                  ? '${tr(ref, 'view_bookcase')} (Beta)'
                                                  : '${tr(ref, 'view_bookcase')} · PRO')),
                                      style: const TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              widget.parentId == null
                                  ? tr(ref, 'all_media').toUpperCase()
                                  : _displayTitle(ref).toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                              ),
                            ),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton.tonalIcon(
                                  onPressed: _showGenreDialog,
                                  icon: Icon(
                                    Icons.category_rounded,
                                    size: 16,
                                    color: effectiveGenre != null ? Theme.of(context).colorScheme.primary : null,
                                  ),
                                  label: Text(effectiveGenre ?? tr(ref, 'all_categories')),
                                ),
                                FilledButton.tonalIcon(
                                  onPressed: _showSortDialog,
                                  icon: Icon(
                                    _sortOrder == 'Ascending' ? Icons.arrow_upward : Icons.arrow_downward,
                                    size: 16,
                                  ),
                                  label: Text('${tr(ref, 'sort_by')}: ${_sortLabel(_sortBy)}'),
                                ),
                                if (isLibrariesTab)
                                  FilledButton.tonalIcon(
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(builder: (_) => const LiveTvScreen()),
                                      );
                                    },
                                    icon: const Icon(Icons.live_tv_rounded, size: 16),
                                    label: Text(tr(ref, 'live_tv_title')),
                                  ),
                                FilledButton.tonalIcon(
                                  onPressed: () => _showItemsPerRowDialog(displayedPerRow, isPhone: false),
                                  icon: const Icon(Icons.grid_view_rounded, size: 16),
                                  label: Text('$displayedPerRow ${tr(ref, 'items_per_row_short')}'),
                                ),
                                FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: (_bookcaseMode && canUseBookcase) ? Theme.of(context).colorScheme.primary : null,
                                    foregroundColor: (_bookcaseMode && canUseBookcase) ? Colors.white : null,
                                  ),
                                  onPressed: () {
                                    if (!canUseBookcase) {
                                      FinoraProDialog.show(context);
                                      return;
                                    }
                                    setState(() => _bookcaseMode = !_bookcaseMode);
                                  },
                                  icon: Icon(
                                    (_bookcaseMode && canUseBookcase)
                                        ? Icons.grid_view_rounded
                                        : (canUseBookcase ? Icons.shelves : Icons.workspace_premium_rounded),
                                    size: 16,
                                    color: !canUseBookcase ? const Color(0xFFFFC83D) : null,
                                  ),
                                  label: Text(
                                    (_bookcaseMode && canUseBookcase)
                                        ? tr(ref, 'view_grid')
                                        : (isPro
                                            ? tr(ref, 'view_bookcase')
                                            : (canUseBookcase
                                                ? '${tr(ref, 'view_bookcase')} (Beta)'
                                                : '${tr(ref, 'view_bookcase')} · PRO')),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                ),
              ),
              if (items.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(48),
                    child: Center(
                      child: Text(tr(ref, 'no_items_found'), style: const TextStyle(color: Colors.white54)),
                    ),
                  ),
                )
              else if (_bookcaseMode && canUseBookcase)
                SliverFillRemaining(
                  hasScrollBody: true,
                  child: BookcaseLibraryView(items: items),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: pad, vertical: 16),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 14,
                      childAspectRatio: 2 / 3.45,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (ctx, i) {
                        final item = items[i];
                        return PosterCard(item);
                      },
                      childCount: items.length,
                    ),
                  ),
                ),
              if (result.total > _pageSize)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FilledButton.tonal(
                          onPressed: _page > 0
                              ? () {
                                  setState(() => _page--);
                                  _scrollController.animateTo(
                                    0,
                                    duration: const Duration(milliseconds: 300),
                                    curve: Curves.easeInOut,
                                  );
                                }
                              : null,
                          child: Text(tr(ref, 'previous_page')),
                        ),
                        const SizedBox(width: 16),
                        Text(
                          tr(ref, 'page_x_of_y')
                              .replaceAll('{x}', '${_page + 1}')
                              .replaceAll('{y}', '${((result.total + _pageSize - 1) / _pageSize).ceil()}'),
                          style: const TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(width: 16),
                        FilledButton.tonal(
                          onPressed: (_page + 1) * _pageSize < result.total
                              ? () {
                                  setState(() => _page++);
                                  _scrollController.animateTo(
                                    0,
                                    duration: const Duration(milliseconds: 300),
                                    curve: Curves.easeInOut,
                                  );
                                }
                              : null,
                          child: Text(tr(ref, 'next_page')),
                        ),
                      ],
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 36)),
            ],
          );
        },
      ),
    );
  }

  String _sortLabel(String val) {
    switch (val) {
      case 'DateCreated':
        return tr(ref, 'sort_date_added');
      case 'PremiereDate':
        return tr(ref, 'sort_release_date');
      case 'CommunityRating':
        return tr(ref, 'sort_rating');
      case 'Random':
        return tr(ref, 'sort_random');
      default:
        return tr(ref, 'sort_name');
    }
  }

  Future<void> _showSortDialog() async {
    final orderLabel = _sortOrder == 'Ascending' ? tr(ref, 'sort_ascending') : tr(ref, 'sort_descending');
    final picked = await showOptionSheet<String>(
      context,
      title: tr(ref, 'sort_and_order'),
      selected: _sortBy,
      options: [
        ('__toggle_order__', '${tr(ref, 'sort_and_order')}: $orderLabel', '⇄'),
        ('SortName', tr(ref, 'sort_name'), null),
        ('DateCreated', tr(ref, 'sort_date_added'), null),
        ('PremiereDate', tr(ref, 'sort_release_date'), null),
        ('CommunityRating', tr(ref, 'sort_rating'), null),
        ('Random', tr(ref, 'sort_random'), null),
      ],
    );
    if (picked == null || !mounted) return;
    if (picked == '__toggle_order__') {
      setState(() {
        _sortOrder = _sortOrder == 'Ascending' ? 'Descending' : 'Ascending';
        _page = 0;
      });
    } else {
      setState(() {
        _sortBy = picked;
        _page = 0;
      });
    }
  }
}

