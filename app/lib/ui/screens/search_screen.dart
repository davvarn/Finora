import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../widgets/cards.dart';
import '../widgets/server_offline_view.dart';
import '../widgets/tv_keyboard.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _ctrl = TextEditingController();
  final FocusNode _firstKeyFocusNode = FocusNode();
  Timer? _debounce;
  bool _searching = false;
  List<BaseItem> _results = [];
  dynamic _error;

  static const List<String> _quickGenresSv = [
    'Action',
    'Komedi',
    'Drama',
    'Sci-Fi',
    'Skräck',
    'Thriller',
    'Dokumentär',
    'Animation',
    'Familj',
    'Musik',
  ];

  static const List<String> _quickGenresEn = [
    'Action',
    'Comedy',
    'Drama',
    'Sci-Fi',
    'Horror',
    'Thriller',
    'Documentary',
    'Animation',
    'Family',
    'Music',
  ];

  List<String> _quickGenresFor(String lang) =>
      lang == 'sv' ? _quickGenresSv : _quickGenresEn;

  static const List<List<String>> _keyboardRows = [
    ['A', 'B', 'C', 'D', 'E', 'F'],
    ['G', 'H', 'I', 'J', 'K', 'L'],
    ['M', 'N', 'O', 'P', 'Q', 'R'],
    ['S', 'T', 'U', 'V', 'W', 'X'],
    ['Y', 'Z', 'Å', 'Ä', 'Ö', '-'],
    ['1', '2', '3', '4', '5', '6'],
    ['7', '8', '9', '0', '.', '/'],
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _firstKeyFocusNode.requestFocus();
    });
  }

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    if (query.trim().isEmpty) {
      setState(() {
        _results = [];
        _searching = false;
        _error = null;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 320), () async {
      setState(() {
        _searching = true;
        _error = null;
      });
      try {
        final api = ref.read(apiProvider);
        final res = await api.items(
          searchTerm: query.trim(),
          includeItemTypes: 'Movie,Series,Episode,MusicVideo,BoxSet,Audio,MusicAlbum,MusicArtist',
          limit: 60,
        );
        if (mounted) {
          setState(() {
            _results = deduplicateMediaItems(res.items);
            _searching = false;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _error = e;
            _searching = false;
          });
        }
      }
    });
  }

  void _appendChar(String c) {
    _ctrl.text = '${_ctrl.text}$c';
    _onQueryChanged(_ctrl.text);
  }

  void _backspace() {
    if (_ctrl.text.isNotEmpty) {
      _ctrl.text = _ctrl.text.substring(0, _ctrl.text.length - 1);
      _onQueryChanged(_ctrl.text);
    }
  }

  void _clearQuery() {
    _ctrl.clear();
    _onQueryChanged('');
  }

  void _setQuery(String q) {
    _ctrl.text = q;
    _onQueryChanged(q);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _firstKeyFocusNode.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 860;
    final accent = Theme.of(context).colorScheme.primary;
    final ambient = ref.watch(localSettingsProvider).ambientBackdrop;

    return Scaffold(
      backgroundColor: ambient ? Colors.transparent : const Color(0xFF090A0F),
      body: wide ? _buildWideLayout(accent) : _buildNarrowLayout(accent),
    );
  }

  /// TV / Desktop wide 2-pane layout (Keyboard on left, Results on right)
  Widget _buildWideLayout(Color accent) {
    final itemsPerRow = ref.watch(localSettingsProvider).defaultItemsPerRow;
    final cols = (itemsPerRow - 1).clamp(2, 6);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left Column: Search Bar + On-screen TV keyboard + Quick Genres
        SizedBox(
          width: 360,
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0D0F16),
              border: Border(right: BorderSide(color: Color(0x18FFFFFF), width: 1)),
            ),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              children: [
                // Search display header
                _buildSearchQueryBox(accent),
                const SizedBox(height: 16),

                // TV Keyboard Grid
                _buildTvKeypad(accent),
                const SizedBox(height: 12),

                // Action keys: Space, Backspace, Clear
                _buildActionKeys(accent),
                const SizedBox(height: 16),

                // Secondary system keyboard button
                _buildMobileKeyboardButton(),
                const SizedBox(height: 20),

                // Quick Genre tags
                Text(
                  tr(ref, 'genres').toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: Colors.white54,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _quickGenresFor(ref.watch(appLocaleProvider)).map((genre) {
                    final isSelected = _ctrl.text.toLowerCase() == genre.toLowerCase();
                    return _GenreChip(
                      label: genre,
                      selected: isSelected,
                      accent: accent,
                      onTap: () => _setQuery(genre),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),

        // Right Column: Live Search Results
        Expanded(
          child: _buildResultsPane(cols),
        ),
      ],
    );
  }

  /// Fallback narrow layout
  Widget _buildNarrowLayout(Color accent) {
    final genres = _quickGenresFor(ref.watch(appLocaleProvider));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: _buildSearchQueryBox(accent),
        ),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: genres.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) {
              final genre = genres[i];
              final isSelected = _ctrl.text.toLowerCase() == genre.toLowerCase();
              return _GenreChip(
                label: genre,
                selected: isSelected,
                accent: accent,
                onTap: () => _setQuery(genre),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Expanded(child: _buildResultsPane(3)),
      ],
    );
  }

  Widget _buildSearchQueryBox(Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF161922),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _ctrl.text.isNotEmpty ? accent.withValues(alpha: 0.8) : const Color(0x28FFFFFF),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            color: _ctrl.text.isNotEmpty ? accent : Colors.white54,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _ctrl,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
              decoration: InputDecoration(
                hintText: tr(ref, 'search_placeholder'),
                hintStyle: const TextStyle(
                  fontSize: 16,
                  color: Colors.white38,
                  fontWeight: FontWeight.w500,
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
              ),
              onChanged: (val) {
                _onQueryChanged(val);
                setState(() {});
              },
            ),
          ),
          if (_ctrl.text.isNotEmpty)
            GestureDetector(
              onTap: _clearQuery,
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.cancel_rounded, color: Colors.white54, size: 20),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTvKeypad(Color accent) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: _keyboardRows.map((row) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(
            children: row.map((char) {
              final isFirst = char == 'A';
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: _KeyButton(
                    label: char,
                    accent: accent,
                    focusNode: isFirst ? _firstKeyFocusNode : null,
                    onTap: () => _appendChar(char),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildActionKeys(Color accent) {
    return Row(
      children: [
        // Space key
        Expanded(
          flex: 2,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: _KeyButton(
              label: tr(ref, 'space').toUpperCase(),
              icon: Icons.space_bar_rounded,
              accent: accent,
              onTap: () => _appendChar(' '),
            ),
          ),
        ),
        // Backspace
        Expanded(
          flex: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: _KeyButton(
              icon: Icons.backspace_outlined,
              accent: accent,
              onTap: _backspace,
            ),
          ),
        ),
        // Clear
        Expanded(
          flex: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: _KeyButton(
              icon: Icons.delete_sweep_outlined,
              accent: accent,
              onTap: _clearQuery,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMobileKeyboardButton() {
    return OutlinedButton.icon(
      icon: const Icon(Icons.keyboard_outlined, size: 16, color: Colors.white70),
      label: Text(
        tr(ref, 'search_with_keyboard'),
        style: const TextStyle(fontSize: 12, color: Colors.white70),
      ),
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: Color(0x28FFFFFF)),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: () async {
        final val = await TvKeyboardDialog.show(
          context,
          title: tr(ref, 'search_jellyfin'),
          initialValue: _ctrl.text,
          hintText: tr(ref, 'search_placeholder'),
        );
        if (val != null) {
          _ctrl.text = val;
          _onQueryChanged(val);
        }
      },
    );
  }

  Widget _buildResultsPane(int cols) {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: ServerOfflineView(
          error: _error,
          onRetry: () => _onQueryChanged(_ctrl.text),
        ),
      );
    }
    if (_ctrl.text.trim().isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_rounded, size: 72, color: Colors.white24),
            const SizedBox(height: 16),
            Text(
              tr(ref, 'search_hint'),
              style: const TextStyle(fontSize: 16, color: Colors.white54),
            ),
          ],
        ),
      );
    }
    if (_results.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sentiment_dissatisfied_rounded, size: 64, color: Colors.white24),
            const SizedBox(height: 14),
            Text(
              tr(ref, 'no_search_results'),
              style: const TextStyle(fontSize: 16, color: Colors.white54),
            ),
          ],
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 18,
              crossAxisSpacing: 16,
              childAspectRatio: 2 / 3.45,
            ),
            delegate: SliverChildBuilderDelegate(
              (ctx, i) => PosterCard(_results[i]),
              childCount: _results.length,
            ),
          ),
        ),
      ],
    );
  }
}

