import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_rating.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/widgets/tv_spotlight_scaffold.dart';
import '../test_helpers/media_items.dart';
import '../test_helpers/prefs.dart';

MediaItem _item(String id) => testMediaItem(id: id, backend: MediaBackend.plex, kind: MediaKind.movie, title: id);

const _imdb = MediaRatingSource(source: 'imdb', value: 8.7);
const _rottenTomatoes = MediaRatingSource(source: 'rottentomatoes', value: 9.1);

MediaItem _show() => testMediaItem(
  id: 'show-1',
  kind: MediaKind.show,
  title: 'The Show',
  summary: 'What the show is about.',
  year: 2019,
  contentRating: 'TV-14',
  clearLogoPath: '/logo/show.png',
  artPath: '/art/show.jpg',
  genres: const ['Drama'],
  serverId: 'server-1',
).copyWith(ratings: const [_imdb, _rottenTomatoes]);

MediaItem _season({String id = 'season-2', String? summary}) => testMediaItem(
  id: id,
  kind: MediaKind.season,
  title: 'Season 2',
  parentId: 'show-1',
  parentTitle: 'The Show',
  summary: summary,
  serverId: 'server-1',
);

class _ShowClient implements MediaServerClient {
  _ShowClient(this.show);

  final MediaItem show;
  final fetched = <String>[];

  @override
  Future<MediaItem?> fetchItem(String id) async {
    fetched.add(id);
    return id == show.id ? show : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaHub _hub(String id, List<MediaItem> items) =>
    MediaHub(id: id, title: id, type: 'movie', size: items.length, items: items);

void main() {
  test('spotlight controller cancels an intermediate debounced selection', () async {
    final first = _item('first');
    final second = _item('second');
    final controller = TvSpotlightController(settleDelay: const Duration(milliseconds: 10));
    addTearDown(controller.dispose);
    controller.value = first;

    controller.select(second);
    controller.select(first);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(controller.value, same(first));
  });

  test('spotlight controller resolves valid selection or first hub item', () {
    final first = _item('first');
    final second = _item('second');
    final controller = TvSpotlightController(settleDelay: Duration.zero);
    addTearDown(controller.dispose);
    final hubs = [
      _hub('one', [first]),
      _hub('two', [second]),
    ];

    expect(controller.resolve(hubs), same(first));
    controller.select(second);
    expect(controller.resolve(hubs), same(second));

    controller.value = _item('removed');
    expect(controller.resolve(hubs), same(first));
  });

  test('spotlight controller resolves the latest item instance for a retained selection', () {
    final stale = _item('same');
    final refreshed = testMediaItem(id: 'same', backend: MediaBackend.plex, kind: MediaKind.movie, title: 'Updated');
    final controller = TvSpotlightController(settleDelay: Duration.zero);
    addTearDown(controller.dispose);
    controller.value = stale;

    expect(
      controller.resolve([
        _hub('one', [refreshed]),
      ]),
      same(refreshed),
    );
  });

  group('season series fallback', () {
    test('fills what the season lacks from its show, scores included', () {
      final filled = withSeriesFallback(_season(), _show());

      expect(filled.summary, 'What the show is about.');
      expect(filled.year, 2019);
      expect(filled.contentRating, 'TV-14');
      expect(filled.clearLogoPath, '/logo/show.png');
      expect(filled.artPath, '/art/show.jpg');
      expect(filled.genres, ['Drama']);
      expect(filled.ratings, [_imdb, _rottenTomatoes]);
      expect(filled.globalKey, _season().globalKey, reason: 'still the season');
    });

    test("keeps the season's own details", () {
      final season = _season(summary: 'Season two.').copyWith(year: 2021, ratings: const [_imdb]);
      final filled = withSeriesFallback(season, _show());

      expect(filled.summary, 'Season two.');
      expect(filled.year, 2021);
      expect(filled.ratings, [_imdb]);
    });

    test('leaves other kinds alone', () {
      final movie = _item('movie');
      expect(withSeriesFallback(movie, _show()), same(movie));
    });

    testWidgets('spotlight shows the show description for a bare season, fetching it once', (tester) async {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      LocaleSettings.setLocaleSync(AppLocale.en);
      await SettingsService.getInstance();
      debugClearSeriesFallbackCache();
      addTearDown(debugClearSeriesFallbackCache);
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // No artwork, so the backdrop never asks the fake client for image URLs.
      final client = _ShowClient(_show().copyWith(artPath: null, clearLogoPath: null));
      final spotlight = ValueNotifier<MediaItem?>(_season());
      addTearDown(spotlight.dispose);
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: TvSpotlightScaffold(
              hubs: const [],
              spotlightListenable: spotlight,
              resolveSpotlight: () => spotlight.value,
              resolveClient: (_) => client,
              foreground: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('What the show is about.'), findsOneWidget);

      // A sibling season of the same show reuses the cached show.
      spotlight.value = _season(id: 'season-3');
      await tester.pump();
      // Twice: the info cross-fade starts a frame after the artwork reports.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('What the show is about.'), findsOneWidget);
      expect(client.fetched, ['show-1']);

      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
