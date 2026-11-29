import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/session.dart';

/// TV-first Server Administration Dashboard Dialog.
/// Allows server administrators to force library scans, create new users,
/// inspect server status, and monitor active client playback streams.
class AdminDashboardDialog extends ConsumerStatefulWidget {
  const AdminDashboardDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const AdminDashboardDialog(),
    );
  }

  @override
  ConsumerState<AdminDashboardDialog> createState() => _AdminDashboardDialogState();
}

class _AdminDashboardDialogState extends ConsumerState<AdminDashboardDialog> {
  bool _loading = true;
  bool _syncing = false;
  String? _syncSuccessMessage;
  Map<String, dynamic>? _sysInfo;
  List<Map<String, dynamic>> _activeSessions = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAdminData();
  }

  Future<void> _loadAdminData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final client = ref.read(clientProvider);
    if (client == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    try {
      final info = await client.getSystemInfo();
      final sessions = await client.getActiveSessions();
      if (mounted) {
        setState(() {
          _sysInfo = info;
          _activeSessions = sessions;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _triggerLibrarySync() async {
    final client = ref.read(clientProvider);
    if (client == null) return;

    setState(() => _syncing = true);
    try {
      await client.refreshLibrary();
      if (mounted) {
        setState(() {
          _syncing = false;
          _syncSuccessMessage = tr(ref, 'admin_sync_started');
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(ref, 'admin_sync_started')),
            backgroundColor: Colors.green.shade800,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _syncing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Fel vid synkronisering: $e'),
            backgroundColor: Colors.red.shade900,
          ),
        );
      }
    }
  }

  Future<void> _openCreateUserDialog() async {
    final nameCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    bool creating = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          return AlertDialog(
            backgroundColor: const Color(0xFF141721),
            title: Row(
              children: [
                const Icon(Icons.person_add_rounded, color: Colors.amber),
                const SizedBox(width: 12),
                Text(tr(ref, 'admin_create_user_title')),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(ref, 'admin_create_user_desc'),
                    style: const TextStyle(fontSize: 13, color: Colors.white70),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: tr(ref, 'admin_username_label'),
                      prefixIcon: const Icon(Icons.badge_outlined),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: tr(ref, 'admin_password_optional'),
                      prefixIcon: const Icon(Icons.lock_outline),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.06),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(tr(ref, 'cancel')),
              ),
              ElevatedButton.icon(
                icon: creating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : const Icon(Icons.check, color: Colors.black),
                label: Text(
                  tr(ref, 'save'),
                  style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                ),
                onPressed: creating
                    ? null
                    : () async {
                        final username = nameCtrl.text.trim();
                        if (username.isEmpty) return;

                        setDlgState(() => creating = true);
                        try {
                          final client = ref.read(clientProvider);
                          await client?.createUser(username, password: passCtrl.text);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('${tr(ref, 'admin_user_created')}: $username'),
                                backgroundColor: Colors.green.shade800,
                              ),
                            );
                            _loadAdminData();
                          }
                        } catch (e) {
                          setDlgState(() => creating = false);
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text('Kunde inte skapa användare: $e'),
                                backgroundColor: Colors.red.shade900,
                              ),
                            );
                          }
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;

    return Dialog(
      backgroundColor: const Color(0xFF0E1017),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0x33FFFFFF), width: 1.5),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 36),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040, maxHeight: 660),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0x1AFFFFFF))),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.admin_panel_settings_rounded, color: accent, size: 28),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(ref, 'admin_panel_title'),
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          _sysInfo != null
                              ? '${_sysInfo!['ServerName'] ?? 'Jellyfin'} • v${_sysInfo!['Version'] ?? ''} • ${_sysInfo!['OperatingSystem'] ?? ''}'
                              : tr(ref, 'admin_panel_subtitle'),
                          style: const TextStyle(fontSize: 13, color: Colors.white60),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                    tooltip: 'Uppdatera',
                    onPressed: _loadAdminData,
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 48),
                              const SizedBox(height: 12),
                              Text('Fel vid laddning: $_error', style: const TextStyle(color: Colors.white70)),
                              const SizedBox(height: 16),
                              ElevatedButton(onPressed: _loadAdminData, child: Text(tr(ref, 'retry'))),
                            ],
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.all(28),
                      children: [
                        // Quick Action Buttons Row
                        Text(
                          tr(ref, 'admin_quick_actions'),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.1,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            // Force Sync Button
                            Expanded(
                              child: _AdminActionButton(
                                icon: Icons.sync_rounded,
                                title: tr(ref, 'admin_force_sync'),
                                subtitle: tr(ref, 'admin_force_sync_desc'),
                                accent: accent,
                                isLoading: _syncing,
                                autofocus: true,
                                onTap: _triggerLibrarySync,
                              ),
                            ),
                            const SizedBox(width: 16),
                            // Create User Button
                            Expanded(
                              child: _AdminActionButton(
                                icon: Icons.person_add_alt_1_rounded,
                                title: tr(ref, 'admin_add_user'),
                                subtitle: tr(ref, 'admin_add_user_desc'),
                                accent: accent,
                                onTap: _openCreateUserDialog,
                              ),
                            ),
                          ],
                        ),

                        if (_syncSuccessMessage != null) ...[
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.check_circle_outline, color: Colors.greenAccent, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _syncSuccessMessage!,
                                    style: const TextStyle(color: Colors.greenAccent, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 28),

                        // Active Streams / Sessions section
                        Row(
                          children: [
                            Text(
                              tr(ref, 'admin_active_streams'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.1,
                                color: Colors.white70,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: _activeSessions.any((s) => s['NowPlayingItem'] != null)
                                    ? Colors.green.withValues(alpha: 0.2)
                                    : Colors.white.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${_activeSessions.where((s) => s['NowPlayingItem'] != null).length} aktiva',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: _activeSessions.any((s) => s['NowPlayingItem'] != null)
                                      ? Colors.greenAccent
                                      : Colors.white60,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        if (_activeSessions.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Center(
                              child: Text(
                                tr(ref, 'admin_no_active_streams'),
                                style: const TextStyle(color: Colors.white54),
                              ),
                            ),
                          )
                        else
                          LayoutBuilder(
                            builder: (ctx, constraints) {
                              final w = constraints.maxWidth;
                              final crossAxisCount = w >= 900 ? 4 : (w >= 620 ? 3 : 2);
                              return GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _activeSessions.length,
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  crossAxisSpacing: 10,
                                  mainAxisSpacing: 10,
                                  mainAxisExtent: 72,
                                ),
                                itemBuilder: (ctx, idx) {
                                  final session = _activeSessions[idx];
                                  final nowPlaying = session['NowPlayingItem'];
                                  final userName = session['UserName'] ?? 'Gäst';
                                  final clientName = session['Client'] ?? session['DeviceName'] ?? 'Enhet';
                                  final isPlaying = nowPlaying != null;

                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isPlaying
                                          ? Colors.white.withValues(alpha: 0.08)
                                          : Colors.white.withValues(alpha: 0.03),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isPlaying ? accent.withValues(alpha: 0.5) : const Color(0x18FFFFFF),
                                        width: isPlaying ? 1.5 : 1,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          isPlaying ? Icons.play_circle_filled_rounded : Icons.devices_rounded,
                                          color: isPlaying ? accent : Colors.white38,
                                          size: 24,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      userName,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontWeight: FontWeight.bold,
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Flexible(
                                                    child: Text(
                                                      '• $clientName',
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(color: Colors.white54, fontSize: 11),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                nowPlaying != null
                                                    ? (nowPlaying['Name'] ?? 'Okänt media')
                                                    : 'Inaktiv i menyn',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: isPlaying ? accent : Colors.white38,
                                                  fontWeight: isPlaying ? FontWeight.w600 : FontWeight.normal,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminActionButton extends StatefulWidget {
  const _AdminActionButton({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
    this.isLoading = false,
    this.autofocus = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;
  final bool isLoading;
  final bool autofocus;

  @override
  State<_AdminActionButton> createState() => _AdminActionButtonState();
}

class _AdminActionButtonState extends State<_AdminActionButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
             event.logicalKey == LogicalKeyboardKey.enter ||
             event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
          if (!widget.isLoading) widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.03 : 1.0,
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _focused ? Colors.white.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _focused ? widget.accent : Colors.white12,
              width: _focused ? 2 : 1,
            ),
            boxShadow: _focused
                ? [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.4),
                      blurRadius: 18,
                      spreadRadius: 2,
                    ),
                  ]
                : const [],
          ),
          child: InkWell(
            onTap: widget.isLoading ? null : widget.onTap,
            borderRadius: BorderRadius.circular(14),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: widget.accent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: widget.isLoading
                      ? SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: widget.accent,
                          ),
                        )
                      : Icon(widget.icon, color: widget.accent, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle,
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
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
  }
}