/// D-pad focusable TV Keypad Button
class _KeyButton extends StatefulWidget {
  const _KeyButton({
    this.label,
    this.icon,
    required this.accent,
    required this.onTap,
    this.focusNode,
  });

  final String? label;
  final IconData? icon;
  final Color accent;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  State<_KeyButton> createState() => _KeyButtonState();
}

class _KeyButtonState extends State<_KeyButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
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
      child: AnimatedScale(
        scale: _focused ? 1.15 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 42,
          decoration: BoxDecoration(
            color: _focused ? widget.accent : const Color(0xFF1B1E28),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _focused ? Colors.white : const Color(0x22FFFFFF),
              width: _focused ? 2 : 1,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.6),
                      blurRadius: 14,
                      spreadRadius: 2,
                    ),
                  ]
                : const [],
          ),
          child: InkWell(
            canRequestFocus: false,
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(8),
            child: Center(
              child: widget.icon != null
                  ? Icon(
                      widget.icon,
                      size: 18,
                      color: _focused ? Colors.black : Colors.white,
                    )
                  : Text(
                      widget.label ?? '',
                      style: TextStyle(
                        fontSize: (widget.label?.length ?? 0) > 2 ? 10 : 15,
                        fontWeight: FontWeight.w800,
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

/// D-pad focusable Quick Genre Filter Chip
class _GenreChip extends StatefulWidget {
  const _GenreChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  State<_GenreChip> createState() => _GenreChipState();
}

class _GenreChipState extends State<_GenreChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected || _focused;

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.08 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: active
                ? widget.accent.withValues(alpha: 0.25)
                : const Color(0xFF181B26),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: active ? widget.accent : const Color(0x22FFFFFF),
              width: _focused ? 2 : 1,
            ),
          ),
          child: InkWell(
            canRequestFocus: false,
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(20),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? Colors.white : Colors.white70,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
