import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/jellyfin_client.dart';
import '../../core/localization.dart';

class GenrePickerSheet extends StatefulWidget {
  const GenrePickerSheet({
    super.key,
    required this.api,
    required this.currentGenre,
    required this.accent,
    this.parentId,
  });

  final JellyfinClient api;
  final String? currentGenre;
  final Color accent;
  final String? parentId;

  @override
  State<GenrePickerSheet> createState() => _GenrePickerSheetState();
}

class _GenrePickerSheetState extends State<GenrePickerSheet> {
  late final Future<List<String>> _genresFuture;

  @override
  void initState() {
    super.initState();
    _genresFuture = widget.api.genres(parentId: widget.parentId).catchError((_) => <String>[]);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        final wide = MediaQuery.sizeOf(context).width > 900;
        return SafeArea(
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.75,
              maxWidth: wide ? 700 : double.infinity,
            ),
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.category_rounded, color: widget.accent, size: 24),
                        const SizedBox(width: 10),
                        Text(
                          tr(ref, 'select_category'),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: FutureBuilder<List<String>>(
                    future: _genresFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(40),
                            child: CircularProgressIndicator(),
                          ),
                        );
                      }
                      final genres = snapshot.data ?? [];
                      if (genres.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              tr(ref, 'nothing_here'),
                              style: const TextStyle(color: Colors.white54),
                            ),
                          ),
                        );
                      }

                      return SingleChildScrollView(
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            GenreTile(
                              label: tr(ref, 'all_categories'),
                              isSelected: widget.currentGenre == null || widget.currentGenre!.isEmpty,
                              accent: widget.accent,
                              autofocus: widget.currentGenre == null || widget.currentGenre!.isEmpty,
                              onTap: () => Navigator.pop(context, ''),
                            ),
                            for (final g in genres)
                              GenreTile(
                                label: g,
                                isSelected: widget.currentGenre?.toLowerCase() == g.toLowerCase(),
                                accent: widget.accent,
                                autofocus: widget.currentGenre?.toLowerCase() == g.toLowerCase(),
                                onTap: () => Navigator.pop(context, g),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class GenreTile extends StatefulWidget {
  const GenreTile({
    super.key,
    required this.label,
    required this.isSelected,
    required this.accent,
    required this.onTap,
    this.autofocus = false,
  });

  final String label;
  final bool isSelected;
  final Color accent;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<GenreTile> createState() => _GenreTileState();
}

class _GenreTileState extends State<GenreTile> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.isSelected;
    final highlight = _focused || active;

    return Focus(
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f && mounted) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.3,
            duration: const Duration(milliseconds: 120),
          );
        }
      },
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
        scale: _focused ? 1.05 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: active
                ? widget.accent
                : (_focused ? Colors.white24 : Colors.white.withValues(alpha: 0.08)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _focused ? Colors.white : (active ? widget.accent : Colors.white12),
              width: _focused ? 2 : 1,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.5),
                      blurRadius: 12,
                      spreadRadius: 1,
                    )
                  ]
                : const [],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(12),
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
                    color: active ? Colors.black : Colors.white,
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
