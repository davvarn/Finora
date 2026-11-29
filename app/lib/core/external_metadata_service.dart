import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'session.dart';

class ExternalReviewItem {
  final String author;
  final String? publication;
  final String? avatarUrl;
  final String quote;
  final String? date;
  final bool isCritic;
  final bool isPositive;
  final bool isTopCritic;
  final bool isVerifiedAudience;
  final double? starScore; // out of 5 for audience

  const ExternalReviewItem({
    required this.author,
    this.publication,
    this.avatarUrl,
    required this.quote,
    this.date,
    required this.isCritic,
    this.isPositive = true,
    this.isTopCritic = false,
    this.isVerifiedAudience = false,
    this.starScore,
  });
}

class ExternalMediaReviews {
  final int? tomatometerScore; // 0..100
  final bool tomatometerCertified;
  final bool tomatometerPositive;
  final int? criticReviewCount;
  final String? criticAverageRating;

  final int? audienceScore; // 0..100 (Popcornmeter)
  final bool audienceCertified;
  final bool audiencePositive;
  final String? audienceRatingCount;
  final String? audienceAverageRating;

  final int? metacriticScore; // 0..100
  final String? criticsConsensus;
  final String? rtUrl;
  final List<ExternalReviewItem> criticReviews;
  final List<ExternalReviewItem> audienceReviews;

  const ExternalMediaReviews({
    this.tomatometerScore,
    this.tomatometerCertified = false,
    this.tomatometerPositive = true,
    this.criticReviewCount,
    this.criticAverageRating,
    this.audienceScore,
    this.audienceCertified = false,
    this.audiencePositive = true,
    this.audienceRatingCount,
    this.audienceAverageRating,
    this.metacriticScore,
    this.criticsConsensus,
    this.rtUrl,
    this.criticReviews = const [],
    this.audienceReviews = const [],
  });

  bool get hasAnyScore =>
      tomatometerScore != null || audienceScore != null || metacriticScore != null;

  bool get hasAnyReviews =>
      (criticsConsensus != null && criticsConsensus!.isNotEmpty) ||
      criticReviews.isNotEmpty ||
      audienceReviews.isNotEmpty;
}

class ExternalCreditItem {
  final String title;
  final int? year;
  final String yearsFeatured;
  final String? character;
  final String? creditRole; // Actor, Voice, Producer, Director...
  final String? posterUrl;
  final String? rtPath; // e.g. /m/avengers_endgame
  final int? tomatometerScore;
  final bool tomatometerCertified;
  final int? audienceScore;
  final bool isSeries;
  final bool isUpcoming;
  final BaseItem? serverItem;

  const ExternalCreditItem({
    required this.title,
    this.year,
    this.yearsFeatured = '',
    this.character,
    this.creditRole,
    this.posterUrl,
    this.rtPath,
    this.tomatometerScore,
    this.tomatometerCertified = false,
    this.audienceScore,
    this.isSeries = false,
    this.isUpcoming = false,
    this.serverItem,
  });

  bool get isOnServer => serverItem != null;

  ExternalCreditItem copyWith({BaseItem? serverItem, bool? isUpcoming}) => ExternalCreditItem(
        title: title,
        year: year,
        yearsFeatured: yearsFeatured,
        character: character,
        creditRole: creditRole,
        posterUrl: posterUrl,
        rtPath: rtPath,
        tomatometerScore: tomatometerScore,
        tomatometerCertified: tomatometerCertified,
        audienceScore: audienceScore,
        isSeries: isSeries,
        isUpcoming: isUpcoming ?? this.isUpcoming,
        serverItem: serverItem ?? this.serverItem,
      );
}

class ExternalPersonDetails {
  final String id;
  final String name;
  final String? biography;
  final DateTime? birthDate;
  final DateTime? deathDate;
  final String? birthPlace;
  final String? country;
  final String? imageUrl;
  final List<ExternalCreditItem> allCredits;
  final List<BaseItem> serverItems;

  const ExternalPersonDetails({
    required this.id,
    required this.name,
    this.biography,
    this.birthDate,
    this.deathDate,
    this.birthPlace,
    this.country,
    this.imageUrl,
    this.allCredits = const [],
    this.serverItems = const [],
  });

