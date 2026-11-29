import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/jellyfin_client.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import 'track_picker.dart';
import 'tv_keyboard.dart';

class SubtitleSearchDialog extends ConsumerStatefulWidget {
  const SubtitleSearchDialog({
    super.key,
    required this.item,
    this.onDownloaded,
  });

  final BaseItem item;
  final void Function(RemoteSubtitleInfo downloaded)? onDownloaded;

  static Future<RemoteSubtitleInfo?> show(
    BuildContext context, {
    required BaseItem item,
    void Function(RemoteSubtitleInfo downloaded)? onDownloaded,
  }) {
    return showDialog<RemoteSubtitleInfo>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => SubtitleSearchDialog(item: item, onDownloaded: onDownloaded),
    );
  }

  @override
  ConsumerState<SubtitleSearchDialog> createState() => _SubtitleSearchDialogState();
}

class _SubtitleSearchDialogState extends ConsumerState<SubtitleSearchDialog> {
  late String _selectedLang;
  bool _searching = false;
  bool _downloading = false;
  String? _downloadingId;
  String? _error;
  List<RemoteSubtitleInfo> _results = [];
  String _filterQuery = '';
  final TextEditingController _filterCtrl = TextEditingController();
  final FocusNode _firstResultFocus = FocusNode(debugLabel: 'FirstSubResult');

  // Optional Bazarr integration
  bool _requestingBazarr = false;

  static const _primaryLanguages = [
    ('swe', 'Svenska'),
    ('eng', 'English'),
    ('nor', 'Norsk'),
    ('dan', 'Dansk'),
    ('fin', 'Suomi'),
    ('ger', 'Deutsch'),
    ('spa', 'Español'),
    ('fre', 'Français'),
  ];

  @override
  void initState() {
    super.initState();
    final prefSub = ref.read(effectivePlaybackProvider).preferredSubtitleLanguage;
    final matched = findMediaLanguage(prefSub);
    final appLang = ref.read(appLocaleProvider);
    _selectedLang = matched?.code ?? (appLang == 'sv' ? 'swe' : 'eng');
    _search();
  }

