import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/jellyfin_client.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../widgets/images.dart';
import '../widgets/pin_dialog.dart';
import '../widgets/tv_keyboard.dart';
import 'auth_screens.dart';

class ProfilePickerScreen extends ConsumerStatefulWidget {
  const ProfilePickerScreen({super.key});

  @override
  ConsumerState<ProfilePickerScreen> createState() => _ProfilePickerScreenState();
}

class _ProfilePickerScreenState extends ConsumerState<ProfilePickerScreen> {
  bool _loading = false;
  List<PublicUser> _serverUsers = [];

  @override
  void initState() {
    super.initState();
    _fetchServerUsers();
  }

  Future<void> _fetchServerUsers() async {
    final client = ref.read(clientProvider);
    if (client == null) return;
    try {
      final users = await client.publicUsers();
      if (mounted) setState(() => _serverUsers = users);
    } catch (_) {}
  }

  Future<void> _onProfileTap(SavedProfile profile) async {
    // 0. If profile has a 4-digit PIN, verify first
    if (profile.hasPin) {
      final pinOk = await promptProfilePin(context, profile: profile, ref: ref);
      if (!pinOk || !mounted) return;
    }

    final sessionNotifier = ref.read(sessionProvider.notifier);

    // 1. If we have a saved token, switch immediately!
    if (profile.hasToken) {
      sessionNotifier.selectProfile(profile);
      return;
    }

    // 2. Check if the user has no password on the server
    final serverUser = _serverUsers.where((u) => u.id == profile.id).firstOrNull;
    if (serverUser != null && !serverUser.hasPassword) {
      setState(() => _loading = true);
      try {
        final client = ref.read(clientProvider)!;
        await client.authenticate(profile.name, '');
        final me = await client.currentUser();
        sessionNotifier.setUser(
          token: client.token!,
          userId: client.userId!,
          userName: me['Name'] ?? profile.name,
          imageTag: me['PrimaryImageTag'] ?? profile.primaryImageTag,
          hasPassword: false,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Sign-in failed: $e')),
          );
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
      return;
    }

    // 3. Otherwise prompt for password
    _promptPassword(profile);
  }

  void _promptPassword(SavedProfile profile) {
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161D),
        title: Text('Sign in as ${profile.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TvTextField(
              controller: passCtrl,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                prefixIcon: Icon(Icons.lock_outline),
              ),
              onSubmitted: (_) => Navigator.of(ctx).pop(passCtrl.text),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(passCtrl.text),
            child: const Text('Sign In'),
          ),
        ],
      ),
    ).then((enteredPassword) async {
      if (enteredPassword == null) return;
      setState(() => _loading = true);
      try {
        final client = ref.read(clientProvider)!;
        await client.authenticate(profile.name, enteredPassword);
        final me = await client.currentUser();
        ref.read(sessionProvider.notifier).setUser(
          token: client.token!,
          userId: client.userId!,
          userName: me['Name'] ?? profile.name,
          imageTag: me['PrimaryImageTag'] ?? profile.primaryImageTag,
          hasPassword: true,
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Incorrect password')),
          );
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final client = ref.watch(clientProvider);
    final accent = Theme.of(context).colorScheme.primary;

    // Combine saved profiles with public users from the server that aren't yet saved
    final existingIds = session.savedProfiles.map((p) => p.id).toSet();
    final allProfiles = <SavedProfile>[
      ...session.savedProfiles,
      for (final u in _serverUsers)
        if (!existingIds.contains(u.id))
          SavedProfile(
            id: u.id,
            name: u.name,
            primaryImageTag: u.primaryImageTag,
            hasPassword: u.hasPassword,
          ),
    ];

    final hasActiveSession = session.token != null && session.userId != null;
    final currentUserId = session.userId ?? session.autoLoginUserId;

    // Prioritize current profile so it's first and immediately selectable
    final orderedProfiles = List<SavedProfile>.from(allProfiles);
    if (currentUserId != null) {
      final idx = orderedProfiles.indexWhere((p) => p.id == currentUserId);
      if (idx > 0) {
        final cur = orderedProfiles.removeAt(idx);
        orderedProfiles.insert(0, cur);
      }
    }

    final targetFocusId = currentUserId ?? (orderedProfiles.isNotEmpty ? orderedProfiles.first.id : null);

    return PopScope(
      canPop: !hasActiveSession,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (hasActiveSession) {
          ref.read(sessionProvider.notifier).closeProfilePicker();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0B0F),
        appBar: AppBar(
          leading: hasActiveSession
              ? Focus(
                  canRequestFocus: false,
                  descendantsAreFocusable: false,
                  child: IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Back to app',
                    onPressed: () => ref.read(sessionProvider.notifier).closeProfilePicker(),
                  ),
                )
              : null,
          title: Text(session.serverName ?? ref.watch(appDisplayNameProvider),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          centerTitle: true,
          actions: [
            TextButton.icon(
              onPressed: () => ref.read(sessionProvider.notifier).changeServer(),
              icon: const Icon(Icons.dns_outlined, size: 16),
              label: const Text('Server'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "Who's Watching?",
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Select a profile to continue or switch accounts',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 15),
                    ),
                    const SizedBox(height: 40),

                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(40),
                        child: CircularProgressIndicator(),
                      )
                    else
                      Wrap(
                        spacing: 28,
                        runSpacing: 28,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final p in orderedProfiles)
                            _ProfileCard(
                              profile: p,
                              client: client,
                              accent: accent,
                              isAutoLogin: session.autoLoginUserId == p.id,
                              isCurrentProfile: session.userId == p.id,
                              autofocus: targetFocusId == p.id,
                              onTap: () => _onProfileTap(p),
                              onLongPress: () => _showProfileOptions(p),
                            ),
                          _AddGuestCard(
                            onTap: _createGuestProfile,
                          ),
                          _AddProfileCard(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(builder: (_) => const LoginScreen()),
                              );
                            },
                          ),
                        ],
                      ),
                    const SizedBox(height: 36),
                    OutlinedButton.icon(
                      onPressed: () => _showManageProfilesSheet(orderedProfiles),
                      icon: const Icon(Icons.lock_outline, size: 18),
                      label: Text(tr(ref, 'profile_pin')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

  void _showManageProfilesSheet(List<SavedProfile> profiles) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16161D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Row(
                  children: [
                    const Icon(Icons.lock_outline, color: Colors.amberAccent, size: 22),
                    const SizedBox(width: 10),
                    Text(
                      tr(ref, 'profile_pin'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
                    ),
                  ],
                ),
              ),
              const Divider(color: Colors.white12),
              for (final p in profiles)
                ListTile(
                  leading: Stack(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(0xFF262836),
                        child: Text(
                          p.name.isNotEmpty ? p.name[0].toUpperCase() : '?',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (p.hasPin)
                        const Positioned(
                          bottom: 0,
                          right: 0,
                          child: Icon(Icons.lock, size: 14, color: Colors.amberAccent),
                        ),
                    ],
                  ),
                  title: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    p.hasPin ? tr(ref, 'pin_locked') : tr(ref, 'pin_unlocked'),
                    style: TextStyle(
                      color: p.hasPin ? Colors.amberAccent : Colors.white54,
                      fontSize: 12,
                    ),
                  ),
                  trailing: FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      manageProfilePinDialog(context, profile: p, ref: ref);
                    },
                    icon: Icon(p.hasPin ? Icons.lock_reset : Icons.add_moderator, size: 16),
                    label: Text(p.hasPin ? tr(ref, 'change_pin') : tr(ref, 'set_pin')),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _createGuestProfile() {
    final nameCtrl = TextEditingController(text: 'Guest');

    void doSubmit(BuildContext ctx) async {
      final name = nameCtrl.text.trim().isEmpty ? 'Guest' : nameCtrl.text.trim();
      Navigator.of(ctx).pop();
      setState(() => _loading = true);

      final client = ref.read(clientProvider);
      final sessionNotifier = ref.read(sessionProvider.notifier);
      SavedProfile? newProfile;
      bool createdOnServer = false;

      // 1. Attempt to create real user on Jellyfin server (if admin permissions exist)
      if (client != null) {
        try {
          final newUser = await client.createUser(name);
          final newUserId = newUser['Id'] as String;
          createdOnServer = true;

          // Authenticate with new user (empty password) to obtain dedicated session token
          final tempClient = JellyfinClient(
            baseUrl: client.baseUrl,
            deviceId: client.deviceId,
            deviceName: client.deviceName,
            appVersion: client.appVersion,
          );
          await tempClient.authenticate(name, '');

          newProfile = sessionNotifier.addServerProfile(
            id: newUserId,
            name: name,
            token: tempClient.token ?? client.token ?? '',
            isGuest: true,
          );
        } catch (_) {
          // Not admin or server forbidden -> fall back to virtual guest profile
          createdOnServer = false;
        }
      }

      // 2. Fall back to virtual guest profile linked to host
      newProfile ??= sessionNotifier.addGuestProfile(name: name);

      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(createdOnServer
                ? 'Skapade gästkonto på servern: ${newProfile.name}'
                : 'Skapade gästprofil: ${newProfile.name}'),
            backgroundColor: Colors.teal.shade800,
          ),
        );
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161D),
        title: const Row(
          children: [
            Icon(Icons.theater_comedy, color: Colors.tealAccent),
            SizedBox(width: 8),
            Text('Create Guest Profile'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'A guest profile lets friends or visitors watch media without altering your watch history or Continue Watching row.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            TvTextField(
              controller: nameCtrl,
              autofocus: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => doSubmit(ctx),
              decoration: const InputDecoration(
                labelText: 'Profile Name',
                hintText: 'e.g. Guest, Kids, Friends',
                prefixIcon: Icon(Icons.person),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            autofocus: true,
            onPressed: () => doSubmit(ctx),
            child: const Text('Create Profile'),
          ),
        ],
      ),
    );
  }

  void _showProfileOptions(SavedProfile p) {
    final session = ref.read(sessionProvider);
    final notifier = ref.read(sessionProvider.notifier);
    final isAuto = session.autoLoginUserId == p.id;

    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                p.hasPin ? Icons.lock : Icons.lock_outline,
                color: Colors.amberAccent,
              ),
              title: Text(
                p.hasPin ? tr(ref, 'change_pin') : tr(ref, 'set_pin'),
                style: const TextStyle(color: Colors.white),
              ),
              subtitle: Text(
                p.hasPin
                    ? tr(ref, 'pin_locked')
                    : tr(ref, 'profile_pin_desc'),
              ),
              onTap: () {
                Navigator.pop(ctx);
                manageProfilePinDialog(context, profile: p, ref: ref);
              },
            ),
            if (!p.isGuest)
              ListTile(
                leading: const Icon(Icons.flash_on),
                title: Text(isAuto ? 'Disable auto-login' : 'Set as default auto-login profile'),
                subtitle: Text(isAuto
                    ? 'App will not automatically sign into ${p.name}'
                    : 'App will automatically sign into ${p.name} on launch'),
                onTap: () {
                  Navigator.pop(ctx);
                  notifier.setAutoLogin(isAuto ? null : p.id);
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: Text(p.isGuest ? 'Delete guest profile' : 'Forget saved login',
                  style: const TextStyle(color: Colors.redAccent)),
              subtitle: Text(p.isGuest ? 'Remove this guest profile' : 'Remove saved password/token for this profile'),
              onTap: () {
                Navigator.pop(ctx);
                notifier.removeSavedProfile(p.id);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileCard extends StatefulWidget {
  const _ProfileCard({
    required this.profile,
    required this.client,
    required this.accent,
    required this.isAutoLogin,
    this.isCurrentProfile = false,
    this.autofocus = false,
    required this.onTap,
    required this.onLongPress,
  });

  final SavedProfile profile;
  final JellyfinClient? client;
  final Color accent;
  final bool isAutoLogin;
  final bool isCurrentProfile;
  final bool autofocus;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final client = widget.client;
    final accent = widget.accent;

    final imgUrl = (client != null && profile.primaryImageTag != null)
        ? client.userImageUrl(profile.id, profile.primaryImageTag)
        : null;

    final initial = profile.name.isNotEmpty ? profile.name[0].toUpperCase() : '?';

    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _isFocused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.select ||
              key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.space ||
              key == LogicalKeyboardKey.numpadEnter ||
              key == LogicalKeyboardKey.gameButtonA) {
            widget.onTap();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _isFocused ? 1.15 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: 130,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _isFocused ? Colors.white : Colors.transparent,
                      width: 4,
                    ),
                    boxShadow: _isFocused
                        ? [
                            BoxShadow(
                              color: Colors.white.withValues(alpha: 0.7),
                              blurRadius: 24,
                              spreadRadius: 3,
                            ),
                            BoxShadow(
                              color: accent.withValues(alpha: 0.5),
                              blurRadius: 36,
                              spreadRadius: 5,
                            ),
                          ]
                        : const [],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (profile.isGuest)
                            Container(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [Color(0xFF00796B), Color(0xFF004D40), Color(0xFF16161D)],
                                ),
                              ),
                              alignment: Alignment.center,
                              child: const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.theater_comedy, size: 48, color: Colors.tealAccent),
                                  SizedBox(height: 2),
                                  Text('GUEST',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.tealAccent,
                                          letterSpacing: 1.2)),
                                ],
                              ),
                            )
                          else if (imgUrl != null)
                            NetImage(imgUrl, fit: BoxFit.cover)
                          else
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    accent.withValues(alpha: 0.85),
                                    accent.withValues(alpha: 0.45),
                                    const Color(0xFF1E1E26),
                                  ],
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                initial,
                                style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                            ),
                          if (widget.isAutoLogin)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.amber, width: 1.5),
                                ),
                                child: const Icon(Icons.flash_on, size: 12, color: Colors.amber),
                              ),
                            ),
                          if (profile.hasPin)
                            Positioned(
                              bottom: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F1017),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.amberAccent, width: 1.5),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.6),
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                                child: const Icon(Icons.lock, size: 12, color: Colors.amberAccent),
                              ),
                            )
                          else if (!profile.hasToken && profile.hasPassword && !profile.isGuest)
                            Positioned(
                              bottom: 6,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Icon(Icons.lock_outline, size: 14, color: Colors.white70),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        profile.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: _isFocused ? 16 : 14,
                          fontWeight: _isFocused ? FontWeight.w900 : FontWeight.w600,
                          color: _isFocused ? Colors.white : Colors.white70,
                        ),
                      ),
                    ),
                    if (profile.hasPin) ...[
                      const SizedBox(width: 4),
                      const Icon(Icons.lock, size: 13, color: Colors.amberAccent),
                    ],
                  ],
                ),
                if (widget.isCurrentProfile)
                  Container(
                    margin: const EdgeInsets.only(top: 3),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: accent.withValues(alpha: 0.6), width: 1),
                    ),
                    child: const Text(
                      'Active',
                      style: TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  )
                else if (profile.isGuest)
                  const Text(
                    'No history tracking',
                    style: TextStyle(fontSize: 10, color: Colors.tealAccent),
                  )
                else if (widget.isAutoLogin)
                  const Text(
                    'Default',
                    style: TextStyle(fontSize: 11, color: Colors.amber, fontWeight: FontWeight.bold),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddGuestCard extends StatefulWidget {
  const _AddGuestCard({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_AddGuestCard> createState() => _AddGuestCardState();
}

class _AddGuestCardState extends State<_AddGuestCard> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) {
        setState(() => _isFocused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.select ||
              key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.space ||
              key == LogicalKeyboardKey.numpadEnter ||
              key == LogicalKeyboardKey.gameButtonA) {
            widget.onTap();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _isFocused ? 1.15 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: 130,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    color: Colors.teal.withValues(alpha: _isFocused ? 0.2 : 0.08),
                    border: Border.all(
                      color: _isFocused ? Colors.white : Colors.tealAccent.withValues(alpha: 0.35),
                      width: _isFocused ? 4 : 1.5,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: _isFocused
                        ? [
                            BoxShadow(
                              color: Colors.white.withValues(alpha: 0.6),
                              blurRadius: 20,
                              spreadRadius: 2,
                            ),
                          ]
                        : const [],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: const AspectRatio(
                      aspectRatio: 1,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.person_add_alt_1_outlined, size: 40, color: Colors.tealAccent),
                          SizedBox(height: 4),
                          Text('GUEST',
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.tealAccent,
                                  letterSpacing: 1.2)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Add Guest',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: _isFocused ? 16 : 14,
                    fontWeight: _isFocused ? FontWeight.w900 : FontWeight.w600,
                    color: _isFocused ? Colors.white : Colors.tealAccent,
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

class _AddProfileCard extends StatefulWidget {
  const _AddProfileCard({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_AddProfileCard> createState() => _AddProfileCardState();
}

class _AddProfileCardState extends State<_AddProfileCard> {
  bool _isFocused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) {
        setState(() => _isFocused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.5,
            duration: const Duration(milliseconds: 200),
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          final key = event.logicalKey;
          if (key == LogicalKeyboardKey.select ||
              key == LogicalKeyboardKey.enter ||
              key == LogicalKeyboardKey.space ||
              key == LogicalKeyboardKey.numpadEnter ||
              key == LogicalKeyboardKey.gameButtonA) {
            widget.onTap();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _isFocused ? 1.15 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: 130,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: _isFocused ? 0.15 : 0.05),
                    border: Border.all(
                      color: _isFocused ? Colors.white : Colors.white24,
                      width: _isFocused ? 4 : 1.5,
                    ),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: _isFocused
                        ? [
                            BoxShadow(
                              color: Colors.white.withValues(alpha: 0.6),
                              blurRadius: 20,
                              spreadRadius: 2,
                            ),
                          ]
                        : const [],
                  ),
                  child: const ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Icon(Icons.add, size: 48, color: Colors.white70),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Add Profile',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: _isFocused ? 16 : 14,
                    fontWeight: _isFocused ? FontWeight.w900 : FontWeight.w600,
                    color: _isFocused ? Colors.white : Colors.white70,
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