  int? get age {
    final b = birthDate;
    if (b == null) return null;
    final end = deathDate ?? DateTime.now();
    // Note: if system clock in emulator is set to 2026, use realistic reference or current year
    final refYear = end.year > 2025 && deathDate == null ? 2025 : end.year;
    var a = refYear - b.year;
    if (end.month < b.month || (end.month == b.month && end.day < b.day)) {
      a--;
    }
    return a > 0 && a < 130 ? a : null;
  }

  List<ExternalCreditItem> get onServerCredits =>
      allCredits.where((c) => c.isOnServer).toList();

  List<ExternalCreditItem> get upcomingCredits =>
      allCredits.where((c) => c.isUpcoming).toList();
}

class ExternalTitleSynopsis {
  final String title;
  final String? description;
  final String? consensus;
  final int? tomatometer;
  final int? audienceScore;
  final String? posterUrl;

  const ExternalTitleSynopsis({
    required this.title,
    this.description,
    this.consensus,
    this.tomatometer,
    this.audienceScore,
    this.posterUrl,
  });
}

class ExternalMetadataService {
  ExternalMetadataService()
      : _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 12),
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
            'Accept-Language': 'en-US,en;q=0.9',
          },
        ));

  final Dio _dio;

  static final Map<String, ExternalMediaReviews> _reviewsCache = {};
  static final Map<String, ExternalPersonDetails> _personCache = {};
  static final Map<String, ExternalTitleSynopsis> _synopsisCache = {};

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _toSlug(String name, {String sep = '_'}) {
    return name
        .toLowerCase()
        .replaceAll("'", '')
        .replaceAll('’', '')
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z0-9]+'), sep)
        .replaceAll(RegExp('^$sep+|$sep+\$'), '');
  }

  static String? _upgradeFlixsterPoster(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.contains('rtvideodefault.jpg')) return null;
    final stripped = url.replaceFirst(
      RegExp(r'^https://resizing\.flixster\.com/[^/]+/\d+x\d+/v2/'),
      '',
    );
    if (stripped.startsWith('http')) return stripped;
    return url;
  }

  // ------------------------------------------------------------------ Media Reviews (Rotten Tomatoes + Wikidata)

  Future<ExternalMediaReviews> fetchMediaReviews(BaseItem item) async {
    final cacheKey = item.id.isNotEmpty ? item.id : '${item.name}_${item.productionYear}';
    if (_reviewsCache.containsKey(cacheKey)) {
      return _reviewsCache[cacheKey]!;
    }

    String? rtPath;
    int? wikiTomatometer;
    int? wikiMetacritic;

    final imdbId = item.providerIds['Imdb'] ?? item.providerIds['imdb'];
    final tmdbId = item.providerIds['Tmdb'] ?? item.providerIds['tmdb'];

    // 1. Query Wikidata for exact Rotten Tomatoes path & Metacritic score
    if ((imdbId != null && imdbId.isNotEmpty) || (tmdbId != null && tmdbId.isNotEmpty)) {
      try {
        final filterClause = (imdbId != null && imdbId.isNotEmpty)
            ? '?item wdt:P345 "$imdbId".'
            : (item.isSeries ? '?item wdt:P4983 "$tmdbId".' : '?item wdt:P4947 "$tmdbId".');
        final sparql = '''
SELECT ?rtId ?reviewScore ?scoreBy WHERE {
  $filterClause
  OPTIONAL { ?item wdt:P1258 ?rtId. }
  OPTIONAL {
    ?item p:P444 ?scoreStmt.
    ?scoreStmt ps:P444 ?reviewScore.
    OPTIONAL { ?scoreStmt pq:P459 ?method. ?method rdfs:label ?scoreBy FILTER(LANG(?scoreBy)="en") }
  }
} LIMIT 15
''';
        final res = await _dio.get(
          'https://query.wikidata.org/sparql',
          queryParameters: {'format': 'json', 'query': sparql},
          options: Options(headers: {'Accept': 'application/sparql-results+json'}),
        );
        final bindings = (res.data?['results']?['bindings'] as List?) ?? const [];
        for (final b in bindings) {
          final rt = b['rtId']?['value']?.toString();
          if (rt != null && rt.isNotEmpty) rtPath = rt;
          final scoreStr = b['reviewScore']?['value']?.toString() ?? '';
          final byStr = (b['scoreBy']?['value']?.toString() ?? '').toLowerCase();
          if (byStr.contains('tomatometer') && scoreStr.endsWith('%')) {
            wikiTomatometer = int.tryParse(scoreStr.replaceAll('%', '').trim());
          } else if (byStr.contains('metascore') && scoreStr.contains('/100')) {
            wikiMetacritic = int.tryParse(scoreStr.split('/').first.trim());
          }
        }
      } catch (_) {}
    }

    // 2. Build candidate Rotten Tomatoes paths
    final candidates = <String>[
      if (rtPath != null && rtPath.isNotEmpty) rtPath.startsWith('/') ? rtPath.substring(1) : rtPath,
    ];
    final slug = _toSlug(item.name, sep: '_');
    if (slug.isNotEmpty) {
      if (item.isSeries) {
        candidates.add('tv/$slug');
      } else {
        if (item.productionYear != null) {
          candidates.add('m/${slug}_${item.productionYear}');
        }
        candidates.add('m/$slug');
      }
    }

    // 3. Fetch Rotten Tomatoes page & extract scorecard, consensus, and reviews
    for (final path in candidates.toSet()) {
      try {
        final url = 'https://www.rottentomatoes.com/$path';
        final resp = await _dio.get<String>(
          url,
          options: Options(responseType: ResponseType.plain),
        );
        final html = resp.data;
        if (html == null || html.isEmpty) continue;

        final parsed = _parseRtMoviePage(
          html,
          url: url,
          fallbackTomatometer: item.criticRating?.round() ?? wikiTomatometer,
          metacriticScore: wikiMetacritic,
        );
        if (parsed.hasAnyScore || parsed.hasAnyReviews) {
          _reviewsCache[cacheKey] = parsed;
          return parsed;
        }
      } catch (_) {}
    }

    final fallback = ExternalMediaReviews(
      tomatometerScore: item.criticRating?.round() ?? wikiTomatometer,
      tomatometerPositive: (item.criticRating?.round() ?? wikiTomatometer ?? 60) >= 60,
      metacriticScore: wikiMetacritic,
    );
    _reviewsCache[cacheKey] = fallback;
    return fallback;
  }

  ExternalMediaReviews _parseRtMoviePage(
    String html, {
    required String url,
    int? fallbackTomatometer,
    int? metacriticScore,
  }) {
    int? tomatometer = fallbackTomatometer;
    bool tomatoCertified = false;
    bool tomatoPositive = (tomatometer ?? 60) >= 60;
    int? criticCount;
    String? criticAvg;

    int? audienceScore;
    bool audienceCertified = false;
    bool audiencePositive = true;
    String? audienceCount;
    String? audienceAvg;

    // 1. Parse <script id="media-scorecard-json">
    final scMatch = RegExp(
      r'<script[^>]*id="media-scorecard-json"[^>]*>([\s\S]*?)</script>',
      caseSensitive: false,
    ).firstMatch(html);
    if (scMatch != null) {
      try {
        final j = jsonDecode(scMatch.group(1)!.trim()) as Map<String, dynamic>;
        final critics = (j['criticsScore'] ?? j['overlay']?['criticsAll']) as Map?;
        if (critics != null) {
          tomatometer = int.tryParse('${critics['score'] ?? ''}') ?? tomatometer;
          tomatoCertified = critics['certified'] == true;
          final sent = '${critics['sentiment'] ?? ''}'.toUpperCase();
          tomatoPositive = sent.isEmpty ? (tomatometer ?? 60) >= 60 : sent == 'POSITIVE';
          criticCount = int.tryParse('${critics['reviewCount'] ?? critics['ratingCount'] ?? ''}');
          criticAvg = critics['averageRating']?.toString();
        }
        final aud = (j['audienceScore'] ?? j['overlay']?['audienceAll']) as Map?;
        if (aud != null) {
          audienceScore = int.tryParse('${aud['score'] ?? ''}');
          audienceCertified = aud['certified'] == true;
          final sent = '${aud['sentiment'] ?? ''}'.toUpperCase();
          audiencePositive = sent.isEmpty ? (audienceScore ?? 60) >= 60 : sent == 'POSITIVE';
          audienceCount = aud['bandedRatingCount']?.toString();
          audienceAvg = aud['averageRating']?.toString();
        }
      } catch (_) {}
    }

    // 2. Parse Critics Consensus
    String? consensus;
    final conMatch = RegExp(
      r'id="critics-consensus"[\s\S]*?<p[^>]*>([\s\S]*?)</p>',
      caseSensitive: false,
    ).firstMatch(html);
    if (conMatch != null) {
      final cleaned = _decodeHtmlEntities(conMatch.group(1)!);
      if (cleaned.isNotEmpty) consensus = cleaned;
    }

    // 3. Parse Critic Reviews (<review-card-critic>)
    final criticReviews = <ExternalReviewItem>[];
    final criticBlocks = RegExp(
      r'<review-card-critic([\s\S]*?)</review-card-critic>',
      caseSensitive: false,
    ).allMatches(html);
    for (final m in criticBlocks) {
      final block = m.group(1)!;
      final isTop = block.contains('top-publication');
      final nameMatch = RegExp(r'slot="name"[^>]*>([\s\S]*?)</rt-link>').firstMatch(block);
      final pubMatch = RegExp(r'slot="publication"[^>]*>([\s\S]*?)</rt-link>').firstMatch(block);
      final dateMatch = RegExp(r'slot="timestamp"[^>]*>([\s\S]*?)</span>').firstMatch(block);
      final quoteMatch = RegExp(r'slot="review"[^>]*>([\s\S]*?)</span>').firstMatch(block);
      final avatarMatch = RegExp(r'<avatar-icon[^>]*icon="([^"]+)"').firstMatch(block);
      final sentMatch = RegExp(r'sentiment="([^"]+)"').firstMatch(block);

      final quote = quoteMatch != null ? _decodeHtmlEntities(quoteMatch.group(1)!) : '';
      if (quote.isEmpty) continue;
      final author = nameMatch != null ? _decodeHtmlEntities(nameMatch.group(1)!) : 'Critic';
      final pub = pubMatch != null ? _decodeHtmlEntities(pubMatch.group(1)!) : null;
      final date = dateMatch != null ? _decodeHtmlEntities(dateMatch.group(1)!) : null;
      final avatar = avatarMatch?.group(1);
      final isPos = (sentMatch?.group(1) ?? 'POSITIVE').toUpperCase() != 'NEGATIVE';

      criticReviews.add(ExternalReviewItem(
        author: author,
        publication: pub,
        avatarUrl: (avatar != null && avatar.startsWith('http')) ? avatar : null,
        quote: quote,
        date: date,
        isCritic: true,
        isPositive: isPos,
        isTopCritic: isTop,
      ));
    }

    // 4. Parse Audience Reviews (<review-card-audience>)
    final audienceReviews = <ExternalReviewItem>[];
    final audBlocks = RegExp(
      r'<review-card-audience([\s\S]*?)</review-card-audience>',
      caseSensitive: false,
    ).allMatches(html);
    for (final m in audBlocks) {
      final block = m.group(1)!;
      final isVerified = block.contains('verified-review');
      final nameMatch = RegExp(r'slot="name"[^>]*>([\s\S]*?)</rt-link>').firstMatch(block);
      final dateMatch = RegExp(r'slot="timestamp"[^>]*>([\s\S]*?)</span>').firstMatch(block);
      final quoteMatch = RegExp(r'slot="content"[^>]*>([\s\S]*?)</span>').firstMatch(block);
      final scoreMatch = RegExp(r'<rating-stars-group[^>]*score="([^"]+)"').firstMatch(block);

      final quote = quoteMatch != null ? _decodeHtmlEntities(quoteMatch.group(1)!) : '';
      if (quote.isEmpty) continue;
      final author = nameMatch != null ? _decodeHtmlEntities(nameMatch.group(1)!) : 'Viewer';
      final date = dateMatch != null ? _decodeHtmlEntities(dateMatch.group(1)!) : null;
      final stars = double.tryParse(scoreMatch?.group(1) ?? '');

      audienceReviews.add(ExternalReviewItem(
        author: author.isEmpty ? 'Verified Viewer' : author,
        quote: quote,
        date: date,
        isCritic: false,
        isPositive: (stars ?? 4.0) >= 3.0,
        isVerifiedAudience: isVerified,
        starScore: stars,
      ));
    }

    return ExternalMediaReviews(
      tomatometerScore: tomatometer,
      tomatometerCertified: tomatoCertified,
      tomatometerPositive: tomatoPositive,
      criticReviewCount: criticCount,
      criticAverageRating: criticAvg,
      audienceScore: audienceScore,
      audienceCertified: audienceCertified,
      audiencePositive: audiencePositive,
      audienceRatingCount: audienceCount,
      audienceAverageRating: audienceAvg,
      metacriticScore: metacriticScore,
      criticsConsensus: consensus,
      rtUrl: url,
      criticReviews: criticReviews,
      audienceReviews: audienceReviews,
    );
  }

  // ------------------------------------------------------------------ Actor / Person Bio & Complete Filmography

  Future<ExternalPersonDetails> fetchPersonDetails({
    required String personId,
    required String personName,
    required List<BaseItem> rawServerItems,
    BaseItem? serverPersonItem,
  }) async {
    final cacheKey = '$personId:${rawServerItems.length}';
    if (_personCache.containsKey(cacheKey)) {
      return _personCache[cacheKey]!;
    }

    // 1. Deduplicate server items so duplicates like Avengers: Endgame / Age of Ultron never repeat
    final serverItems = deduplicateMediaItems(
      rawServerItems.where((i) => i.isMovie || i.isSeries).toList(),
    );

    // Map normalized title -> BaseItem on server for fast matching
    final serverByNormTitle = <String, BaseItem>{};
    for (final s in serverItems) {
      final norm = normalizeMediaTitle(s.name);
      if (norm.isNotEmpty) {
        serverByNormTitle.putIfAbsent(norm, () => s);
        if (s.productionYear != null) {
          serverByNormTitle['$norm:${s.productionYear}'] = s;
        }
      }
    }

    String? biography = serverPersonItem?.overview;
    DateTime? birthDate = serverPersonItem?.premiereDate;
    DateTime? deathDate = serverPersonItem?.endDate;
    String? birthPlace = serverPersonItem?.productionLocations.firstOrNull;
    String? country;
    String? imageUrl;
    String? rtCelebSlug;

    final imdbId = serverPersonItem?.providerIds['Imdb'] ?? serverPersonItem?.providerIds['imdb'];
    final tmdbId = serverPersonItem?.providerIds['Tmdb'] ?? serverPersonItem?.providerIds['tmdb'];

    // 2. Query Wikidata for accurate birthDate, deathDate, birthPlace, country, and RT slug
    try {
      String? lookupClause;
      if (imdbId != null && imdbId.isNotEmpty) {
        lookupClause = '?person wdt:P345 "$imdbId".';
      } else if (tmdbId != null && tmdbId.isNotEmpty) {
        lookupClause = '?person wdt:P4985 "$tmdbId".';
      }
      if (lookupClause != null) {
        final sparql = '''
SELECT ?birthDate ?deathDate ?birthPlaceLabel ?countryLabel ?rtId WHERE {
  $lookupClause
  OPTIONAL { ?person wdt:P569 ?birthDate. }
  OPTIONAL { ?person wdt:P570 ?deathDate. }
  OPTIONAL { ?person wdt:P19 ?birthPlace. }
  OPTIONAL { ?person wdt:P27 ?country. }
  OPTIONAL { ?person wdt:P1258 ?rtId. }
  SERVICE wikibase:label { bd:serviceParam wikibase:language "sv,en". }
} LIMIT 3
''';
        final res = await _dio.get(
          'https://query.wikidata.org/sparql',
          queryParameters: {'format': 'json', 'query': sparql},
          options: Options(headers: {'Accept': 'application/sparql-results+json'}),
        );
        final first = ((res.data?['results']?['bindings'] as List?) ?? const []).firstOrNull;
        if (first != null) {
          final bStr = first['birthDate']?['value']?.toString();
          if (bStr != null) birthDate ??= DateTime.tryParse(bStr);
          final dStr = first['deathDate']?['value']?.toString();
          if (dStr != null) deathDate ??= DateTime.tryParse(dStr);
          birthPlace ??= first['birthPlaceLabel']?['value']?.toString();
          country ??= first['countryLabel']?['value']?.toString();
          final rt = first['rtId']?['value']?.toString();
          if (rt != null && rt.isNotEmpty) rtCelebSlug = rt;
        }
      }
    } catch (_) {}

    // 3. Fetch Rotten Tomatoes Celebrity Page (Bio + Birthday + Birthplace + Complete Filmography)
    final slugHyphen = _toSlug(personName, sep: '-');
    final slugUnderscore = _toSlug(personName, sep: '_');
    final celebCandidates = <String>[
      if (rtCelebSlug != null && rtCelebSlug.isNotEmpty)
        rtCelebSlug.startsWith('/') ? rtCelebSlug.substring(1) : rtCelebSlug,
      if (slugHyphen.isNotEmpty) 'celebrity/$slugHyphen',
      if (slugUnderscore.isNotEmpty) 'celebrity/$slugUnderscore',
    ];

    final externalCredits = <ExternalCreditItem>[];
    final seenCreditKeys = <String>{};
    final matchedServerIds = <String>{};

    for (final path in celebCandidates.toSet()) {
      try {
        final resp = await _dio.get<String>(
          'https://www.rottentomatoes.com/$path',
          options: Options(responseType: ResponseType.plain),
        );
        final html = resp.data;
        if (html == null || html.isEmpty) continue;

        // Parse JSON-LD Person metadata
        final ldMatch = RegExp(
          r'<script type="application/ld\+json">\s*([\s\S]*?)\s*</script>',
          caseSensitive: false,
        ).firstMatch(html);
        if (ldMatch != null) {
          try {
            final ld = jsonDecode(ldMatch.group(1)!) as Map<String, dynamic>;
            final bDate = ld['birthDate']?.toString();
            if (bDate != null && bDate.isNotEmpty) {
              birthDate ??= DateTime.tryParse(bDate);
            }
            final bPlace = (ld['birthPlace'] as Map?)?['name']?.toString();
            if (bPlace != null && bPlace.isNotEmpty) {
              birthPlace ??= _decodeHtmlEntities(bPlace);
            }
          } catch (_) {}
        }

        // Parse Bio summary from HTML if needed
        if (biography == null || biography.trim().isEmpty) {
          final bioMatch = RegExp(
            r'data-qa="celebrity-bio-summary"[^>]*>([\s\S]*?)</',
            caseSensitive: false,
          ).firstMatch(html);
          if (bioMatch != null) {
            final cleaned = _decodeHtmlEntities(bioMatch.group(1)!);
            if (cleaned.isNotEmpty) biography = cleaned;
          }
        }

        // Parse Birthday & Birthplace fallback from HTML
        if (birthPlace == null || birthPlace.isEmpty) {
          final bpMatch = RegExp(
            r'data-qa="celebrity-bio-birthplace"[^>]*>[\s\S]*?</rt-text>([\s\S]*?)</p>',
            caseSensitive: false,
          ).firstMatch(html);
          if (bpMatch != null) {
            final cleaned = _decodeHtmlEntities(bpMatch.group(1)!);
            if (cleaned.isNotEmpty) birthPlace = cleaned;
          }
        }

        // Extract country from birthPlace if country is null (e.g. "Melbourne, Victoria, Australia" -> "Australia")
        if (country == null && birthPlace != null && birthPlace.contains(',')) {
          country = birthPlace.split(',').last.trim();
        }

        // Parse <script data-json="filmographyModule" type="application/json">
        final fmMatch = RegExp(
          r'<script data-json="filmographyModule" type="application/json">\s*([\s\S]*?)\s*</script>',
          caseSensitive: false,
        ).firstMatch(html);

        if (fmMatch != null) {
          final fmJson = jsonDecode(fmMatch.group(1)!) as Map<String, dynamic>;
          final pag = fmJson['paginatedData'] as Map<String, dynamic>?;
          if (pag != null) {
            final emsId = pag['celebrityEmsId']?.toString();
            final pageInfo = pag['pageInfo'] as Map?;
            final hasNext = pageInfo?['hasNextPage'] == true;
            final endCursor = pageInfo?['endCursor']?.toString();

            final allMovieRaw = <Map<String, dynamic>>[
              for (final e in (pag['media'] as List?) ?? const [])
                if (e is Map) Map<String, dynamic>.from(e),
            ];

            // Fetch page 2 of movies + page 1 of TV shows in parallel!
            if (emsId != null && emsId.isNotEmpty) {
              final futures = <Future<void>>[];
              if (hasNext && endCursor != null && endCursor.isNotEmpty) {
                futures.add(_dio
                    .get('https://www.rottentomatoes.com/cnapi/modules/filmography/$emsId/movie/newest',
                        queryParameters: {'after': endCursor})
                    .then((r) {
                  final list = (r.data is Map ? r.data['media'] : null) as List?;
                  if (list != null) {
                    for (final e in list) {
                      if (e is Map) allMovieRaw.add(Map<String, dynamic>.from(e));
                    }
                  }
                }).catchError((_) {}));
              }

              final allTvRaw = <Map<String, dynamic>>[];
              futures.add(_dio
                  .get('https://www.rottentomatoes.com/cnapi/modules/filmography/$emsId/tv/newest')
                  .then((r) {
                final list = (r.data is Map ? r.data['media'] : null) as List?;
                if (list != null) {
                  for (final e in list) {
                    if (e is Map) allTvRaw.add(Map<String, dynamic>.from(e));
                  }
                }
              }).catchError((_) {}));

              await Future.wait(futures);

              void addMediaList(List<Map<String, dynamic>> rawList, {required bool isSeries}) {
                for (final m in rawList) {
                  final title = _decodeHtmlEntities((m['title'] ?? '').toString());
                  if (title.isEmpty) continue;
                  final lowerTitle = title.toLowerCase();
                  if (lowerTitle.endsWith(': trailer') || lowerTitle.contains('trailer')) continue;

                  final norm = normalizeMediaTitle(title);
                  if (norm.isEmpty || seenCreditKeys.contains('${isSeries ? "tv" : "m"}:$norm')) {
                    continue;
                  }
                  seenCreditKeys.add('${isSeries ? "tv" : "m"}:$norm');

                  final yearsStr = (m['yearsFeatured'] ?? '').toString().trim();
                  final yrMatch = RegExp(r'(\d{4})').firstMatch(yearsStr);
                  final year = yrMatch != null ? int.tryParse(yrMatch.group(1)!) : null;

                  final charStr = m['celebCharacters'] != null
                      ? _decodeHtmlEntities(m['celebCharacters'].toString())
                      : null;
                  final credStr = m['celebCredits'] != null
                      ? _decodeHtmlEntities(m['celebCredits'].toString())
                      : null;

                  // Skip talk-show "Self" appearances on TV unless they are documentaries/series on server
                  final serverMatch = (year != null ? serverByNormTitle['$norm:$year'] : null) ??
                      serverByNormTitle[norm];
                  if (isSeries &&
                      serverMatch == null &&
                      credStr != null &&
                      credStr.toLowerCase() == 'self' &&
                      (lowerTitle.contains('show') || lowerTitle.contains('live') || lowerTitle.contains('tonight'))) {
                    continue;
                  }

                  if (serverMatch != null) {
                    matchedServerIds.add(serverMatch.id);
                  }

                  final tMap = m['tomatometerScore'] as Map?;
                  final aMap = m['audienceScore'] as Map?;
                  final tScore = tMap != null ? int.tryParse('${tMap['score'] ?? ''}') : null;
                  final tCert = tMap?['certified'] == true;
                  final aScore = aMap != null ? int.tryParse('${aMap['score'] ?? ''}') : null;

                  final poster = _upgradeFlixsterPoster(m['posterUrl']?.toString());
                  final rtUrl = m['titleUrl']?.toString();

                  // Determine if upcoming ("Kommer snart")
                  final isUpcoming = serverMatch == null &&
                      ((year != null && year >= 2026 && tScore == null && aScore == null) ||
                          (year != null && year > 2026) ||
                          yearsStr.toLowerCase().contains('tba') ||
                          yearsStr.isEmpty);

                  externalCredits.add(ExternalCreditItem(
                    title: title,
                    year: year,
                    yearsFeatured: yearsStr,
                    character: (charStr != null && charStr.isNotEmpty) ? charStr : null,
                    creditRole: (credStr != null && credStr.isNotEmpty) ? credStr : null,
                    posterUrl: poster,
                    rtPath: rtUrl,
                    tomatometerScore: tScore,
                    tomatometerCertified: tCert,
                    audienceScore: aScore,
                    isSeries: isSeries,
                    isUpcoming: isUpcoming,
                    serverItem: serverMatch,
                  ));
                }
              }

              addMediaList(allMovieRaw, isSeries: false);
              addMediaList(allTvRaw, isSeries: true);
            }
          }
        }
        if (externalCredits.isNotEmpty || (biography != null && biography.isNotEmpty)) {
          break;
        }
      } catch (_) {}
    }

    // 4. Ensure EVERY deduplicated item on the user's Jellyfin server is present in allCredits!
    for (final s in serverItems) {
      if (!matchedServerIds.contains(s.id)) {
        final norm = normalizeMediaTitle(s.name);
        if (seenCreditKeys.contains('${s.isSeries ? "tv" : "m"}:$norm')) continue;
        seenCreditKeys.add('${s.isSeries ? "tv" : "m"}:$norm');

        final personRole = s.people.where((p) => p.id == personId || p.name == personName).firstOrNull?.role;
        externalCredits.insert(
          0,
          ExternalCreditItem(
            title: s.name,
            year: s.productionYear,
            yearsFeatured: s.productionYear?.toString() ?? '',
            character: personRole,
            tomatometerScore: s.criticRating?.round(),
            isSeries: s.isSeries,
            isUpcoming: false,
            serverItem: s,
          ),
        );
      }
    }

    // Sort credits: Upcoming first when viewing upcoming, otherwise newest year first
    externalCredits.sort((a, b) {
      final ya = a.year ?? (a.isUpcoming ? 2027 : 0);
      final yb = b.year ?? (b.isUpcoming ? 2027 : 0);
      return yb.compareTo(ya);
    });

    final result = ExternalPersonDetails(
      id: personId,
      name: personName,
      biography: biography,
      birthDate: birthDate,
      deathDate: deathDate,
      birthPlace: birthPlace,
      country: country,
      imageUrl: imageUrl,
      allCredits: externalCredits,
      serverItems: serverItems,
    );
    _personCache[cacheKey] = result;
    return result;
  }

  Future<ExternalTitleSynopsis?> fetchExternalTitleSynopsis(ExternalCreditItem credit) async {
    final path = credit.rtPath;
    if (path == null || path.isEmpty) return null;
    if (_synopsisCache.containsKey(path)) return _synopsisCache[path];
    try {
      final cleanPath = path.startsWith('/') ? path.substring(1) : path;
      final resp = await _dio.get<String>(
        'https://www.rottentomatoes.com/$cleanPath',
        options: Options(responseType: ResponseType.plain),
      );
      final html = resp.data;
      if (html == null || html.isEmpty) return null;

      String? description;
      final scMatch = RegExp(
        r'<script[^>]*id="media-scorecard-json"[^>]*>([\s\S]*?)</script>',
        caseSensitive: false,
      ).firstMatch(html);
      if (scMatch != null) {
        try {
          final j = jsonDecode(scMatch.group(1)!.trim()) as Map<String, dynamic>;
          description = j['description']?.toString();
        } catch (_) {}
      }

      String? consensus;
      final conMatch = RegExp(
        r'id="critics-consensus"[\s\S]*?<p[^>]*>([\s\S]*?)</p>',
        caseSensitive: false,
      ).firstMatch(html);
      if (conMatch != null) {
        consensus = _decodeHtmlEntities(conMatch.group(1)!);
      }

      final syn = ExternalTitleSynopsis(
        title: credit.title,
        description: description != null ? _decodeHtmlEntities(description) : null,
        consensus: consensus,
        tomatometer: credit.tomatometerScore,
        audienceScore: credit.audienceScore,
        posterUrl: credit.posterUrl,
      );
      _synopsisCache[path] = syn;
      return syn;
    } catch (_) {
      return null;
    }
  }
}

final externalMetadataServiceProvider = Provider<ExternalMetadataService>(
  (ref) => ExternalMetadataService(),
);

final mediaReviewsProvider = FutureProvider.autoDispose.family<ExternalMediaReviews, BaseItem>((ref, item) {
  return ref.watch(externalMetadataServiceProvider).fetchMediaReviews(item);
});

final personDetailsProvider = FutureProvider.autoDispose.family<ExternalPersonDetails, (String, String)>((ref, arg) async {
  final (personId, personName) = arg;
  final api = ref.watch(apiProvider);
  BaseItem? personItem;
  try {
    personItem = await api.item(personId);
  } catch (_) {}
  final serverRes = await api
      .items(
        personIds: personId,
        includeItemTypes: 'Movie,Series',
        sortBy: 'PremiereDate,SortName',
        sortOrder: 'Descending',
        limit: 200,
      )
      .catchError((_) => ItemsResult(const [], 0));

  return ref.watch(externalMetadataServiceProvider).fetchPersonDetails(
        personId: personId,
        personName: personItem?.name.isNotEmpty == true ? personItem!.name : personName,
        rawServerItems: serverRes.items,
        serverPersonItem: personItem,
      );
});