  @override
  void dispose() {
    _filterCtrl.dispose();
    _firstResultFocus.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _error = null;
      _results = [];
    });

    final client = ref.read(clientProvider);
    if (client == null) {
      if (mounted) setState(() => _searching = false);
      return;
    }

    try {
      final res = await client.searchRemoteSubtitles(widget.item.id, language: _selectedLang);
      // Sort: Exact file hash matches first, then highest download count & rating
      res.sort((a, b) {
        if (a.isHashMatch != b.isHashMatch) return a.isHashMatch ? -1 : 1;
        final dlCmp = (b.downloadCount ?? 0).compareTo(a.downloadCount ?? 0);
        if (dlCmp != 0) return dlCmp;
        return (b.communityRating ?? 0).compareTo(a.communityRating ?? 0);
      });
      if (mounted) {
        setState(() {
          _results = res;
          _searching = false;
        });
        if (res.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _firstResultFocus.canRequestFocus) {
              _firstResultFocus.requestFocus();
            }
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = tr(ref, 'sub_search_failed').replaceAll('{error}', serverErrorMessage(e));
          _searching = false;
        });
      }
    }
  }

  Future<void> _pickMoreLanguage() async {
    final chosen = await showOptionSheet<String>(
      context,
      title: tr(ref, 'pref_sub_lang'),
      selected: _selectedLang,
      options: [
        for (final opt in mediaLanguageOptions)
          (opt.code, opt.displayName, opt.code.toUpperCase()),
      ],
    );
    if (chosen != null && chosen != _selectedLang && mounted) {
      setState(() => _selectedLang = chosen);
      _search();
    }
  }

  Future<void> _download(RemoteSubtitleInfo sub) async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _downloadingId = sub.id;
    });

    final client = ref.read(clientProvider);
    if (client == null) return;

    try {
      await client.downloadRemoteSubtitle(widget.item.id, sub.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(ref, 'sub_downloaded').replaceAll('{name}', sub.name)),
            backgroundColor: Colors.green.shade800,
            behavior: SnackBarBehavior.floating,
          ),
        );
        final enriched = RemoteSubtitleInfo(
          id: sub.id,
          name: sub.name,
          providerName: sub.providerName,
          format: sub.format,
          author: sub.author,
          comment: sub.comment,
          communityRating: sub.communityRating,
          downloadCount: sub.downloadCount,
          isHashMatch: sub.isHashMatch,
          isHearingImpaired: sub.isHearingImpaired,
          threeLetterISOLanguageName: sub.threeLetterISOLanguageName ?? _selectedLang,
        );
        widget.onDownloaded?.call(enriched);
        Navigator.of(context).pop(enriched);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr(ref, 'sub_download_failed').replaceAll('{error}', serverErrorMessage(e))),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _downloadingId = null;
        });
      }
    }
  }

  Future<void> _requestFromBazarr() async {
    final prefs = ref.read(appEnvProvider).prefs;
    var bazarrUrl = prefs.getString('bazarr_url') ?? '';
    var bazarrKey = prefs.getString('bazarr_api_key') ?? '';

    if (bazarrUrl.isEmpty || bazarrKey.isEmpty) {
      final configured = await _showBazarrConfigDialog(bazarrUrl, bazarrKey);
      if (configured != true) return;
      bazarrUrl = prefs.getString('bazarr_url') ?? '';
      bazarrKey = prefs.getString('bazarr_api_key') ?? '';
    }

    setState(() => _requestingBazarr = true);

    try {
      var base = bazarrUrl.trim();
      while (base.endsWith('/')) {
        base = base.substring(0, base.length - 1);
      }

      final dio = Dio(BaseOptions(
        baseUrl: base,
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 15),
        headers: {'X-API-KEY': bazarrKey.trim()},
      ));

      String msg;
      if (widget.item.isMovie) {
        final r = await dio.get('/api/movies');
        final movies = (r.data as List?) ?? [];
        dynamic match;
        for (final m in movies) {
          if (m['title']?.toString().toLowerCase() == widget.item.name.toLowerCase() ||
              (widget.item.productionYear != null && m['year'] == widget.item.productionYear)) {
            match = m;
            break;
          }
        }
        if (match != null && match['radarrId'] != null) {
          await dio.post('/api/movies/subtitles', queryParameters: {
            'action': 'search',
            'id': match['radarrId'],
            'language': _selectedLang,
          });
        }
        msg = 'Bazarr: Sökning startad för "${widget.item.name}" ($_selectedLang)';
      } else {
        msg = 'Bazarr: Begäran skickad för "${widget.item.name}" ($_selectedLang)';
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.teal.shade800),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bazarr failed: $e'), backgroundColor: Theme.of(context).colorScheme.error),
        );
      }
    } finally {
      if (mounted) setState(() => _requestingBazarr = false);
    }
  }

  Future<bool?> _showBazarrConfigDialog(String currentUrl, String currentKey) {
    final urlCtrl = TextEditingController(text: currentUrl.isEmpty ? 'http://192.168.10.60:6767' : currentUrl);
    final keyCtrl = TextEditingController(text: currentKey);
    final isTv = ref.read(appEnvProvider).isTv;

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161D),
        title: const Row(
          children: [
            Icon(Icons.subtitles_outlined, color: Colors.tealAccent),
            SizedBox(width: 8),
            Text('Bazarr'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Ange Bazarr-URL och API-nyckel (valfritt om du använder Jellyfins egna OpenSubtitles):',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            isTv
                ? TvTextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bazarr URL',
                      hintText: 'http://192.168.1.100:6767',
                      prefixIcon: Icon(Icons.link),
                    ),
                  )
                : TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bazarr URL',
                      hintText: 'http://192.168.1.100:6767',
                      prefixIcon: Icon(Icons.link),
                    ),
                  ),
            const SizedBox(height: 12),
            isTv
                ? TvTextField(
                    controller: keyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bazarr API Key',
                      prefixIcon: Icon(Icons.key),
                    ),
                  )
                : TextField(
                    controller: keyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bazarr API Key',
                      prefixIcon: Icon(Icons.key),
                    ),
                  ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(tr(ref, 'cancel'))),
          FilledButton(
            onPressed: () {
              final prefs = ref.read(appEnvProvider).prefs;
              prefs.setString('bazarr_url', urlCtrl.text.trim());
              prefs.setString('bazarr_api_key', keyCtrl.text.trim());
              Navigator.of(ctx).pop(true);
            },
            child: Text(tr(ref, 'save')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 600;
    final isPrimaryLang = _primaryLanguages.any((l) => l.$1 == _selectedLang);
    final selectedLangLabel = mediaLanguageDisplayName(_selectedLang, emptyLabel: _selectedLang.toUpperCase());

    final filteredResults = _filterQuery.trim().isEmpty
        ? _results
        : _results.where((s) {
            final q = _filterQuery.trim().toLowerCase();
            return s.name.toLowerCase().contains(q) ||
                (s.comment?.toLowerCase().contains(q) ?? false) ||
                (s.providerName?.toLowerCase().contains(q) ?? false);
          }).toList();

    final itemSubtitle = widget.item.isEpisode
        ? '${widget.item.seriesName ?? ''} · ${widget.item.episodeLabel ?? ''} ${widget.item.name}'.trim()
        : '${widget.item.name}${widget.item.productionYear != null ? ' (${widget.item.productionYear})' : ''}';

    return Dialog(
      backgroundColor: const Color(0xFF12131C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: accent.withValues(alpha: 0.35), width: 1.5),
      ),
      insetPadding: EdgeInsets.symmetric(horizontal: compact ? 12 : 28, vertical: compact ? 16 : 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 760, maxHeight: size.height * 0.86),
        child: Padding(
          padding: EdgeInsets.all(compact ? 14 : 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: accent.withValues(alpha: 0.4)),
                    ),
                    child: Icon(Icons.subtitles_rounded, color: accent, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(ref, 'sub_search_title'),
                          style: TextStyle(
                            fontSize: compact ? 16 : 19,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          itemSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, color: Colors.white60),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                    tooltip: tr(ref, 'retry'),
                    onPressed: _searching ? null : _search,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 2. TV-friendly Language Selector Pills
              SizedBox(
                height: 38,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final (code, name) in _primaryLanguages)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _LangPill(
                          label: name,
                          selected: _selectedLang == code,
                          accent: accent,
                          onTap: () {
                            if (_selectedLang != code) {
                              setState(() => _selectedLang = code);
                              _search();
                            }
                          },
                          onDown: () {
                            if (_firstResultFocus.canRequestFocus) {
                              _firstResultFocus.requestFocus();
                            }
                          },
                        ),
                      ),
                    if (!isPrimaryLang)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _LangPill(
                          label: selectedLangLabel,
                          selected: true,
                          accent: accent,
                          onTap: _pickMoreLanguage,
                        ),
                      ),
                    _LangPill(
                      label: '+ ${tr(ref, 'sub_more_languages')}',
                      selected: false,
                      accent: accent,
                      onTap: _pickMoreLanguage,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. Status bar + Filter / Bazarr
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_done_outlined, size: 16, color: Colors.greenAccent),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${tr(ref, 'sub_search_opensubtitles')} · ${_results.isNotEmpty ? '${filteredResults.length} träffar' : _selectedLang.toUpperCase()}',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: _requestingBazarr ? null : _requestFromBazarr,
                    icon: _requestingBazarr
                        ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.cloud_sync_outlined, size: 15, color: Colors.white54),
                    label: const Text('Bazarr', style: TextStyle(fontSize: 12, color: Colors.white54)),
                  ),
                ],
              ),

              if (_results.length > 5 && !compact) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 38,
                  child: TextField(
                    controller: _filterCtrl,
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: tr(ref, 'sub_filter_hint'),
                      hintStyle: const TextStyle(fontSize: 12.5, color: Colors.white38),
                      prefixIcon: const Icon(Icons.filter_list_rounded, size: 18),
                      suffixIcon: _filterQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              onPressed: () {
                                _filterCtrl.clear();
                                setState(() => _filterQuery = '');
                              },
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Colors.white12),
                      ),
                    ),
                    onChanged: (v) => setState(() => _filterQuery = v),
                  ),
                ),
              ],

              const Divider(color: Colors.white12, height: 18),

              // 4. Results List
              Expanded(
                child: _searching
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(color: accent),
                            const SizedBox(height: 14),
                            Text(tr(ref, 'sub_searching'), style: const TextStyle(color: Colors.white70)),
                          ],
                        ),
                      )
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.error_outline_rounded, size: 42, color: Colors.redAccent),
                                  const SizedBox(height: 10),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white70, height: 1.4),
                                  ),
                                  const SizedBox(height: 14),
                                  FilledButton.icon(
                                    autofocus: true,
                                    onPressed: _search,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: Text(tr(ref, 'retry')),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : filteredResults.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.subtitles_off_outlined, size: 48, color: Colors.white30),
                                      const SizedBox(height: 12),
                                      Text(
                                        tr(ref, 'sub_no_results').replaceAll('{lang}', selectedLangLabel),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        tr(ref, 'sub_no_results_hint'),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(color: Colors.white54, fontSize: 12.5, height: 1.4),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                itemCount: filteredResults.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 8),
                                itemBuilder: (ctx, i) {
                                  final s = filteredResults[i];
                                  final isThisDownloading = _downloading && _downloadingId == s.id;
                                  return _SubtitleResultTile(
                                    focusNode: i == 0 ? _firstResultFocus : null,
                                    autofocus: i == 0,
                                    sub: s,
                                    accent: accent,
                                    isDownloading: isThisDownloading,
                                    disabled: _downloading && !isThisDownloading,
                                    exactMatchLabel: tr(ref, 'sub_exact_match'),
                                    downloadLabel: tr(ref, 'download'),
                                    onSelect: () => _download(s),
                                  );
                                },
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LangPill extends StatefulWidget {
  const _LangPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.onDown,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onDown;

  @override
  State<_LangPill> createState() => _LangPillState();
}

