import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../i18n/strings.g.dart';
import '../media/catalog_item_ref.dart';
import '../media/media_hub.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../models/catalog/catalog_item.dart';
import '../navigation/main_screen_scope.dart';
import '../services/settings_service.dart';
import '../utils/debouncer.dart';
import '../utils/layout_constants.dart';
import '../utils/formatters.dart';
import 'tv_browse_rail.dart';
import 'tv_spotlight_background.dart';

class TvSpotlightController extends ValueNotifier<MediaItem?> {
  TvSpotlightController({Duration settleDelay = const Duration(milliseconds: 150)})
    : _settleDelay = settleDelay,
      _debouncer = Debouncer(settleDelay),
      super(null);

  final Duration _settleDelay;
  final Debouncer _debouncer;

  void select(MediaItem item) {
    void apply() {
      if (value?.globalKey == item.globalKey) return;
      value = item;
    }

    if (_settleDelay == Duration.zero) {
      apply();
    } else {
      _debouncer.run(apply);
    }
  }

  MediaItem? resolve(Iterable<MediaHub> hubs) {
    MediaItem? fallback;
    final current = value;
    for (final hub in hubs) {
      if (hub.items.isEmpty) continue;
      fallback ??= hub.items.first;
      if (current == null) continue;
      for (final item in hub.items) {
        if (item.globalKey == current.globalKey) return item;
      }
    }
    return fallback;
  }

  @override
  void dispose() {
    _debouncer.dispose();
    super.dispose();
  }
}

typedef TvSpotlightClientResolver = MediaServerClient? Function(MediaItem? item);

/// Shared full-screen TV backdrop and foreground stack used by hub rails.
class TvSpotlightScaffold extends StatelessWidget {
  const TvSpotlightScaffold({
    super.key,
    required this.hubs,
    required this.spotlightListenable,
    required this.resolveSpotlight,
    required this.resolveClient,
    required this.foreground,
    this.hideSpoilers,
    this.spotlightTop,
  });

  final List<MediaHub> hubs;
  final ValueListenable<MediaItem?> spotlightListenable;
  final MediaItem? Function() resolveSpotlight;
  final TvSpotlightClientResolver resolveClient;
  final Widget foreground;
  final bool? hideSpoilers;

  /// Top of the spotlight info region. Defaults to 7.5% of the screen height
  /// (clamped), which clears a toolbar row; screens whose toolbar keeps only
  /// a clock can raise it to line up with that chrome.
  final double? spotlightTop;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final settings = SettingsService.instance;
    final scale = TvLayoutConstants.scaleForSize(size);
    final railSize = MainScreenFocusScope.foregroundSizeOf(context);
    final fullBleedWidth = MainScreenFocusScope.fullBleedWidthOf(context);
    final railHeight = hubs.isEmpty
        ? 0.0
        : TvBrowseRailLayout.estimateHeight(
            size: railSize,
            hubs: hubs,
            density: settings.read(SettingsService.libraryDensity),
            episodePosterMode: settings.read(SettingsService.episodePosterMode),
            fullCardLayout: settings.read(SettingsService.tvFullCardLayout),
            gridSpacing: settings.read(SettingsService.gridSpacing),
            tallPosterScale: TvBrowseRailLayout.compactTallPosterScale,
            widePosterScale: TvBrowseRailLayout.compactEpisodeThumbnailScale,
          );
    final spotlightTop = this.spotlightTop ?? (size.height * 0.075).clamp(64.0 * scale, 120.0 * scale).toDouble();
    final minimumSpotlightBottom = railHeight + (8 * scale);
    final baseSpotlightBottom = (size.height * 0.48).clamp(160.0, 820.0).toDouble();
    final desiredSpotlightBottom = minimumSpotlightBottom > baseSpotlightBottom
        ? minimumSpotlightBottom
        : baseSpotlightBottom;
    final maxSpotlightBottom = (size.height - spotlightTop - (96 * scale)).clamp(0.0, double.infinity).toDouble();
    final spotlightBottom = desiredSpotlightBottom > maxSpotlightBottom ? maxSpotlightBottom : desiredSpotlightBottom;
    final spotlightLeft = (24 * scale).clamp(18.0, 40.0).toDouble();

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            Builder(
              builder: (context) {
                final foregroundLeft = MainScreenFocusScope.foregroundLeftOf(context);
                // Lay the info out at the rail's resting width and slide it
                // with the rail, like the content rails, instead of
                // squeezing it into the space left while the rail is open.
                final restingLeft = MainScreenFocusScope.reservedSideNavigationWidthOf(context) ?? foregroundLeft;
                return SideNavigationBleedBuilder(
                  targetBleed: foregroundLeft,
                  child: ValueListenableBuilder<MediaItem?>(
                    valueListenable: spotlightListenable,
                    builder: (context, _, _) {
                      final spotlight = resolveSpotlight();
                      return _CatalogSpotlightBackground(
                        item: spotlight,
                        client: resolveClient(spotlight),
                        hideSpoilers: hideSpoilers ?? settings.read(SettingsService.hideSpoilers),
                        contentTop: spotlightTop,
                        contentBottom: spotlightBottom,
                        contentLeft: spotlightLeft + restingLeft,
                        infoTransition: (context, info) => SideNavigationBleedBuilder(
                          targetBleed: foregroundLeft,
                          // Its own layer, so the slide moves cached pixels
                          // instead of repainting the logo and text per frame.
                          child: RepaintBoundary(child: info),
                          builder: (context, animatedLeft, info) =>
                              Transform.translate(offset: Offset(animatedLeft - restingLeft, 0), child: info),
                        ),
                        targetWidthPx: (size.width * MediaQuery.devicePixelRatioOf(context)).ceil(),
                      );
                    },
                  ),
                  builder: (context, animatedBleed, child) =>
                      Positioned(top: 0, bottom: 0, left: -animatedBleed, width: fullBleedWidth, child: child!),
                );
              },
            ),
            foreground,
          ],
        ),
      ),
    );
  }
}

