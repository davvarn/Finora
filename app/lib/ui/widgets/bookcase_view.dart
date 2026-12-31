import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../navigation.dart';
import '../screens/details_screen.dart' show itemProvider, quickPlay;
import 'images.dart';

/// Studio-grade Interactive 3D Collector's Bookcase View for Movies & Series.
/// Matches the 3D keepcase prototype: recessed gallery cabinet, warm overhead cove LED,
/// brushed-metal shelf dividers, 3D sliding keepcases with angled front-cover reveal,
/// depth-of-field neighbor dimming, and a flippable 3D inspection modal.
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

  static const double _slotWidth = 48.0;
  static const double _activeSlotWidthTv = 224.0;
  static const double _activeSlotWidthPhone = 186.0;
  static const double _dividerWidth = 30.0;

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

  void _scrollToEntry(int entryIdx, List<_ShelfEntry> entries, {required bool isTv}) {
    if (!_scrollCtrl.hasClients) return;
    double offset = 36.0; // left padding
    for (int i = 0; i < entryIdx && i < entries.length; i++) {
      offset += entries[i].isDivider ? _dividerWidth : _slotWidth;
    }
    final activeW = isTv ? _activeSlotWidthTv : _activeSlotWidthPhone;
    final viewportW = _scrollCtrl.position.viewportDimension;
    final target = (offset - viewportW / 2 + activeW / 2)
        .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
    _scrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  void _jumpToLetter(String letter, List<_ShelfEntry> entries, {required bool isTv}) {
    final idx = entries.indexWhere(
      (e) => !e.isDivider && e.item!.name.toUpperCase().startsWith(letter),
    );
    if (idx != -1) {
      setState(() => _activeIndex = idx);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToEntry(idx, entries, isTv: isTv);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildEntries();
    final api = ref.watch(apiProvider);
    final size = MediaQuery.sizeOf(context);
    final isTv = ref.watch(appEnvProvider).isTv || size.width > 900;
    final letters = <String>{
      for (final e in entries)
        if (!e.isDivider && e.item!.name.isNotEmpty) e.item!.name[0].toUpperCase(),
    }.toList()
      ..sort();

    if (entries.isNotEmpty) {
      if (_activeIndex >= entries.length || entries[_activeIndex].isDivider) {
        final firstItem = entries.indexWhere((e) => !e.isDivider);
        if (firstItem != -1) _activeIndex = firstItem;
      }
    }

    final activeItem = (entries.isNotEmpty && _activeIndex < entries.length)
        ? entries[_activeIndex].item
        : null;

    void openInspectedModal(BaseItem item) {
      setState(() {
        _flippedToBack = false;
        _inspectedItem = item;
      });
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black.withValues(alpha: 0.78),
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (dialogCtx, _, _) {
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              return _BroughtForwardCaseModal(
                item: item,
                posterUrl: api.posterUrl(item),
                flippedToBack: _flippedToBack,
                onToggleFlip: () {
                  setModalState(() => _flippedToBack = !_flippedToBack);
                },
                onClose: () => Navigator.of(dialogCtx).pop(),
                onPlay: () async {
                  Navigator.of(dialogCtx).pop();
                  await quickPlay(context, ref, item);
                },
                onOpenFullDetails: () {
                  Navigator.of(dialogCtx).pop();
                  openItem(context, item);
                },
              );
            },
          );
        },
        transitionBuilder: (_, anim, _, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      ).whenComplete(() {
        if (mounted) {
          setState(() => _inspectedItem = null);
        }
      });
    }

    return Stack(
      children: [
        // Studio dark vignette backdrop (neutral, never shifts distracting colors)
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.15),
                radius: 0.95,
                colors: [
                  Color(0xFF171A24),
                  Color(0xFF0B0C12),
                  Color(0xFF050608),
                ],
                stops: [0.0, 0.58, 1.0],
              ),
            ),
          ),
        ),

        // Main 3D Bookcase Stage (blurs & recedes when a case is opened for depth-of-field)
        AnimatedScale(
          scale: _inspectedItem != null ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: _inspectedItem != null ? 0.35 : 1.0,
            duration: const Duration(milliseconds: 380),
            child: ImageFiltered(
              imageFilter: _inspectedItem != null
                  ? ImageFilter.blur(sigmaX: 16, sigmaY: 16)
                  : ImageFilter.blur(sigmaX: 0, sigmaY: 0),
              child: Column(
                children: [
                  // Integrated Segmented Shelf Mode Bar
                  Padding(
                    padding: EdgeInsets.fromLTRB(isTv ? 36 : 16, 4, isTv ? 36 : 16, 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _ModeChip(
                                icon: Icons.view_column_rounded,
                                label: tr(ref, 'bookcase_dividers'),
                                selected: _shelfFilter == 'grouped',
                                onTap: () => setState(() {
                                  _shelfFilter = 'grouped';
                                  _activeIndex = 0;
                                }),
                              ),
                              _ModeChip(
                                icon: Icons.play_circle_outline_rounded,
                                label: tr(ref, 'bookcase_watching'),
                                selected: _shelfFilter == 'watching',
                                onTap: () => setState(() {
                                  _shelfFilter = 'watching';
                                  _activeIndex = 0;
                                }),
                              ),
                              _ModeChip(
                                icon: Icons.star_rounded,
                                label: tr(ref, 'nav_favorites'),
                                selected: _shelfFilter == 'favorites',
                                onTap: () => setState(() {
                                  _shelfFilter = 'favorites';
                                  _activeIndex = 0;
                                }),
                              ),
                              _ModeChip(
                                icon: Icons.apps_rounded,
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
                    ),
                  ),

                  // Recessed Gallery Cabinet + Shelf (responsive height — zero overflow)
                  Expanded(
                    child: entries.isEmpty
                        ? Center(
                            child: Text(
                              tr(ref, 'no_items_found'),
                              style: const TextStyle(color: Colors.white54, fontSize: 15),
                            ),
                          )
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final availH = constraints.maxHeight;
                              final caseHeight = (availH - 72).clamp(160.0, isTv ? 290.0 : 255.0);
                              return Center(
                                child: Container(
                                  margin: EdgeInsets.symmetric(horizontal: isTv ? 36 : 10, vertical: 2),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    gradient: const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Color(0xFF121318), Color(0xFF0B0C10), Color(0xFF07080B)],
                                      stops: [0.0, 0.6, 1.0],
                                    ),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0xF5000000),
                                        blurRadius: 48,
                                        spreadRadius: 2,
                                        offset: Offset(0, 20),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // Warm Recessed Overhead Cove LED Strip
                                      Container(
                                        height: 2.0,
                                        margin: const EdgeInsets.symmetric(horizontal: 28),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(4),
                                          gradient: const LinearGradient(
                                            colors: [
                                              Colors.transparent,
                                              Color(0xC7FFF4E4),
                                              Colors.transparent,
                                            ],
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Color(0x22FFECD2),
                                              blurRadius: 30,
                                              spreadRadius: 8,
                                              offset: Offset(0, 8),
                                            ),
                                          ],
                                        ),
                                      ),

                                      // Shelf Track
                                      SizedBox(
                                        height: caseHeight + 36,
                                        child: ListView.builder(
                                          controller: _scrollCtrl,
                                          scrollDirection: Axis.horizontal,
                                          clipBehavior: Clip.none,
                                          padding: const EdgeInsets.fromLTRB(32, 22, 32, 0),
                                          itemCount: entries.length,
                                          itemBuilder: (ctx, idx) {
                                            final entry = entries[idx];
                                            if (entry.isDivider) {
                                              return _ShelfDividerPlate(
                                                label: entry.dividerLabel!,
                                                accent: entry.dividerColor!,
                                                width: _dividerWidth,
                                                height: caseHeight + 8,
                                              );
                                            }
                                            final item = entry.item!;
                                            final isActive = idx == _activeIndex;
                                            final distance = (idx - _activeIndex).abs();
                                            return _Keepcase3DSlot(
                                              item: item,
                                              baseWidth: _slotWidth,
                                              activeWidth: isTv ? _activeSlotWidthTv : _activeSlotWidthPhone,
                                              caseHeight: caseHeight,
                                              isActive: isActive,
                                              distanceFromActive: distance,
                                              posterUrl: api.posterUrl(item),
                                              onFocusOrHover: () {
                                                if (_activeIndex != idx) {
                                                  setState(() => _activeIndex = idx);
                                                  if (!isTv) HapticFeedback.selectionClick();
                                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                                    if (mounted) _scrollToEntry(idx, entries, isTv: isTv);
                                                  });
                                                }
                                              },
                                              onTap: () {
                                                if (_activeIndex != idx) {
                                                  setState(() => _activeIndex = idx);
                                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                                    if (mounted) _scrollToEntry(idx, entries, isTv: isTv);
                                                  });
                                                } else {
                                                  openInspectedModal(item);
                                                }
                                              },
                                            );
                                          },
                                        ),
                                      ),

                                      // Beveled Metallic-Graphite Shelf Ledge
                                      Container(
                                        height: 20,
                                        decoration: BoxDecoration(
                                          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(7)),
                                          gradient: const LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Color(0xFF2B2E3B),
                                              Color(0xFF171921),
                                              Color(0xFF0D0E13),
                                              Color(0xFF07080B),
                                            ],
                                            stops: [0.0, 0.25, 0.82, 1.0],
                                          ),
                                          border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.8),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Color(0xEE000000),
                                              blurRadius: 28,
                                              offset: Offset(0, 14),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),

                  // Active Item Metadata Footer + A-Z Quick Jump Rail
                  if (activeItem != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  activeItem.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                              if (activeItem.productionYear != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  '${activeItem.productionYear}',
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                              if (activeItem.communityRating != null) ...[
                                const SizedBox(width: 10),
                                Icon(Icons.star_rounded, size: 15, color: Colors.amber.shade400),
                                const SizedBox(width: 2),
                                Text(
                                  activeItem.communityRating!.toStringAsFixed(1),
                                  style: TextStyle(
                                    color: Colors.amber.shade300,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (letters.length > 3) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 26,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                shrinkWrap: true,
                                itemCount: letters.length,
                                separatorBuilder: (_, _) => const SizedBox(width: 4),
                                itemBuilder: (_, i) => InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => _jumpToLetter(letters[i], entries, isTv: isTv),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.07),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                                    ),
                                    child: Text(
                                      letters[i],
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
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

class _ModeChip extends StatefulWidget {
  const _ModeChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ModeChip> createState() => _ModeChipState();
}

class _ModeChipState extends State<_ModeChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: widget.selected
                ? accent
                : (_focused ? Colors.white.withValues(alpha: 0.14) : Colors.transparent),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _focused ? Colors.white : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 14,
                color: widget.selected || _focused ? Colors.white : Colors.white60,
              ),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: widget.selected || _focused ? Colors.white : Colors.white70,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Brushed-metal record-store shelf divider standing slightly taller than the cases.
class _ShelfDividerPlate extends StatelessWidget {
  const _ShelfDividerPlate({
    required this.label,
    required this.accent,
    required this.width,
    required this.height,
  });

  final String label;
  final Color accent;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: 16,
          height: height,
          padding: const EdgeInsets.only(top: 10, bottom: 10),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF2D3140), Color(0xFF171A22), Color(0xFF0C0E13)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1),
            boxShadow: const [
              BoxShadow(color: Color(0xD8000000), blurRadius: 14, offset: Offset(4, 6)),
            ],
          ),
          child: Column(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.75), blurRadius: 8)],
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
                      letterSpacing: 1.8,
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

