import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../navigation.dart';
import '../screens/details_screen.dart' show itemProvider, quickPlay;
import '../screens/person_screen.dart';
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
  String _selectedShelfLetter = 'ALL'; // 'ALL' | '#' | 'A'..'Z'
  int _shelfTransitionDir = 1; // +1 = going down to next shelf, -1 = going up

  static const double _slotWidth = 52.0;
  static const double _dividerWidth = 30.0;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  static String _letterBucketFor(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '#';
    final ch = trimmed[0].toUpperCase();
    if (RegExp(r'^[A-ZÅÄÖ]$').hasMatch(ch)) return ch;
    return '#';
  }

  List<BaseItem> _filteredBaseItems() {
    final all = widget.items;
    if (all.isEmpty) return const [];
    if (_shelfFilter == 'watching') {
      return all.where((i) => (i.userData.playedPercentage ?? 0) > 0 && !i.userData.played).toList();
    }
    if (_shelfFilter == 'favorites') {
      return all.where((i) => i.userData.isFavorite).toList();
    }
    return all;
  }

  List<String> _buildDialLetters(List<BaseItem> baseItems) {
    final set = <String>{
      for (final it in baseItems) _letterBucketFor(it.name),
    };
    final list = set.toList()
      ..sort((a, b) {
        if (a == '#') return -1;
        if (b == '#') return 1;
        return a.compareTo(b);
      });
    return ['ALL', ...list];
  }

  List<_ShelfEntry> _buildEntries(List<BaseItem> baseItems) {
    if (baseItems.isEmpty) return const [];

    // If a specific shelf letter (e.g. 'B') is selected on the rotary dial,
    // show that dedicated letter shelf cleanly.
    if (_selectedShelfLetter != 'ALL') {
      final matching = baseItems
          .where((i) => _letterBucketFor(i.name) == _selectedShelfLetter)
          .toList();
      if (matching.isEmpty) return const [];
      return [
        _ShelfEntry.divider(
          tr(ref, 'bookcase_shelf').replaceAll('{letter}', _selectedShelfLetter),
          const Color(0xFF38BDF8),
        ),
        for (final it in matching) _ShelfEntry.item(it),
      ];
    }

    if (_shelfFilter == 'watching' || _shelfFilter == 'favorites' || _shelfFilter == 'all') {
      return [for (final it in baseItems) _ShelfEntry.item(it)];
    }

    // Grouped with physical dividers: In Watching -> Favorites -> Library
    final watching = baseItems
        .where((i) => (i.userData.playedPercentage ?? 0) > 0 && !i.userData.played)
        .toList();
    final watchingIds = watching.map((e) => e.id).toSet();
    final favorites = baseItems
        .where((i) => i.userData.isFavorite && !watchingIds.contains(i.id))
        .toList();
    final favIds = favorites.map((e) => e.id).toSet();
    final rest = baseItems
        .where((i) => !watchingIds.contains(i.id) && !favIds.contains(i.id))
        .toList();

    final entries = <_ShelfEntry>[];
    if (watching.isNotEmpty) {
      entries.add(_ShelfEntry.divider(tr(ref, 'bookcase_watching').toUpperCase(), const Color(0xFFE50914)));
      entries.addAll(watching.map(_ShelfEntry.item));
    }
    if (favorites.isNotEmpty) {
      entries.add(_ShelfEntry.divider(tr(ref, 'nav_favorites').toUpperCase(), const Color(0xFFFFC83D)));
      entries.addAll(favorites.map(_ShelfEntry.item));
    }
    if (rest.isNotEmpty) {
      if (entries.isNotEmpty) {
        entries.add(_ShelfEntry.divider(tr(ref, 'nav_libraries').toUpperCase(), const Color(0xFF38BDF8)));
      }
      entries.addAll(rest.map(_ShelfEntry.item));
    }
    return entries;
  }

  void _selectShelfLetter(String letter, List<String> dialLetters) {
    if (letter == _selectedShelfLetter) return;
    final oldIdx = dialLetters.indexOf(_selectedShelfLetter);
    final newIdx = dialLetters.indexOf(letter);
    setState(() {
      _shelfTransitionDir = (newIdx >= oldIdx) ? 1 : -1;
      _selectedShelfLetter = letter;
      _activeIndex = 0;
    });
    HapticFeedback.selectionClick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(0);
      }
    });
  }

  void _scrollToEntry(int entryIdx, List<_ShelfEntry> entries, {required bool isTv}) {
    if (!_scrollCtrl.hasClients) return;
    double offset = 36.0; // left padding
    for (int i = 0; i < entryIdx && i < entries.length; i++) {
      offset += entries[i].isDivider ? _dividerWidth : _slotWidth;
    }
    final viewportW = _scrollCtrl.position.viewportDimension;
    final target = (offset - viewportW / 2 + _slotWidth / 2)
        .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
    _scrollCtrl.animateTo(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseItems = _filteredBaseItems();
    final dialLetters = _buildDialLetters(baseItems);
    if (!dialLetters.contains(_selectedShelfLetter)) {
      _selectedShelfLetter = 'ALL';
    }
    final entries = _buildEntries(baseItems);
    final api = ref.watch(apiProvider);
    final size = MediaQuery.sizeOf(context);
    final isTv = ref.watch(appEnvProvider).isTv || size.width > 900;

    if (entries.isNotEmpty) {
      if (_activeIndex >= entries.length || entries[_activeIndex].isDivider) {
        final firstItem = entries.indexWhere((e) => !e.isDivider);
        if (firstItem != -1) _activeIndex = firstItem;
      }
    }

    final activeItem = (entries.isNotEmpty && _activeIndex < entries.length)
        ? entries[_activeIndex].item
        : null;
    final shelfItemCount = entries.where((e) => !e.isDivider).length;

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

        // Main 3D Bookcase Stage (blurs & excludes focus when a case is opened)
        ExcludeFocus(
          excluding: _inspectedItem != null,
          child: AnimatedScale(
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
                              final caseHeight = (availH - 72).clamp(150.0, isTv ? 280.0 : 245.0);
                              final shelfKey = ValueKey<String>('shelf_${_shelfFilter}_$_selectedShelfLetter');

                              return ClipRect(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 380),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, anim) {
                                    final isIncoming = child.key == shelfKey;
                                    final beginOffset = isIncoming
                                        ? Offset(0, 0.32 * _shelfTransitionDir)
                                        : Offset(0, -0.32 * _shelfTransitionDir);
                                    return FadeTransition(
                                      opacity: anim,
                                      child: SlideTransition(
                                        position: Tween<Offset>(
                                          begin: beginOffset,
                                          end: Offset.zero,
                                        ).animate(anim),
                                        child: child,
                                      ),
                                    );
                                  },
                                  child: Center(
                                    key: shelfKey,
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
                                              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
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

                                          // Beveled Metallic-Graphite Shelf Ledge with Engraved Shelf Plaque
                                          Container(
                                            height: 20,
                                            padding: const EdgeInsets.symmetric(horizontal: 16),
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
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Text(
                                                  _selectedShelfLetter == 'ALL'
                                                      ? tr(ref, 'bookcase_all_shelves')
                                                      : tr(ref, 'bookcase_shelf')
                                                          .replaceAll('{letter}', _selectedShelfLetter),
                                                  style: const TextStyle(
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w900,
                                                    letterSpacing: 1.8,
                                                    color: Colors.white54,
                                                  ),
                                                ),
                                                Text(
                                                  '$shelfItemCount',
                                                  style: const TextStyle(
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.w800,
                                                    letterSpacing: 1.2,
                                                    color: Colors.white38,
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
                              );
                            },
                          ),
                  ),

                  // Active Item Metadata Footer + Curved Rotary A-Z Dial Wheel
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Column(
                      children: [
                        if (activeItem != null)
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
                                    fontSize: 15.5,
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
                                    fontSize: 13.5,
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
                        if (dialLetters.length > 2) ...[
                          const SizedBox(height: 8),
                          _RotaryLetterDial(
                            letters: dialLetters,
                            allLabel: tr(ref, 'filter_all').toUpperCase(),
                            selected: _selectedShelfLetter,
                            onChanged: (letter) => _selectShelfLetter(letter, dialLetters),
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
    required this.caseHeight,
    required this.isActive,
    required this.distanceFromActive,
    required this.posterUrl,
    required this.onFocusOrHover,
    required this.onTap,
  });

  final BaseItem item;
  final double baseWidth;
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
    const spineWidth = 44.0;

    // Depth-of-field dimming for non-active neighbors
    final double dofOpacity = widget.isActive
        ? 1.0
        : (widget.distanceFromActive <= 2 ? 0.80 : 0.54);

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
          child: SizedBox(
            width: widget.baseWidth,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedOpacity(
                opacity: dofOpacity,
                duration: const Duration(milliseconds: 280),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: widget.isActive ? 1.0 : 0.0),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, _) {
                    // Real-life shelf pull-out: spine slides forward toward you & lifts cleanly
                    final liftY = -16.0 * t;
                    final pullScale = 1.0 + (0.085 * t);

                    return Transform.translate(
                      offset: Offset(0, liftY),
                      child: Transform.scale(
                        scale: pullScale,
                        alignment: Alignment.bottomCenter,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.bottomCenter,
                          children: [
                            // Deep shelf contact shadow when pulled forward
                            Positioned(
                              bottom: -4 - (10 * t),
                              left: -4 * t,
                              right: -4 * t,
                              child: Container(
                                height: 10 + (8 * t),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(100),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.94 - 0.2 * t),
                                      blurRadius: 8 + 16 * t,
                                      spreadRadius: 1 + 3 * t,
                                    ),
                                  ],
                                ),
                              ),
                            ),

                            // Molded 4K Keepcase Spine
                            _buildSpine(
                              context: context,
                              width: spineWidth,
                              height: widget.caseHeight,
                              spineBase: spineBase,
                              inWatching: inWatching,
                              isActive: widget.isActive,
                              pullT: t,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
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
    required double pullT,
  }) {
    final ud = widget.item.userData;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.fromLTRB(3, 4, 3, 4),
      decoration: BoxDecoration(
        color: const Color(0xFF101218),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Color.lerp(
            Colors.white.withValues(alpha: 0.11),
            Colors.white.withValues(alpha: 0.55),
            pullT,
          )!,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.85),
            blurRadius: 10 + (18 * pullT),
            spreadRadius: 2 * pullT,
            offset: Offset(2 + 4 * pullT, 6 + 8 * pullT),
          ),
          if (pullT > 0.05)
            BoxShadow(
              color: const Color(0xFFFFF4E4).withValues(alpha: 0.12 * pullT),
              blurRadius: 14,
              offset: const Offset(0, -4),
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
    with TickerProviderStateMixin {
  late final AnimationController _entranceCtrl;
  late final AnimationController _ambientCtrl;
  final FocusNode _playBtnNode = FocusNode(debugLabel: 'BookcaseModalPlay');
  final ScrollController _modalScrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _entranceCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..forward();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 8800),
    )..repeat();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _playBtnNode.canRequestFocus) {
        _playBtnNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _modalScrollCtrl.dispose();
    _playBtnNode.dispose();
    _entranceCtrl.dispose();
    _ambientCtrl.dispose();
    super.dispose();
  }

  Future<void> _playTrailer(BaseItem fullItem) async {
    final api = ref.read(apiProvider);
    if (fullItem.localTrailerCount > 0) {
      try {
        final trailers = await api.localTrailers(fullItem.id);
        if (trailers.isNotEmpty && mounted) {
          widget.onClose();
          await openPlayer(context, item: trailers.first);
          return;
        }
      } catch (_) {}
    }
    if (fullItem.remoteTrailers.isNotEmpty) {
      final url = fullItem.remoteTrailers.first;
      final uri = Uri.tryParse(url);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullItem = ref.watch(itemProvider(widget.item.id)).value ?? widget.item;
    final api = ref.watch(apiProvider);
    final isSv = ref.watch(appLocaleProvider) == 'sv';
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
        .take(10)
        .toList();
    final directors = fullItem.people
        .where((p) => p.type == 'Director' && p.name.isNotEmpty)
        .map((p) => p.name)
        .toList();
    final primarySource = fullItem.mediaSources.firstOrNull;
    final hasTrailer = fullItem.localTrailerCount > 0 || fullItem.remoteTrailers.isNotEmpty;

    final caseWidget = GestureDetector(
      onTap: widget.onToggleFlip,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: widget.flippedToBack ? math.pi : 0.0),
        duration: const Duration(milliseconds: 560),
        curve: Curves.easeOutBack,
        builder: (context, flipAngle, _) {
          return AnimatedBuilder(
            animation: Listenable.merge([_entranceCtrl, _ambientCtrl]),
            builder: (context, _) {
              // Stage 1 (0.0 -> 0.65): Subtle real-life pull-out & turn from spine to front cover
              final pullT = Curves.easeOutCubic.transform(
                (_entranceCtrl.value / 0.65).clamp(0.0, 1.0),
              );
              final entranceRotateY = -(math.pi * 0.30) * (1.0 - pullT);
              final entranceLiftY = 20.0 * (1.0 - pullT);
              final entranceScale = 0.88 + (0.12 * pullT);

              final phase = _ambientCtrl.value * 2 * math.pi;
              // Refined, subtle breathing 3D tilt + gliding specular sheen
              final tiltY = (math.sin(phase) * 0.045 + 0.025) * pullT;
              final tiltX = math.cos(phase * 0.7) * 0.015 * pullT;
              final bobY = math.sin(phase) * 1.5 * pullT;
              final sheenShift = math.sin(phase) * 0.35;

              final totalAngleY =
                  entranceRotateY + flipAngle + (flipAngle > math.pi / 2 ? -tiltY : tiltY);
              final showingBack = flipAngle > math.pi / 2;

              return Transform.translate(
                offset: Offset(0, entranceLiftY + bobY),
                child: Transform.scale(
                  scale: entranceScale,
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
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Color(0xFF171B26), Color(0xFF0C0E14)],
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isSv ? 'SAMLARUTGÅVA · FAKTA' : 'COLLECTOR SPECS',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.4,
                                      color: Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    fullItem.name.toUpperCase(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 12.5,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const Divider(color: Colors.white12, height: 14),
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          if (directors.isNotEmpty)
                                            _BackSpecRow(
                                              label: isSv ? 'Regissör' : 'Director',
                                              value: directors.take(2).join(', '),
                                            ),
                                          if (fullItem.studios.isNotEmpty)
                                            _BackSpecRow(
                                              label: isSv ? 'Studio' : 'Studio',
                                              value: fullItem.studios.take(2).join(', '),
                                            ),
                                          if (fullItem.genres.isNotEmpty)
                                            _BackSpecRow(
                                              label: isSv ? 'Genre' : 'Genre',
                                              value: fullItem.genres.take(3).join(' · '),
                                            ),
                                          if (fullItem.officialRating != null && fullItem.officialRating!.isNotEmpty)
                                            _BackSpecRow(
                                              label: isSv ? 'Åldersgräns' : 'Rated',
                                              value: fullItem.officialRating!,
                                            ),
                                          if (fullItem.runtimeLabel != null)
                                            _BackSpecRow(
                                              label: isSv ? 'Speltid' : 'Runtime',
                                              value: fullItem.runtimeLabel!,
                                            ),
                                          if (primarySource?.resolutionLabel != null)
                                            _BackSpecRow(
                                              label: 'Video',
                                              value: primarySource!.resolutionLabel!,
                                            ),
                                          if (primarySource != null && primarySource.audioStreams.isNotEmpty)
                                            _BackSpecRow(
                                              label: isSv ? 'Ljudspår' : 'Audio',
                                              value: '${primarySource.audioStreams.length}',
                                            ),
                                          if (primarySource != null && primarySource.subtitleStreams.isNotEmpty)
                                            _BackSpecRow(
                                              label: isSv ? 'Undertexter' : 'Subtitles',
                                              value: '${primarySource.subtitleStreams.length}',
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const Divider(color: Colors.white12, height: 12),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      if (fullItem.communityRating != null)
                                        Text(
                                          '★ ${fullItem.communityRating!.toStringAsFixed(1)}',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFFFC83D),
                                          ),
                                        ),
                                      if (fullItem.criticRating != null)
                                        Text(
                                          '🍅 ${fullItem.criticRating!.round()}%',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white70,
                                          ),
                                        ),
                                      Text(
                                        '${fullItem.productionYear ?? ''}',
                                        style: const TextStyle(fontSize: 10, color: Colors.white54),
                                      ),
                                    ],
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
            if (fullItem.communityRating != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.star_rounded, size: 14, color: Color(0xFFFFC83D)),
                    const SizedBox(width: 3),
                    Text(
                      fullItem.communityRating!.toStringAsFixed(1),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                  ],
                ),
              ),
            if (fullItem.criticRating != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: Text(
                  '🍅 ${fullItem.criticRating!.round()}%',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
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
              focusNode: _playBtnNode,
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
            if (hasTrailer)
              OutlinedButton.icon(
                onPressed: () => _playTrailer(fullItem),
                icon: const Icon(Icons.movie_filter_outlined, size: 18),
                label: Text(tr(ref, 'trailer')),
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

    return FocusScope(
      autofocus: true,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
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
                  child: FocusTraversalGroup(
                    policy: OrderedTraversalPolicy(),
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
                        controller: _modalScrollCtrl,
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
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  for (final actor in actors)
                                    _BookcaseActorChip(
                                      actor: actor,
                                      photoUrl: (actor.id.isNotEmpty && actor.primaryImageTag != null)
                                          ? api.imageUrl(
                                              actor.id,
                                              'Primary',
                                              tag: actor.primaryImageTag,
                                              maxWidth: 160,
                                            )
                                          : null,
                                      onTap: actor.id.isEmpty
                                          ? null
                                          : () {
                                              widget.onClose();
                                              Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) => PersonScreen(
                                                    personId: actor.id,
                                                    personName: actor.name,
                                                  ),
                                                ),
                                              );
                                            },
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
        ),
      ),
    );
  }
}

/// Curved Rotary A–Z Dial Wheel for switching between bookcase shelves (`ALL`, `#`, `A`..`Z`).
/// Supports smooth swipe left/right on phone/touch, tap on any visible arc letter,
/// and D-pad Left/Right on Android TV with a glowing center notch.
class _RotaryLetterDial extends StatefulWidget {
  const _RotaryLetterDial({
    required this.letters,
    required this.allLabel,
    required this.selected,
    required this.onChanged,
  });

  final List<String> letters;
  final String allLabel;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  State<_RotaryLetterDial> createState() => _RotaryLetterDialState();
}

class _RotaryLetterDialState extends State<_RotaryLetterDial> {
  bool _focused = false;
  double _dragAccum = 0.0;

  int get _selectedIndex {
    final idx = widget.letters.indexOf(widget.selected);
    return idx >= 0 ? idx : 0;
  }

  void _step(int delta) {
    if (widget.letters.isEmpty) return;
    final next = (_selectedIndex + delta).clamp(0, widget.letters.length - 1);
    if (next != _selectedIndex) {
      widget.onChanged(widget.letters[next]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final selIdx = _selectedIndex;
    final maxW = (MediaQuery.sizeOf(context).width - 40).clamp(240.0, 380.0);

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _step(-1);
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            _step(1);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _dragAccum = 0.0,
        onHorizontalDragUpdate: (details) {
          _dragAccum += details.delta.dx;
          const stepThreshold = 30.0;
          if (_dragAccum <= -stepThreshold) {
            _dragAccum += stepThreshold;
            _step(1);
          } else if (_dragAccum >= stepThreshold) {
            _dragAccum -= stepThreshold;
            _step(-1);
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          width: maxW,
          height: 50,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1B1E2A), Color(0xFF101219)],
            ),
            border: Border.all(
              color: _focused ? Colors.white.withValues(alpha: 0.75) : Colors.white.withValues(alpha: 0.14),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: _focused ? accent.withValues(alpha: 0.35) : Colors.black.withValues(alpha: 0.65),
                blurRadius: _focused ? 18 : 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(27),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Curved rotary arc + tick notches painted behind the letters
                Positioned.fill(
                  child: CustomPaint(
                    painter: _RotaryDialArcPainter(
                      accent: accent,
                      focused: _focused,
                    ),
                  ),
                ),

                // Left chevron button
                Positioned(
                  left: 6,
                  child: GestureDetector(
                    onTap: selIdx > 0 ? () => _step(-1) : null,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: selIdx > 0 ? Colors.white70 : Colors.white24,
                      ),
                    ),
                  ),
                ),

                // Right chevron button
                Positioned(
                  right: 6,
                  child: GestureDetector(
                    onTap: selIdx < widget.letters.length - 1 ? () => _step(1) : null,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: selIdx < widget.letters.length - 1 ? Colors.white70 : Colors.white24,
                      ),
                    ),
                  ),
                ),

                // Curved arc letter slots (-3 .. 0 .. +3)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (int offset = -3; offset <= 3; offset++) ...[
                        Builder(
                          builder: (context) {
                            final idx = selIdx + offset;
                            final inRange = idx >= 0 && idx < widget.letters.length;
                            final rawLetter = inRange ? widget.letters[idx] : '';
                            final label = rawLetter == 'ALL' ? widget.allLabel : rawLetter;
                            final isCenter = offset == 0;
                            final absOff = offset.abs();
                            final arcDy = absOff * absOff * 1.9;
                            final scale = isCenter ? 1.0 : (1.0 - absOff * 0.12).clamp(0.65, 1.0);
                            final opacity = inRange
                                ? (isCenter ? 1.0 : (1.0 - absOff * 0.25).clamp(0.22, 0.8))
                                : 0.0;

                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: inRange ? () => widget.onChanged(rawLetter) : null,
                                child: Transform.translate(
                                  offset: Offset(0, arcDy),
                                  child: Transform.scale(
                                    scale: scale,
                                    child: AnimatedOpacity(
                                      opacity: opacity,
                                      duration: const Duration(milliseconds: 180),
                                      child: Center(
                                        child: isCenter
                                            ? Container(
                                                padding: EdgeInsets.symmetric(
                                                  horizontal: label.length > 1 ? 8 : 10,
                                                  vertical: 5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: accent,
                                                  borderRadius: BorderRadius.circular(16),
                                                  border: Border.all(
                                                    color: _focused
                                                        ? Colors.white
                                                        : Colors.white.withValues(alpha: 0.35),
                                                    width: 1.4,
                                                  ),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: accent.withValues(alpha: 0.65),
                                                      blurRadius: 12,
                                                    ),
                                                  ],
                                                ),
                                                child: Text(
                                                  label,
                                                  maxLines: 1,
                                                  style: TextStyle(
                                                    fontSize: label.length > 1 ? 10.5 : 13,
                                                    fontWeight: FontWeight.w900,
                                                    color: Colors.white,
                                                    letterSpacing: 0.4,
                                                  ),
                                                ),
                                              )
                                            : Text(
                                                label,
                                                maxLines: 1,
                                                style: TextStyle(
                                                  fontSize: label.length > 1 ? 10 : 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Colors.white70,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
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
    );
  }
}

class _RotaryDialArcPainter extends CustomPainter {
  const _RotaryDialArcPainter({required this.accent, required this.focused});

  final Color accent;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    // Subtle curved horizon arc mimicking a physical rotary dial rim
    final arcPaint = Paint()
      ..color = Colors.white.withValues(alpha: focused ? 0.16 : 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final path = Path()
      ..moveTo(24, size.height - 6)
      ..quadraticBezierTo(cx, 2, size.width - 24, size.height - 6);
    canvas.drawPath(path, arcPaint);

    // Top center pointer notch
    final notchPaint = Paint()
      ..color = focused ? Colors.white : accent.withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;
    final notch = Path()
      ..moveTo(cx - 4, 2)
      ..lineTo(cx + 4, 2)
      ..lineTo(cx, 7)
      ..close();
    canvas.drawPath(notch, notchPaint);
  }

  @override
  bool shouldRepaint(covariant _RotaryDialArcPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.focused != focused;
}

class _BackSpecRow extends StatelessWidget {
  const _BackSpecRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: Colors.white38,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}

class _BookcaseActorChip extends StatefulWidget {
  const _BookcaseActorChip({
    required this.actor,
    required this.photoUrl,
    this.onTap,
  });

  final Person actor;
  final String? photoUrl;
  final VoidCallback? onTap;

  @override
  State<_BookcaseActorChip> createState() => _BookcaseActorChipState();
}

class _BookcaseActorChipState extends State<_BookcaseActorChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Focus(
      onFocusChange: (f) {
        if (mounted && _focused != f) setState(() => _focused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.6,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
          );
        }
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap?.call();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 85),
          padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
          decoration: BoxDecoration(
            color: _focused ? accent.withValues(alpha: 0.28) : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _focused ? Colors.white : Colors.white.withValues(alpha: 0.11),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipOval(
                child: SizedBox(
                  width: 30,
                  height: 30,
                  child: widget.photoUrl != null
                      ? NetImage(
                          widget.photoUrl,
                          memCacheWidth: 120,
                          fit: BoxFit.cover,
                          fallbackWidget: _initialsAvatar(accent),
                        )
                      : _initialsAvatar(accent),
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.actor.name,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  if (widget.actor.role != null && widget.actor.role!.isNotEmpty)
                    Text(
                      widget.actor.role!,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Colors.white60,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _initialsAvatar(Color accent) {
    return Container(
      color: accent.withValues(alpha: 0.30),
      alignment: Alignment.center,
      child: Text(
        widget.actor.name.isNotEmpty ? widget.actor.name[0].toUpperCase() : '?',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }
}