class _CatalogSpotlightBackground extends StatefulWidget {
  const _CatalogSpotlightBackground({
    required this.item,
    required this.client,
    required this.hideSpoilers,
    required this.contentTop,
    required this.contentBottom,
    required this.contentLeft,
    required this.targetWidthPx,
    this.infoTransition,
  });

  final MediaItem? item;
  final MediaServerClient? client;
  final bool hideSpoilers;
  final double contentTop;
  final double contentBottom;
  final double contentLeft;
  final int targetWidthPx;
  final TransitionBuilder? infoTransition;

  @override
  State<_CatalogSpotlightBackground> createState() => _CatalogSpotlightBackgroundState();
}

/// Fills the gaps in a season's shelf listing (no description, logo, scores
/// or year is common) from its show's full metadata, which carries every
/// rating source (IMDb, Rotten Tomatoes, …) rather than a listing's one or two.
@visibleForTesting
MediaItem withSeriesFallback(MediaItem season, MediaItem? series) {
  if (series == null || season.kind != MediaKind.season) return season;
  String? orSeries(String? own, String? fallback) => own != null && own.isNotEmpty ? own : fallback;
  final ownRatings = season.ratings;
  final hasRatings = (ownRatings != null && ownRatings.isNotEmpty) || season.rating != null;
  final ownBackdrops = season.backdropPaths;
  final hasArt = (season.artPath?.isNotEmpty ?? false) || (ownBackdrops != null && ownBackdrops.isNotEmpty);
  return season.copyWith(
    summary: orSeries(season.summary, series.summary),
    clearLogoPath: orSeries(season.clearLogoPath, series.clearLogoPath),
    contentRating: orSeries(season.contentRating, series.contentRating),
    year: season.year ?? series.year,
    genres: (season.genres?.isNotEmpty ?? false) ? season.genres : series.genres,
    ratings: hasRatings ? ownRatings : series.ratings,
    rating: hasRatings ? season.rating : series.rating,
    artPath: hasArt ? season.artPath : series.artPath,
    backdropPaths: hasArt ? ownBackdrops : series.backdropPaths,
  );
}

/// Shows fetched for [withSeriesFallback], keyed by the series' global key,
/// so revisiting a season (or its siblings) costs no request. A failed fetch
/// is remembered as null and not retried this session.
final _seriesFallbackCache = <String, Future<MediaItem?>>{};
const _seriesFallbackCacheLimit = 64;

Future<MediaItem?> _fetchSeries(MediaServerClient client, MediaItem season) {
  final key = season.seriesGlobalKey;
  final seriesId = season.grandparentId ?? season.parentId;
  if (key == null || seriesId == null) return Future.value();
  final cached = _seriesFallbackCache.remove(key);
  if (cached != null) return _seriesFallbackCache[key] = cached;
  if (_seriesFallbackCache.length >= _seriesFallbackCacheLimit) {
    _seriesFallbackCache.remove(_seriesFallbackCache.keys.first);
  }
  return _seriesFallbackCache[key] = client.fetchItem(seriesId).then<MediaItem?>((item) => item, onError: (_) => null);
}

@visibleForTesting
void debugClearSeriesFallbackCache() => _seriesFallbackCache.clear();

class _CatalogSpotlightBackgroundState extends State<_CatalogSpotlightBackground> {
  CatalogItem? _catalogItem;
  MediaItem? _renderItem;
  Color? _accentColor;

