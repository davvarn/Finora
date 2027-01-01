import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/session.dart';
import '../../core/syncplay.dart';
import '../theme.dart';

/// Shows the SyncPlay management dialog for viewing, creating, joining, and leaving watch parties.
Future<void> showSyncPlayDialog(BuildContext context, {String? defaultGroupName}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => SyncPlayDialog(defaultGroupName: defaultGroupName),
  );
}

class SyncPlayDialog extends ConsumerStatefulWidget {
  const SyncPlayDialog({super.key, this.defaultGroupName});

  final String? defaultGroupName;

  @override
  ConsumerState<SyncPlayDialog> createState() => _SyncPlayDialogState();
}

class _SyncPlayDialogState extends ConsumerState<SyncPlayDialog> {
  late final TextEditingController _nameController;
  final _createFocus = FocusNode(debugLabel: 'SyncPlayCreateButton');
  final _textFocus = FocusNode(debugLabel: 'SyncPlayTextField');
  final _leaveFocus = FocusNode(debugLabel: 'SyncPlayLeaveButton');
  final _closeFocus = FocusNode(debugLabel: 'SyncPlayCloseButton');
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).userName ?? 'My';
    final initialName = widget.defaultGroupName ?? "$user's Watch Party";
    _nameController = TextEditingController(text: initialName);

    // Initial refresh
    Future.microtask(() => ref.read(syncPlayProvider.notifier).refreshGroups());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _createFocus.dispose();
    _textFocus.dispose();
    _leaveFocus.dispose();
    _closeFocus.dispose();
    super.dispose();
  }

  Future<void> _handleCreate() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    setState(() => _creating = true);
    final success = await ref.read(syncPlayProvider.notifier).createGroup(name);
    if (mounted) {
      setState(() => _creating = false);
      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Joined SyncPlay group "$name"')),
        );
      }
    }
  }

  Future<void> _handleJoin(SyncPlayGroup group) async {
    final success = await ref.read(syncPlayProvider.notifier).joinGroup(group.groupId);
    if (mounted && success) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Joined "${group.groupName}"')),
      );
    }
  }

  Future<void> _handleLeave() async {
    await ref.read(syncPlayProvider.notifier).leaveGroup();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Left SyncPlay group')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final syncPlay = ref.watch(syncPlayProvider);
    final active = syncPlay.activeGroup;
    final accent = Theme.of(context).colorScheme.primary;
    final session = ref.watch(sessionProvider);

    final size = MediaQuery.sizeOf(context);
    final isPhone = size.width < 600;
    final pad = isPhone ? 16.0 : 24.0;

    return FocusScope(
      autofocus: true,
      child: Dialog(
        backgroundColor: const Color(0xFF14151E),
        insetPadding: EdgeInsets.symmetric(
          horizontal: isPhone ? 14 : 32,
          vertical: isPhone ? 16 : 24,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isPhone ? size.width - 28 : 580,
            maxHeight: (size.height - (isPhone ? 56 : 84)).clamp(300.0, 620.0),
          ),
          child: Padding(
            padding: EdgeInsets.all(pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(isPhone ? 7 : 9),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.groups_rounded, color: accent, size: isPhone ? 22 : 26),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SyncPlay Watch Party',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isPhone ? 17 : 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            active != null
                                ? 'Connected to "${active.groupName}"'
                                : 'Watch movies and shows in sync with friends',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      focusNode: _closeFocus,
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Close',
                    ),
                  ],
                ),
                SizedBox(height: isPhone ? 12 : 16),
                const Divider(color: Colors.white12, height: 1),
                SizedBox(height: isPhone ? 12 : 16),

                // Content Area
                Expanded(
                  child: active != null
                      ? _buildActiveGroupView(active, session, accent)
                      : _buildBrowseAndCreateView(syncPlay, accent),
                ),

                // Footer
                SizedBox(height: isPhone ? 12 : 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (active != null)
                      OutlinedButton.icon(
                        focusNode: _leaveFocus,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent, width: 1.8),
                        ),
                        onPressed: syncPlay.isLoading ? null : _handleLeave,
                        icon: const Icon(Icons.exit_to_app, size: 18),
                        label: const Text('Leave'),
                      ),
                    const Spacer(),
                    FilledButton(
                      autofocus: active != null,
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveGroupView(SyncPlayGroup group, SessionState session, Color accent) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.4), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.check_circle_outline, color: accent, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        group.groupName,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        group.state.toUpperCase(),
                        style: TextStyle(
                          color: accent,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ],
                ),
                if (group.playingItemName != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.movie_outlined, size: 16, color: Colors.white70),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Now Playing: ${group.playingItemName}',
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Icon(Icons.people_outline, size: 18, color: Colors.white70),
              const SizedBox(width: 8),
              Text(
                'Members in Party (${group.participants.length})',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: group.participants.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (ctx, i) {
              final p = group.participants[i];
              final isMe = (session.userId != null && p.userId == session.userId) ||
                  (session.userName != null && p.userName.toLowerCase() == session.userName!.toLowerCase());
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white10),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 14,
                      backgroundColor: isMe ? accent : Colors.white24,
                      child: Text(
                        p.userName.isNotEmpty ? p.userName[0].toUpperCase() : '?',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        p.userName,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: isMe ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                    if (isMe)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'You',
                          style: TextStyle(fontSize: 11, color: accent, fontWeight: FontWeight.bold),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBrowseAndCreateView(SyncPlayState syncPlay, Color accent) {
    return ListView(
      children: [
        // Create Section
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Start a New Watch Party',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      focusNode: _textFocus,
                      controller: _nameController,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Enter party name...',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      ),
                      onSubmitted: (_) => _handleCreate(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    focusNode: _createFocus,
                    autofocus: syncPlay.availableGroups.isEmpty,
                    style: tvWhiteButtonStyle(accent),
                    onPressed: _creating ? null : _handleCreate,
                    icon: _creating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                          )
                        : const Icon(Icons.add),
                    label: const Text('Create'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Available Groups Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(Icons.podcasts_rounded, size: 18, color: Colors.white70),
                const SizedBox(width: 8),
                Text(
                  'Available Groups (${syncPlay.availableGroups.length})',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.refresh, size: 20),
              tooltip: 'Refresh',
              onPressed: () => ref.read(syncPlayProvider.notifier).refreshGroups(),
            ),
          ],
        ),
        const SizedBox(height: 10),

        if (syncPlay.availableGroups.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 36),
            alignment: Alignment.center,
            child: Column(
              children: const [
                Icon(Icons.group_off_outlined, size: 42, color: Colors.white30),
                SizedBox(height: 10),
                Text(
                  'No active watch parties on this server.',
                  style: TextStyle(color: Colors.white60, fontSize: 14),
                ),
                SizedBox(height: 4),
                Text(
                  'Create one above to invite friends!',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: syncPlay.availableGroups.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) {
              final g = syncPlay.availableGroups[i];
              return _GroupCard(
                group: g,
                accent: accent,
                onJoin: () => _handleJoin(g),
              );
            },
          ),
      ],
    );
  }
}

class _GroupCard extends StatefulWidget {
  const _GroupCard({
    required this.group,
    required this.accent,
    required this.onJoin,
  });

  final SyncPlayGroup group;
  final Color accent;
  final VoidCallback onJoin;

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.group;
    final memberNames = g.participants.map((p) => p.userName).join(', ');

    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _focused ? widget.accent.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _focused ? widget.accent : Colors.white12,
            width: _focused ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        g.groupName,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white12,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${g.participants.length} member${g.participants.length == 1 ? '' : 's'}',
                          style: const TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                  if (memberNames.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      memberNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                  ],
                  if (g.playingItemName != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Playing: ${g.playingItemName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: widget.accent),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              style: tvWhiteButtonStyle(widget.accent),
              onPressed: widget.onJoin,
              child: const Text('Join'),
            ),
          ],
        ),
      ),
    );
  }
}
