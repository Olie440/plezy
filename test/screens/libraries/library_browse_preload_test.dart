import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/library_filter_result.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/media_sort.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/screens/libraries/library_browse_grouping.dart';
import 'package:plezy/screens/libraries/library_browse_preload.dart';
import 'package:plezy/utils/media_server_http_client.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

const _movies = MediaLibrary(
  id: 'movies',
  backend: MediaBackend.plex,
  title: 'Movies',
  kind: MediaKind.movie,
  serverId: 'server',
);
const _shows = MediaLibrary(
  id: 'shows',
  backend: MediaBackend.plex,
  title: 'Shows',
  kind: MediaKind.show,
  serverId: 'server',
);

/// Counts every fetch Browse's preload makes; [itemsPerPage] items per page,
/// out of [total] in the library.
class _CountingClient implements MediaServerClient {
  _CountingClient({this.itemsPerPage = 3, this.total = 3});

  final int itemsPerPage;
  final int total;
  final pageRequests = <String>[];
  var sortRequests = 0;
  var filterRequests = 0;
  Completer<void>? gate;

  @override
  final serverId = ServerId('server');

  @override
  String get serverName => 'Server';

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;

  @override
  Future<List<MediaSort>> fetchSortOptions(String libraryId, {String? libraryType}) async {
    sortRequests++;
    return const [];
  }

  @override
  Future<LibraryFilterResult> fetchLibraryFiltersWithValues(String libraryId, {MediaKind? libraryKind}) async {
    filterRequests++;
    return LibraryFilterResult.empty;
  }

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    pageRequests.add(libraryId);
    await gate?.future;
    return LibraryPage<MediaItem>(
      items: [for (var i = 0; i < itemsPerPage; i++) testMediaItem(id: '$libraryId-$i', serverId: 'server')],
      totalCount: total,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LibraryQuery _firstPageQuery(MediaLibrary library, {int limit = LibraryBrowsePreload.preloadPageSize}) =>
    browseLibraryQuery(
      library: library,
      grouping: normalizeLibraryBrowseGrouping(library, null, canGroupByFolders: false),
      clauses: const [],
      offset: 0,
      limit: limit,
    );

void main() {
  final preload = LibraryBrowsePreload.instance;

  setUp(() {
    resetSharedPreferencesForTest();
    preload.clear();
  });

  Future<bool> run(_CountingClient client, List<MediaLibrary> libraries, {int epoch = 0, bool Function()? stop}) =>
      preload.preload(
        [for (final library in libraries) (library: library, client: client, canGroupByFolders: false)],
        epochOf: (_) => epoch,
        shouldStop: stop,
      );

  test('fetches each library once, then keeps fresh copies', () async {
    final client = _CountingClient();

    expect(await run(client, [_movies, _shows]), isTrue);
    expect(client.pageRequests, ['movies', 'shows']);
    expect(client.sortRequests, 2);
    expect(client.filterRequests, 2);

    expect(await run(client, [_movies, _shows]), isTrue);
    expect(client.pageRequests, ['movies', 'shows'], reason: 'fresh copies are not fetched again');
    expect(client.sortRequests, 2);
  });

  test('serves the first page Browse asks for from the same epoch', () async {
    final client = _CountingClient(itemsPerPage: 3, total: 500);
    await run(client, [_movies], epoch: 4);

    final page = preload.cachedFirstPage(client, _movies, _firstPageQuery(_movies, limit: 2), size: 2, epoch: 4);
    expect(page?.items.map((item) => item.id), ['movies-0', 'movies-1']);

    expect(
      preload.cachedFirstPage(client, _movies, _firstPageQuery(_movies), size: 2, epoch: 5),
      isNull,
      reason: 'a push since the fetch retires the copy',
    );
    expect(
      preload.cachedFirstPage(client, _movies, _firstPageQuery(_movies), size: 400, epoch: 4),
      isNull,
      reason: 'the copy holds fewer items than asked for, of a larger library',
    );
    expect(
      preload.cachedFirstPage(_CountingClient(), _movies, _firstPageQuery(_movies), size: 2, epoch: 4),
      isNull,
      reason: 'copies belong to the client that fetched them',
    );
  });

  test('a copy of a whole library serves any size', () async {
    final client = _CountingClient(itemsPerPage: 3, total: 3);
    await run(client, [_movies]);

    final page = preload.cachedFirstPage(client, _movies, _firstPageQuery(_movies), size: 1000, epoch: 0);
    expect(page?.items, hasLength(3));
  });

  test('invalidate drops one library, and only that library', () async {
    final client = _CountingClient();
    await run(client, [_movies, _shows]);

    preload.invalidate(_movies);
    expect(preload.cachedFirstPage(client, _movies, _firstPageQuery(_movies), size: 3, epoch: 0), isNull);
    expect(preload.cachedFirstPage(client, _shows, _firstPageQuery(_shows), size: 3, epoch: 0), isNotNull);

    await run(client, [_movies, _shows]);
    expect(client.pageRequests, ['movies', 'shows', 'movies']);
    expect(client.sortRequests, 3, reason: 'its sorts are fetched again too');
  });

  test('dropFirstPages keeps sorts and filters', () async {
    final client = _CountingClient();
    await run(client, [_movies]);

    preload.dropFirstPages((key) => key == _movies.globalKey);
    expect(preload.cachedFirstPage(client, _movies, _firstPageQuery(_movies), size: 3, epoch: 0), isNull);

    await run(client, [_movies]);
    expect(client.pageRequests, ['movies', 'movies']);
    expect(client.sortRequests, 1);
    expect(client.filterRequests, 1);
  });

  test('stops before the next library when asked, and reports it', () async {
    final client = _CountingClient();
    var stop = false;
    client.gate = Completer<void>();

    final result = run(client, [_movies, _shows], stop: () => stop);
    await pumpEventQueue();
    expect(client.pageRequests, ['movies']);

    stop = true;
    client.gate!.complete();
    expect(await result, isFalse);
    expect(client.pageRequests, ['movies']);

    stop = false;
    expect(await run(client, [_movies, _shows]), isTrue);
    expect(client.pageRequests, ['movies', 'shows'], reason: 'the next run picks up where it stopped');
  });

  test('a call while one runs is dropped and reports it', () async {
    final client = _CountingClient()..gate = Completer<void>();

    final first = run(client, [_movies]);
    expect(await run(client, [_shows]), isFalse);

    client.gate!.complete();
    expect(await first, isTrue);
    expect(client.pageRequests, ['movies']);
  });
}