/// Realistic 3D Keepcase Slot:
/// - Resting: Molded 4K plastic spine with recessed paper insert grooves, vertical title,
///   mini bottom artwork, plastic sheen reflection, and shelf contact shadow.
/// - Active: Smoothly slides out, lifts slightly, and reveals the 3D perspective-angled
///   front cover art right beside the spine — just like pulling a Blu-ray/4K case off a shelf.
class _Keepcase3DSlot extends StatefulWidget {
  const _Keepcase3DSlot({
    required this.item,
    required this.baseWidth,
    required this.activeWidth,
    required this.caseHeight,
    required this.isActive,
    required this.distanceFromActive,
    required this.posterUrl,
    required this.onFocusOrHover,
    required this.onTap,
  });

  final BaseItem item;
  final double baseWidth;
  final double activeWidth;
  final double caseHeight;
  final bool isActive;
  final int distanceFromActive;
  final String? posterUrl;
  final VoidCallback onFocusOrHover;
  final VoidCallback onTap;

  @override
  State<_Keepcase3DSlot> createState() => _Keepcase3DSlotState();
}

class _Keepcase3DSlotState extends State<_Keepcase3DSlot> {
  static Color _spineColorFor(String id) {
    final hash = id.codeUnits.fold<int>(0, (p, c) => (p * 31 + c) & 0xFFFFFF);
    const palette = [
      Color(0xFF1A2836),
      Color(0xFF331719),
      Color(0xFF1A2238),
      Color(0xFF281836),
      Color(0xFF172E25),
      Color(0xFF332214),
      Color(0xFF22252E),
    ];
    return palette[hash % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final ud = widget.item.userData;
    final inWatching = (ud.playedPercentage ?? 0) > 0 && !ud.played;
    final spineBase = _spineColorFor(widget.item.id);
    const spineWidth = 42.0;
    final coverWidth = (widget.caseHeight * 0.62).clamp(118.0, 178.0);
    final targetSlotWidth = widget.isActive ? (spineWidth + coverWidth + 14) : widget.baseWidth;

    // Depth-of-field dimming for non-active neighbors
    final double dofOpacity = widget.isActive
        ? 1.0
        : (widget.distanceFromActive <= 2 ? 0.84 : 0.58);

    return Focus(
      onFocusChange: (f) {
        if (f) widget.onFocusOrHover();
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        onEnter: (_) => widget.onFocusOrHover(),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            width: targetSlotWidth,
            alignment: Alignment.bottomCenter,
            child: AnimatedOpacity(
              opacity: dofOpacity,
              duration: const Duration(milliseconds: 320),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: widget.isActive ? 1.0 : 0.0),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                builder: (context, t, _) {
                  // True convex 3D box pull-out:
                  // Seam is closest to viewer; spine recedes to the left, front cover recedes slightly to the right.
                  final liftY = -10.0 * t;
                  final spineAngleY = -0.52 * t;
                  final coverAngleY = 0.20 * t;
                  final visibleCoverW = coverWidth * t;

                  return Transform.translate(
                    offset: Offset(0, liftY),
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.bottomCenter,
                      children: [
                        // Contact shadow on the shelf ledge
                        Positioned(
                          bottom: -4 - (8 * t),
                          left: 2,
                          right: 2,
                          child: Container(
                            height: 10 + (6 * t),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(100),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.92 - 0.25 * t),
                                  blurRadius: 8 + 14 * t,
                                  spreadRadius: 1 + 2 * t,
                                ),
                              ],
                            ),
                          ),
                        ),

                        // 3D Keepcase Assembly: Spine + Peeking Angled Front Cover
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            // 1. Molded Keepcase Spine
                            Transform(
                              alignment: Alignment.centerRight,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, 0.0018)
                                ..rotateY(spineAngleY),
                              child: _buildSpine(
                                context: context,
                                width: spineWidth,
                                height: widget.caseHeight,
                                spineBase: spineBase,
                                inWatching: inWatching,
                                isActive: widget.isActive,
                              ),
                            ),

                            // 2. 3D Angled Front Cover (smoothly unfolds when sliding out)
                            if (visibleCoverW > 1.5)
                              ClipRect(
                                child: SizedBox(
                                  width: visibleCoverW,
                                  height: widget.caseHeight,
                                  child: OverflowBox(
                                    alignment: Alignment.centerLeft,
                                    minWidth: coverWidth,
                                    maxWidth: coverWidth,
                                    child: Transform(
                                      alignment: Alignment.centerLeft,
                                      transform: Matrix4.identity()
                                        ..setEntry(3, 2, 0.0018)
                                        ..rotateY(coverAngleY),
                                      child: _buildFrontCover(
                                        width: coverWidth,
                                        height: widget.caseHeight,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpine({
    required BuildContext context,
    required double width,
    required double height,
    required Color spineBase,
    required bool inWatching,
    required bool isActive,
  }) {
    final ud = widget.item.userData;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.fromLTRB(3, 4, 3, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF101218),
        borderRadius: BorderRadius.horizontal(
          left: const Radius.circular(4),
          right: Radius.circular(isActive ? 1 : 4),
        ),
        border: Border.all(
          color: isActive
              ? Colors.white.withValues(alpha: 0.32)
              : Colors.white.withValues(alpha: 0.11),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.85),
            blurRadius: isActive ? 22 : 10,
            offset: const Offset(3, 6),
          ),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            children: [
              // Molded 4K UHD plastic top cap
              Container(
                height: 18,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF222633), Color(0xFF0E1016)],
                  ),
                ),
                child: const Text(
                  '4K',
                  style: TextStyle(
                    fontSize: 7.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: Colors.white70,
                  ),
                ),
              ),

              // Recessed paper sleeve insert
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(1.5)),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Subtle poster tint backdrop for authentic varied spine tones
                      if (widget.posterUrl != null && widget.posterUrl!.isNotEmpty)
                        Opacity(
                          opacity: 0.24,
                          child: NetImage(widget.posterUrl, fit: BoxFit.cover),
                        ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              spineBase.withValues(alpha: 0.84),
                              const Color(0xFF0A0C12).withValues(alpha: 0.94),
                            ],
                          ),
                        ),
                      ),

