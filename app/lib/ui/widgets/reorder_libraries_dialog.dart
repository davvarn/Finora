import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import 'server_offline_view.dart';

/// TV and touch-friendly dialog allowing users to reorder their libraries.
class ReorderLibrariesDialog extends ConsumerStatefulWidget {
  const ReorderLibrariesDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => const ReorderLibrariesDialog(),
    );
  }

  @override
  ConsumerState<ReorderLibrariesDialog> createState() => _ReorderLibrariesDialogState();
}

class _ReorderLibrariesDialogState extends ConsumerState<ReorderLibrariesDialog> {
  List<BaseItem>? _items;

  IconData _iconFor(BaseItem v) {
    switch (v.collectionType) {
      case 'movies':
        return Icons.movie_outlined;
      case 'tvshows':
        return Icons.tv;
      case 'music':
        return Icons.music_note;
      case 'homevideos':
      case 'musicvideos':
        return Icons.video_library_outlined;
      case 'boxsets':
        return Icons.collections_bookmark_outlined;
      default:
        return Icons.folder_outlined;
    }
  }

  void _move(int oldIndex, int newIndex) {
    if (_items == null) return;
    if (newIndex < 0 || newIndex >= _items!.length) return;
    setState(() {
      final item = _items!.removeAt(oldIndex);
      _items!.insert(newIndex, item);
    });
    final order = _items!.map((e) => e.id).toList();
    ref.read(localSettingsProvider.notifier).update({'customLibraryOrder': order});
  }

  void _reset() {
    ref.read(localSettingsProvider.notifier).update({'customLibraryOrder': null});
    setState(() => _items = null);
  }

  @override
  Widget build(BuildContext context) {
    final asyncViews = ref.watch(userViewsProvider);
    final isSv = ref.watch(appLocaleProvider) == 'sv';

    return AlertDialog(
      backgroundColor: const Color(0xFF161622),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Row(
        children: [
          const Icon(Icons.swap_vert_circle_outlined, color: Colors.blueAccent, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              tr(ref, 'settings_reorder_libraries'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 48).clamp(280.0, 520.0),
        height: 420,
        child: asyncViews.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: ServerOfflineView(
              error: e,
              compact: true,
              onRetry: () => ref.invalidate(userViewsProvider),
            ),
          ),
          data: (views) {
            _items ??= List.from(views);
            if (_items!.isEmpty) {
              return Center(
                child: Text(tr(ref, 'no_libraries_found'), style: const TextStyle(color: Colors.white54)),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSv
                      ? 'Använd knapparna Flytta upp/ner eller dra för att anpassa vilka bibliotek som visas först:'
                      : 'Use the Move Up/Down buttons or drag to customize which libraries appear first:',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    itemCount: _items!.length,
                    onReorderItem: _move,
                    itemBuilder: (ctx, i) {
                      final item = _items![i];
                      final isFirst = i == 0;
                      final isLast = i == _items!.length - 1;

                      return Container(
                        key: ValueKey(item.id),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF222230),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          horizontalTitleGap: 8,
                          leading: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 22,
                                child: Text(
                                  '#${i + 1}',
                                  style: const TextStyle(
                                    color: Colors.white38,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Icon(_iconFor(item), size: 20, color: Theme.of(context).colorScheme.primary),
                            ],
                          ),
                          title: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.arrow_upward, size: 18),
                                tooltip: isSv ? 'Flytta upp' : 'Move Up',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                onPressed: isFirst ? null : () => _move(i, i - 1),
                              ),
                              IconButton(
                                icon: const Icon(Icons.arrow_downward, size: 18),
                                tooltip: isSv ? 'Flytta ner' : 'Move Down',
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                onPressed: isLast ? null : () => _move(i, i + 1),
                              ),
                              ReorderableDragStartListener(
                                index: i,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6),
                                  child: Icon(Icons.drag_handle, color: Colors.white38),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _reset,
          icon: const Icon(Icons.restore, size: 18),
          label: Text(tr(ref, 'reset_to_default')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr(ref, 'done')),
        ),
      ],
    );
  }
}
