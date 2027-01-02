import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../navigation.dart';
import '../screens/details_screen.dart' show quickPlay;
import 'images.dart';
import 'subtitle_search_dialog.dart';
import 'syncplay_dialog.dart';
import 'track_picker.dart';

/// Opens a TV-friendly Quick Actions menu when long-pressing any media card.
Future<void> showItemQuickActions(BuildContext context, WidgetRef ref, BaseItem item) async {
  if (!item.isMovie && !item.isSeries && !item.isEpisode) return;
  final api = ref.read(apiProvider);
  final isWatched = item.userData.played;
  final isFav = item.userData.isFavorite;

  final choice = await showOptionSheet<String>(
    context,
    title: item.name,
    selected: 'play',
    options: [
      ('play', tr(ref, 'play_now'), item.runtimeLabel),
      ('details', tr(ref, 'more_info'), item.productionYear?.toString()),
      if (item.isEpisode && (item.seriesId?.isNotEmpty ?? false))
        ('series', tr(ref, 'go_to_series'), item.seriesName),
      if (item.isMovie || item.isEpisode)
        ('subtitles', tr(ref, 'sub_search_title'), 'OpenSubtitles'),
      ('syncplay', tr(ref, 'syncplay_title'), null),
      (
        'watched',
        isWatched ? tr(ref, 'mark_unwatched') : tr(ref, 'mark_watched'),
        null,
      ),
      (
        'fav',
        isFav ? tr(ref, 'remove_favorite') : tr(ref, 'add_favorite'),
        null,
      ),
    ],
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case 'play':
      await quickPlay(context, ref, item);
      ref.read(dataVersionProvider.notifier).increment();
    case 'details':
      openItem(context, item);
    case 'series':
      if (item.seriesId != null && item.seriesId!.isNotEmpty) {
        final series = await api.item(item.seriesId!);
        if (context.mounted) openItem(context, series);
      }
    case 'subtitles':
      await SubtitleSearchDialog.show(context, item: item);
      ref.read(dataVersionProvider.notifier).increment();
    case 'syncplay':
      showSyncPlayDialog(context);
    case 'watched':
      await api.setPlayed(item.id, !isWatched);
      ref.read(dataVersionProvider.notifier).increment();
    case 'fav':
      await api.setFavorite(item.id, !isFav);
      ref.read(dataVersionProvider.notifier).increment();
  }
}

/// A card that works with touch AND a TV remote: grows + gets an accent
/// outline when focused and scrolls itself into view.
/// Also supports holding the TV remote OK/Select button for quick actions.
class FocusableCard extends StatefulWidget {
  const FocusableCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius = 8,
    this.autofocus = false,
    this.focusScale = 1.06,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double borderRadius;
  final bool autofocus;
  final double focusScale;

  @override
  State<FocusableCard> createState() => _FocusableCardState();
}

class _FocusableCardState extends State<FocusableCard> {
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
    final accent = Theme.of(context).colorScheme.primary;
    final r = BorderRadius.circular(widget.borderRadius);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        final isEnter = event.logicalKey == LogicalKeyboardKey.select ||
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter ||
            event.logicalKey == LogicalKeyboardKey.space ||
            event.logicalKey == LogicalKeyboardKey.gameButtonA;

        if (isEnter) {
          if (event is KeyDownEvent) {
            if (_longPressTimer == null && !_longPressTriggered && widget.onLongPress != null) {
              _longPressTimer = Timer(const Duration(milliseconds: 600), () {
                _longPressTriggered = true;
                HapticFeedback.heavyImpact();
                widget.onLongPress?.call();
              });
            }
          } else if (event is KeyUpEvent) {
            _longPressTimer?.cancel();
            _longPressTimer = null;
            if (_longPressTriggered) {
              _longPressTriggered = false;
              return KeyEventResult.handled;
            }
          }
        }
        return KeyEventResult.ignored;
      },
      child: RepaintBoundary(
        child: AnimatedScale(
          scale: _focused ? widget.focusScale : 1,
          duration: const Duration(milliseconds: 85),
          curve: Curves.easeOutQuad,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 85),
            curve: Curves.easeOutQuad,
            decoration: BoxDecoration(
              borderRadius: r,
              border: Border.all(
                color: _focused ? accent : Colors.transparent,
                width: 2.5,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(color: accent.withValues(alpha: 0.45), blurRadius: 10),
                    ]
                  : const [],
            ),
          child: Material(
            color: Colors.transparent,
            borderRadius: r,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              autofocus: widget.autofocus,
              onTap: () {
                if (_longPressTriggered) {
                  _longPressTriggered = false;
                  return;
                }
                widget.onTap?.call();
              },
              onLongPress: widget.onLongPress,
              focusColor: Colors.transparent,
              onFocusChange: (f) {
                setState(() => _focused = f);
                if (f) {
                  Scrollable.ensureVisible(
                    context,
                    alignment: 0.5,
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                    alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
                  );
                } else {
                  _longPressTimer?.cancel();
                  _longPressTimer = null;
                  _longPressTriggered = false;
                }
              },
              child: widget.child,
            ),
          ),
        ),
        ),
      ),
    );
  }
}