                      // Molded left & right paper-sleeve crease grooves
                      Positioned(
                        left: 1.5,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 1.5, color: Colors.black.withValues(alpha: 0.45)),
                      ),
                      Positioned(
                        right: 1.5,
                        top: 0,
                        bottom: 0,
                        child: Container(width: 1.5, color: Colors.black.withValues(alpha: 0.45)),
                      ),

                      // Spine Content: Badges, Vertical Title, Mini Cover Thumb, Progress
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              children: [
                                if (ud.isFavorite)
                                  const Text('★', style: TextStyle(fontSize: 9, color: Color(0xFFFFC83D))),
                                if (ud.played)
                                  const Text('✓', style: TextStyle(fontSize: 9, color: Colors.greenAccent, fontWeight: FontWeight.bold)),
                                if (widget.item.productionYear != null)
                                  Text(
                                    '${widget.item.productionYear}',
                                    style: const TextStyle(
                                      fontSize: 7.5,
                                      color: Colors.white60,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                            Expanded(
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 6),
                                  child: RotatedBox(
                                    quarterTurns: 3,
                                    child: Text(
                                      widget.item.name.toUpperCase(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.0,
                                        color: Colors.white,
                                      ),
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
                                  color: const Color(0xFFE50914),
                                ),
                              )
                            else
                              Container(
                                width: 16,
                                height: 2,
                                margin: const EdgeInsets.only(bottom: 2),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Glossy diagonal plastic sleeve sheen
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0x2EFFFFFF),
                                Color(0x08FFFFFF),
                                Colors.transparent,
                                Color(0x38000000),
                              ],
                              stops: [0.0, 0.25, 0.5, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // V-notched crimson silk bookmark ribbon for "In Watching"
          if (inWatching)
            Positioned(
              top: -7,
              right: 2,
              child: ClipPath(
                clipper: _RibbonClipper(),
                child: Container(
                  width: 7.5,
                  height: 24,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFFF2A38), Color(0xFFC90814)],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFrontCover({required double width, required double height}) {
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.fromLTRB(2, 4, 5, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF101218),
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(7)),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.22),
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(color: Color(0xD9000000), blurRadius: 24, offset: Offset(6, 10)),
        ],
      ),
      child: Stack(
        children: [
          Column(
            children: [
              // Molded 4K ULTRA HD Front Top Cap
              Container(
                height: 18,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: const BoxDecoration(
                  borderRadius: BorderRadius.only(topRight: Radius.circular(4)),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF232734), Color(0xFF0D0F15)],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '4K ULTRA HD',
                      style: TextStyle(
                        fontSize: 7.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                        color: Color(0xFFE2E8F0),
                      ),
                    ),
                    if (widget.item.communityRating != null)
                      Text(
                        '★ ${widget.item.communityRating!.toStringAsFixed(1)}',
                        style: const TextStyle(
                          fontSize: 7.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFFFC83D),
                        ),
                      ),
                  ],
                ),
              ),

              // Cover Art inside glossy plastic sleeve
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.only(bottomRight: Radius.circular(3)),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Rich fallback collector cover when poster is unavailable or still loading
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              _spineColorFor(widget.item.id),
                              const Color(0xFF141724),
                              const Color(0xFF0A0C12),
                            ],
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.item.name.toUpperCase(),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.5,
                                  color: Colors.white,
                                  height: 1.15,
                                ),
                              ),
                              if (widget.item.productionYear != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '${widget.item.productionYear}',
                                  style: const TextStyle(fontSize: 10.5, color: Colors.white60, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (widget.posterUrl != null && widget.posterUrl!.isNotEmpty)
                        Image.network(
                          widget.posterUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      // Spine-hinge shadow on left edge
                      const Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: 10,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0x88000000), Colors.transparent],
                            ),
                          ),
                        ),
                      ),
                      // Glossy plastic wrap diagonal reflection
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0x2EFFFFFF),
                                Color(0x08FFFFFF),
                                Colors.transparent,
                                Color(0x38000000),
                              ],
                              stops: [0.0, 0.26, 0.48, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          // Molded plastic right-edge keepcase clasp
          Positioned(
            right: -1,
            top: height * 0.42,
            child: Container(
              width: 5,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(3)),
                gradient: const LinearGradient(
                  colors: [Color(0xFF090A0F), Color(0xFF1F232E)],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RibbonClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * 0.5, size.height * 0.76)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _BroughtForwardCaseModal extends ConsumerStatefulWidget {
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
  ConsumerState<_BroughtForwardCaseModal> createState() => _BroughtForwardCaseModalState();
}

class _BroughtForwardCaseModalState extends ConsumerState<_BroughtForwardCaseModal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambientCtrl;

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5600),
    )..repeat();
  }

  @override
  void dispose() {
    _ambientCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fullItem = ref.watch(itemProvider(widget.item.id)).value ?? widget.item;
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width > 740;
    final caseW = isWide ? 202.0 : 156.0;
    final caseH = isWide ? 302.0 : 234.0;

    // Compute "Ends at HH:mm" if starting/resuming right now
    String? endsAtLabel;
    final totalTicks = fullItem.runTimeTicks ?? 0;
    if (totalTicks > 0) {
      final resumeTicks = fullItem.userData.playbackPositionTicks;
      final remainingTicks = (totalTicks - resumeTicks).clamp(0, totalTicks);
      final remainingMs = remainingTicks ~/ 10000;
      if (remainingMs > 60000) {
        final end = DateTime.now().add(Duration(milliseconds: remainingMs));
        final hh = end.hour.toString().padLeft(2, '0');
        final mm = end.minute.toString().padLeft(2, '0');
        endsAtLabel = tr(ref, 'ends_at_time').replaceAll('{time}', '$hh:$mm');
      }
    }

    final actors = fullItem.people
        .where((p) => p.type == 'Actor' && p.name.isNotEmpty)
        .take(6)
        .toList();

    final caseWidget = GestureDetector(
      onTap: widget.onToggleFlip,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: widget.flippedToBack ? math.pi : 0.0),
        duration: const Duration(milliseconds: 560),
        curve: Curves.easeOutBack,
        builder: (context, flipAngle, _) {
          return AnimatedBuilder(
            animation: _ambientCtrl,
            builder: (context, _) {
              final phase = _ambientCtrl.value * 2 * math.pi;
              // Gentle alive 3D tilt + floating bob + gliding specular light
              final tiltY = math.sin(phase) * 0.14 + 0.08;
              final tiltX = math.cos(phase * 0.7) * 0.045;
              final bobY = math.sin(phase) * 4.5;
              final sheenShift = math.sin(phase) * 0.55;

              final totalAngleY = flipAngle + (flipAngle > math.pi / 2 ? -tiltY : tiltY);
              final showingBack = flipAngle > math.pi / 2;

              return Transform.translate(
                offset: Offset(0, bobY),
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0014)
                    ..rotateX(tiltX)
                    ..rotateY(totalAngleY),
                  child: Container(
                    width: caseW,
                    height: caseH,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101218),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.24), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.92),
                          blurRadius: 44,
                          spreadRadius: 4,
                          offset: Offset(-math.sin(phase) * 10, 20),
                        ),
                      ],
                    ),
                    child: showingBack
                        ? Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.rotationY(math.pi),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0xFF161923), Color(0xFF0D0F15)],
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    fullItem.name.toUpperCase(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13.5,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                  const Divider(color: Colors.white12),
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: Text(
                                        fullItem.overview ?? '',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Colors.white70,
                                          height: 1.48,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const Divider(color: Colors.white12),
                                  Text(
                                    [
                                      if (fullItem.productionYear != null) '${fullItem.productionYear}',
                                      if (fullItem.runtimeLabel != null) fullItem.runtimeLabel!,
                                      if (fullItem.genres.isNotEmpty) fullItem.genres.take(2).join(' · '),
                                    ].join('  ·  '),
                                    style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Column(
                                  children: [
                                    Container(
                                      height: 22,
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [Color(0xFF232734), Color(0xFF0D0F15)],
                                        ),
                                        border: Border(
                                          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text(
                                            'FINORA · 4K ULTRA HD',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: 1.3,
                                            ),
                                          ),
                                          if (fullItem.communityRating != null)
                                            Text(
                                              '★ ${fullItem.communityRating!.toStringAsFixed(1)}',
                                              style: const TextStyle(
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFFFFC83D),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: NetImage(
                                        widget.posterUrl,
                                        fallbackText: fullItem.name,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ],
                                ),
                                // Animated gliding specular reflection across plastic sleeve
                                IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment(-1.0 + sheenShift, -1.0),
                                        end: Alignment(1.0 + sheenShift, 1.0),
                                        colors: const [
                                          Colors.transparent,
                                          Color(0x28FFFFFF),
                                          Color(0x0AFFFFFF),
                                          Colors.transparent,
                                          Color(0x2E000000),
                                        ],
                                        stops: const [0.0, 0.28, 0.42, 0.65, 1.0],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );

    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isWide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Text(
          fullItem.name,
          textAlign: isWide ? TextAlign.left : TextAlign.center,
          style: TextStyle(fontSize: isWide ? 28 : 21, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: isWide ? WrapAlignment.start : WrapAlignment.center,
          children: [
            Text(
              [
                if (fullItem.productionYear != null) '${fullItem.productionYear}',
                if (fullItem.officialRating != null && fullItem.officialRating!.isNotEmpty)
                  fullItem.officialRating!,
                if (fullItem.runtimeLabel != null) fullItem.runtimeLabel!,
                if (fullItem.genres.isNotEmpty) fullItem.genres.take(3).join(' · '),
              ].join('  ·  '),
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            if (endsAtLabel != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.schedule_rounded, size: 13, color: Colors.white70),
                    const SizedBox(width: 4),
                    Text(
                      endsAtLabel,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (fullItem.overview != null && fullItem.overview!.isNotEmpty) ...[
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              fullItem.overview!,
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
              onPressed: widget.onPlay,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(
                (fullItem.userData.playedPercentage ?? 0) > 0 ? tr(ref, 'resume') : tr(ref, 'play_now'),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: widget.onToggleFlip,
              icon: const Icon(Icons.flip_rounded, size: 18),
              label: Text(tr(ref, 'flip_case')),
            ),
            OutlinedButton.icon(
              onPressed: widget.onOpenFullDetails,
              icon: const Icon(Icons.info_outline_rounded, size: 18),
              label: Text(tr(ref, 'more_info')),
            ),
            TextButton(
              onPressed: widget.onClose,
              child: Text(tr(ref, 'close')),
            ),
          ],
        ),
      ],
    );

    return Focus(
      autofocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.escape ||
                event.logicalKey == LogicalKeyboardKey.goBack)) {
          widget.onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        type: MaterialType.transparency,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onClose,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: GestureDetector(
                onTap: () {},
                child: Container(
                  padding: EdgeInsets.all(isWide ? 28 : 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10121A).withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black,
                        blurRadius: 60,
                        spreadRadius: 8,
                        offset: Offset(0, 24),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isWide)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              caseWidget,
                              const SizedBox(width: 36),
                              details,
                            ],
                          )
                        else ...[
                          Center(child: caseWidget),
                          const SizedBox(height: 18),
                          details,
                        ],
                        if (actors.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          Divider(height: 1, color: Colors.white.withValues(alpha: 0.10)),
                          const SizedBox(height: 14),
                          Text(
                            tr(ref, 'cast_label').toUpperCase(),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: Colors.white54,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final actor in actors)
                                Container(
                                  padding: const EdgeInsets.fromLTRB(6, 5, 11, 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircleAvatar(
                                        radius: 11,
                                        backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.28),
                                        child: Text(
                                          actor.name[0].toUpperCase(),
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            actor.name,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                          ),
                                          if (actor.role != null && actor.role!.isNotEmpty)
                                            Text(
                                              actor.role!,
                                              style: const TextStyle(
                                                fontSize: 10,
                                                color: Colors.white54,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
