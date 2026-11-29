import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/jellyfin_client.dart';
import '../../core/localization.dart';
import '../../core/session.dart';

/// Clean, user-friendly card displayed whenever a request fails or the server is offline.
class ServerOfflineView extends ConsumerWidget {
  final dynamic error;
  final VoidCallback? onRetry;
  final String? customTitle;
  final String? customMessage;
  final bool compact;

  const ServerOfflineView({
    super.key,
    required this.error,
    this.onRetry,
    this.customTitle,
    this.customMessage,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final offline = isServerOffline(error);
    final accent = Theme.of(context).colorScheme.primary;

    final title = customTitle ??
        (offline ? tr(ref, 'server_offline_title') : 'Connection Error');
    final message = customMessage ?? serverErrorMessage(error);

    if (compact) {
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF14141E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  offline ? Icons.cloud_off_rounded : Icons.error_outline_rounded,
                  color: offline ? Colors.orangeAccent : Colors.redAccent,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: const TextStyle(fontSize: 13, color: Colors.white70, height: 1.4),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(tr(ref, 'retry')),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 540),
        margin: const EdgeInsets.all(28),
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: const Color(0xFF14141E),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
          boxShadow: const [
            BoxShadow(color: Colors.black87, blurRadius: 32, spreadRadius: 4),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              offline ? Icons.cloud_off_rounded : Icons.error_outline_rounded,
              size: 60,
              color: offline ? Colors.orangeAccent : Colors.redAccent,
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: const TextStyle(fontSize: 14, color: Colors.white70, height: 1.5),
              textAlign: TextAlign.center,
            ),
            if (session.serverUrl != null && session.serverUrl!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'Server: ${session.serverUrl}',
                style: const TextStyle(fontSize: 12, color: Colors.white38),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 28),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 14,
              runSpacing: 10,
              children: [
                if (onRetry != null)
                  FilledButton.icon(
                    autofocus: true,
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    ),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: Text(tr(ref, 'retry')),
                  ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    side: const BorderSide(color: Colors.white24),
                  ),
                  onPressed: () => ref.read(sessionProvider.notifier).changeServer(),
                  icon: const Icon(Icons.swap_horiz),
                  label: Text(tr(ref, 'change_server')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
