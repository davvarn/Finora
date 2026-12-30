import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';

/// Plex-style "Video / Audio / Subtitles" selectors shown on the details
/// page so you can see and choose tracks *before* pressing play.
class TrackSelectorPanel extends ConsumerStatefulWidget {
  const TrackSelectorPanel({
    super.key,
    required this.sources,
    required this.sourceIndex,
    required this.audioIndex,
    required this.subtitleIndex,
    required this.onSourceChanged,
    required this.onAudioChanged,
    required this.onSubtitleChanged,
    this.onSearchSubtitles,
    this.onRefreshSubtitles,
  });

  final List<MediaSource> sources;
  final int sourceIndex;
  final int? audioIndex;
  final int subtitleIndex;
  final ValueChanged<int> onSourceChanged;
  final ValueChanged<int?> onAudioChanged;
  final ValueChanged<int> onSubtitleChanged;
  final VoidCallback? onSearchSubtitles;
  final Future<List<MediaStream>?> Function()? onRefreshSubtitles;

  @override
  ConsumerState<TrackSelectorPanel> createState() => _TrackSelectorPanelState();
}

class _TrackSelectorPanelState extends ConsumerState<TrackSelectorPanel> {
  bool _refreshingSubs = false;

  Future<void> _handleOpenSubtitlePicker(List<MediaStream> initialSubs, String lang) async {
    var liveSubs = initialSubs;
    if (widget.onRefreshSubtitles != null) {
      setState(() => _refreshingSubs = true);
      try {
        final refreshed = await widget.onRefreshSubtitles!();
        if (refreshed != null) liveSubs = refreshed;
      } catch (_) {
      } finally {
        if (mounted) setState(() => _refreshingSubs = false);
      }
    }
    if (!mounted) return;
    if (liveSubs.isEmpty && widget.onSearchSubtitles != null) {
      widget.onSearchSubtitles!();
      return;
    }
    final chosen = await pickSubtitle(
      context,
      liveSubs,
      widget.subtitleIndex,
      onSearch: widget.onSearchSubtitles,
      lang: lang,
    );
    if (chosen != null && mounted) {
      widget.onSubtitleChanged(chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(appLocaleProvider);
    final isSv = lang == 'sv';
    final sources = widget.sources;
    final src = sources[widget.sourceIndex.clamp(0, sources.length - 1)];
    final audios = src.audioStreams;
    final subs = src.subtitleStreams;
    final effectiveAudio = widget.audioIndex ?? src.defaultAudioStreamIndex ?? audios.firstOrNull?.index;
    final rawAudio = audios.where((a) => a.index == effectiveAudio).firstOrNull?.label ?? (isSv ? 'Standard' : 'Default');
    final audioLabel = localizeMediaLabel(rawAudio, lang);
    final subLabel = _refreshingSubs
        ? tr(ref, 'sub_refresh_server')
        : (widget.subtitleIndex < 0
            ? (subs.isEmpty
                ? (isSv ? 'Inga tillgängliga (Tryck för att söka)' : 'None available (Tap to search)')
                : (isSv ? 'Av' : 'Off'))
            : localizeMediaLabel(
                subs.where((s) => s.index == widget.subtitleIndex).firstOrNull?.label ?? (isSv ? 'Av' : 'Off'),
                lang,
              ));

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(children: [
        if (sources.length > 1)
          _SelectorRow(
            icon: Icons.high_quality_outlined,
            label: 'Version',
            value: _sourceLabel(src),
            onTap: () async {
              final i = await showOptionSheet<int>(
                context,
                title: 'Version',
                selected: widget.sourceIndex,
                options: [
                  for (var i = 0; i < sources.length; i++)
                    (i, _sourceLabel(sources[i]), _sourceDetail(sources[i]))
                ],
              );
              if (i != null) widget.onSourceChanged(i);
            },
          )
        else if (src.videoStream != null)
          _SelectorRow(
            icon: Icons.videocam_outlined,
            label: 'Video',
            value: _sourceDetail(src) ?? src.videoStream!.label,
          ),
        _SelectorRow(
          icon: Icons.graphic_eq,
          label: tr(ref, 'audio'),
          value: audioLabel,
          trailingCount: audios.length > 1 ? audios.length : null,
          onTap: audios.length < 2
              ? null
              : () async {
                  final a = await showOptionSheet<int>(
                    context,
                    title: isSv ? 'Välj ljudspår' : 'Select Audio Track',
                    selected: effectiveAudio ?? -99,
                    options: [
                      for (final a in audios)
                        (a.index, localizeMediaLabel(a.label, lang), _audioDetail(a, isSv: isSv))
                    ],
                  );
                  if (a != null) widget.onAudioChanged(a);
                },
        ),
        Row(
          children: [
            Expanded(
              child: _SelectorRow(
                icon: subs.isEmpty ? Icons.closed_caption_disabled_outlined : Icons.closed_caption_outlined,
                label: tr(ref, 'subtitles'),
                value: subLabel,
                trailingCount: subs.isNotEmpty ? subs.length : null,
                onTap: _refreshingSubs ? null : () => _handleOpenSubtitlePicker(subs, lang),
              ),
            ),
            if (widget.onSearchSubtitles != null) ...[
              const SizedBox(width: 4),
              _SearchSubInlineButton(
                label: tr(ref, 'sub_search_btn'),
                onTap: widget.onSearchSubtitles!,
              ),
            ],
          ],
        ),
      ]),
    );
  }
}

class _SearchSubInlineButton extends StatefulWidget {
  const _SearchSubInlineButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_SearchSubInlineButton> createState() => _SearchSubInlineButtonState();
}

class _SearchSubInlineButtonState extends State<_SearchSubInlineButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final compact = MediaQuery.sizeOf(context).width < 520;
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.space ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Tooltip(
        message: widget.label,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            color: _focused ? accent.withValues(alpha: 0.32) : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _focused ? Colors.white : Colors.white24,
              width: _focused ? 2 : 1,
            ),
          ),
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(8),
            onTap: widget.onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.travel_explore_rounded, size: 17, color: _focused ? Colors.white : accent),
                  if (!compact) ...[
                    const SizedBox(width: 6),
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: _focused ? FontWeight.w800 : FontWeight.w600,
                        color: Colors.white,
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

String _sourceLabel(MediaSource s) => s.name ?? s.resolutionLabel ?? s.container ?? 'Version';

String? _sourceDetail(MediaSource s) {
  final v = s.videoStream;
  final parts = [
    if (s.resolutionLabel != null) s.resolutionLabel!,
    if (v?.codec != null) v!.codec!.toUpperCase(),
    if (s.container != null) s.container!.toUpperCase(),
    if (s.bitrate != null) '${(s.bitrate! / 1e6).toStringAsFixed(1)} Mbps',
    if (s.size != null) '${(s.size! / 1e9).toStringAsFixed(1)} GB',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String? _audioDetail(MediaStream a, {bool isSv = true}) {
  final parts = [
    if (a.codec != null) a.codec!.toUpperCase(),
    if (a.channelLayout != null) a.channelLayout! else if (a.channels != null) '${a.channels} ch',
    if (a.isDefault) (isSv ? 'Standard' : 'Default'),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String? subtitleDetail(MediaStream s, {bool isSv = true}) {
  final parts = [
    if (s.codec != null) s.codec!.toUpperCase(),
    if (s.isForced) (isSv ? 'Tvingad' : 'Forced'),
    if (s.isHearingImpaired == true) (isSv ? 'Hörselskadade' : 'SDH'),
    if (s.isExternal) (isSv ? 'Externt spår' : 'External track'),
    if (!s.isTextSubtitleStream && !s.isExternal) (isSv ? 'Bildbaserad (kan kräva omkodning)' : 'Image-based (may require transcoding)'),
    if (s.isDefault) (isSv ? 'Standard' : 'Default'),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// Returns the chosen subtitle index (-1 = off) or null when dismissed.
Future<int?> pickSubtitle(
  BuildContext context,
  List<MediaStream> subs,
  int current, {
  VoidCallback? onSearch,
  String lang = 'sv',
}) {
  final isSv = lang == 'sv';
  final effectiveCurrent = (current < 0 || !subs.any((s) => s.index == current)) ? -1 : current;
  return showOptionSheet<int>(
    context,
    title: isSv ? 'Välj undertext' : 'Select Subtitles',
    selected: effectiveCurrent,
    actionLabel: onSearch != null ? (isSv ? 'Sök undertexter' : 'Search Subtitles') : null,
    onAction: onSearch,
    options: [
      (-1, isSv ? 'Av (Ingen undertext)' : 'Off (No Subtitles)', null),
      for (final s in subs) (s.index, localizeMediaLabel(s.label, lang), subtitleDetail(s, isSv: isSv)),
    ],
  );
}

Future<T?> showOptionSheet<T>(
  BuildContext context, {
  required String title,
  required T selected,
  required List<(T, String, String?)> options,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF14151F),
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _TvOptionSheet<T>(
      title: title,
      selected: selected,
      options: options,
      actionLabel: actionLabel,
      onAction: onAction,
    ),
  );
}

class _TvOptionSheet<T> extends StatefulWidget {
  const _TvOptionSheet({
    required this.title,
    required this.selected,
    required this.options,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final T selected;
  final List<(T, String, String?)> options;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  State<_TvOptionSheet<T>> createState() => _TvOptionSheetState<T>();
}

class _TvOptionSheetState<T> extends State<_TvOptionSheet<T>> {
  late final List<FocusNode> _itemNodes;
  late final FocusNode _actionNode;
  int _focusedIndex = 0;
  bool _actionFocused = false;

  @override
  void initState() {
    super.initState();
    _itemNodes = List.generate(
      widget.options.length,
      (i) => FocusNode(debugLabel: 'OptionItem_$i'),
    );
    _actionNode = FocusNode(debugLabel: 'OptionActionButton');

    final matchIdx = widget.options.indexWhere((o) => o.$1 == widget.selected);
    _focusedIndex = matchIdx >= 0 ? matchIdx : 0;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_itemNodes.isNotEmpty) {
        final targetNode = _itemNodes[_focusedIndex.clamp(0, _itemNodes.length - 1)];
        targetNode.requestFocus();
        final ctx = targetNode.context;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.4,
            duration: const Duration(milliseconds: 120),
          );
        }
      }
    });
  }

  @override
  void dispose() {
    for (final n in _itemNodes) {
      n.dispose();
    }
    _actionNode.dispose();
    super.dispose();
  }

  void _focusItem(int index) {
    if (_itemNodes.isEmpty) return;
    final clamped = index.clamp(0, _itemNodes.length - 1);
    setState(() {
      _actionFocused = false;
      _focusedIndex = clamped;
    });
    _itemNodes[clamped].requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _itemNodes[clamped].context;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final maxH = MediaQuery.sizeOf(context).height * 0.78;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.tune_rounded, color: accent, size: 22),
                        const SizedBox(width: 10),
                        Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    if (widget.actionLabel != null && widget.onAction != null)
                      Focus(
                        focusNode: _actionNode,
                        onFocusChange: (f) => setState(() => _actionFocused = f),
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent) {
                            if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                              _focusItem(0);
                              return KeyEventResult.handled;
                            }
                            if (event.logicalKey == LogicalKeyboardKey.select ||
                                event.logicalKey == LogicalKeyboardKey.enter ||
                                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                                event.logicalKey == LogicalKeyboardKey.gameButtonA) {
                              Navigator.pop(context);
                              widget.onAction!();
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: _actionFocused ? accent.withValues(alpha: 0.35) : Colors.white10,
                            side: BorderSide(
                              color: _actionFocused ? Colors.white : Colors.white24,
                              width: _actionFocused ? 2.5 : 1,
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onAction!();
                          },
                          icon: const Icon(Icons.search_rounded, size: 17),
                          label: Text(widget.actionLabel!),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  itemCount: widget.options.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (ctx, i) {
                    final (value, label, detail) = widget.options[i];
                    final isSelected = value == widget.selected;
                    final isFocused = !_actionFocused && (_focusedIndex == i || _itemNodes[i].hasFocus);

                    return TvOptionTile(
                      focusNode: _itemNodes[i],
                      autofocus: i == _focusedIndex,
                      label: label,
                      subtitle: detail,
                      isSelected: isSelected,
                      isFocused: isFocused,
                      accent: accent,
                      onFocusChange: (f) {
                        if (f && mounted) {
                          setState(() {
                            _actionFocused = false;
                            _focusedIndex = i;
                          });
                        }
                      },
                      onMoveUp: () {
                        if (i > 0) {
                          _focusItem(i - 1);
                        } else if (widget.actionLabel != null && widget.onAction != null) {
                          setState(() => _actionFocused = true);
                          _actionNode.requestFocus();
                        }
                      },
                      onMoveDown: () {
                        if (i + 1 < widget.options.length) {
                          _focusItem(i + 1);
                        }
                      },
                      onSelect: () => Navigator.pop(context, value),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reusable TV-friendly menu option row with unmistakable D-pad focus highlight,
/// filled radio dot when focused or active, and deterministic Up/Down navigation.
class TvOptionTile extends StatelessWidget {
  const TvOptionTile({
    super.key,
    required this.focusNode,
    required this.label,
    this.subtitle,
    required this.isSelected,
    required this.isFocused,
    required this.accent,
    required this.onSelect,
    this.onFocusChange,
    this.onMoveUp,
    this.onMoveDown,
    this.leadingIcon,
    this.trailing,
    this.autofocus = false,
  });

  final FocusNode focusNode;
  final String label;
  final String? subtitle;
  final bool isSelected;
  final bool isFocused;
  final Color accent;
  final VoidCallback onSelect;
  final ValueChanged<bool>? onFocusChange;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final IconData? leadingIcon;
  final Widget? trailing;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final showFilledDot = isSelected || isFocused;
    return Focus(
      focusNode: focusNode,
      autofocus: autofocus,
      onFocusChange: onFocusChange,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          final k = event.logicalKey;
          if (k == LogicalKeyboardKey.arrowDown && onMoveDown != null) {
            onMoveDown!();
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowUp && onMoveUp != null) {
            onMoveUp!();
            return KeyEventResult.handled;
          }
          if (event is KeyDownEvent &&
              (k == LogicalKeyboardKey.select ||
                  k == LogicalKeyboardKey.enter ||
                  k == LogicalKeyboardKey.numpadEnter ||
                  k == LogicalKeyboardKey.space ||
                  k == LogicalKeyboardKey.gameButtonA)) {
            onSelect();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: isFocused ? 1.015 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: isFocused
                ? accent.withValues(alpha: 0.32)
                : (isSelected ? Colors.white.withValues(alpha: 0.09) : Colors.white.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isFocused ? Colors.white : (isSelected ? accent.withValues(alpha: 0.7) : Colors.white10),
              width: 2.0,
            ),
            boxShadow: isFocused
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.45),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : const [],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(12),
              onTap: onSelect,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(
                      leadingIcon ??
                          (showFilledDot ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
                      color: isFocused
                          ? Colors.white
                          : (isSelected ? accent : Colors.white38),
                      size: 22,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: (isFocused || isSelected) ? FontWeight.w800 : FontWeight.w500,
                              color: isFocused ? Colors.white : Colors.white.withValues(alpha: 0.92),
                            ),
                          ),
                          if (subtitle != null && subtitle!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 12,
                                color: isFocused ? Colors.white70 : Colors.white54,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (trailing != null)
                      trailing!
                    else if (isSelected)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isFocused ? Colors.white : accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: isFocused ? Colors.black : Colors.white,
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

class _SelectorRow extends StatefulWidget {
  const _SelectorRow({required this.icon, required this.label, required this.value, this.onTap, this.trailingCount});
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final int? trailingCount;

  @override
  State<_SelectorRow> createState() => _SelectorRowState();
}

class _SelectorRowState extends State<_SelectorRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: _focused ? accent.withValues(alpha: 0.3) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: _focused ? Colors.white : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: widget.onTap,
        onFocusChange: (f) => setState(() => _focused = f),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Icon(widget.icon, size: 20, color: _focused ? Colors.white : Colors.white70),
            const SizedBox(width: 12),
            SizedBox(
              width: 84,
              child: Text(
                widget.label,
                style: TextStyle(
                  color: _focused ? Colors.white : Colors.white54,
                  fontWeight: _focused ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ),
            Expanded(
              child: Text(
                widget.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _focused ? Colors.white : Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
            if (widget.trailingCount != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '${widget.trailingCount}',
                  style: TextStyle(color: _focused ? Colors.white70 : Colors.white38, fontSize: 12),
                ),
              ),
            if (widget.onTap != null)
              Icon(Icons.expand_more, color: _focused ? Colors.white : Colors.white54),
          ]),
        ),
      ),
    );
  }
}
