import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../media/library_filter_result.dart';
import '../../media/library_query.dart';
import '../../media/media_item.dart';
import '../../media/media_kind.dart';
import '../../media/media_library.dart';
import '../../media/media_server_client.dart';
import '../../media/media_sort.dart';
import '../../services/library_query_translator.dart';
import '../../services/plex_constants.dart';
import '../../services/storage_service.dart';
import '../../utils/app_logger.dart';
import 'library_browse_grouping.dart';

/// Plex metadata type id for a Browse grouping, or '' for groupings that
/// list the library's own type.
String browseGroupingTypeId(String grouping) => switch (grouping) {
  browseGroupingMovies => '1',
  browseGroupingShows => '2',
  browseGroupingSeasons => '3',
  browseGroupingEpisodes => '4',
  browseGroupingArtists => '8',
  browseGroupingAlbums => '9',
  browseGroupingTracks => '10',
  _ => '',
};

/// `libraryType` for sort-option fetches. Plex music sections serve a
/// distinct sort list per type (`?type=9|10` for albums/tracks), so the
/// grouping picks the type; every other grouping shares the library's list.
String browseSortOptionsLibraryType(MediaLibrary library, String grouping) => switch (grouping) {
  browseGroupingAlbums => MediaKind.album.id,
  browseGroupingTracks => MediaKind.track.id,
  _ => library.kind.id,
};

/// The query Browse sends for [library] with this selection. The Browse tab
/// and [LibraryBrowsePreload] both build their queries here, so a preloaded
/// first page is exactly the one the tab asks for.
LibraryQuery browseLibraryQuery({
  required MediaLibrary library,
  required String grouping,
  required List<LibraryFilter> clauses,
  String? sortParam,
  String? alphaPrefix,
  required int offset,
  required int limit,
}) {
  String? typeParam;
  if (grouping != browseGroupingAll && grouping != browseGroupingFolders) {
    final typeId = browseGroupingTypeId(grouping);
    typeParam = typeId.isEmpty ? null : typeId;
  } else if (grouping == browseGroupingAll && library.isShared) {
    // Shared libraries: video content only (exclude library section entries).
    typeParam = PlexMetadataType.videoCsv;
  }
  final baseQuery = libraryQueryFromSelection(
    clauses: clauses,
    libraryKind: typeParam != null ? null : library.kind,
    typeParam: typeParam,
    sortParam: sortParam,
    alphaPrefix: alphaPrefix,
    offset: offset,
    limit: limit,
  );
  return (baseQuery.kind == null || baseQuery.kind == MediaKind.folder) &&
          baseQuery.includeKinds.isEmpty &&
          grouping == browseGroupingAll &&
          library.defaultBrowseKinds.isNotEmpty
      ? baseQuery.copyWith(includeKinds: library.defaultBrowseKinds)
      : baseQuery;
}

/// The sort Browse restores for a library from its saved choice, matched
/// against the sorts the server offers. Null when nothing saved matches.
({MediaSort? sort, bool descending}) restoredBrowseSort(Map<String, dynamic>? savedSort, List<MediaSort> sorts) {
  final sortKey = savedSort?['key'] as String?;
  final sort = sortKey == null ? null : sorts.where((s) => s.key == sortKey).firstOrNull;
  if (sort == null) return (sort: null, descending: false);
  return (sort: sort, descending: (savedSort!['descending'] as bool?) ?? false);
}

class _Entry<T> {
  _Entry(this.value, this.limit, this.epoch) : at = DateTime.now();
  final T value;
  final int limit;
  final int epoch;
  final DateTime at;
}