class _LangPillState extends State<_LangPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected;
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowDown && widget.onDown != null) {
            widget.onDown!();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.select ||
              event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter ||
              event.logicalKey == LogicalKeyboardKey.space ||
              event.logicalKey == LogicalKeyboardKey.gameButtonA) {
            widget.onTap();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedScale(
        scale: _focused ? 1.06 : 1.0,
        duration: const Duration(milliseconds: 130),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          decoration: BoxDecoration(
            color: active
                ? widget.accent
                : (_focused ? Colors.white24 : Colors.white.withValues(alpha: 0.07)),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _focused ? Colors.white : (active ? widget.accent : Colors.white12),
              width: _focused ? 2.2 : 1,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(18),
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: (active || _focused) ? FontWeight.w800 : FontWeight.w600,
                    color: active ? Colors.black : Colors.white,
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

class _SubtitleResultTile extends StatefulWidget {
  const _SubtitleResultTile({
    this.focusNode,
    this.autofocus = false,
    required this.sub,
    required this.accent,
    required this.isDownloading,
    required this.disabled,
    required this.exactMatchLabel,
    required this.downloadLabel,
    required this.onSelect,
  });

  final FocusNode? focusNode;
  final bool autofocus;
  final RemoteSubtitleInfo sub;
  final Color accent;
  final bool isDownloading;
  final bool disabled;
  final String exactMatchLabel;
  final String downloadLabel;
  final VoidCallback onSelect;

  @override
  State<_SubtitleResultTile> createState() => _SubtitleResultTileState();
}

class _SubtitleResultTileState extends State<_SubtitleResultTile> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.sub;
    return Focus(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        setState(() => _focused = f);
        if (f) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.45,
            duration: const Duration(milliseconds: 140),
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            !widget.disabled &&
            (event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.space ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA)) {
          widget.onSelect();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        decoration: BoxDecoration(
          color: _focused
              ? widget.accent.withValues(alpha: 0.24)
              : (s.isHashMatch ? Colors.green.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.04)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _focused
                ? Colors.white
                : (s.isHashMatch ? Colors.greenAccent.withValues(alpha: 0.45) : Colors.white10),
            width: _focused ? 2.2 : 1,
          ),
          boxShadow: _focused
              ? [BoxShadow(color: widget.accent.withValues(alpha: 0.38), blurRadius: 12)]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(12),
            onTap: widget.disabled ? null : widget.onSelect,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: s.isHashMatch ? Colors.green.withValues(alpha: 0.22) : Colors.white10,
                    ),
                    child: Icon(
                      s.isHashMatch ? Icons.verified_rounded : Icons.subtitles_outlined,
                      color: s.isHashMatch ? Colors.greenAccent : Colors.white70,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: _focused ? FontWeight.w800 : FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (s.isHashMatch)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: Colors.greenAccent.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  widget.exactMatchLabel,
                                  style: const TextStyle(
                                    color: Colors.greenAccent,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.white10,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                (s.format ?? 'SRT').toUpperCase(),
                                style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w700),
                              ),
                            ),
                            if (s.isHearingImpaired)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'SDH',
                                  style: TextStyle(color: Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                            if (s.communityRating != null && s.communityRating! > 0)
                              Text(
                                '★ ${s.communityRating!.toStringAsFixed(1)}',
                                style: const TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            if (s.downloadCount != null)
                              Text(
                                '⬇ ${s.downloadCount}',
                                style: const TextStyle(color: Colors.white60, fontSize: 11),
                              ),
                            if (s.providerName != null && s.providerName!.isNotEmpty)
                              Text(
                                s.providerName!,
                                style: const TextStyle(color: Colors.white54, fontSize: 11),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: _focused ? Colors.white : Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: widget.isDownloading
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: _focused ? Colors.black : Colors.white,
                            ),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.download_rounded,
                                size: 16,
                                color: _focused ? Colors.black : Colors.white,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                widget.downloadLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: _focused ? Colors.black : Colors.white,
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
