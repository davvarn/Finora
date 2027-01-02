import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_shortcuts.dart';
import '../../core/localization.dart';
import '../../core/session.dart';
import '../../core/syncplay.dart';
import '../widgets/admin_dashboard_dialog.dart';
import '../widgets/ambient_backdrop.dart';
import '../widgets/finora_logo.dart';
import '../widgets/syncplay_dialog.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';
import 'downloads_screen.dart';
import 'settings_screen.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _currentIndex = 0;
  final Set<int> _loadedTabs = {0};
  DateTime? _lastBackPressTime;
  StreamSubscription<String>? _shortcutSub;

  @override
  void initState() {
    super.initState();
    AppShortcutsBridge.ensureInitialized();
    _shortcutSub = AppShortcutsBridge.stream.listen(_applyShortcutTarget);
    AppShortcutsBridge.consumeInitialShortcut().then((initial) {
      if (initial != null && mounted) {
        _applyShortcutTarget(initial);
      }
    });
  }

  late final List<FocusNode> _navPillNodes =
      List.generate(4, (i) => FocusNode(debugLabel: 'TopNavPill_$i'));

  @override
  void dispose() {
    for (final n in _navPillNodes) {
      n.dispose();
    }
    _shortcutSub?.cancel();
    super.dispose();
  }

  void _applyShortcutTarget(String target) {
    final tabIdx = AppShortcutsBridge.tabIndexForTarget(target);
    if (tabIdx != null) {
      _onTabSelected(tabIdx);
    }
  }

  void _onTabSelected(int index) {
    if (_currentIndex != index) {
      setState(() {
        _currentIndex = index;
        _loadedTabs.add(index);
      });
    }
  }

  void _handleBackPress() {
    if (_currentIndex != 0) {
      _onTabSelected(0);
      return;
    }

    final doubleBack = ref.read(localSettingsProvider).doubleBackToExit;
    if (!doubleBack) {
      SystemNavigator.pop();
      return;
    }

    final now = DateTime.now();
    if (_lastBackPressTime == null || now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
      _lastBackPressTime = now;
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.exit_to_app_rounded, color: Colors.amberAccent, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  tr(ref, 'press_back_again_to_exit'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14.5,
                  ),
                ),
              ),
            ],
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xF0181822),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0x40FFFFFF), width: 1.2),
          ),
          margin: const EdgeInsets.symmetric(horizontal: 48, vertical: 24),
        ),
      );
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final env = ref.watch(appEnvProvider);
    final ambient = ref.watch(localSettingsProvider).ambientBackdrop;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 900 || env.isTv;

    final screens = [
      const HomeScreen(),
      _loadedTabs.contains(1)
          ? LibraryScreen(titleKey: 'nav_shows', title: tr(ref, 'nav_shows'), includeItemTypes: 'Series')
          : const SizedBox.shrink(),
      _loadedTabs.contains(2)
          ? LibraryScreen(titleKey: 'nav_movies', title: tr(ref, 'nav_movies'), includeItemTypes: 'Movie')
          : const SizedBox.shrink(),
      _loadedTabs.contains(3)
          ? LibraryScreen(
              titleKey: 'nav_libraries',
              title: tr(ref, 'nav_libraries'),
              includeItemTypes: 'Movie,Series',
            )
          : const SizedBox.shrink(),
      _loadedTabs.contains(4) ? const DownloadsScreen() : const SizedBox.shrink(),
      _loadedTabs.contains(5) ? const SearchScreen() : const SizedBox.shrink(),
      _loadedTabs.contains(6) ? const SettingsScreen() : const SizedBox.shrink(),
    ];

    final tabStack = Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: ambient ? Colors.transparent : const Color(0xFF090A0F),
      ),
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        child: IndexedStack(
          index: _currentIndex,
          children: screens,
        ),
      ),
    );

    final content = wide
        ? Scaffold(
            backgroundColor: const Color(0xFF090A0F),
            body: Stack(
              children: [
                const AmbientBackdropLayer(),
                Column(
                  children: [
                    // Netflix-inspired Top Navigation Bar
                    _NetflixTopNavBar(
                      selectedIndex: _currentIndex,
                      onSelect: _onTabSelected,
                      onOpenSyncPlay: () => showSyncPlayDialog(context),
                      navPillNodes: _navPillNodes,
                    ),
                    // Screen Content
                    Expanded(
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onKeyEvent: (node, event) {
                          if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                            final cur = FocusManager.instance.primaryFocus;
                            if (cur != null && cur.focusInDirection(TraversalDirection.up)) {
                              return KeyEventResult.handled;
                            }
                            final targetIdx = _currentIndex <= 3 ? _currentIndex : 0;
                            final targetNode = _navPillNodes[targetIdx];
                            if (targetNode.canRequestFocus) {
                              targetNode.requestFocus();
                              return KeyEventResult.handled;
                            }
                          }
                          return KeyEventResult.ignored;
                        },
                        child: tabStack,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          )
        : Scaffold(
            backgroundColor: const Color(0xFF090A0F),
            extendBody: ambient,
            body: Stack(
              children: [
                const AmbientBackdropLayer(),
                Column(
                  children: [
                    _MobileTopNavBar(
                      selectedIndex: _currentIndex,
                      onSelect: _onTabSelected,
                      onOpenSyncPlay: () => showSyncPlayDialog(context),
                    ),
                    Expanded(child: tabStack),
                  ],
                ),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              backgroundColor: ambient ? const Color(0xCC090A0F) : null,
              surfaceTintColor: Colors.transparent,
              selectedIndex: switch (_currentIndex) {
                0 => 0,
                1 => 1,
                2 => 2,
                3 => 3,
                6 => 4,
                _ => 0,
              },
              onDestinationSelected: (idx) {
                final mapped = idx == 4 ? 6 : idx;
                _onTabSelected(mapped);
              },
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              height: 64,
              destinations: [
                NavigationDestination(
                  icon: Icon(_currentIndex == 0 ? Icons.home_rounded : Icons.home_outlined),
                  selectedIcon: Icon(
                    Icons.home_rounded,
                    color: (_currentIndex == 4 || _currentIndex == 5) ? Colors.white70 : null,
                  ),
                  label: tr(ref, 'nav_home'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.tv_outlined),
                  selectedIcon: const Icon(Icons.tv_rounded),
                  label: tr(ref, 'nav_shows'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.movie_outlined),
                  selectedIcon: const Icon(Icons.movie_rounded),
                  label: tr(ref, 'nav_movies'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.video_library_outlined),
                  selectedIcon: const Icon(Icons.video_library_rounded),
                  label: tr(ref, 'nav_libraries'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings_rounded),
                  label: tr(ref, 'nav_settings'),
                ),
              ],
            ),
          );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackPress();
      },
      child: content,
    );
  }
}

/// Sleek Netflix-style Mobile Top Bar (safe-area aware, prevents notch overlap,
/// and surfaces Search, Downloads, Watch Party, Admin & Profile switcher cleanly).
class _MobileTopNavBar extends ConsumerWidget {
  const _MobileTopNavBar({
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpenSyncPlay,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenSyncPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final appName = ref.watch(appDisplayNameProvider);
    final syncPlay = ref.watch(syncPlayProvider);
    final client = ref.watch(clientProvider);
    final isAdmin = ref.watch(isServerAdminProvider).value == true;
    final accent = Theme.of(context).colorScheme.primary;
    final rawAvatarUrl = (client != null && session.userId != null)
        ? client.userImageUrl(session.userId!, session.userImageTag ?? session.activeProfile?.primaryImageTag)
        : null;
    final avatarUrl = (rawAvatarUrl != null && rawAvatarUrl.isNotEmpty) ? rawAvatarUrl : null;
    final initial = (session.userName?.isNotEmpty == true) ? session.userName![0].toUpperCase() : 'U';

    final ambient = ref.watch(localSettingsProvider).ambientBackdrop;

    return Container(
      decoration: BoxDecoration(
        color: ambient ? const Color(0xAA090A0F) : const Color(0xF0090A0F),
        border: const Border(bottom: BorderSide(color: Color(0x18FFFFFF), width: 1)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => onSelect(0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FinoraLogo(
                        size: 30,
                        glowColor: accent.withValues(alpha: 0.35),
                        glowRadius: 10,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        appName.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1,
                          color: Colors.white,
                        ),
                      ),
                      if (session.isDemoMode) ...[
                        const SizedBox(width: 6),
                        _DemoModeBadge(onTap: () => _showExitDemoDialog(context, ref)),
                      ],
                    ],
                  ),
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr(ref, 'nav_search'),
                  icon: Icon(
                    Icons.search_rounded,
                    color: selectedIndex == 5 ? accent : Colors.white,
                    size: 22,
                  ),
                  onPressed: () => onSelect(5),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr(ref, 'nav_downloads'),
                  icon: Icon(
                    selectedIndex == 4
                        ? Icons.download_for_offline_rounded
                        : Icons.download_for_offline_outlined,
                    color: selectedIndex == 4 ? accent : Colors.white70,
                    size: 22,
                  ),
                  onPressed: () => onSelect(4),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: tr(ref, 'nav_watch_party'),
                  icon: Icon(
                    Icons.groups_rounded,
                    color: syncPlay.isInGroup ? Colors.greenAccent : Colors.white70,
                    size: 22,
                  ),
                  onPressed: onOpenSyncPlay,
                ),
                if (isAdmin)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: tr(ref, 'admin_dashboard'),
                    icon: const Icon(Icons.admin_panel_settings_rounded, color: Colors.amber, size: 21),
                    onPressed: () => AdminDashboardDialog.show(context),
                  ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => ref.read(sessionProvider.notifier).openProfilePicker(),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: avatarUrl != null
                        ? CachedNetworkImage(
                            imageUrl: avatarUrl,
                            width: 28,
                            height: 28,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => Text(
                              initial,
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Colors.white),
                            ),
                          )
                        : Text(
                            initial,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Colors.white),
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

/// Netflix-style Top Navigation Bar
class _NetflixTopNavBar extends ConsumerWidget {
  const _NetflixTopNavBar({
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpenSyncPlay,
    required this.navPillNodes,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenSyncPlay;
  final List<FocusNode> navPillNodes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final appName = ref.watch(appDisplayNameProvider);
    final syncPlay = ref.watch(syncPlayProvider);
    final client = ref.watch(clientProvider);
    final isAdmin = ref.watch(isServerAdminProvider).value == true;
    final accent = Theme.of(context).colorScheme.primary;

    final rawAvatarUrl = (client != null && session.userId != null)
        ? client.userImageUrl(session.userId!, session.userImageTag ?? session.activeProfile?.primaryImageTag)
        : null;
    final avatarUrl = (rawAvatarUrl != null && rawAvatarUrl.isNotEmpty) ? rawAvatarUrl : null;

    final ambient = ref.watch(localSettingsProvider).ambientBackdrop;

    return FocusTraversalGroup(
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: ambient ? const Color(0xAA090A0F) : const Color(0xFF090A0F),
        border: const Border(
          bottom: BorderSide(color: Color(0x18FFFFFF), width: 1),
        ),
      ),
      child: Row(
        children: [
          // 1. Logo & App Name on the LEFT
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FinoraLogo(
                size: 34,
                glowColor: accent.withValues(alpha: 0.4),
                glowRadius: 12,
              ),
              const SizedBox(width: 10),
              Text(
                appName.toUpperCase(),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                  color: Colors.white,
                ),
              ),
              if (session.isDemoMode) ...[
                const SizedBox(width: 8),
                _DemoModeBadge(onTap: () => _showExitDemoDialog(context, ref)),
              ],
            ],
          ),
          const SizedBox(width: 24),

          // 2. Navigation Category Pills: Hem, Serier, Filmer, Bibliotek
          _TopNavPill(
            focusNode: navPillNodes[0],
            label: tr(ref, 'nav_home'),
            selected: selectedIndex == 0,
            accent: accent,
            onPressed: () => onSelect(0),
          ),
          const SizedBox(width: 8),
          _TopNavPill(
            focusNode: navPillNodes[1],
            label: tr(ref, 'nav_shows'),
            selected: selectedIndex == 1,
            accent: accent,
            onPressed: () => onSelect(1),
          ),
          const SizedBox(width: 8),
          _TopNavPill(
            focusNode: navPillNodes[2],
            label: tr(ref, 'nav_movies'),
            selected: selectedIndex == 2,
            accent: accent,
            onPressed: () => onSelect(2),
          ),
          const SizedBox(width: 8),
          _TopNavPill(
            focusNode: navPillNodes[3],
            label: tr(ref, 'nav_libraries'),
            selected: selectedIndex == 3,
            accent: accent,
            onPressed: () => onSelect(3),
          ),

          const Spacer(),

          // 3. Right-side utility & action buttons
          _TopNavIconButton(
            icon: Icons.search_rounded,
            tooltip: tr(ref, 'nav_search'),
            selected: selectedIndex == 5,
            accent: accent,
            onPressed: () => onSelect(5),
          ),
          const SizedBox(width: 8),
          _TopNavIconButton(
            icon: Icons.download_for_offline_outlined,
            tooltip: tr(ref, 'nav_downloads'),
            selected: selectedIndex == 4,
            accent: accent,
            onPressed: () => onSelect(4),
          ),
          const SizedBox(width: 8),
          _TopNavIconButton(
            icon: Icons.groups_rounded,
            tooltip: syncPlay.isInGroup
                ? '${syncPlay.activeGroup!.groupName} (${syncPlay.activeGroup!.participants.length})'
                : (syncPlay.availableGroups.isNotEmpty
                    ? '${tr(ref, 'nav_watch_party')} (${syncPlay.availableGroups.length})'
                    : tr(ref, 'nav_watch_party')),
            selected: false,
            isActive: syncPlay.isInGroup,
            accent: accent,
            onPressed: onOpenSyncPlay,
          ),
          const SizedBox(width: 8),
          if (isAdmin) ...[
            _TopNavIconButton(
              icon: Icons.admin_panel_settings_rounded,
              tooltip: tr(ref, 'admin_dashboard'),
              selected: false,
              accent: Colors.amber,
              onPressed: () => AdminDashboardDialog.show(context),
            ),
            const SizedBox(width: 8),
          ],
          _TopNavIconButton(
            icon: Icons.settings_outlined,
            tooltip: tr(ref, 'nav_settings'),
            selected: selectedIndex == 6,
            accent: accent,
            onPressed: () => onSelect(6),
          ),
          const SizedBox(width: 14),

          // 4. Profile Avatar on FAR RIGHT
          _ProfileNavButton(
            userName: session.userName ?? 'User',
            avatarUrl: avatarUrl,
            accent: accent,
            onPressed: () => ref.read(sessionProvider.notifier).openProfilePicker(),
          ),
        ],
      ),
    ),
  );
}
}

