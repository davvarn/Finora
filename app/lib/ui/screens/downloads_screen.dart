import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/download_service.dart';
import '../../core/localization.dart';
import '../widgets/cards.dart';
import 'player_screen.dart';

/// Lists offline downloads and lets the user play, pause/resume and delete them.
/// Works completely without a server connection.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key, this.standalone = false});

  /// True when pushed as its own route (e.g. from the offline screen).
  final bool standalone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(downloadsProvider);
    final notifier = ref.read(downloadsProvider.notifier);
    final wide = MediaQuery.sizeOf(context).width > 900;
    final pad = wide ? 36.0 : 16.0;
    final completed = tasks.where((t) => t.isCompleted).length;

    return Scaffold(
      appBar: standalone ? AppBar(title: Text(tr(ref, 'downloads_title'))) : null,
      body: tasks.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.download_for_offline_outlined, size: 72, color: Colors.white24),
                  const SizedBox(height: 16),
                  Text(tr(ref, 'downloads_empty'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(tr(ref, 'downloads_empty_desc'),
                      textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)),
                ]),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(pad, 16, pad, 36),
              children: [
                Row(children: [
                  Text(
                    tr(ref, 'downloads_title').toUpperCase(),
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2),
                  ),
                  const Spacer(),
                  const Icon(Icons.sd_storage_outlined, size: 16, color: Colors.white54),
                  const SizedBox(width: 6),
                  Text(
                    '${tr(ref, 'downloads_storage_used')}: ${formatBytes(notifier.usedBytes)} · '
                    '$completed/${tasks.length} ${tr(ref, 'downloads_ready')}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ]),
                const SizedBox(height: 14),
                for (var i = 0; i < tasks.length; i++) ...[
                  _DownloadTile(task: tasks[i], autofocus: i == 0),
                  const SizedBox(height: 12),
                ],
              ],
            ),
    );
  }
}

class _DownloadTile extends ConsumerWidget {
  const _DownloadTile({required this.task, this.autofocus = false});
  final DownloadTask task;
  final bool autofocus;

  void _play(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(
      builder: (_) => PlayerScreen(
        item: task.item,
        mediaSourceId: task.mediaSourceId,
        startTicks: task.positionTicks,
        offlineTask: task,
      ),
    ));
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161D),
        title: Text(tr(ref, 'downloads_delete_title')),
        content: Text(tr(ref, 'downloads_delete_desc').replaceAll('{title}', task.item.name)),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: Text(tr(ref, 'cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ref, 'delete')),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(downloadsProvider.notifier).delete(task.itemId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(downloadsProvider.notifier);
    final item = task.item;
    final accent = Theme.of(context).colorScheme.primary;
    final subtitle = item.isEpisode ? '${item.seriesName ?? ''} · ${item.episodeLabel ?? ''}' : '${item.productionYear ?? ''}';

    String statusText;
    Color statusColor;
    switch (task.status) {
      case DownloadStatus.completed:
        statusText = '${tr(ref, 'downloads_status_done')} · ${formatBytes(task.totalBytes)}'
            '${task.subtitles.isNotEmpty ? ' · ${task.subtitles.length} ${tr(ref, 'subtitles').toLowerCase()}' : ''}';
        statusColor = Colors.greenAccent;
      case DownloadStatus.downloading:
        statusText = '${tr(ref, 'downloads_status_downloading')} ${(task.progress * 100).toStringAsFixed(0)}% · '
            '${formatBytes(task.receivedBytes)} / ${formatBytes(task.totalBytes)}';
        statusColor = accent;
      case DownloadStatus.queued:
        statusText = tr(ref, 'downloads_status_queued');
        statusColor = Colors.white70;
      case DownloadStatus.paused:
        statusText = '${tr(ref, 'downloads_status_paused')} · ${(task.progress * 100).toStringAsFixed(0)}%';
        statusColor = Colors.amberAccent;
      case DownloadStatus.failed:
        statusText = '${tr(ref, 'downloads_status_failed')}${task.error != null ? ' – ${task.error}' : ''}';
        statusColor = Colors.redAccent;
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF16161D),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 64,
            height: 96,
            child: task.posterPath != null && File(task.posterPath!).existsSync()
                ? Image.file(File(task.posterPath!), fit: BoxFit.cover)
                : Container(
                    color: Colors.white10,
                    alignment: Alignment.center,
                    child: const Icon(Icons.movie_outlined, color: Colors.white38),
                  ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            if (subtitle.trim().isNotEmpty && subtitle.trim() != '·')
              Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 8),
            Text(statusText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: statusColor, fontSize: 12.5, fontWeight: FontWeight.w600)),
            if (!task.isCompleted) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: task.status == DownloadStatus.queued ? null : task.progress,
                  minHeight: 5,
                  backgroundColor: Colors.white12,
                  color: statusColor,
                ),
              ),
            ] else if (task.positionTicks > 0 && (item.runTimeTicks ?? 0) > 0) ...[
              const SizedBox(height: 8),
              ProgressStrip((task.positionTicks / item.runTimeTicks!).clamp(0.0, 1.0)),
            ],
          ]),
        ),
        const SizedBox(width: 12),
        Wrap(spacing: 8, children: [
          if (task.isCompleted)
            FilledButton.icon(
              autofocus: autofocus,
              onPressed: () => _play(context),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(task.positionTicks > 0 ? tr(ref, 'resume') : tr(ref, 'play')),
            )
          else if (task.status == DownloadStatus.downloading || task.status == DownloadStatus.queued)
            OutlinedButton.icon(
              autofocus: autofocus,
              onPressed: () => notifier.pause(task.itemId),
              icon: const Icon(Icons.pause_rounded),
              label: Text(tr(ref, 'downloads_pause')),
            )
          else
            FilledButton.tonalIcon(
              autofocus: autofocus,
              onPressed: () => notifier.resume(task.itemId),
              icon: const Icon(Icons.refresh_rounded),
              label: Text(task.status == DownloadStatus.failed ? tr(ref, 'retry') : tr(ref, 'downloads_resume')),
            ),
          OutlinedButton(
            onPressed: () => _confirmDelete(context, ref),
            child: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
          ),
        ]),
      ]),
    );
  }
}
