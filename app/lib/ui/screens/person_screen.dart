import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/external_metadata_service.dart';
import '../../core/localization.dart';
import '../../core/session.dart';
import '../navigation.dart';
import '../theme.dart';
import '../widgets/cards.dart';
import '../widgets/images.dart';
import '../widgets/server_offline_view.dart';
import '../widgets/track_picker.dart';

class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({
    super.key,
    required this.personId,
    required this.personName,
    this.primaryImageTag,
  });

  final String personId;
  final String personName;
  final String? primaryImageTag;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends ConsumerState<PersonScreen> {
  String _filter = 'all'; // 'all', 'server', 'upcoming'
  bool _bioExpanded = false;
  static const String _storageKey = 'person_grid';

  Future<void> _showItemsPerRowPicker(int current) async {
    final chosen = await showOptionSheet<int>(
      context,
      title: tr(ref, 'items_per_row'),
      selected: current,
      options: [
        for (final n in [5, 6, 7, 8, 9, 10])
          (n, '$n ${tr(ref, 'per_row_short')}', n == 7 ? 'Rekommenderad (TV)' : null),
      ],
    );
    if (chosen != null) {
      ref.read(localSettingsProvider.notifier).setLibraryItemsPerRow(_storageKey, chosen);
    }
  }

  void _openExternalCreditModal(ExternalCreditItem credit) {
    showDialog(
      context: context,
      builder: (ctx) => _ExternalCreditDialog(credit: credit),
    );
  }

  String _formatDate(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  @override
  Widget build(BuildContext context) {
    final asyncPerson = ref.watch(personDetailsProvider((widget.personId, widget.personName)));
    final api = ref.watch(apiProvider);
    final local = ref.watch(localSettingsProvider);
    final accent = Theme.of(context).colorScheme.primary;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > 900;
    final pad = wide ? 44.0 : 16.0;
    final itemsPerRow = wide ? local.itemsPerRowFor(_storageKey).clamp(5, 10) : 3;

    final portraitUrl = api.imageUrl(
      widget.personId,
      'Primary',
      tag: widget.primaryImageTag,
      maxWidth: 400,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0B0B10),
      appBar: AppBar(
        leading: IconButton(
          focusNode: FocusNode(skipTraversal: true, canRequestFocus: false),
          icon: const BackButtonIcon(),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(widget.personName, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (wide)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: FilledButton.tonalIcon(
                onPressed: () => _showItemsPerRowPicker(itemsPerRow),
                icon: const Icon(Icons.grid_view_rounded, size: 17),
                label: Text('$itemsPerRow ${tr(ref, 'per_row_short')}'),
              ),
            ),
        ],
      ),
      body: asyncPerson.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => ServerOfflineView(
          error: err,
          onRetry: () => ref.invalidate(personDetailsProvider((widget.personId, widget.personName))),
        ),
        data: (details) {
          final allList = details.allCredits;
          final serverList = details.onServerCredits;
          final upcomingList = details.upcomingCredits;

          List<ExternalCreditItem> displayed;
          switch (_filter) {
            case 'server':
              displayed = serverList;
            case 'upcoming':
              displayed = upcomingList;
            default:
              displayed = allList;
          }

          final age = details.age;
          final bDate = details.birthDate;
          final bPlace = details.birthPlace;
          final bio = details.biography;

          return CustomScrollView(
            slivers: [
              // ------------------------------------------------ Actor Bio Header
              SliverToBoxAdapter(
                child: Container(
                  margin: EdgeInsets.fromLTRB(pad, 8, pad, 16),
                  padding: EdgeInsets.all(wide ? 26 : 16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        accent.withValues(alpha: 0.16),
                        const Color(0xFF141520),
                        const Color(0xFF0E0F17),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Actor Portrait
                      Container(
                        width: wide ? 155 : 100,
                        height: wide ? 215 : 140,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: Colors.white24, width: 2),
                          boxShadow: const [
                            BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 6)),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: NetImage(
                            portraitUrl,
                            fallbackText: details.name.isNotEmpty ? details.name[0] : '?',
                          ),
                        ),
                      ),
                      SizedBox(width: wide ? 28 : 16),
                      // Actor Info & Bio
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              details.name,
                              style: (wide
                                      ? Theme.of(context).textTheme.headlineMedium
                                      : Theme.of(context).textTheme.titleLarge)
                                  ?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.3),
                            ),
                            const SizedBox(height: 12),
                            // Metadata Badges (Age, Born, Birthplace/Country, Counts)
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                if (age != null)
                                  _InfoBadge(
                                    icon: Icons.cake_rounded,
                                    iconColor: Colors.amberAccent,
                                    label: bDate != null
                                        ? '$age ${tr(ref, 'actor_years_old')} (${_formatDate(bDate)})'
                                        : '$age ${tr(ref, 'actor_years_old')}',
                                  )
                                else if (bDate != null)
                                  _InfoBadge(
                                    icon: Icons.calendar_today_rounded,
                                    iconColor: Colors.amberAccent,
                                    label: '${tr(ref, 'actor_born')}: ${_formatDate(bDate)}',
                                  ),
                                if (bPlace != null && bPlace.isNotEmpty)
                                  _InfoBadge(
                                    icon: Icons.place_rounded,
                                    iconColor: Colors.cyanAccent,
                                    label: bPlace,
                                  )
                                else if (details.country != null && details.country!.isNotEmpty)
                                  _InfoBadge(
                                    icon: Icons.public_rounded,
                                    iconColor: Colors.cyanAccent,
                                    label: details.country!,
                                  ),
                                _InfoBadge(
                                  icon: Icons.dns_rounded,
                                  iconColor: Colors.greenAccent,
                                  label: '${serverList.length} ${tr(ref, 'actor_on_server').toLowerCase()}',
                                ),
                                if (upcomingList.isNotEmpty)
                                  _InfoBadge(
                                    icon: Icons.upcoming_rounded,
                                    iconColor: Colors.orangeAccent,
                                    label: '${upcomingList.length} ${tr(ref, 'actor_coming_soon').toLowerCase()}',
                                  ),
                              ],
                            ),
                            if (bio != null && bio.trim().isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Text(
                                bio,
                                maxLines: _bioExpanded ? 30 : 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13.5,
                                  height: 1.48,
                                ),
                              ),
                              if (bio.length > 220) ...[
                                const SizedBox(height: 8),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () => setState(() => _bioExpanded = !_bioExpanded),
                                  icon: Icon(
                                    _bioExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                    size: 18,
                                    color: accent,
                                  ),
                                  label: Text(
                                    _bioExpanded ? tr(ref, 'show_less') : tr(ref, 'read_more'),
                                    style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 13),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ------------------------------------------------ Filter Tabs & Per-Row Control
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(pad, 4, pad, 12),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          _FilterTabPill(
                            autofocus: true,
                            label: '${tr(ref, 'actor_all_titles')} (${allList.length})',
                            icon: Icons.movie_filter_rounded,
                            isSelected: _filter == 'all',
                            accent: accent,
                            onTap: () => setState(() => _filter = 'all'),
                          ),
                          _FilterTabPill(
                            label: '${tr(ref, 'actor_on_server')} (${serverList.length})',
                            icon: Icons.check_circle_rounded,
                            isSelected: _filter == 'server',
                            accent: Colors.greenAccent.shade400,
                            onTap: () => setState(() => _filter = 'server'),
                          ),
                          if (upcomingList.isNotEmpty)
                            _FilterTabPill(
                              label: '${tr(ref, 'actor_coming_soon')} (${upcomingList.length})',
                              icon: Icons.auto_awesome_rounded,
                              isSelected: _filter == 'upcoming',
                              accent: Colors.amberAccent,
                              onTap: () => setState(() => _filter = 'upcoming'),
                            ),
                        ],
                      ),
                      if (wide)
                        FilledButton.tonalIcon(
                          onPressed: () => _showItemsPerRowPicker(itemsPerRow),
                          icon: const Icon(Icons.view_module_rounded, size: 18),
                          label: Text('${tr(ref, 'items_per_row')}: $itemsPerRow'),
                        ),
                    ],
                  ),
                ),
              ),

              // ------------------------------------------------ Filmography Grid (6-8+ items per row)
              if (displayed.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(56),
                    child: Center(
                      child: Text(
                        tr(ref, 'no_items_found'),
                        style: const TextStyle(color: Colors.white54, fontSize: 16),
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(pad, 6, pad, 48),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: itemsPerRow,
                      mainAxisSpacing: 18,
                      crossAxisSpacing: 14,
                      childAspectRatio: 0.54,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (ctx, i) {
                        final credit = displayed[i];
                        return _ActorCreditCard(
                          credit: credit,
                          onOpenExternal: () => _openExternalCreditModal(credit),
                        );
                      },
                      childCount: displayed.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _InfoBadge extends StatelessWidget {
  const _InfoBadge({
    required this.icon,
    required this.iconColor,
    required this.label,
  });

  final IconData icon;
  final Color iconColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: iconColor),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _FilterTabPill extends StatefulWidget {
  const _FilterTabPill({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.accent,
    required this.onTap,
    this.autofocus = false,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final Color accent;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  State<_FilterTabPill> createState() => _FilterTabPillState();
}

class _FilterTabPillState extends State<_FilterTabPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.isSelected;
    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.space ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onTap();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.05 : 1.0,
        duration: const Duration(milliseconds: 130),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          decoration: BoxDecoration(
            color: active
                ? widget.accent.withValues(alpha: 0.25)
                : (_focused ? Colors.white12 : Colors.white.withValues(alpha: 0.05)),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _focused ? Colors.white : (active ? widget.accent : Colors.white12),
              width: _focused ? 2.5 : 1.3,
            ),
            boxShadow: _focused
                ? [BoxShadow(color: widget.accent.withValues(alpha: 0.45), blurRadius: 12)]
                : const [],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(24),
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.icon,
                      size: 17,
                      color: active ? widget.accent : Colors.white70,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: (active || _focused) ? FontWeight.w800 : FontWeight.w600,
                        color: Colors.white,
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

class _ActorCreditCard extends ConsumerWidget {
  const _ActorCreditCard({
    required this.credit,
    required this.onOpenExternal,
  });

  final ExternalCreditItem credit;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final serverItem = credit.serverItem;
    final imgUrl = serverItem != null ? api.posterUrl(serverItem) : credit.posterUrl;
    final ud = serverItem?.userData;

    final subParts = <String>[
      if (credit.year != null) '${credit.year}',
      if (credit.character != null && credit.character!.isNotEmpty)
        '${tr(ref, 'as_character')} ${credit.character}',
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: FocusableCard(
            onTap: () {
              if (serverItem != null) {
                openItem(context, serverItem);
              } else {
                onOpenExternal();
              }
            },
            onLongPress: serverItem != null ? () => showItemQuickActions(context, ref, serverItem) : null,
            child: AspectRatio(
              aspectRatio: 2 / 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(imgUrl, fallbackText: credit.title),
                  // Top-left Tomatometer badge if available
                  if (credit.tomatometerScore != null)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.78),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              credit.tomatometerScore! >= 60 ? '🍅' : '🟢',
                              style: const TextStyle(fontSize: 10),
                            ),
                            const SizedBox(width: 3),
                            Text(
                              '${credit.tomatometerScore}%',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Top-right Server / Upcoming badge
                  if (serverItem != null)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xEE10B981),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              ud?.played == true ? Icons.check_circle_rounded : Icons.dns_rounded,
                              size: 11,
                              color: Colors.black,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              tr(ref, 'on_server_badge'),
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900,
                                color: Colors.black,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (credit.isUpcoming)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.amberAccent.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tr(ref, 'coming_soon_badge'),
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.black,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                  if (ud != null && (ud.playedPercentage ?? 0) > 0 && !ud.played)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: ProgressStrip(ud.playedPercentage! / 100),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          credit.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        if (subParts.isNotEmpty)
          Text(
            subParts.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: Colors.white54),
          ),
      ],
    );
  }
}

class _ExternalCreditDialog extends ConsumerStatefulWidget {
  const _ExternalCreditDialog({required this.credit});
  final ExternalCreditItem credit;

  @override
  ConsumerState<_ExternalCreditDialog> createState() => _ExternalCreditDialogState();
}

class _ExternalCreditDialogState extends ConsumerState<_ExternalCreditDialog> {
  Future<ExternalTitleSynopsis?>? _synopsisFuture;

  @override
  void initState() {
    super.initState();
    _synopsisFuture = ref.read(externalMetadataServiceProvider).fetchExternalTitleSynopsis(widget.credit);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.credit;
    final accent = Theme.of(context).colorScheme.primary;

    return Dialog(
      backgroundColor: const Color(0xFF141520),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Colors.white12),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 120,
                      height: 180,
                      child: NetImage(c.posterUrl, fallbackText: c.title),
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (c.isUpcoming)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.amberAccent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              tr(ref, 'coming_soon_badge'),
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        Text(
                          c.title,
                          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 10,
                          runSpacing: 6,
                          children: [
                            if (c.year != null)
                              Text('${c.year}', style: const TextStyle(color: Colors.white70)),
                            if (c.character != null && c.character!.isNotEmpty)
                              Text(
                                '${tr(ref, 'as_character')} ${c.character}',
                                style: TextStyle(color: accent, fontWeight: FontWeight.w700),
                              ),
                            if (c.tomatometerScore != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(c.tomatometerScore! >= 60 ? '🍅' : '🟢'),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${c.tomatometerScore}%',
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            if (c.audienceScore != null)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('🍿'),
                                  const SizedBox(width: 4),
                                  Text(
                                    '${c.audienceScore}%',
                                    style: const TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FutureBuilder<ExternalTitleSynopsis?>(
                          future: _synopsisFuture,
                          builder: (context, snap) {
                            if (snap.connectionState == ConnectionState.waiting) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              );
                            }
                            final syn = snap.data;
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (syn?.consensus != null && syn!.consensus!.isNotEmpty) ...[
                                  Text(
                                    syn.consensus!,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontStyle: FontStyle.italic,
                                      color: Colors.amberAccent,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                if (syn?.description != null && syn!.description!.isNotEmpty)
                                  Text(
                                    syn.description!,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white10),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, color: Colors.white54, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        tr(ref, 'not_on_server_desc'),
                        style: const TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  autofocus: true,
                  style: tvWhiteButtonStyle(accent),
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr(ref, 'close')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