/// Profile Avatar Button for Top Navigation Bar
class _ProfileNavButton extends StatefulWidget {
  const _ProfileNavButton({
    required this.userName,
    this.avatarUrl,
    required this.accent,
    required this.onPressed,
  });

  final String userName;
  final String? avatarUrl;
  final Color accent;
  final VoidCallback onPressed;

  @override
  State<_ProfileNavButton> createState() => _ProfileNavButtonState();
}

class _ProfileNavButtonState extends State<_ProfileNavButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final initial = widget.userName.isNotEmpty ? widget.userName[0].toUpperCase() : 'U';

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.numpadEnter ||
             event.logicalKey == LogicalKeyboardKey.space ||
             event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.15 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _focused ? widget.accent : Colors.transparent,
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
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(10),
              onTap: widget.onPressed,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Avatar square with face/initial
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: widget.accent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: widget.avatarUrl != null
                          ? CachedNetworkImage(
                              imageUrl: widget.avatarUrl!,
                              width: 32,
                              height: 32,
                              fit: BoxFit.cover,
                              errorWidget: (context, url, error) => Text(
                                initial,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 16,
                                ),
                              ),
                            )
                          : Text(
                              initial,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.arrow_drop_down,
                      color: Colors.white70,
                      size: 18,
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

/// Icon Button for Top Navigation Bar
class _TopNavIconButton extends StatefulWidget {
  const _TopNavIconButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.accent,
    required this.onPressed,
    this.isActive = false,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final Color accent;
  final VoidCallback onPressed;
  final bool isActive;

  @override
  State<_TopNavIconButton> createState() => _TopNavIconButtonState();
}

class _TopNavIconButtonState extends State<_TopNavIconButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.numpadEnter ||
             event.logicalKey == LogicalKeyboardKey.space ||
             event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Tooltip(
        message: widget.tooltip,
        child: AnimatedScale(
          scale: _focused ? 1.15 : 1.0,
          duration: const Duration(milliseconds: 140),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _focused
                  ? widget.accent.withValues(alpha: 0.35)
                  : (widget.selected
                      ? Colors.white.withValues(alpha: 0.18)
                      : (widget.isActive ? widget.accent.withValues(alpha: 0.22) : Colors.transparent)),
              border: Border.all(
                color: _focused
                    ? widget.accent
                    : (widget.selected
                        ? Colors.white38
                        : (widget.isActive ? widget.accent : Colors.transparent)),
                width: _focused ? 2.5 : (widget.isActive ? 1.5 : 1.0),
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: widget.accent.withValues(alpha: 0.6),
                        blurRadius: 16,
                        spreadRadius: 2,
                      ),
                    ]
                  : (widget.isActive
                      ? [
                          BoxShadow(
                            color: widget.accent.withValues(alpha: 0.4),
                            blurRadius: 8,
                          ),
                        ]
                      : const []),
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                canRequestFocus: false,
                customBorder: const CircleBorder(),
                onTap: widget.onPressed,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        widget.icon,
                        size: 20,
                        color: _focused || widget.selected || widget.isActive ? Colors.white : Colors.white70,
                      ),
                    ),
                    if (widget.isActive)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.accent,
                            boxShadow: [
                              BoxShadow(
                                color: widget.accent,
                                blurRadius: 4,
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
      ),
    );
  }
}

