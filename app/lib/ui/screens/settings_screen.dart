import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_logger.dart';
import '../../core/localization.dart';
import '../../core/pro_service.dart';
import '../../core/server_config.dart' show parseHexColor, EnhancedConfig, PlaybackConfig;
import '../../core/session.dart';
import '../widgets/admin_dashboard_dialog.dart';
import '../widgets/pin_dialog.dart';
import '../widgets/pro_and_kofi_widgets.dart';
import '../widgets/reorder_libraries_dialog.dart';
import '../widgets/tv_dropdown.dart';
import '../widgets/tv_keyboard.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int _selectedTabIndex = 0;
  late final List<FocusNode> _tabFocusNodes =
      List.generate(5, (i) => FocusNode(debugLabel: 'SettingsTab_$i'));
  final FocusNode _contentScopeNode = FocusNode(debugLabel: 'SettingsContent');

  @override
  void dispose() {
    for (final n in _tabFocusNodes) {
      n.dispose();
    }
    _contentScopeNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final cfg = ref.watch(configProvider);
    final local = ref.watch(localSettingsProvider);
    final effective = ref.watch(effectivePlaybackProvider);
    final localNotifier = ref.read(localSettingsProvider.notifier);
    final allowsOverride = cfg.features.allowUserOverrides;
    final isAdmin = ref.watch(isServerAdminProvider).value == true;

    final tabs = [
      _TabDef(
        icon: Icons.manage_accounts_rounded,
        label: tr(ref, 'settings_tab_account'),
      ),
      _TabDef(
        icon: Icons.palette_rounded,
        label: tr(ref, 'settings_tab_appearance'),
      ),
      _TabDef(
        icon: Icons.play_circle_filled_rounded,
        label: tr(ref, 'settings_tab_playback'),
      ),
      _TabDef(
        icon: Icons.subtitles_rounded,
        label: tr(ref, 'settings_tab_subtitles'),
      ),
      _TabDef(
        icon: Icons.dns_rounded,
        label: tr(ref, 'settings_tab_server'),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(ref, 'settings_title'), style: const TextStyle(fontWeight: FontWeight.w700)),
        elevation: 0,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // -------------------------------- Top Category Tabs
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Colors.white10)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(
                children: [
                  for (int i = 0; i < tabs.length; i++) ...[
                    _TvTabButton(
                      focusNode: _tabFocusNodes[i],
                      icon: tabs[i].icon,
                      label: tabs[i].label,
                      isSelected: _selectedTabIndex == i,
                      onTap: () {
                        setState(() {
                          _selectedTabIndex = i;
                        });
                      },
                    ),
                    if (i < tabs.length - 1) const SizedBox(width: 12),
                  ],
                ],
              ),
            ),
          ),

          // -------------------------------- Active Tab Content
          Expanded(
            child: Focus(
              focusNode: _contentScopeNode,
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  final cur = FocusManager.instance.primaryFocus;
                  if (cur != null) {
                    final moved = cur.focusInDirection(TraversalDirection.up);
                    final stillInContent = FocusManager.instance.primaryFocus != null &&
                        _contentScopeNode.descendants.contains(FocusManager.instance.primaryFocus);
                    if (moved && stillInContent) {
                      return KeyEventResult.handled;
                    }
                    final activeTabNode = _tabFocusNodes[_selectedTabIndex.clamp(0, _tabFocusNodes.length - 1)];
                    if (activeTabNode.canRequestFocus) {
                      activeTabNode.requestFocus();
                      return KeyEventResult.handled;
                    }
                  }
                }
                return KeyEventResult.ignored;
              },
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Center(
                  key: ValueKey<int>(_selectedTabIndex),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                        MediaQuery.sizeOf(context).width < 600 ? 14 : 24,
                        18,
                        MediaQuery.sizeOf(context).width < 600 ? 14 : 24,
                        MediaQuery.sizeOf(context).width < 600 ? 96 : 48,
                      ),
                      children: [
                        if (_selectedTabIndex == 0) ..._buildAccountTab(context, ref, session),
                        if (_selectedTabIndex == 1) ..._buildAppearanceTab(context, ref, cfg, local, localNotifier, isAdmin),
                        if (_selectedTabIndex == 2) ..._buildPlaybackTab(context, ref, effective, local, localNotifier, allowsOverride),
                        if (_selectedTabIndex == 3) ..._buildSubtitlesTab(context, ref, effective, local, localNotifier, allowsOverride),
                        if (_selectedTabIndex == 4) ..._buildServerTab(context, ref, cfg, local, localNotifier, isAdmin),
                        const SizedBox(height: 48),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------- TAB 0: Account & Profiles
  List<Widget> _buildAccountTab(BuildContext context, WidgetRef ref, SessionState session) {
    return [
      _SectionHeader(title: tr(ref, 'active_profile_header')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 44,
                      height: 44,
                      color: Theme.of(context).colorScheme.primary,
                      alignment: Alignment.center,
                      child: Text(
                        (session.userName != null && session.userName!.isNotEmpty)
                            ? session.userName![0].toUpperCase()
                            : '?',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.userName ?? 'User',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                        ),
                        Text(
                          session.autoLoginUserId == session.userId
                              ? tr(ref, 'default_auto_login_profile')
                              : tr(ref, 'active_profile_label'),
                          style: TextStyle(
                            color: session.autoLoginUserId == session.userId
                                ? Colors.amber
                                : Colors.white54,
                            fontSize: 12,
                            fontWeight: session.autoLoginUserId == session.userId
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => ref.read(sessionProvider.notifier).openProfilePicker(),
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: Text(tr(ref, 'switch_profile')),
                  ),
                ],
              ),
              const Divider(height: 24, color: Colors.white12),

              // Auto-login selector
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.flash_on, color: Colors.amber),
                title: Text(tr(ref, 'auto_login_profile')),
                subtitle: Text(session.autoLoginProfile != null
                    ? tr(ref, 'auto_login_desc').replaceAll('{user}', session.autoLoginProfile!.name)
                    : tr(ref, 'auto_login_none')),
                trailing: TvDropdownButton<String?>(
                  value: session.autoLoginUserId,
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(tr(ref, 'auto_login_disabled'), overflow: TextOverflow.ellipsis),
                    ),
                    for (final p in session.savedProfiles)
                      DropdownMenuItem<String?>(
                        value: p.id,
                        child: Text(p.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    ref.read(sessionProvider.notifier).setAutoLogin(v);
                  },
                ),
              ),

              // Ask who's watching toggle
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr(ref, 'ask_who_is_watching')),
                subtitle: Text(tr(ref, 'ask_who_is_watching_desc')),
                value: session.askProfileOnStart,
                onChanged: (v) {
                  ref.read(sessionProvider.notifier).setAskProfileOnStart(v);
                },
              ),

              // Profile PIN Security Section
              const Divider(height: 24, color: Colors.white12),
              Row(
                children: [
                  const Icon(Icons.lock_outline, color: Colors.amberAccent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(ref, 'profile_pin'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr(ref, 'profile_pin_desc'),
                          style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.6)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final p in session.savedProfiles)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F1017),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth < 360;
                      final pinBtn = FilledButton.tonalIcon(
                        onPressed: () => manageProfilePinDialog(context, profile: p, ref: ref),
                        icon: Icon(p.hasPin ? Icons.lock_reset : Icons.add_moderator, size: 16),
                        label: Text(
                          p.hasPin ? tr(ref, 'change_pin') : tr(ref, 'set_pin'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      );
                      final infoRow = Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: const Color(0xFF262836),
                            child: Text(
                              p.name.isNotEmpty ? p.name[0].toUpperCase() : '?',
                              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                                ),
                                Text(
                                  p.hasPin ? tr(ref, 'pin_locked') : tr(ref, 'pin_unlocked'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.hasPin ? Colors.amberAccent : Colors.white38,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            infoRow,
                            const SizedBox(height: 10),
                            Align(alignment: Alignment.centerRight, child: pinBtn),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: infoRow),
                          const SizedBox(width: 10),
                          pinBtn,
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),

      _SectionHeader(title: tr(ref, 'server_connection')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.dns, size: 24, color: Colors.white70),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.serverName ?? "Jellyfin Server",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      session.serverUrl ?? "",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                  ],
                ),
              ),
              FilledButton.tonal(
                onPressed: () => ref.read(sessionProvider.notifier).changeServer(),
                child: Text(tr(ref, 'switch_server')),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 430;
              final info = Row(
                children: [
                  const Icon(Icons.qr_code_2_rounded, size: 24, color: Colors.white70),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(ref, 'quick_connect_title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr(ref, 'quick_connect_desc'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final btn = FilledButton.tonalIcon(
                onPressed: () => _showQuickConnectAuthorizeDialog(context, ref),
                icon: const Icon(Icons.tv_rounded, size: 16),
                label: Text(tr(ref, 'quick_connect_btn')),
              );
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    info,
                    const SizedBox(height: 10),
                    Align(alignment: Alignment.centerRight, child: btn),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: info),
                  const SizedBox(width: 12),
                  btn,
                ],
              );
            },
          ),
        ),
      ),
      if (!kIsPlayStoreBuild) ...[
        const SizedBox(height: 24),
        _SectionHeader(title: tr(ref, 'support_section')),
        const KofiSponsorCard(),
      ],
    ];
  }

  // -------------------------------- TAB 1: Appearance & Customization
  List<Widget> _buildAppearanceTab(
    BuildContext context,
    WidgetRef ref,
    EnhancedConfig cfg,
    LocalSettings local,
    LocalSettingsNotifier localNotifier,
    bool isAdmin,
  ) {
    return [
      _SectionHeader(title: tr(ref, 'accent_color')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            ListTile(
              leading: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.6),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              title: Text(tr(ref, 'accent_color')),
              subtitle: Text(
                local.accentOverride != null
                    ? '${tr(ref, 'custom_color')} (${local.accentOverride})'
                    : 'Default (${cfg.branding.accentColor})',
                style: TextStyle(
                  color: local.accentOverride != null
                      ? Theme.of(context).colorScheme.primary
                      : Colors.white70,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (local.accentOverride != null)
                    IconButton(
                      tooltip: tr(ref, 'reset_color'),
                      icon: const Icon(Icons.undo),
                      onPressed: () {
                        localNotifier.update({'accentOverride': null});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr(ref, 'reset_color'))),
                        );
                      },
                    ),
                  FilledButton.tonal(
                    onPressed: () => _showColorPickerModal(
                      context,
                      ref,
                      local.accentOverride ?? cfg.branding.accentColor,
                    ),
                    child: Text(tr(ref, 'custom_color')),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in _accentPresets)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _ColorPresetChip(
                          hex: preset.hex,
                          name: preset.name,
                          isSelected: (local.accentOverride?.toUpperCase() == preset.hex.toUpperCase()) ||
                              (local.accentOverride == null &&
                                  cfg.branding.accentColor.toUpperCase() == preset.hex.toUpperCase()),
                          onTap: () {
                            localNotifier.update({'accentOverride': preset.hex});
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('${preset.name}: ${tr(ref, 'color_applied')}')),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),

      _SectionHeader(title: tr(ref, 'library_layout_section')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.swap_vert_circle_outlined, color: Colors.blueAccent),
              title: Text(tr(ref, 'reorder_libraries')),
              subtitle: Text(
                local.customLibraryOrder != null && local.customLibraryOrder!.isNotEmpty
                    ? tr(ref, 'custom_order_active').replaceAll('{count}', local.customLibraryOrder!.length.toString())
                    : tr(ref, 'default_server_order'),
                style: TextStyle(
                  color: local.customLibraryOrder != null && local.customLibraryOrder!.isNotEmpty
                      ? Colors.blueAccent
                      : Colors.white70,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (local.customLibraryOrder != null && local.customLibraryOrder!.isNotEmpty)
                    IconButton(
                      tooltip: tr(ref, 'reset_to_default_order'),
                      icon: const Icon(Icons.undo),
                      onPressed: () {
                        localNotifier.update({'customLibraryOrder': null});
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(tr(ref, 'library_order_reset'))),
                        );
                      },
                    ),
                  FilledButton.tonal(
                    onPressed: () => ReorderLibrariesDialog.show(context),
                    child: Text(tr(ref, 'reorder')),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.shelves, color: Colors.amberAccent, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(ref, 'bookcase_setting_title'),
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tr(ref, 'bookcase_setting_desc'),
                              style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final opt in [
                        ('off', tr(ref, 'bookcase_scope_off')),
                        ('all', tr(ref, 'bookcase_scope_all')),
                        ('per_library', tr(ref, 'bookcase_scope_per_library')),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                          selected: local.bookcaseScope == opt.$1,
                          onSelected: (_) => localNotifier.update({'bookcaseScope': opt.$1}),
                        ),
                    ],
                  ),
                  if (local.bookcaseScope == 'per_library') ...[
                    const SizedBox(height: 12),
                    Text(
                      tr(ref, 'bookcase_select_libraries'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    ...[
                      ('Movie', tr(ref, 'nav_movies'), Icons.movie_outlined),
                      ('Series', tr(ref, 'nav_shows'), Icons.tv_rounded),
                      ('Movie,Series', tr(ref, 'nav_libraries'), Icons.video_library_outlined),
                    ].map(
                      (entry) => SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(entry.$3, size: 18, color: Colors.white70),
                        title: Text(entry.$2, style: const TextStyle(fontSize: 13.5)),
                        value: local.bookcaseLibraryKeys.contains(entry.$1),
                        onChanged: (v) => localNotifier.toggleBookcaseLibrary(entry.$1, v),
                      ),
                    ),
                    ...(ref.watch(userViewsProvider).value ?? const []).map(
                      (lib) => SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.folder_outlined, size: 18, color: Colors.white54),
                        title: Text(lib.name, style: const TextStyle(fontSize: 13.5)),
                        value: local.bookcaseLibraryKeys.contains(lib.id),
                        onChanged: (v) => localNotifier.toggleBookcaseLibrary(lib.id, v),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              leading: const Icon(Icons.grid_view_rounded, color: Colors.tealAccent),
              title: Text(tr(ref, 'default_items_per_row')),
              subtitle: Text(tr(ref, 'default_items_per_row_desc')),
              trailing: TvDropdownButton<int>(
                value: local.defaultItemsPerRow.clamp(4, 10),
                items: [
                  for (final n in [4, 5, 6, 7, 8, 9, 10])
                    DropdownMenuItem<int>(
                      value: n,
                      child: Text('$n ${tr(ref, 'items_per_row_short')}'),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    localNotifier.update({'defaultItemsPerRow': v});
                  }
                },
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            SwitchListTile(
              secondary: const Icon(Icons.wallpaper_rounded, color: Colors.purpleAccent),
              title: Text(tr(ref, 'settings_ambient_backdrop')),
              subtitle: Text(tr(ref, 'settings_ambient_backdrop_desc')),
              value: local.ambientBackdrop,
              onChanged: (v) => localNotifier.setAmbientBackdrop(v),
            ),
          ],
        ),
      ),
    ];
  }

  // -------------------------------- TAB 2: Playback Experience
  List<Widget> _buildPlaybackTab(
    BuildContext context,
    WidgetRef ref,
    PlaybackConfig effective,
    LocalSettings local,
    LocalSettingsNotifier localNotifier,
    bool allowsOverride,
  ) {
    return [
      _SectionHeader(title: tr(ref, 'playback_experience')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            SwitchListTile(
              title: Text(tr(ref, 'auto_play_next')),
              subtitle: Text(tr(ref, 'auto_play_next_desc')),
              value: effective.autoPlayNextEpisode,
              onChanged: allowsOverride
                  ? (v) => localNotifier.update({'autoPlayNextEpisode': v})
                  : null,
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              title: Text(tr(ref, 'skip_intro_recaps')),
              subtitle: Text(tr(ref, 'skip_intro_recaps_desc')),
              trailing: Icon(
                effective.showSkipIntro ? Icons.check_circle : Icons.cancel,
                color: effective.showSkipIntro ? Colors.greenAccent : Colors.white38,
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            SwitchListTile(
              title: Text(tr(ref, 'timeline_preview')),
              subtitle: Text(tr(ref, 'timeline_preview_desc')),
              value: local.showTimelinePreview,
              onChanged: (v) => localNotifier.update({'showTimelinePreview': v}),
            ),
            const Divider(height: 1, color: Colors.white12),
            SwitchListTile(
              title: Text(tr(ref, 'settings_double_back')),
              subtitle: Text(tr(ref, 'settings_double_back_desc')),
              value: local.doubleBackToExit,
              onChanged: (v) => localNotifier.update({'doubleBackToExit': v}),
            ),
            const Divider(height: 1, color: Colors.white12),
            SwitchListTile(
              secondary: const Icon(Icons.music_note_rounded, color: Colors.purpleAccent),
              title: Text(tr(ref, 'settings_theme_songs')),
              subtitle: Text(tr(ref, 'settings_theme_songs_desc')),
              value: local.playThemeSongs,
              onChanged: (v) => localNotifier.update({'playThemeSongs': v}),
            ),
          ],
        ),
      ),
    ];
  }

  // -------------------------------- TAB 3: Subtitles & Audio
  List<Widget> _buildSubtitlesTab(
    BuildContext context,
    WidgetRef ref,
    PlaybackConfig effective,
    LocalSettings local,
    LocalSettingsNotifier localNotifier,
    bool allowsOverride,
  ) {
    return [
      _SectionHeader(title: tr(ref, 'subtitles_audio_pref')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            ListTile(
              title: Text(tr(ref, 'subtitle_mode')),
              subtitle: Text('${tr(ref, 'current_mode')}: ${_describeSubMode(ref, effective.subtitleMode)}'),
              trailing: allowsOverride
                  ? TvDropdownButton<String>(
                      value: (['default', 'always', 'onlyForced', 'none', 'smart']
                                  .contains(local.subtitleMode)
                              ? local.subtitleMode
                              : null) ??
                          'default',
                      items: [
                        DropdownMenuItem(value: 'default', child: Text(tr(ref, 'sub_mode_default'), overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'always', child: Text(tr(ref, 'sub_mode_always'), overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'onlyForced', child: Text(tr(ref, 'sub_mode_only_forced'), overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'smart', child: Text(tr(ref, 'sub_mode_smart'), overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'none', child: Text(tr(ref, 'sub_mode_none'), overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => localNotifier.update({'subtitleMode': v}),
                    )
                  : null,
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              title: Text(tr(ref, 'pref_sub_lang')),
              subtitle: Text(
                mediaLanguageDisplayName(
                  local.preferredSubtitleLanguage ?? effective.preferredSubtitleLanguage,
                  emptyLabel: tr(ref, 'lang_not_set_any'),
                ),
              ),
              onTap: allowsOverride
                  ? () => _showLanguagePicker(
                        context: context,
                        title: tr(ref, 'pref_sub_lang'),
                        currentValue: local.preferredSubtitleLanguage ?? effective.preferredSubtitleLanguage,
                        emptyLabel: tr(ref, 'lang_not_set_any'),
                        onSelected: (v) => localNotifier.update({'preferredSubtitleLanguage': v}),
                      )
                  : null,
              trailing: allowsOverride
                  ? TvDropdownButton<String>(
                      value: _resolveDropdownValue(
                        local.preferredSubtitleLanguage ?? effective.preferredSubtitleLanguage,
                      ),
                      dropdownColor: const Color(0xFF20202C),
                      items: [
                        DropdownMenuItem(value: '', child: Text(tr(ref, 'lang_not_set_any'), overflow: TextOverflow.ellipsis)),
                        ...mediaLanguageOptions.map((opt) => DropdownMenuItem(
                              value: opt.code,
                              child: Text(opt.displayName, overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => localNotifier.update({'preferredSubtitleLanguage': v ?? ''}),
                    )
                  : null,
            ),
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              title: Text(tr(ref, 'pref_audio_lang')),
              subtitle: Text(
                mediaLanguageDisplayName(
                  local.preferredAudioLanguage ?? effective.preferredAudioLanguage,
                  emptyLabel: tr(ref, 'lang_not_set_original'),
                ),
              ),
              onTap: allowsOverride
                  ? () => _showLanguagePicker(
                        context: context,
                        title: tr(ref, 'pref_audio_lang'),
                        currentValue: local.preferredAudioLanguage ?? effective.preferredAudioLanguage,
                        emptyLabel: tr(ref, 'lang_not_set_original'),
                        onSelected: (v) => localNotifier.update({'preferredAudioLanguage': v}),
                      )
                  : null,
              trailing: allowsOverride
                  ? TvDropdownButton<String>(
                      value: _resolveDropdownValue(
                        local.preferredAudioLanguage ?? effective.preferredAudioLanguage,
                      ),
                      dropdownColor: const Color(0xFF20202C),
                      items: [
                        DropdownMenuItem(value: '', child: Text(tr(ref, 'lang_not_set_original'), overflow: TextOverflow.ellipsis)),
                        ...mediaLanguageOptions.map((opt) => DropdownMenuItem(
                              value: opt.code,
                              child: Text(opt.displayName, overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => localNotifier.update({'preferredAudioLanguage': v ?? ''}),
                    )
                  : null,
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),

      _SectionHeader(title: tr(ref, 'subtitle_appearance')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            ListTile(
              title: Text(tr(ref, 'subtitle_size')),
              subtitle: Text('${(local.subtitleScale * 100).round()}%'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove),
                    onPressed: local.subtitleScale > 0.8
                        ? () => localNotifier.update(
                            {'subtitleScale': (local.subtitleScale - 0.1).clamp(0.7, 1.8)})
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.add),
                    onPressed: local.subtitleScale < 1.8
                        ? () => localNotifier.update(
                            {'subtitleScale': (local.subtitleScale + 0.1).clamp(0.7, 1.8)})
                        : null,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colors.white12),
            SwitchListTile(
              title: Text(tr(ref, 'subtitle_background_box')),
              subtitle: Text(tr(ref, 'subtitle_background_box_desc')),
              value: local.subtitleBackground,
              onChanged: (v) => localNotifier.update({'subtitleBackground': v}),
            ),
          ],
        ),
      ),
    ];
  }

  // -------------------------------- TAB 4: Server & System
  List<Widget> _buildServerTab(
    BuildContext context,
    WidgetRef ref,
    EnhancedConfig cfg,
    LocalSettings local,
    LocalSettingsNotifier localNotifier,
    bool isAdmin,
  ) {
    final allowsOverride = cfg.features.allowUserOverrides;
    final isPro = ref.watch(isFinoraProProvider);

    return [
      _SectionHeader(title: tr(ref, 'pro_section_title')),
      const FinoraProServerSyncCard(),
      const SizedBox(height: 24),

      _SectionHeader(title: tr(ref, 'server_sync_title')),
      if (!isPro)
        Card(
          color: const Color(0xFF16161D),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.lock_outline_rounded, color: Color(0xFFFFC83D)),
            title: Text(tr(ref, 'pro_server_sync_locked')),
            subtitle: Text(tr(ref, 'pro_server_sync_locked_desc')),
            trailing: FilledButton.tonalIcon(
              onPressed: () => FinoraProDialog.show(context),
              icon: const Icon(Icons.workspace_premium_rounded, size: 17, color: Color(0xFFFFC83D)),
              label: Text(tr(ref, 'pro_unlock_short')),
            ),
            onTap: () => FinoraProDialog.show(context),
          ),
        )
      else
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            ListTile(
              leading: Icon(
                cfg.fromServer ? Icons.cloud_done : Icons.cloud_off,
                color: cfg.fromServer ? Colors.greenAccent : Colors.orangeAccent,
              ),
              title: Text(cfg.fromServer
                  ? tr(ref, 'server_synced')
                  : tr(ref, 'server_local_only')),
              subtitle: Text(cfg.fromServer
                  ? tr(ref, 'server_config_rev').replaceAll('{rev}', cfg.revision.toString()).replaceAll('{name}', cfg.branding.appName)
                  : tr(ref, 'server_install_plugin_hint')),
              trailing: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: tr(ref, 'force_sync_now'),
                onPressed: () async {
                  await ref.read(enhancedConfigProvider.notifier).refresh();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(tr(ref, 'config_refreshed'))),
                    );
                  }
                },
              ),
            ),
            if (!allowsOverride)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                ),
                child: Text(
                  tr(ref, 'admin_policy_locked'),
                  style: const TextStyle(color: Colors.amber, fontSize: 13),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 24),

      // Server Admin Tools (Only if admin)
      if (isAdmin) ...[
        _SectionHeader(title: tr(ref, 'admin_dashboard')),
        Card(
          color: const Color(0xFF16161D),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: const Icon(Icons.admin_panel_settings_rounded, color: Colors.amber),
            title: Text(tr(ref, 'admin_panel_title')),
            subtitle: Text(tr(ref, 'admin_panel_subtitle')),
            trailing: FilledButton.tonalIcon(
              icon: const Icon(Icons.tune_rounded),
              label: Text(tr(ref, 'manage')),
              onPressed: () => AdminDashboardDialog.show(context),
            ),
            onTap: () => AdminDashboardDialog.show(context),
          ),
        ),
        const SizedBox(height: 24),
      ],

      // Language & Translations
      _SectionHeader(title: tr(ref, 'settings_language')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ListTile(
          leading: const Icon(Icons.language_rounded, color: Colors.blueAccent),
          title: Text(tr(ref, 'settings_language')),
          subtitle: Text(
            supportedLocales.firstWhere(
              (l) => l.code == ref.watch(appLocaleProvider),
              orElse: () => supportedLocales.first,
            ).nativeName,
          ),
          trailing: TvDropdownButton<String>(
            value: ref.watch(appLocaleProvider),
            items: [
              for (final loc in supportedLocales)
                DropdownMenuItem(
                  value: loc.code,
                  child: Text('${loc.nativeName} (${loc.name})'),
                ),
            ],
            onChanged: (val) {
              if (val != null) {
                ref.read(appLocaleProvider.notifier).setLocale(val);
              }
            },
          ),
        ),
      ),
      const SizedBox(height: 24),
      _SectionHeader(title: tr(ref, 'diag_logs_title')),
      Card(
        color: const Color(0xFF16161D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ListTile(
          leading: const Icon(Icons.bug_report_outlined, color: Colors.tealAccent),
          title: Text(tr(ref, 'diag_logs_title')),
          subtitle: Text(tr(ref, 'diag_logs_desc')),
          trailing: FilledButton.tonalIcon(
            onPressed: () => _showLogsDialog(context, ref),
            icon: const Icon(Icons.article_outlined, size: 18),
            label: Text(tr(ref, 'diag_logs_btn')),
          ),
          onTap: () => _showLogsDialog(context, ref),
        ),
      ),
      if (!kIsPlayStoreBuild) ...[
        const SizedBox(height: 24),
        _SectionHeader(title: tr(ref, 'support_section')),
        const KofiSponsorCard(),
      ],
    ];
  }

  Future<void> _showLogsDialog(BuildContext context, WidgetRef ref) async {
    final logs = AppLogger.dump();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF151722),
        title: Row(
          children: [
            const Icon(Icons.bug_report_outlined, color: Colors.tealAccent),
            const SizedBox(width: 10),
            Text(tr(ref, 'diag_logs_title')),
          ],
        ),
        content: SizedBox(
          width: 640,
          height: 360,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0B0C12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white12),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                logs,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  color: Colors.white70,
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              AppLogger.clear();
              Navigator.pop(ctx);
            },
            child: Text(tr(ref, 'clear')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr(ref, 'close')),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: logs));
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr(ref, 'diag_logs_copied'))),
                );
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: Text(tr(ref, 'copy')),
          ),
        ],
      ),
    );
  }

  String _describeSubMode(WidgetRef ref, String mode) {
    switch (mode) {
      case 'always':
        return tr(ref, 'sub_mode_always');
      case 'onlyForced':
        return tr(ref, 'sub_mode_only_forced');
      case 'smart':
        return tr(ref, 'sub_mode_smart');
      case 'none':
        return tr(ref, 'sub_mode_none');
      default:
        return tr(ref, 'sub_mode_default');
    }
  }

  String _resolveDropdownValue(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final opt = findMediaLanguage(raw);
    if (opt != null) return opt.code;
    return '';
  }

  Future<void> _showLanguagePicker({
    required BuildContext context,
    required String title,
    required String currentValue,
    required String emptyLabel,
    required ValueChanged<String> onSelected,
  }) async {
    final currentNorm = _resolveDropdownValue(currentValue);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final q = query.trim().toLowerCase();
            final filtered = q.isEmpty
                ? mediaLanguageOptions
                : mediaLanguageOptions.where((o) =>
                    o.name.toLowerCase().contains(q) ||
                    o.nativeName.toLowerCase().contains(q) ||
                    o.code.toLowerCase().contains(q) ||
                    o.iso1.toLowerCase().contains(q)).toList();

            return AlertDialog(
              backgroundColor: const Color(0xFF1A1A24),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: 440,
                height: 480,
                child: Column(
                  children: [
                    TextField(
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search, size: 20, color: Colors.white60),
                        hintText: 'Search language...',
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.06),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      onChanged: (text) => setDlgState(() => query = text),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView(
                        children: [
                          if (query.isEmpty) ...[
                            ListTile(
                              leading: Icon(
                                currentNorm.isEmpty ? Icons.radio_button_checked : Icons.radio_button_off,
                                color: currentNorm.isEmpty ? Theme.of(ctx).colorScheme.primary : Colors.white38,
                              ),
                              title: Text(emptyLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
                              onTap: () {
                                onSelected('');
                                Navigator.of(ctx).pop();
                              },
                            ),
                            const Divider(color: Colors.white12),
                          ],
                          for (final opt in filtered)
                            ListTile(
                              leading: Icon(
                                currentNorm == opt.code ? Icons.radio_button_checked : Icons.radio_button_off,
                              ),
                              title: Text(opt.displayName),
                              subtitle: Text(
                                '${opt.code.toUpperCase()} • ${opt.iso1.toUpperCase()}',
                                style: const TextStyle(fontSize: 11, color: Colors.white38),
                              ),
                              onTap: () {
                                onSelected(opt.code);
                                Navigator.of(ctx).pop();
                              },
                            ),
                          if (filtered.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(24),
                              child: Center(
                                child: Consumer(
                                  builder: (context, ref, _) => Text(
                                    tr(ref, 'no_items_found'),
                                    style: const TextStyle(color: Colors.white54),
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
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Consumer(
                    builder: (context, ref, _) => Text(tr(ref, 'cancel')),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showColorPickerModal(BuildContext context, WidgetRef ref, String currentColor) async {
    final localNotifier = ref.read(localSettingsProvider.notifier);
    await showDialog(
      context: context,
      builder: (ctx) {
        final controller = TextEditingController(text: currentColor);
        return StatefulBuilder(
          builder: (context, setDlgState) {
            final activeColor = parseHexColor(controller.text, Theme.of(context).colorScheme.primary);
            return AlertDialog(
              backgroundColor: const Color(0xFF1B1B26),
              title: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: activeColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(tr(ref, 'accent_color')),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(ref, 'accent_color_desc'),
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in _accentPresets)
                          ActionChip(
                            avatar: CircleAvatar(
                              backgroundColor: parseHexColor(p.hex, Colors.red),
                              radius: 6,
                            ),
                            label: Text(p.name),
                            backgroundColor: controller.text.toUpperCase() == p.hex.toUpperCase()
                                ? activeColor.withValues(alpha: 0.3)
                                : const Color(0xFF262638),
                            onPressed: () {
                              setDlgState(() {
                                controller.text = p.hex;
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    TvTextField(
                      controller: controller,
                      autofocus: true,
                      onChanged: (_) => setDlgState(() {}),
                      decoration: InputDecoration(
                        labelText: tr(ref, 'custom_color_hint'),
                        hintText: '#00E5FF',
                        filled: true,
                        fillColor: const Color(0xFF101018),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.keyboard),
                          tooltip: 'On-Screen TV Keyboard',
                          onPressed: () async {
                            final text = await showDialog<String>(
                              context: context,
                              builder: (_) => TvKeyboardDialog(
                                title: tr(ref, 'accent_color'),
                                initialValue: controller.text,
                                hintText: '#RRGGBB',
                              ),
                            );
                            if (text != null && text.trim().isNotEmpty) {
                              setDlgState(() => controller.text = text.trim());
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(tr(ref, 'cancel')),
                ),
                FilledButton(
                  onPressed: () {
                    var hex = controller.text.trim();
                    if (hex.isNotEmpty) {
                      if (!hex.startsWith('#')) hex = '#$hex';
                      localNotifier.update({'accentOverride': hex});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(tr(ref, 'color_applied'))),
                      );
                    }
                    Navigator.pop(ctx);
                  },
                  child: Text(tr(ref, 'save')),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showQuickConnectAuthorizeDialog(BuildContext context, WidgetRef ref) async {
    final api = ref.read(clientProvider);
    if (api == null) return;
    final controller = TextEditingController();
    var submitting = false;
    String? errorMsg;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setStateDialog) {
            Future<void> submit() async {
              final code = controller.text.trim();
              if (code.isEmpty || submitting) return;
              setStateDialog(() {
                submitting = true;
                errorMsg = null;
              });
              try {
                final ok = await api.quickConnectAuthorize(code);
                if (!ctx.mounted) return;
                if (ok) {
                  Navigator.pop(ctx);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(tr(ref, 'quick_connect_success')),
                        backgroundColor: Colors.green.shade700,
                      ),
                    );
                  }
                } else {
                  setStateDialog(() {
                    submitting = false;
                    errorMsg = tr(ref, 'quick_connect_failed');
                  });
                }
              } catch (_) {
                if (!ctx.mounted) return;
                setStateDialog(() {
                  submitting = false;
                  errorMsg = tr(ref, 'quick_connect_failed');
                });
              }
            }

            return AlertDialog(
              backgroundColor: const Color(0xFF16161D),
              title: Row(
                children: [
                  const Icon(Icons.qr_code_2_rounded, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: Text(tr(ref, 'quick_connect_dialog_title'))),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(ref, 'quick_connect_dialog_hint'),
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    maxLength: 12,
                    onSubmitted: (_) => submit(),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 4,
                    ),
                    textAlign: TextAlign.center,
                    decoration: InputDecoration(
                      labelText: tr(ref, 'quick_connect_code_label'),
                      counterText: '',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorMsg!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: submitting ? null : () => Navigator.pop(ctx),
                  child: Text(tr(ref, 'cancel')),
                ),
                FilledButton(
                  onPressed: submitting ? null : submit,
                  child: submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr(ref, 'quick_connect_authorize_btn')),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
  }
}

class _TabDef {
  final IconData icon;
  final String label;
  const _TabDef({required this.icon, required this.label});
}

class _TvTabButton extends StatefulWidget {
  const _TvTabButton({
    this.focusNode,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_TvTabButton> createState() => _TvTabButtonState();
}

class _TvTabButtonState extends State<_TvTabButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f && !widget.isSelected) {
          widget.onTap();
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.space ||
             event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: InkWell(
        canRequestFocus: false,
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: widget.isSelected
                ? (_focused ? primary : primary.withValues(alpha: 0.85))
                : (_focused ? Colors.white.withValues(alpha: 0.15) : const Color(0xFF181822)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _focused
                  ? Colors.white
                  : (widget.isSelected ? primary : Colors.white12),
              width: _focused ? 2.5 : (widget.isSelected ? 1.5 : 1.0),
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.6),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ]
                : (widget.isSelected
                    ? [
                        BoxShadow(
                          color: primary.withValues(alpha: 0.3),
                          blurRadius: 8,
                        ),
                      ]
                    : const []),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 20,
                color: widget.isSelected
                    ? Colors.white
                    : (_focused ? Colors.white : Colors.white70),
              ),
              const SizedBox(width: 10),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: widget.isSelected || _focused ? FontWeight.w800 : FontWeight.w600,
                  color: widget.isSelected
                      ? Colors.white
                      : (_focused ? Colors.white : Colors.white70),
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

class _AccentPreset {
  final String name;
  final String hex;
  const _AccentPreset(this.name, this.hex);
}

const _accentPresets = <_AccentPreset>[
  _AccentPreset('Finora Red', '#E50914'),
  _AccentPreset('Jellyfin Purple', '#AA5CC3'),
  _AccentPreset('Cyber Cyan', '#00E5FF'),
  _AccentPreset('Emerald Green', '#00C853'),
  _AccentPreset('Vibrant Blue', '#2979FF'),
  _AccentPreset('Sunset Orange', '#FF6D00'),
  _AccentPreset('Sunny Gold', '#FFD600'),
  _AccentPreset('Hot Pink', '#FF1493'),
  _AccentPreset('Crimson', '#D50000'),
  _AccentPreset('Royal Indigo', '#651FFF'),
  _AccentPreset('Minimal White', '#FFFFFF'),
];

class _ColorPresetChip extends StatefulWidget {
  const _ColorPresetChip({
    required this.hex,
    required this.name,
    required this.isSelected,
    required this.onTap,
  });

  final String hex;
  final String name;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_ColorPresetChip> createState() => _ColorPresetChipState();
}

class _ColorPresetChipState extends State<_ColorPresetChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = parseHexColor(widget.hex, Colors.red);
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.space ||
             event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Tooltip(
        message: '${widget.name} (${widget.hex})',
        child: InkWell(
          canRequestFocus: false,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: widget.isSelected
                  ? color.withValues(alpha: 0.28)
                  : (_focused ? Colors.white.withValues(alpha: 0.15) : const Color(0xFF1E1E26)),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _focused
                    ? Colors.white
                    : (widget.isSelected ? color : Colors.white24),
                width: _focused ? 2.5 : (widget.isSelected ? 2.0 : 1.0),
              ),
              boxShadow: (_focused || widget.isSelected)
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.5),
                        blurRadius: 10,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: color.withValues(alpha: 0.8), blurRadius: 4),
                    ],
                  ),
                  child: widget.isSelected
                      ? const Center(child: Icon(Icons.check, size: 12, color: Colors.white))
                      : null,
                ),
                const SizedBox(width: 8),
                Text(
                  widget.name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: widget.isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: Colors.white,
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