/// In-memory copies of what Browse fetches before it can show a library: its
/// sort options, its filters and its first page. Picking a library whose
/// copies are here shows its grid in the same frame, with no placeholder grid
/// and no wait on the server.
///
/// Filled by [preload] for every visible library in the background, and by
/// each Browse load for the next visit. Kept current by events rather than a
/// short expiry: a server push about a library drops its copies
/// ([invalidate]), a watch-state change drops its first page
/// ([dropFirstPages]), and a first page is also tied to the library's content
/// epoch, so a push that lands mid-fetch never leaves a stale copy. A manual
/// refresh drops the library's copies too. [ttl] is only the safety net for
/// changes nothing reports (watch state set on another device).
class LibraryBrowsePreload {
  LibraryBrowsePreload._();
  static final instance = LibraryBrowsePreload._();

  /// The oldest copy Browse will show.
  static const ttl = Duration(hours: 2);

  /// Copies older than this are fetched again by the next [preload]; the
  /// hourly preload keeps every copy younger than [ttl].
  static const refreshAge = Duration(minutes: 50);

  /// First-page size the preloader asks for: at least what Browse's first
  /// fetch takes on a TV screen, so the copy covers it.
  static const preloadPageSize = 200;

  /// How many libraries (in rail order) the background preload covers.
  static const maxLibraries = 5;
  static const mediaBrowserPreloadPageSize = 72;

  final _sorts = <String, _Entry<List<MediaSort>>>{};
  final _filters = <String, _Entry<LibraryFilterResult>>{};
  final _pages = <String, _Entry<LibraryPage<MediaItem>>>{};
  Future<bool>? _running;

  static String _clientKey(MediaServerClient client, MediaLibrary library) =>
      '${identityHashCode(client)}|${library.globalKey}';

  static bool _fresh(_Entry<Object?>? entry, [Duration maxAge = ttl]) =>
      entry != null && DateTime.now().difference(entry.at) < maxAge;

  /// Drop every copy for [library], so the next Browse load fetches it anew.
  void invalidate(MediaLibrary library) {
    bool matches(String key) => key.split('|').elementAtOrNull(1) == library.globalKey;
    _sorts.removeWhere((key, _) => matches(key));
    _filters.removeWhere((key, _) => matches(key));
    _pages.removeWhere((key, _) => matches(key));
  }

  /// Drop the first pages of every library whose global key passes [test]
  /// (watch state changed: the pages carry watched marks and progress),
  /// keeping its sorts and filters.
  void dropFirstPages(bool Function(String libraryGlobalKey) test) {
    _pages.removeWhere((key, _) => test(key.split('|').elementAtOrNull(1) ?? ''));
  }

  @visibleForTesting
  void clear() {
    _sorts.clear();
    _filters.clear();
    _pages.clear();
  }

  Future<List<MediaSort>> sortOptions(
    MediaServerClient client,
    MediaLibrary library,
    String libraryType, {
    Duration maxAge = ttl,
  }) async {
    final key = '${_clientKey(client, library)}|$libraryType';
    final cached = _sorts[key];
    if (_fresh(cached, maxAge)) return cached!.value;
    final sorts = await client.fetchSortOptions(library.id, libraryType: libraryType);
    _sorts[key] = _Entry(sorts, 0, 0);
    return sorts;
  }

  Future<LibraryFilterResult> filters(MediaServerClient client, MediaLibrary library, {Duration maxAge = ttl}) async {
    final key = _clientKey(client, library);
    final cached = _filters[key];
    if (_fresh(cached, maxAge)) return cached!.value;
    final result = await client.fetchLibraryFiltersWithValues(library.id, libraryKind: library.kind);
    _filters[key] = _Entry(result, 0, 0);
    return result;
  }

  static String _pageKey(MediaServerClient client, MediaLibrary library, LibraryQuery query) =>
      '${_clientKey(client, library)}|${query.copyWith(offset: 0, limit: 0)}';