void _showExitDemoDialog(BuildContext context, WidgetRef ref) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF161822),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const Icon(Icons.science_rounded, color: Colors.amberAccent),
          const SizedBox(width: 10),
          Flexible(child: Text(tr(ref, 'demo_mode_exit_title'))),
        ],
      ),
      content: Text(
        tr(ref, 'demo_mode_exit_desc'),
        style: const TextStyle(color: Colors.white70),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr(ref, 'cancel')),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(ctx).pop();
            ref.read(sessionProvider.notifier).changeServer();
          },
          child: Text(tr(ref, 'demo_mode_exit_btn')),
        ),
      ],
    ),
  );
}

class _DemoModeBadge extends StatelessWidget {
  const _DemoModeBadge({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.amberAccent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: Colors.amberAccent.withValues(alpha: 0.65), width: 1),
          ),
          child: const Text(
            'DEMO',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
              color: Colors.amberAccent,
            ),
          ),
        ),
      ),
    );
  }
}

/// Category Pill for Top Navigation Bar
class _TopNavPill extends StatefulWidget {
  const _TopNavPill({
    this.focusNode,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onPressed,
  });

  final FocusNode? focusNode;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onPressed;

  @override
  State<_TopNavPill> createState() => _TopNavPillState();
}

class _TopNavPillState extends State<_TopNavPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected;
    final highlight = _focused || active;
    final pillColor = _focused
        ? widget.accent.withValues(alpha: 0.35)
        : (active ? Colors.white.withValues(alpha: 0.18) : Colors.transparent);

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.numpadEnter ||
             event.logicalKey == LogicalKeyboardKey.space ||
             event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onPressed();
          return KeyEventResult.handled;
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
            color: pillColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _focused
                  ? widget.accent
                  : (active ? Colors.white24 : Colors.transparent),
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
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
                    color: highlight ? Colors.white : Colors.white.withValues(alpha: 0.7),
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
