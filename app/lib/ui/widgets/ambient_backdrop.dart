import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../screens/home_screen.dart' show homeDataProvider;
import 'images.dart';

/// Tracks the currently highlighted Hero Spotlight item so the ambient backdrop
/// reacts live to what the user is browsing on the Home screen.
class ActiveAmbientItemNotifier extends Notifier<BaseItem?> {
  @override
  BaseItem? build() => null;

  void setItem(BaseItem? item) {
    if (state?.id != item?.id) {
      state = item;
    }
  }
}

final activeAmbientItemProvider =
    NotifierProvider<ActiveAmbientItemNotifier, BaseItem?>(ActiveAmbientItemNotifier.new);

/// A softly blurred, GPU-cached ambient backdrop layer rendered behind MainShell.
/// Uses `ImageFiltered` inside `RepaintBoundary` instead of per-frame `BackdropFilter`
/// so scrolling on mobile and TV stays silky smooth.
class AmbientBackdropLayer extends ConsumerStatefulWidget {
  const AmbientBackdropLayer({super.key});

  @override
  ConsumerState<AmbientBackdropLayer> createState() => _AmbientBackdropLayerState();
}

class _AmbientBackdropLayerState extends ConsumerState<AmbientBackdropLayer> {
  Timer? _rotationTimer;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _rotationTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted) return;
      setState(() {
        _currentIndex++;
      });
    });
  }

  @override
  void dispose() {
    _rotationTimer?.cancel();
    super.dispose();
  }

  List<String> _collectUrls(List<BaseItem> items, {required bool preferPortrait}) {
    final client = ref.read(apiProvider);
    final urls = <String>[];
    for (final item in items) {
      final u = preferPortrait
          ? (client.posterUrl(item, width: 320) ??
              client.backdropUrl(item, width: 360) ??
              client.thumbUrl(item, width: 360))
          : (client.backdropUrl(item, width: 360) ??
              client.thumbUrl(item, width: 360) ??
              client.posterUrl(item, width: 320));
      if (u != null && u.isNotEmpty && !urls.contains(u)) {
        urls.add(u);
      }
    }
    return urls;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(localSettingsProvider).ambientBackdrop;
    if (!enabled) return const SizedBox.shrink();

    final size = MediaQuery.sizeOf(context);
    final isPortrait = size.height > size.width;
    final client = ref.watch(apiProvider);
    final activeHero = ref.watch(activeAmbientItemProvider);
    final homeData = ref.watch(homeDataProvider).asData?.value;

    String? currentUrl;
    if (activeHero != null) {
      currentUrl = isPortrait
          ? (client.posterUrl(activeHero, width: 320) ?? client.backdropUrl(activeHero, width: 360))
          : (client.backdropUrl(activeHero, width: 360) ?? client.posterUrl(activeHero, width: 320));
    }

    if ((currentUrl == null || currentUrl.isEmpty) && homeData != null) {
      final allItems = [...homeData.hero, for (final s in homeData.sections) ...s.items];
      final urls = _collectUrls(allItems, preferPortrait: isPortrait);
      if (urls.isNotEmpty) {
        currentUrl = urls[_currentIndex % urls.length];
      }
    }

    return Positioned.fill(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 650),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: (currentUrl == null || currentUrl.isEmpty)
                ? const SizedBox.shrink()
                : Stack(
                    key: ValueKey('$currentUrl-$isPortrait'),
                    fit: StackFit.expand,
                    children: [
                      // Scale slightly past edges so Gaussian blur never leaks dark borders
                      Transform.scale(
                        scale: 1.14,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: 26,
                            sigmaY: 26,
                            tileMode: TileMode.decal,
                          ),
                          child: NetImage(
                            currentUrl,
                            fit: BoxFit.cover,
                            fallbackText: '',
                            memCacheWidth: 720,
                          ),
                        ),
                      ),
                      // Balanced atmospheric scrim: rich ambient color glow + high text legibility
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.0, 0.45, 1.0],
                            colors: [
                              Color(0x48090A0F),
                              Color(0x6E090A0F),
                              Color(0x96090A0F),
                            ],
                          ),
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
