import 'models.dart';
import 'server_config.dart';
import 'session.dart';

/// Result of choosing tracks. `subtitleIndex == -1` means subtitles off.
class TrackChoice {
  final int? audioIndex;
  final int subtitleIndex;
  const TrackChoice(this.audioIndex, this.subtitleIndex);
}

const _iso1to2 = {
  // ISO-639-1 to standard 3-letter codes
  'en': 'eng', 'sv': 'swe', 'no': 'nor', 'nb': 'nob', 'da': 'dan', 'fi': 'fin', 'de': 'ger',
  'fr': 'fre', 'es': 'spa', 'it': 'ita', 'nl': 'dut', 'pt': 'por', 'pl': 'pol', 'ru': 'rus',
  'ja': 'jpn', 'ko': 'kor', 'zh': 'chi', 'ar': 'ara', 'tr': 'tur', 'hi': 'hin', 'is': 'ice',
  'cs': 'cze', 'hu': 'hun', 'el': 'gre', 'he': 'heb', 'th': 'tha', 'uk': 'ukr', 'ro': 'rum',
  'id': 'ind', 'vi': 'vie', 'ms': 'may', 'fa': 'per', 'bg': 'bul', 'hr': 'hrv', 'sr': 'srp',
  'sk': 'slo', 'sl': 'slv', 'et': 'est', 'lv': 'lav', 'lt': 'lit', 'tl': 'tgl', 'fil': 'tgl',
  'bn': 'ben', 'ta': 'tam', 'te': 'tel', 'mr': 'mar', 'ur': 'urd', 'gu': 'guj', 'kn': 'kan',
  'ml': 'mal', 'pa': 'pan', 'sw': 'swa', 'ca': 'cat', 'eu': 'baq', 'gl': 'glg',

  // Full name aliases & native names
  'english': 'eng',
  'swedish': 'swe', 'svenska': 'swe',
  'spanish': 'spa', 'español': 'spa', 'espanol': 'spa',
  'german': 'ger', 'deutsch': 'ger',
  'french': 'fre', 'français': 'fre', 'francais': 'fre',
  'italian': 'ita', 'italiano': 'ita',
  'portuguese': 'por', 'português': 'por', 'portugues': 'por',
  'norwegian': 'nor', 'norsk': 'nor', 'bokmål': 'nob', 'bokmal': 'nob', 'nynorsk': 'nno',
  'danish': 'dan', 'dansk': 'dan',
  'finnish': 'fin', 'suomi': 'fin',
  'dutch': 'dut', 'nederlands': 'dut',
  'japanese': 'jpn', 'nihongo': 'jpn',
  'korean': 'kor', 'hangul': 'kor',
  'chinese': 'chi', 'mandarin': 'chi', 'cantonese': 'chi',
  'russian': 'rus', 'russkiy': 'rus',
  'polish': 'pol', 'polski': 'pol',
  'turkish': 'tur', 'türkçe': 'tur', 'turkce': 'tur',
  'arabic': 'ara', 'al-arabiya': 'ara',
  'hindi': 'hin',
  'icelandic': 'ice', 'íslenska': 'ice', 'islenska': 'ice',
  'czech': 'cze', 'čeština': 'cze', 'cestina': 'cze',
  'hungarian': 'hun', 'magyar': 'hun',
  'greek': 'gre', 'ellinika': 'gre',
  'hebrew': 'heb', 'ivrit': 'heb',
  'thai': 'tha',
  'ukrainian': 'ukr',
  'romanian': 'rum', 'română': 'rum', 'romana': 'rum',
  'indonesian': 'ind', 'bahasa': 'ind',
  'vietnamese': 'vie', 'tiếng việt': 'vie', 'tieng viet': 'vie',
};

const _alt2 = {
  'deu': 'ger', 'fra': 'fre', 'nld': 'dut', 'zho': 'chi', 'ces': 'cze', 'ell': 'gre',
  'isl': 'ice', 'ron': 'rum', 'nob': 'nor', 'nno': 'nor', 'fas': 'per', 'slk': 'slo',
  'sqi': 'alb', 'mya': 'bur', 'kat': 'geo', 'hye': 'arm', 'mkd': 'mac', 'msa': 'may',
  'spa': 'spa', 'swe': 'swe', 'eng': 'eng', 'fre': 'fre', 'ger': 'ger',
};

String? normLang(String? l) {
  if (l == null) return null;
  final s = l.trim().toLowerCase();
  if (s.isEmpty) return null;
  final three = _iso1to2[s] ?? s;
  return _alt2[three] ?? three;
}

bool langMatches(String? a, String? b) {
  final x = normLang(a), y = normLang(b);
  return x != null && x == y;
}

