import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../widgets/cards.dart';
import '../widgets/images.dart';
import '../widgets/server_offline_view.dart';
import 'player_screen.dart';

final liveTvChannelsProvider = FutureProvider.autoDispose<List<BaseItem>>((ref) async {
  ref.watch(dataVersionProvider);
  final api = ref.watch(apiProvider);
  try {
    return await api.liveTvChannels();
  } catch (_) {
    return const [];
  }
});

class LiveTvScreen extends ConsumerWidget {
  const LiveTvScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncChannels = ref.watch(liveTvChannelsProvider);
    final api = ref.watch(apiProvider);
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 900;
    final cols = wide ? 4 : (size.width < 600 ? 2 : 3);
    final pad = wide ? 36.0 : 16.0;

    return Scaffold(
      backgroundColor: const Color(0xFF090A0F),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(tr(ref, 'live_tv_title'), style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: tr(ref, 'refresh'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(liveTvChannelsProvider),
          ),
        ],
      ),
      body: asyncChannels.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ServerOfflineView(
          error: e,
          onRetry: () => ref.invalidate(liveTvChannelsProvider),
        ),
        data: (channels) {
          if (channels.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.live_tv_rounded, size: 56, color: Colors.white24),
                    const SizedBox(height: 14),
                    Text(
                      tr(ref, 'live_tv_empty'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 15),
                    ),
                  ],
                ),
              ),
            );
          }

          return GridView.builder(
            padding: EdgeInsets.all(pad),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 16 / 10,
            ),
            itemCount: channels.length,
            itemBuilder: (_, i) {
              final ch = channels[i];
              final prog = (ch.raw['CurrentProgram'] as Map?)?['Name']?.toString();
              final chNum = ch.raw['ChannelNumber']?.toString();
              return FocusableCard(
                autofocus: i == 0,
                borderRadius: 12,
                onTap: () {
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute(builder: (_) => PlayerScreen(item: ch)),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF151722),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 56,
                                height: 56,
                                child: NetImage(
                                  api.posterUrl(ch),
                                  fit: BoxFit.contain,
                                  fallbackWidget: Container(
                                    color: Colors.white10,
                                    alignment: Alignment.center,
                                    child: const Icon(Icons.live_tv_rounded, color: Colors.white54),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (chNum != null && chNum.isNotEmpty)
                                    Text(
                                      'CH $chNum',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                    ),
                                  Text(
                                    ch.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (prog != null && prog.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          prog,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