class ProgressStrip extends StatelessWidget {
  const ProgressStrip(this.value, {super.key});
  final double value;
  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
        value: value.clamp(0, 1),
        minHeight: 4,
        backgroundColor: Colors.white24,
        color: Theme.of(context).colorScheme.primary,
      );
}

/// Portrait 2:3 poster.
class PosterCard extends ConsumerWidget {
  const PosterCard(this.item, {super.key, this.width = 140, this.autofocus = false, this.onTap, this.subtitleOverride});
  final BaseItem item;
  final double width;
  final bool autofocus;
  final VoidCallback? onTap;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final ud = item.userData;
    final sub = subtitleOverride ?? (item.productionYear != null ? '${item.productionYear}' : null);
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: FocusableCard(
              autofocus: autofocus,
              onTap: onTap ?? () => openItem(context, item),
              onLongPress: () => showItemQuickActions(context, ref, item),
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: Stack(fit: StackFit.expand, children: [
                  NetImage(api.posterUrl(item), fallbackText: item.name),
                  if (ud.played)
                    const Positioned(top: 6, right: 6, child: _Badge(icon: Icons.check)),
                  if (!ud.played && (ud.unplayedItemCount ?? 0) > 0)
                    Positioned(top: 6, right: 6, child: _Badge(text: '${ud.unplayedItemCount}')),
                  if ((ud.playedPercentage ?? 0) > 0 && !ud.played)
                    Positioned(left: 0, right: 0, bottom: 0, child: ProgressStrip(ud.playedPercentage! / 100)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            (item.isEpisode || item.isSeason) && (item.seriesName?.isNotEmpty ?? false)
                ? item.seriesName!
                : item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          if (sub != null && sub.isNotEmpty)
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: Colors.white54)),
        ],
      ),
    );
  }
}

/// Landscape 16:9 card – continue watching, next up, episodes.
class LandscapeCard extends ConsumerWidget {
  const LandscapeCard(this.item, {super.key, this.width = 260, this.onTap, this.autofocus = false});
  final BaseItem item;
  final double width;
  final VoidCallback? onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final ud = item.userData;
    final title = item.isEpisode ? (item.seriesName ?? item.name) : item.name;
    final subtitle = item.isEpisode ? '${item.episodeLabel ?? ''}  ${item.name}' : (item.productionYear?.toString() ?? '');
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FocusableCard(
            autofocus: autofocus,
            onTap: onTap ?? () => openItem(context, item),
            onLongPress: () => showItemQuickActions(context, ref, item),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(fit: StackFit.expand, children: [
                NetImage(api.thumbUrl(item), fallbackText: title, memCacheWidth: 480),
                if ((ud.playedPercentage ?? 0) > 0)
                  Positioned(left: 0, right: 0, bottom: 0, child: ProgressStrip(ud.playedPercentage! / 100)),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              if (item.isEpisode && (item.seriesId?.isNotEmpty ?? false))
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () async {
                    final series = await api.item(item.seriesId!);
                    if (context.mounted) openItem(context, series);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.video_library_outlined,
                          size: 12,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          tr(ref, 'go_to_series'),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (subtitle.trim().isNotEmpty)
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({this.icon, this.text});
  final IconData? icon;
  final String? text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        child: icon != null
            ? Icon(icon, size: 14, color: Colors.white)
            : Text(text!, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

/// Finora horizontal row with a title.
class MediaRow extends ConsumerWidget {
  const MediaRow({super.key, required this.title, required this.children, this.height, this.onSeeAll});
  final String title;
  final List<Widget> children;
  final double? height;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (children.isEmpty) return const SizedBox.shrink();
    final pad = MediaQuery.sizeOf(context).width > 900 ? 48.0 : 16.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 4, pad, 8),
            child: Row(children: [
              Container(
                width: 3.5,
                height: 18,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 0.2)),
              const Spacer(),
              if (onSeeAll != null)
                TextButton(onPressed: onSeeAll, child: Text(tr(ref, 'see_all'))),
            ]),
          ),
          SizedBox(
            height: height,
            child: FocusTraversalGroup(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                scrollCacheExtent: const ScrollCacheExtent.pixels(650),
                clipBehavior: Clip.none,
                padding: EdgeInsets.symmetric(horizontal: pad, vertical: 6),
                itemCount: children.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) => children[i],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LibraryCard extends ConsumerWidget {
  const LibraryCard(this.view, {super.key, this.width = 220});
  final BaseItem view;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final tag = view.imageTags['Primary'];
    return SizedBox(
      width: width,
      child: FocusableCard(
        onTap: () => openItem(context, view),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(tag == null ? null : api.imageUrl(view.id, 'Primary', tag: tag, maxWidth: 500)),
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 10,
              right: 12,
              child: Text(view.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
          ]),
        ),
      ),
    );
  }
}