  /// The copy of [query]'s first [size] items, if one is fresh, from the same
  /// content [epoch] and holds at least that many (or the whole library).
  LibraryPage<MediaItem>? cachedFirstPage(
    MediaServerClient client,
    MediaLibrary library,
    LibraryQuery query, {
    required int size,
    required int epoch,
    Duration maxAge = ttl,
  }) {
    final entry = _pages[_pageKey(client, library, query)];
    if (!_fresh(entry, maxAge) || entry!.epoch != epoch) return null;
    final page = entry.value;
    final complete = page.items.length >= page.totalCount;
    if (entry.limit < size && !complete) return null;
    return page.items.length <= size ? page : page.copyWith(items: page.items.take(size).toList());
  }

  /// Keep a first page Browse fetched itself, for its next visit.
  void storeFirstPage(
    MediaServerClient client,
    MediaLibrary library,
    LibraryQuery query,
    LibraryPage<MediaItem> page, {
    required int limit,
    required int epoch,
  }) {
    if (page.offset != 0) return;
    _pages[_pageKey(client, library, query)] = _Entry(page, limit, epoch);
  }

  /// Fetch, one library at a time, what Browse needs to open each of
  /// [libraries] with its saved sort, filters and grouping. Copies younger
  /// than [refreshAge] are kept. [shouldStop] is checked before each library
  /// (for example, a video started playing).
  ///
  /// Completes with true once every library was covered; false when it
  /// stopped early or another preload was already running, so the caller
  /// knows to try again.
  Future<bool> preload(
    List<({MediaLibrary library, MediaServerClient client, bool canGroupByFolders})> libraries, {
    required int Function(MediaLibrary library) epochOf,
    bool Function()? shouldStop,
  }) {
    if (_running != null) return Future.value(false);
    return _running = _preload(libraries, epochOf, shouldStop).whenComplete(() => _running = null);
  }

  Future<bool> _preload(
    List<({MediaLibrary library, MediaServerClient client, bool canGroupByFolders})> libraries,
    int Function(MediaLibrary library) epochOf,
    bool Function()? shouldStop,
  ) async {
    final storage = await StorageService.getInstance();
    var fetched = 0;
    final stopwatch = Stopwatch()..start();
    for (final (:library, :client, :canGroupByFolders) in libraries) {
      if (shouldStop?.call() ?? false) {
        appLogger.i('Browse preload paused after $fetched libraries');
        return false;
      }
      try {
        final grouping = normalizeLibraryBrowseGrouping(
          library,
          storage.getLibraryGrouping(library.globalKey),
          canGroupByFolders: canGroupByFolders,
        );
        // Folder grouping renders a tree, not the flat page.
        if (grouping == browseGroupingFolders) continue;
        final mediaBrowser = library.backend.usesMediaBrowserApi;
        final sorts = await sortOptions(
          client,
          library,
          browseSortOptionsLibraryType(library, grouping),
          maxAge: refreshAge,
        );
        if (!mediaBrowser) await filters(client, library, maxAge: refreshAge);
        final (:sort, :descending) = restoredBrowseSort(storage.getLibrarySort(library.globalKey), sorts);
        final limit = mediaBrowser ? mediaBrowserPreloadPageSize : preloadPageSize;
        final query = browseLibraryQuery(
          library: library,
          grouping: grouping,
          clauses: storage.getLibraryFilters(sectionId: library.globalKey),
          sortParam: sort?.getSortKey(descending: descending),
          offset: 0,
          limit: limit,
        );
        final epoch = epochOf(library);
        if (cachedFirstPage(client, library, query, size: limit, epoch: epoch, maxAge: refreshAge) != null) continue;
        final page = await client.fetchLibraryPagedContent(library.id, query: query, libraryKind: library.kind);
        // A push that landed mid-fetch leaves the page unproven: drop it.
        if (epochOf(library) != epoch) continue;
        storeFirstPage(client, library, query, page, limit: limit, epoch: epoch);
        fetched++;
      } catch (e) {
        appLogger.d('Browse preload skipped ${library.title}', error: e);
      }
    }
    appLogger.i('Browse preload: $fetched libraries in ${stopwatch.elapsedMilliseconds} ms');
    return true;
  }
}
