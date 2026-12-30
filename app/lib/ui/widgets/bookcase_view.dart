import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../navigation.dart';
import '../screens/details_screen.dart' show quickPlay;
import 'images.dart';

/// Interactive 3D Collector's Bookcase View for Movies & Series.
/// Supports Android TV D-pad navigation (Left/Right/Enter) and mobile swipe + tap.
class BookcaseLibraryView extends ConsumerStatefulWidget {
  const BookcaseLibraryView({
    super.key,
    required this.items,
  });

  final List<BaseItem> items;

  @override
  ConsumerState<BookcaseLibraryView> createState() => _BookcaseLibraryViewState();
}

class _BookcaseLibraryViewState extends ConsumerState<BookcaseLibraryView> {
  final ScrollController _scrollCtrl = ScrollController();
  int _activeIndex = 0;
  BaseItem? _inspectedItem;
  bool _flippedToBack = false;
  String _shelfFilter = 'grouped'; // 'grouped' | 'watching' | 'favorites' | 'all'

  static const double _slotWidth = 58.0;
  static const double _dividerWidth = 34.0;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  List<_ShelfEntry> _buildEntries() {
    final all = widget.items;
    if (all.isEmpty) return const [];

    if (_shelfFilter == 'watching') {
      return [
        for (final it in all.where((i) => (i.userData.playedPercentage ?? 0) > 0 && !i.userData.played))
          _ShelfEntry.item(it),
      ];
    }
    if (_shelfFilter == 'favorites') {
      return [
        for (final it in all.where((i) => i.userData.isFavorite))
          _ShelfEntry.item(it),
      ];
    }
    if (_shelfFilter == 'all') {
      return [for (final it in all) _ShelfEntry.item(it)];
    }

    // Grouped with physical dividers: In Watching -> Favorites -> Library
    final watching = all
        .where((i) => (i.userData.playedPercentage ?? 0) > 0 && !i.userData.played)
        .toList();
    final watchingIds = watching.map((e) => e.id).toSet();
    final favorites = all
        .where((i) => i.userData.isFavorite && !watchingIds.contains(i.id))
        .toList();
    final favIds = favorites.map((e) => e.id).toSet();
    final rest = all
        .where((i) => !watchingIds.contains(i.id) && !favIds.contains(i.id))
        .toList();

    final entries = <_ShelfEntry>[];
    if (watching.isNotEmpty) {
      entries.add(_ShelfEntry.divider('IN WATCHING', const Color(0xFFE50914)));
      entries.addAll(watching.map(_ShelfEntry.item));
    }
    if (favorites.isNotEmpty) {
      entries.add(_ShelfEntry.divider('FAVORITES', const Color(0xFFFFC83D)));
      entries.addAll(favorites.map(_ShelfEntry.item));
    }
    if (rest.isNotEmpty) {
      if (entries.isNotEmpty) {
        entries.add(_ShelfEntry.divider('LIBRARY', const Color(0xFF38BDF8)));
      }
      entries.addAll(rest.map(_ShelfEntry.item));
    }
    return entries;
  }

