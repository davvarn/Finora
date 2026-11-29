import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jelly_enhanced/core/jellyfin_client.dart';
import 'package:jelly_enhanced/core/localization.dart';
import 'package:jelly_enhanced/core/models.dart';
import 'package:jelly_enhanced/core/track_selection.dart';

void main() {
  group('Server offline detection & sanitized error messages', () {
    test('detects Dio connectionError type as offline', () {
      final dioErr = DioException(
        requestOptions: RequestOptions(path: '/Items'),
        type: DioExceptionType.connectionError,
        message: 'The connection errored: This indicates an error which most likely cannot be solved by the library.',
      );

      expect(isServerOffline(dioErr), isTrue);
      expect(serverErrorMessage(dioErr), contains('offline or unreachable'));
    });

    test('detects raw string connection error as offline', () {
      const errStr =
          'DioException [connection error]: The connection errored: This indicates an error which most likely cannot be solved by the library.';

      expect(isServerOffline(errStr), isTrue);
      expect(serverErrorMessage(errStr), contains('offline or unreachable'));
    });

    test('handles standard timeout types', () {
      final timeoutErr = DioException(
        requestOptions: RequestOptions(path: '/System/Info'),
        type: DioExceptionType.connectionTimeout,
      );

      expect(isServerOffline(timeoutErr), isTrue);
      expect(serverErrorMessage(timeoutErr), contains('offline or unreachable'));
    });

    test('handles 502/503 bad gateway / unavailable as offline', () {
      final badGateway = DioException(
        requestOptions: RequestOptions(path: '/'),
        response: Response(
          requestOptions: RequestOptions(path: '/'),
          statusCode: 503,
        ),
      );

      expect(isServerOffline(badGateway), isTrue);
    });
  });

  group('Media Language & Track Selection', () {
    test('finds media language by 2-letter, 3-letter, English name and native name', () {
      final sv1 = findMediaLanguage('sv');
      expect(sv1?.code, 'swe');
      expect(sv1?.name, 'Swedish');
      expect(sv1?.nativeName, 'Svenska');

      final sv2 = findMediaLanguage('swe');
      expect(sv2?.code, 'swe');

      final sv3 = findMediaLanguage('Swedish');
      expect(sv3?.code, 'swe');

      final sv4 = findMediaLanguage('Svenska');
      expect(sv4?.code, 'swe');

      final en = findMediaLanguage('en');
      expect(en?.code, 'eng');

      final ja = findMediaLanguage('ja');
      expect(ja?.code, 'jpn');
    });

    test('mediaLanguageDisplayName formats correctly', () {
      expect(mediaLanguageDisplayName('sv'), 'Swedish (Svenska)');
      expect(mediaLanguageDisplayName('swe'), 'Swedish (Svenska)');
      expect(mediaLanguageDisplayName('en'), 'English');
      expect(mediaLanguageDisplayName(''), 'Not set (Any)');
      expect(mediaLanguageDisplayName(null, emptyLabel: 'Original'), 'Original');
    });

    test('normLang maps codes and full names consistently', () {
      expect(normLang('sv'), 'swe');
      expect(normLang('swe'), 'swe');
      expect(normLang('Swedish'), 'swe');
      expect(normLang('Svenska'), 'swe');

      expect(normLang('en'), 'eng');
      expect(normLang('eng'), 'eng');
      expect(normLang('English'), 'eng');

      expect(normLang('es'), 'spa');
      expect(normLang('spa'), 'spa');
      expect(normLang('Spanish'), 'spa');

      expect(normLang('ja'), 'jpn');
      expect(normLang('jpn'), 'jpn');
      expect(normLang('Japanese'), 'jpn');
    });

    test('langMatches matches regardless of 2-letter, 3-letter or name', () {
      expect(langMatches('sv', 'swe'), isTrue);
      expect(langMatches('Swedish', 'swe'), isTrue);
      expect(langMatches('sv', 'Swedish'), isTrue);
      expect(langMatches('en', 'eng'), isTrue);
      expect(langMatches('en', 'swe'), isFalse);
    });
  });

  group('Chapter & Timeline Preview', () {
    test('BaseItem parses chapters correctly', () {
      final item = BaseItem({
        'Id': 'item123',
        'Name': 'Action Movie',
        'Chapters': [
          {'Name': 'Prologue', 'StartPositionTicks': 0, 'ImageTag': 'img0'},
          {'Name': 'Chapter 1: The Chase', 'StartPositionTicks': 3000000000, 'ImageTag': 'img1'},
          {'Name': 'Chapter 2: The Hideout', 'StartPositionTicks': 6000000000, 'ImageTag': null},
        ],
      });

      expect(item.chapters.length, 3);
      expect(item.chapters[0].name, 'Prologue');
      expect(item.chapters[0].startPosition, Duration.zero);
      expect(item.chapters[0].imageTag, 'img0');

      expect(item.chapters[1].name, 'Chapter 1: The Chase');
      expect(item.chapters[1].startPosition, const Duration(seconds: 300));
      expect(item.chapters[1].imageTag, 'img1');

      expect(item.chapters[2].name, 'Chapter 2: The Hideout');
      expect(item.chapters[2].imageTag, isNull);
    });
  });

  group('Swedish Translations and Interleaved Hero', () {
    test('all critical UI keys exist and are translated to Swedish', () {
      final sv = appTranslations['sv']!;
      final en = appTranslations['en']!;

      const requiredKeys = [
        'latest_added',
        'season',
        'seasons',
        'new_season',
        'new_movie',
        'top_10',
        'filter_all',
        'filter_movies',
        'filter_shows',
        'favorites',
        'play',
        'resume',
        'more_info',
        'from_start',
        'trailer',
        'subtitles',
        'audio',
        'sort_by',
        'sort_and_order',
        'no_items_found',
        'previous_page',
        'next_page',
        'search_hint',
        'no_search_results',
        'syncplay_join',
        'syncplay_leave',
        'syncplay_in_party',
      ];

      for (final key in requiredKeys) {
        expect(en.containsKey(key), isTrue, reason: 'en missing $key');
        expect(sv.containsKey(key), isTrue, reason: 'sv missing $key');
        expect(sv[key], isNotEmpty, reason: 'sv empty $key');
      }

      // New categories and random pick keys
      const newKeys = [
        'filter_genres',
        'random_pick',
        'random_pick_prompt',
        'random_movie',
        'random_series',
        'random_any',
        'finding_random',
        'all_categories',
        'select_category',
      ];
      for (final key in newKeys) {
        expect(en.containsKey(key), isTrue, reason: 'en missing $key');
        expect(sv.containsKey(key), isTrue, reason: 'sv missing $key');
        expect(sv[key], isNotEmpty, reason: 'sv empty $key');
      }

      expect(sv['season'], 'Säsong');
      expect(sv['seasons'], 'Säsonger');
      expect(sv['latest_added'], 'Senast tillagda');
      expect(sv['new_season'], 'Ny säsong');
      expect(sv['new_movie'], 'Ny film');
      expect(sv['top_10'], 'Topp 10');
      expect(sv['resume'], 'Fortsätt');
      expect(sv['from_start'], 'Från början');
      expect(sv['filter_genres'], 'Kategorier');
      expect(sv['random_pick'], 'Överraska mig');
    });

    test('filters items accurately by genre and category', () {
      final items = [
        BaseItem({'Id': '1', 'Name': 'Die Hard', 'Type': 'Movie', 'Genres': ['Action', 'Thriller']}),
        BaseItem({'Id': '2', 'Name': 'The Office', 'Type': 'Series', 'Genres': ['Comedy']}),
        BaseItem({'Id': '3', 'Name': 'Brooklyn 99', 'Type': 'Series', 'Genres': ['Action', 'Comedy']}),
        BaseItem({'Id': '4', 'Name': 'Superbad', 'Type': 'Movie', 'Genres': ['Comedy']}),
      ];

      // Filter by genre Comedy
      final comedy = items.where((i) => i.genres.any((g) => g.toLowerCase() == 'comedy')).toList();
      expect(comedy.length, 3);
      expect(comedy.map((i) => i.name), containsAll(['The Office', 'Brooklyn 99', 'Superbad']));

      // Filter by genre Action AND type Movie
      final actionMovies = items.where((i) => i.isMovie && i.genres.any((g) => g.toLowerCase() == 'action')).toList();
      expect(actionMovies.length, 1);
      expect(actionMovies.first.name, 'Die Hard');

      // Filter by genre Action AND type Series
      final actionSeries = items.where((i) => i.isSeries && i.genres.any((g) => g.toLowerCase() == 'action')).toList();
      expect(actionSeries.length, 1);
      expect(actionSeries.first.name, 'Brooklyn 99');
    });

    test('interleaves movies and series alternating', () {
      final movies = [
        BaseItem({'Id': 'm1', 'Name': 'Movie 1', 'Type': 'Movie'}),
        BaseItem({'Id': 'm2', 'Name': 'Movie 2', 'Type': 'Movie'}),
      ];
      final series = [
        BaseItem({'Id': 's1', 'Name': 'Series 1', 'Type': 'Series'}),
        BaseItem({'Id': 's2', 'Name': 'Series 2', 'Type': 'Series'}),
      ];

      final interleaved = <BaseItem>[];
      final maxLen = movies.length > series.length ? movies.length : series.length;
      for (var i = 0; i < maxLen; i++) {
        if (i < movies.length) interleaved.add(movies[i]);
        if (i < series.length) interleaved.add(series[i]);
      }

      expect(interleaved.length, 4);
      expect(interleaved[0].id, 'm1');
      expect(interleaved[1].id, 's1');
      expect(interleaved[2].id, 'm2');
      expect(interleaved[3].id, 's2');
      expect(interleaved[0].isMovie, isTrue);
      expect(interleaved[1].isSeries, isTrue);
    });

    test('verifies stats_for_nerds localization in English and Swedish', () {
      expect(trCode('sv', 'stats_for_nerds'), 'Statistik för nördar');
      expect(trCode('en', 'stats_for_nerds'), 'Stats for Nerds');
      expect(trCode('sv', 'stats_overlay'), contains('Visa teknisk info'));
    });

    test('verifies MediaStream and MediaSource technical property parsing for Stats for Nerds', () {
      final src = MediaSource.fromJson({
        'Id': 'src1',
        'Container': 'mkv',
        'Bitrate': 18500000,
        'MediaStreams': [
          {
            'Index': 0,
            'Type': 'Video',
            'Codec': 'hevc',
            'Profile': 'Main 10',
            'Width': 3840,
            'Height': 2160,
            'VideoRange': 'HDR10',
            'BitDepth': 10,
            'AverageFrameRate': '23.976',
            'BitRate': 18000000,
            'AspectRatio': '16:9',
          },
          {
            'Index': 1,
            'Type': 'Audio',
            'Codec': 'eac3',
            'Channels': 6,
            'ChannelLayout': '5.1',
            'SampleRate': 48000,
            'BitRate': 640000,
          },
        ],
      });

      expect(src.width, 3840);
      expect(src.height, 2160);
      expect(src.resolutionLabel, '4K HDR10');
      expect(src.videoStreams.length, 1);
      expect(src.videoStreams.first.codec, 'hevc');
      expect(src.videoStreams.first.profile, 'Main 10');
      expect(src.videoStreams.first.bitDepth, 10);
      expect(src.videoStreams.first.averageFrameRate, '23.976');
      expect(src.audioStreams.first.channelLayout, '5.1');
      expect(src.audioStreams.first.sampleRate, 48000);
      expect(src.audioStreams.first.bitRate, 640000);
    });
  });
}