  /// The show behind the current season item, once fetched, and its key.
  MediaItem? _series;
  String? _seriesKey;

  @override
  void initState() {
    super.initState();
    _rehydrateCatalogItem();
  }

  @override
  void didUpdateWidget(_CatalogSpotlightBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.item, oldWidget.item)) {
      _rehydrateCatalogItem();
    } else if (widget.targetWidthPx != oldWidget.targetWidthPx) {
      _projectArtwork();
    }
  }

  void _rehydrateCatalogItem() {
    _catalogItem = widget.item?.catalogItem;
    _loadSeriesFallback();
    _projectArtwork();
  }

  void _loadSeriesFallback() {
    final item = widget.item;
    final client = widget.client;
    final seriesKey = item?.kind == MediaKind.season ? item!.seriesGlobalKey : null;
    if (_seriesKey != seriesKey) {
      _series = null;
      _seriesKey = null;
    }
    if (item == null || client == null || seriesKey == null) return;
    unawaited(
      _fetchSeries(client, item).then((series) {
        if (!mounted || series == null || !identical(widget.item, item)) return;
        setState(() {
          _series = series;
          _seriesKey = seriesKey;
          _projectArtwork();
        });
      }),
    );
  }

  void _projectArtwork() {
    final source = widget.item;
    final item = source == null ? null : withSeriesFallback(source, _series);
    final catalogItem = _catalogItem;
    if (item == null || catalogItem == null) {
      _renderItem = item;
      _accentColor = null;
      return;
    }

    final bannerUrl = catalogItem.bannerUrl;
    final backdrop = bannerUrl != null && bannerUrl.isNotEmpty
        ? bannerUrl
        : catalogItem.backdropFor(widget.targetWidthPx);
    final logoUrl = catalogItem.logoUrl;
    _renderItem = item.copyWith(
      artPath: backdrop ?? item.artPath,
      backdropPaths: backdrop == null ? item.backdropPaths : [backdrop],
      clearLogoPath: logoUrl != null && logoUrl.isNotEmpty ? logoUrl : null,
    );
    _accentColor = _parseAccentColor(catalogItem.accentColor);
  }

  Color? _parseAccentColor(String? value) {
    final match = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(value ?? '');
    final hex = match?.group(1);
    if (hex == null) return null;
    return Color(0xff000000 | int.parse(hex, radix: 16));
  }

  Widget? _buildNextEpisodeMetadata(BuildContext context) {
    final nextEpisode = _catalogItem?.nextEpisode;
    if (nextEpisode == null) return null;
    final duration = formatDurationTextual(nextEpisode.timeUntil(DateTime.now()).inMilliseconds);
    final episode = nextEpisode.episode;
    final label = episode == null
        ? t.explore.badge.nextAiringIn(duration: duration)
        : t.explore.badge.nextEpisodeIn(episode: episode, duration: duration);
    final scale = TvLayoutConstants.scaleOf(context);
    return Text(
      label,
      maxLines: 1,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 16 * scale,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accentColor = _accentColor;
    final background = TvSpotlightBackground(
      item: _renderItem,
      client: widget.client,
      hideSpoilers: widget.hideSpoilers,
      contentTop: widget.contentTop,
      contentBottom: widget.contentBottom,
      contentLeft: widget.contentLeft,
      compact: true,
      // Pin the info to the top of its region so it stays put however tall
      // the card rails below are.
      infoAlignment: Alignment.topLeft,
      metadataTrailing: _buildNextEpisodeMetadata(context),
      infoTransition: widget.infoTransition,
    );
    if (accentColor == null) return background;
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: Color.alphaBlend(accentColor.withValues(alpha: 0.18), theme.scaffoldBackgroundColor),
      ),
      child: background,
    );
  }
}

/// Pins a toolbar to the top of the viewport across the full bleed width,
/// sliding with the sidebar so it stays put while the content box translates.
///
/// Excluded from default focus traversal so that initial/tab-switch focus
/// lands on content (hero/rails) rather than the toolbar; its buttons stay
/// reachable via explicit UP from the content. Reads the offset aspect from
/// its own element, so a sidebar flip rebuilds only this overlay.
class TvToolbarOverlay extends StatelessWidget {
  const TvToolbarOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fullBleedWidth = MainScreenFocusScope.fullBleedWidthOf(context);
    return SideNavigationBleedBuilder(
      targetBleed: MainScreenFocusScope.sideNavigationBleedOf(context),
      child: ExcludeFocusTraversal(child: child),
      builder: (context, animatedBleed, child) =>
          Positioned(top: 0, left: -animatedBleed, width: fullBleedWidth, child: child!),
    );
  }
}