  void _scrollToEntry(int entryIdx, List<_ShelfEntry> entries) {
    if (!_scrollCtrl.hasClients) return;
    double offset = 0;
    for (int i = 0; i < entryIdx && i < entries.length; i++) {
      offset += entries[i].isDivider ? _dividerWidth : _slotWidth;
    }
    final viewportW = _scrollCtrl.position.viewportDimension;
    final target = (offset - viewportW / 2 + _slotWidth / 2)
        .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
    _scrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  void _jumpToLetter(String letter, List<_ShelfEntry> entries) {
    final idx = entries.indexWhere(
      (e) => !e.isDivider && e.item!.name.toUpperCase().startsWith(letter),
    );
    if (idx != -1) {
      setState(() => _activeIndex = idx);
      _scrollToEntry(idx, entries);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildEntries();
    final api = ref.watch(apiProvider);
    final isTv = ref.watch(appEnvProvider).isTv;
    final letters = <String>{
      for (final e in entries)
        if (!e.isDivider && e.item!.name.isNotEmpty) e.item!.name[0].toUpperCase(),
    }.toList()
      ..sort();

    if (_activeIndex >= entries.length && entries.isNotEmpty) {
      _activeIndex = entries.indexWhere((e) => !e.isDivider).clamp(0, entries.length - 1);
    }

    final activeItem = (entries.isNotEmpty && _activeIndex < entries.length)
        ? entries[_activeIndex].item
        : null;

    return Stack(
      children: [
        // Main 3D Bookcase Stage (blurs when a case is opened for depth-of-field)
        AnimatedScale(
          scale: _inspectedItem != null ? 0.95 : 1.0,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          child: ImageFiltered(
            imageFilter: _inspectedItem != null
                ? ImageFilter.blur(sigmaX: 12, sigmaY: 12)
                : ImageFilter.blur(sigmaX: 0, sigmaY: 0),
            child: Column(
              children: [
                // Shelf Mode Chips + A-Z Quick Jump
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _ModeChip(
                          label: tr(ref, 'bookcase_dividers'),
                          selected: _shelfFilter == 'grouped',
                          onTap: () => setState(() {
                            _shelfFilter = 'grouped';
                            _activeIndex = 0;
                          }),
                        ),
                        const SizedBox(width: 8),
                        _ModeChip(
                          label: tr(ref, 'bookcase_watching'),
                          selected: _shelfFilter == 'watching',
                          onTap: () => setState(() {
                            _shelfFilter = 'watching';
                            _activeIndex = 0;
                          }),
                        ),
                        const SizedBox(width: 8),
                        _ModeChip(
                          label: '★ ${tr(ref, 'nav_favorites')}',
                          selected: _shelfFilter == 'favorites',
                          onTap: () => setState(() {
                            _shelfFilter = 'favorites';
                            _activeIndex = 0;
                          }),
                        ),
                        const SizedBox(width: 8),
                        _ModeChip(
                          label: tr(ref, 'filter_all'),
                          selected: _shelfFilter == 'all',
                          onTap: () => setState(() {
                            _shelfFilter = 'all';
                            _activeIndex = 0;
                          }),
                        ),
                      ],
                    ),
                  ),
                ),

                // Shelf Cabinet
                Expanded(
                  child: entries.isEmpty
                      ? Center(
                          child: Text(
                            tr(ref, 'no_items_found'),
                            style: const TextStyle(color: Colors.white54, fontSize: 15),
                          ),
                        )
                      : Center(
                          child: Container(
                            margin: EdgeInsets.symmetric(horizontal: isTv ? 32 : 10, vertical: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF13151D), Color(0xFF0B0C11), Color(0xFF07080B)],
                              ),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                              boxShadow: const [
                                BoxShadow(color: Colors.black87, blurRadius: 36, offset: Offset(0, 18)),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Recessed overhead cove LED bar
                                Container(
                                  height: 3,
                                  margin: const EdgeInsets.symmetric(horizontal: 28),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(4),
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.transparent,
                                        Colors.amber.shade100.withValues(alpha: 0.7),
                                        Colors.transparent,
                                      ],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.amber.shade100.withValues(alpha: 0.16),
                                        blurRadius: 22,
                                        spreadRadius: 4,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 18),
                                SizedBox(
                                  height: isTv ? 330 : 290,
                                  child: ListView.builder(
                                    controller: _scrollCtrl,
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(horizontal: 28),
                                    itemCount: entries.length,
                                    itemBuilder: (ctx, idx) {
                                      final entry = entries[idx];
                                      if (entry.isDivider) {
                                        return _ShelfDividerPlate(
                                          label: entry.dividerLabel!,
                                          accent: entry.dividerColor!,
                                          width: _dividerWidth,
                                        );
                                      }
                                      final item = entry.item!;
                                      final isActive = idx == _activeIndex;
                                      return _KeepcaseSpineSlot(
                                        item: item,
                                        width: _slotWidth,
                                        isActive: isActive,
                                        posterUrl: api.posterUrl(item),
                                        onFocusOrHover: () {
                                          if (_activeIndex != idx) {
                                            setState(() => _activeIndex = idx);
                                            if (!isTv) HapticFeedback.selectionClick();
                                          }
                                        },
                                        onTap: () {
                                          if (_activeIndex != idx) {
                                            setState(() => _activeIndex = idx);
                                            _scrollToEntry(idx, entries);
                                          } else {
                                            setState(() {
                                              _flippedToBack = false;
                                              _inspectedItem = item;
                                            });
                                          }
                                        },
                                      );
                                    },
                                  ),
                                ),
                                // Beveled shelf ledge
                                Container(
                                  height: 18,
                                  decoration: BoxDecoration(
                                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                                    gradient: const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Color(0xFF282A36), Color(0xFF161821), Color(0xFF0A0B0F)],
                                    ),
                                    border: Border(
                                      top: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),

                // Active Item Footer + A-Z Jump Rail
                if (activeItem != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                    child: Column(
                      children: [
                        Text(
                          '${activeItem.name}${activeItem.productionYear != null ? ' (${activeItem.productionYear})' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        const SizedBox(height: 6),
                        if (letters.length > 3)
                          SizedBox(
                            height: 28,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              shrinkWrap: true,
                              itemCount: letters.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 4),
                              itemBuilder: (_, i) => InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _jumpToLetter(letters[i], entries),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    letters[i],
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white70),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Brought-Forward 3D Case Inspection Overlay
        if (_inspectedItem != null)
          _BroughtForwardCaseModal(
            item: _inspectedItem!,
            posterUrl: api.posterUrl(_inspectedItem!),
            flippedToBack: _flippedToBack,
            onToggleFlip: () => setState(() => _flippedToBack = !_flippedToBack),
            onClose: () => setState(() => _inspectedItem = null),
            onPlay: () async {
              final it = _inspectedItem!;
              setState(() => _inspectedItem = null);
              await quickPlay(context, ref, it);
            },
            onOpenFullDetails: () {
              final it = _inspectedItem!;
              setState(() => _inspectedItem = null);
              openItem(context, it);
            },
          ),
      ],
    );
  }
}

class _ShelfEntry {
  final BaseItem? item;
  final String? dividerLabel;
  final Color? dividerColor;

  const _ShelfEntry._({this.item, this.dividerLabel, this.dividerColor});
  factory _ShelfEntry.item(BaseItem it) => _ShelfEntry._(item: it);
  factory _ShelfEntry.divider(String label, Color color) =>
      _ShelfEntry._(dividerLabel: label, dividerColor: color);

  bool get isDivider => dividerLabel != null;
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: Theme.of(context).colorScheme.primary,
      backgroundColor: Colors.white10,
      labelStyle: TextStyle(color: selected ? Colors.white : Colors.white70),
    );
  }
}

class _ShelfDividerPlate extends StatelessWidget {
  const _ShelfDividerPlate({required this.label, required this.accent, required this.width});
  final String label;
  final Color accent;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Center(
        child: Container(
          width: 18,
          margin: const EdgeInsets.only(bottom: 4, top: 2),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2B2F3D), Color(0xFF171A22), Color(0xFF0D0F14)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Column(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.7), blurRadius: 6)],
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.5,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KeepcaseSpineSlot extends StatefulWidget {
  const _KeepcaseSpineSlot({
    required this.item,
    required this.width,
    required this.isActive,
    required this.posterUrl,
    required this.onFocusOrHover,
    required this.onTap,
  });

  final BaseItem item;
  final double width;
  final bool isActive;
  final String? posterUrl;
  final VoidCallback onFocusOrHover;
  final VoidCallback onTap;

  @override
  State<_KeepcaseSpineSlot> createState() => _KeepcaseSpineSlotState();
}

class _KeepcaseSpineSlotState extends State<_KeepcaseSpineSlot> {
  static Color _spineColorFor(String id) {
    final hash = id.codeUnits.fold<int>(0, (p, c) => (p * 31 + c) & 0xFFFFFF);
    const palette = [
      Color(0xFF1A2F3D),
      Color(0xFF3E1818),
      Color(0xFF1C2642),
      Color(0xFF2D1640),
      Color(0xFF183629),
      Color(0xFF3D2512),
    ];
    return palette[hash % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final ud = widget.item.userData;
    final inWatching = (ud.playedPercentage ?? 0) > 0 && !ud.played;
    final spineBase = _spineColorFor(widget.item.id);
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0014)
      ..translateByDouble(0.0, widget.isActive ? -10.0 : 0.0, widget.isActive ? 40.0 : 0.0, 1.0)
      ..rotateY(widget.isActive ? -0.32 : 0.0);

    return SizedBox(
      width: widget.width,
      child: Focus(
        onFocusChange: (f) {
          if (f) widget.onFocusOrHover();
        },
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.select ||
                  event.logicalKey == LogicalKeyboardKey.enter)) {
            widget.onTap();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          onEnter: (_) => widget.onFocusOrHover(),
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              transform: matrix,
              transformAlignment: Alignment.bottomCenter,
              margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF101218),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: widget.isActive
                      ? Theme.of(context).colorScheme.primary
                      : Colors.white.withValues(alpha: 0.14),
                  width: widget.isActive ? 2 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: widget.isActive
                        ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.4)
                        : Colors.black87,
                    blurRadius: widget.isActive ? 18 : 8,
                    offset: const Offset(2, 6),
                  ),
                ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    children: [
                      // 4K UHD molded top cap
                      Container(
                        height: 18,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                          color: Color(0xFF1B1F29),
                          borderRadius: BorderRadius.vertical(top: Radius.circular(3)),
                        ),
                        child: const Text(
                          '4K',
                          style: TextStyle(fontSize: 7.5, fontWeight: FontWeight.w900, color: Colors.white70),
                        ),
                      ),
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [spineBase, const Color(0xFF0A0B10)],
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                children: [
                                  if (ud.isFavorite)
                                    const Text('★', style: TextStyle(fontSize: 9, color: Colors.amber)),
                                  if (ud.played)
                                    const Text('✓', style: TextStyle(fontSize: 9, color: Colors.greenAccent, fontWeight: FontWeight.bold)),
                                  if (widget.item.productionYear != null)
                                    Text(
                                      '${widget.item.productionYear}',
                                      style: const TextStyle(fontSize: 7.5, color: Colors.white60, fontWeight: FontWeight.w700),
                                    ),
                                ],
                              ),
                              Expanded(
                                child: Center(
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: Text(
                                      widget.item.name.toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.0,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (inWatching)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(2),
                                  child: LinearProgressIndicator(
                                    value: (ud.playedPercentage! / 100).clamp(0.0, 1.0),
                                    minHeight: 3,
                                    backgroundColor: Colors.white24,
                                    color: Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (inWatching)
                    Positioned(
                      top: -4,
                      right: 5,
                      child: Container(
                        width: 7,
                        height: 20,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(3)),
                          boxShadow: [
                            BoxShadow(
                              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.6),
                              blurRadius: 6,
                            ),
                          ],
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

class _BroughtForwardCaseModal extends ConsumerWidget {
  const _BroughtForwardCaseModal({
    required this.item,
    required this.posterUrl,
    required this.flippedToBack,
    required this.onToggleFlip,
    required this.onClose,
    required this.onPlay,
    required this.onOpenFullDetails,
  });

  final BaseItem item;
  final String? posterUrl;
  final bool flippedToBack;
  final VoidCallback onToggleFlip;
  final VoidCallback onClose;
  final VoidCallback onPlay;
  final VoidCallback onOpenFullDetails;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width > 740;

    final caseWidget = GestureDetector(
      onTap: onToggleFlip,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: flippedToBack ? math.pi : 0.12),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutBack,
        builder: (context, angle, _) {
          final showingBack = angle > math.pi / 2;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              ..rotateY(angle),
            child: Container(
              width: isWide ? 240 : 185,
              height: isWide ? 360 : 278,
              decoration: BoxDecoration(
                color: const Color(0xFF101218),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white24, width: 2),
                boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 42, spreadRadius: 4)],
              ),
              child: showingBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.rotationY(math.pi),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name.toUpperCase(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                            ),
                            const Divider(color: Colors.white12),
                            Expanded(
                              child: SingleChildScrollView(
                                child: Text(
                                  item.overview ?? '',
                                  style: const TextStyle(fontSize: 11.5, color: Colors.white70, height: 1.45),
                                ),
                              ),
                            ),
                            const Divider(color: Colors.white12),
                            Text(
                              [
                                if (item.productionYear != null) '${item.productionYear}',
                                if (item.runtimeLabel != null) item.runtimeLabel!,
                                if (item.genres.isNotEmpty) item.genres.take(2).join(' · '),
                              ].join('  ·  '),
                              style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Column(
                        children: [
                          Container(
                            height: 20,
                            color: const Color(0xFF171A24),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('FINORA 4K', style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
                                if (item.communityRating != null)
                                  Text('★ ${item.communityRating!.toStringAsFixed(1)}', style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Colors.amber)),
                              ],
                            ),
                          ),
                          Expanded(child: NetImage(posterUrl, fallbackText: item.name)),
                        ],
                      ),
                    ),
            ),
          );
        },
      ),
    );

    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isWide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Text(
          item.name,
          textAlign: isWide ? TextAlign.left : TextAlign.center,
          style: TextStyle(fontSize: isWide ? 30 : 22, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(
          [
            if (item.productionYear != null) '${item.productionYear}',
            if (item.runtimeLabel != null) item.runtimeLabel!,
            if (item.genres.isNotEmpty) item.genres.take(3).join(' · '),
          ].join('  ·  '),
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        if (item.overview != null && item.overview!.isNotEmpty) ...[
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              item.overview!,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textAlign: isWide ? TextAlign.left : TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45),
            ),
          ),
        ],
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: isWide ? WrapAlignment.start : WrapAlignment.center,
          children: [
            FilledButton.icon(
              autofocus: true,
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text((item.userData.playedPercentage ?? 0) > 0 ? tr(ref, 'resume') : tr(ref, 'play_now')),
            ),
            FilledButton.tonalIcon(
              onPressed: onToggleFlip,
              icon: const Icon(Icons.flip_rounded, size: 18),
              label: Text(tr(ref, 'flip_case')),
            ),
            OutlinedButton.icon(
              onPressed: onOpenFullDetails,
              icon: const Icon(Icons.info_outline_rounded, size: 18),
              label: Text(tr(ref, 'more_info')),
            ),
            TextButton(
              onPressed: onClose,
              child: Text(tr(ref, 'close')),
            ),
          ],
        ),
      ],
    );

    return Material(
      color: Colors.black.withValues(alpha: 0.72),
      child: InkWell(
        onTap: onClose,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: GestureDetector(
              onTap: () {},
              child: isWide
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        caseWidget,
                        const SizedBox(width: 40),
                        details,
                      ],
                    )
                  : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          caseWidget,
                          const SizedBox(height: 20),
                          details,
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