TrackChoice chooseTracks(
  MediaSource src,
  PlaybackConfig cfg, {
  ({String? audioLang, String? subLang, bool subsOff})? memory,
}) {
  final audios = src.audioStreams;
  final subs = src.subtitleStreams;

  // ---------- audio
  int? audio;
  MediaStream? pick(Iterable<MediaStream> list, String? lang) {
    final m = list.where((s) => langMatches(s.language, lang)).toList();
    if (m.isEmpty) return null;
    return m.firstWhere((s) => s.isDefault, orElse: () => m.first);
  }

  audio = pick(audios, memory?.audioLang)?.index ??
      pick(audios, cfg.preferredAudioLanguage)?.index ??
      src.defaultAudioStreamIndex ??
      audios.firstOrNull?.index;
  final audioLang = audios.where((a) => a.index == audio).firstOrNull?.language;

  // ---------- subtitles
  if (subs.isEmpty) return TrackChoice(audio, -1);

  if (memory != null) {
    if (memory.subsOff) return TrackChoice(audio, -1);
    final full = subs.where((s) => !s.isForced && langMatches(s.language, memory.subLang));
    final m = full.firstOrNull ?? pick(subs, memory.subLang);
    if (m != null) return TrackChoice(audio, m.index);
  }

  final prefSub = cfg.preferredSubtitleLanguage;
  MediaStream? forced() =>
      subs.where((s) => s.isForced && langMatches(s.language, prefSub.isEmpty ? audioLang : prefSub)).firstOrNull ??
      subs.where((s) => s.isForced).firstOrNull;
  MediaStream? preferredFull() =>
      subs.where((s) => !s.isForced && langMatches(s.language, prefSub)).firstOrNull;

  switch (cfg.subtitleMode) {
    case 'none':
      return TrackChoice(audio, -1);
    case 'onlyForced':
      return TrackChoice(audio, forced()?.index ?? -1);
    case 'always':
      return TrackChoice(
        audio,
        preferredFull()?.index ??
            src.defaultSubtitleStreamIndex ??
            subs.firstWhere((s) => !s.isForced, orElse: () => subs.first).index,
      );
    case 'smart':
      if (prefSub.isNotEmpty && !langMatches(audioLang, prefSub)) {
        return TrackChoice(audio, preferredFull()?.index ?? forced()?.index ?? -1);
      }
      return TrackChoice(audio, forced()?.index ?? -1);
    default:
      // Let the server's per-user preference decide, but honour the preferred language.
      final def = src.defaultSubtitleStreamIndex;
      if (def != null && def >= 0 && prefSub.isNotEmpty) {
        final defStream = subs.where((s) => s.index == def).firstOrNull;
        if (defStream != null && !defStream.isForced && !langMatches(defStream.language, prefSub)) {
          return TrackChoice(audio, preferredFull()?.index ?? def);
        }
      }
      return TrackChoice(audio, def ?? -1);
  }
}

/// Key used to remember choices: series for episodes, item otherwise.
String trackMemoryKey(BaseItem item) => item.seriesId ?? item.id;

/// Picks the newly downloaded subtitle stream index from refreshed server streams.
int? findNewlyDownloadedSubtitleIndex(
  List<MediaStream> streams,
  Set<int> previousIndices, {
  String? downloadedLanguage,
}) {
  if (streams.isEmpty) return null;
  final added = streams.where((s) => !previousIndices.contains(s.index)).toList();
  if (added.isNotEmpty) {
    if (downloadedLanguage != null && downloadedLanguage.isNotEmpty) {
      final langMatch = added.where((s) => langMatches(s.language, downloadedLanguage)).lastOrNull;
      if (langMatch != null) return langMatch.index;
    }
    return added.last.index;
  }
  if (downloadedLanguage != null && downloadedLanguage.isNotEmpty) {
    final extMatch = streams
        .where((s) => s.isExternal && langMatches(s.language, downloadedLanguage))
        .lastOrNull;
    if (extMatch != null) return extMatch.index;
    final anyMatch = streams
        .where((s) => langMatches(s.language, downloadedLanguage))
        .lastOrNull;
    if (anyMatch != null) return anyMatch.index;
  }
  return null;
}

extension TrackMemoryX on TrackMemory {
  void remember(BaseItem item, MediaSource src, int? audioIndex, int subtitleIndex) {
    final a = src.audioStreams.where((s) => s.index == audioIndex).firstOrNull;
    final s = src.subtitleStreams.where((s) => s.index == subtitleIndex).firstOrNull;
    set(trackMemoryKey(item), audioLang: a?.language, subLang: s?.language, subsOff: subtitleIndex < 0);
  }
}
