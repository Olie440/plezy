import 'dart:async';
import 'dart:ui' show PointerDeviceKind;
import 'package:plezy/media/ids.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/media/server_capabilities.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/providers/catalog_sources_provider.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/theme/mono_tokens.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/app_icon.dart';
import 'package:plezy/widgets/side_navigation_rail.dart';
import 'package:provider/provider.dart';

import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/theme.dart';

/// A server whose library fetch waits on [libraries], holding the provider in
/// its loading state (the rail then swaps the library rows for a spinner).
class _GatedLibrariesClient implements MediaServerClient {
  final libraries = Completer<List<MediaLibrary>>();

  @override
  ServerId get serverId => ServerId('server-a');

  @override
  String get serverName => 'Server A';

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex;

  @override
  Future<List<MediaLibrary>> fetchLibraries() => libraries.future;

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Minimal source-bearing stand-in: the rail only reads [hasAnySource].
class _FakeCatalogSourcesProvider extends CatalogSourcesProvider {
  @override
  bool get hasAnySource => true;
}

MediaLibrary _library({
  required String id,
  required String title,
  required ServerId serverId,
  required String serverName,
}) {
  return MediaLibrary(
    id: id,
    backend: MediaBackend.plex,
    title: title,
    kind: MediaKind.movie,
    serverId: serverId,
    serverName: serverName,
  );
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

BoxDecoration? _railItemDecoration(WidgetTester tester, Finder item) {
  return tester.widget<Container>(find.descendant(of: item, matching: find.byType(Container)).first).decoration
      as BoxDecoration?;
}

AnimatedOpacity _railSurfaceOpacity(WidgetTester tester) {
  return tester
      .widgetList<AnimatedOpacity>(
        find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedOpacity)),
      )
      .singleWhere((widget) => widget.child is AnimatedContainer);
}

/// The Libraries header's expand/collapse chevron, matched by the symbol that
/// only the given state renders.
Finder _librariesChevron(IconData icon) {
  return find.descendant(of: find.widgetWithText(NavigationRailItem, 'Libraries'), matching: find.byIcon(icon));
}

Future<void> _pumpBasicRail(
  WidgetTester tester, {
  GlobalKey<SideNavigationRailState>? sideNavKey,
  NavigationTabId selectedTab = NavigationTabId.discover,
  String? selectedLibraryKey,
  List<MediaLibrary> libraries = const [],
  bool isSidebarFocused = false,
  bool settle = true,
  bool alwaysExpanded = false,
  double? height,
  CatalogSourcesProvider? catalogSources,
  ValueChanged<bool>? onFloatingPanelChanged,
}) async {
  await SettingsService.getInstance();

  final librariesProvider = LibrariesProvider();
  if (libraries.isNotEmpty) {
    await librariesProvider.updateLibraryOrder(libraries);
  }
  addTearDown(librariesProvider.dispose);

  final hiddenLibrariesProvider = HiddenLibrariesProvider();
  await hiddenLibrariesProvider.ensureInitialized();
  addTearDown(hiddenLibrariesProvider.dispose);

  final manager = MultiServerManager();
  final multiServerProvider = testMultiServerProvider(manager);
  addTearDown(multiServerProvider.dispose);

  final rail = SideNavigationRail(
    key: sideNavKey,
    selectedTab: selectedTab,
    selectedLibraryKey: selectedLibraryKey,
    isSidebarFocused: isSidebarFocused,
    alwaysExpanded: alwaysExpanded,
    onDestinationSelected: (_) {},
    onLibrarySelected: (_) {},
    onFloatingPanelChanged: onFloatingPanelChanged,
  );

  await tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
          ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          if (catalogSources != null) ChangeNotifierProvider<CatalogSourcesProvider>.value(value: catalogSources),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: height == null ? rail : SizedBox(height: height, child: rail),
          ),
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(null);
    TvDetectionService.setForceTVSync(false);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('closed TV rail is slim and keeps primary icons centered', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    addTearDown(() => TvDetectionService.debugSetAppleTVOverride(null));
    await SettingsService.getInstance();

    final librariesProvider = LibrariesProvider();
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    addTearDown(hiddenLibrariesProvider.dispose);

    final manager = MultiServerManager();
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SideNavigationRail(
                selectedTab: NavigationTabId.discover,
                isSidebarFocused: false,
                alwaysExpanded: false,
                onDestinationSelected: (_) {},
                onLibrarySelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(rail).width, SideNavigationRailState.tvCollapsedWidth);

    final firstIconCenter = tester.getCenter(find.byType(AppIcon).first).dx;
    expect(firstIconCenter - tester.getTopLeft(rail).dx, closeTo(SideNavigationRailState.tvCollapsedWidth / 2, 0.1));

    final selectedItem = find.byType(NavigationRailItem).first;
    final selectedItemContainer = tester.widget<Container>(
      find.descendant(of: selectedItem, matching: find.byType(Container)).first,
    );
    // The per-item morph used to stack two `Opacity` subtrees, which cost a
    // saveLayer each on every frame of the 250 ms expand. It now crossfades via
    // colour alpha on the leaf, so a hidden indicator is a fully transparent
    // colour rather than an absent one. Either way it must be invisible.
    final indicatorColor = (selectedItemContainer.decoration as BoxDecoration?)?.color;
    expect(indicatorColor?.a ?? 0.0, 0.0);

    expect(_railSurfaceOpacity(tester).opacity, 0.0);
  });

  testWidgets('closed non-TV rail keeps an opaque surface', (tester) async {
    await _pumpBasicRail(tester);

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(rail).width, SideNavigationRailState.collapsedWidth);
    expect(_railSurfaceOpacity(tester).opacity, 1.0);
  });

  testWidgets('closed desktop rail shows icon-only pill destinations', (tester) async {
    await _pumpBasicRail(tester);

    // Collapsed destinations are icon-only. The label is kept laid out (so
    // opening needn't build it on its first frame) but fully transparent.
    final homeLabel = tester.widget<RichText>(find.descendant(of: find.text('Home'), matching: find.byType(RichText)));
    expect(homeLabel.text.style?.color?.a, 0.0);

    final homeItem = find.byType(NavigationRailItem).first;
    final pillFinder = find.descendant(of: homeItem, matching: find.byType(Container)).first;
    expect(
      tester.getSize(pillFinder),
      const Size(NavigationRailItem.collapsedIndicatorWidth, NavigationRailItem.collapsedIndicatorHeight),
    );
    // Home is the selected tab: the pill carries the active indicator tint.
    expect(_railItemDecoration(tester, homeItem)?.color, testMonoTokens.text.withValues(alpha: 0.1));

    // Pill (and its icon) are centered in the rail.
    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(
      tester.getCenter(pillFinder).dx - tester.getTopLeft(rail).dx,
      closeTo(SideNavigationRailState.collapsedWidth / 2, 0.1),
    );
  });

  Rect railItemsRect(WidgetTester tester) =>
      tester.getRect(find.descendant(of: find.byType(AnimatedAlign), matching: find.byType(Column)).first);
  Rect railScrollRect(WidgetTester tester) => tester.getRect(
    find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(SingleChildScrollView)),
  );

  testWidgets('closed rail centers its destinations vertically', (tester) async {
    await _pumpBasicRail(tester, height: 800);

    final items = railItemsRect(tester);
    final viewport = railScrollRect(tester);
    expect(items.height, lessThan(viewport.height));
    expect(items.center.dy, closeTo(viewport.center.dy, 0.5));
  });

  testWidgets('open rail keeps its destinations top-aligned', (tester) async {
    await _pumpBasicRail(tester, alwaysExpanded: true, height: 800);

    expect(railItemsRect(tester).top, closeTo(railScrollRect(tester).top, 0.5));
  });

  testWidgets('expanded rail destination uses a full-width stadium indicator', (tester) async {
    await _pumpBasicRail(tester, alwaysExpanded: true);

    final homeItem = find.byType(NavigationRailItem).first;
    final indicator = find.descendant(of: homeItem, matching: find.byType(Container)).first;
    expect(tester.getSize(indicator), const Size(SideNavigationRailState.expandedWidth - 24, 48));
    expect(_railItemDecoration(tester, homeItem)?.borderRadius, BorderRadius.circular(MonoTokens.radiusFull));
  });

  testWidgets('expanded TV rail keeps a transparent surface', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    addTearDown(() => TvDetectionService.debugSetAppleTVOverride(null));
    await SettingsService.getInstance();

    final librariesProvider = LibrariesProvider();
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    addTearDown(hiddenLibrariesProvider.dispose);

    final manager = MultiServerManager();
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SideNavigationRail(
                selectedTab: NavigationTabId.discover,
                isSidebarFocused: true,
                alwaysExpanded: false,
                onDestinationSelected: (_) {},
                onLibrarySelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(rail).width, SideNavigationRailState.expandedWidth);

    expect(_railSurfaceOpacity(tester).opacity, 0.0);
  });

  testWidgets('expanded rail keeps selected background outside sidebar keyboard focus', (tester) async {
    await _pumpBasicRail(tester, alwaysExpanded: true);

    final selectedItem = find.byType(NavigationRailItem).first;
    expect(_railItemDecoration(tester, selectedItem)?.color, testMonoTokens.text.withValues(alpha: 0.1));
  });

  testWidgets('D-pad sidebar focus hides selected item background after focus moves', (tester) async {
    final sideNavKey = GlobalKey<SideNavigationRailState>();
    await _pumpBasicRail(tester, sideNavKey: sideNavKey, isSidebarFocused: true, alwaysExpanded: true);

    sideNavKey.currentState!.focusActiveItem();
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown);

    final selectedItem = find.byType(NavigationRailItem).first;
    expect(_railItemDecoration(tester, selectedItem)?.color, isNull);
  });

  testWidgets('focusActiveItem focuses selected library and scrolls it into view', (tester) async {
    final sideNavKey = GlobalKey<SideNavigationRailState>();
    final libraries = List.generate(
      18,
      (index) => _library(id: '$index', title: 'Library $index', serverId: ServerId('server'), serverName: 'Server'),
    );
    final targetLibrary = libraries.last;

    await _pumpBasicRail(
      tester,
      sideNavKey: sideNavKey,
      selectedTab: NavigationTabId.libraries,
      selectedLibraryKey: targetLibrary.globalKey,
      libraries: libraries,
      isSidebarFocused: true,
      alwaysExpanded: true,
      height: 260,
    );

    final scrollable = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(Scrollable)).first;
    final scrollableState = tester.state<ScrollableState>(scrollable);
    expect(scrollableState.position.pixels, 0);

    sideNavKey.currentState!.focusActiveItem();
    await tester.pump();
    await tester.pumpAndSettle();

    final targetItemFinder = find.widgetWithText(NavigationRailItem, targetLibrary.title);
    expect(targetItemFinder, findsOneWidget);
    final targetItem = tester.widget<NavigationRailItem>(targetItemFinder);
    expect(targetItem.focusNode.hasFocus, isTrue);
    expect(scrollableState.position.pixels, greaterThan(0));

    final railRect = tester.getRect(find.byType(SideNavigationRail));
    final targetRect = tester.getRect(find.text(targetLibrary.title));
    expect(targetRect.top, greaterThanOrEqualTo(railRect.top));
    expect(targetRect.bottom, lessThanOrEqualTo(railRect.bottom));
  });

  testWidgets('focusActiveItem skips a remembered library row that has unmounted', (tester) async {
    await SettingsService.getInstance();
    final movies = _library(id: '1', title: 'Movies', serverId: ServerId('server-a'), serverName: 'Server A');

    final librariesProvider = LibrariesProvider();
    await librariesProvider.updateLibraryOrder([movies]);
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    addTearDown(hiddenLibrariesProvider.dispose);

    final client = _GatedLibrariesClient();
    final manager = MultiServerManager()..debugRegisterClientForTesting(client);
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    final sideNavKey = GlobalKey<SideNavigationRailState>();
    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SideNavigationRail(
                key: sideNavKey,
                selectedTab: NavigationTabId.libraries,
                selectedLibraryKey: movies.globalKey,
                isSidebarFocused: true,
                alwaysExpanded: true,
                onDestinationSelected: (_) {},
                onLibrarySelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    sideNavKey.currentState!.focusActiveItem();
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRailItem>(find.widgetWithText(NavigationRailItem, 'Movies')).focusNode.hasFocus,
      isTrue,
    );
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();

    // A reload swaps the rows for a spinner; the remembered row's node keeps
    // its old context, so a null-context check still takes it for mounted.
    librariesProvider.initialize(multiServerProvider.aggregationService);
    unawaited(librariesProvider.loadLibraries());
    await tester.pump();
    expect(find.widgetWithText(NavigationRailItem, 'Movies'), findsNothing);

    sideNavKey.currentState!.focusActiveItem();
    await tester.pump();

    expect(
      tester.widget<NavigationRailItem>(find.widgetWithText(NavigationRailItem, 'Libraries')).focusNode.hasFocus,
      isTrue,
    );

    client.libraries.complete([movies]);
    await tester.pumpAndSettle();
  });

  testWidgets('Explore item follows the showExploreTab appearance setting', (tester) async {
    final catalogSources = _FakeCatalogSourcesProvider();
    addTearDown(catalogSources.dispose);

    await _pumpBasicRail(tester, alwaysExpanded: true, catalogSources: catalogSources);
    expect(find.widgetWithText(NavigationRailItem, 'Explore'), findsOneWidget);

    await SettingsService.instance.write(SettingsService.showExploreTab, false);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(NavigationRailItem, 'Explore'), findsNothing);

    await SettingsService.instance.write(SettingsService.showExploreTab, true);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(NavigationRailItem, 'Explore'), findsOneWidget);
  });

  testWidgets('collapsing the Libraries section survives a fresh rail', (tester) async {
    final movies = _library(id: '1', title: 'Movies', serverId: ServerId('server-a'), serverName: 'Server A');

    await _pumpBasicRail(tester, alwaysExpanded: true, libraries: [movies]);
    expect(_librariesChevron(Symbols.expand_less_rounded), findsOneWidget);

    await tester.tap(find.widgetWithText(NavigationRailItem, 'Libraries'));
    await tester.pumpAndSettle();
    expect(_librariesChevron(Symbols.expand_more_rounded), findsOneWidget);
    expect(SettingsService.instance.read(SettingsService.librariesSectionExpanded), isFalse);

    // Tear the rail down so the next pump builds a brand-new State — the app
    // restart the session-only flag used to lose (#1896).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await _pumpBasicRail(tester, alwaysExpanded: true, libraries: [movies]);
    expect(_librariesChevron(Symbols.expand_more_rounded), findsOneWidget);
  });

  testWidgets('a collapsed Libraries section keeps its rows out of D-pad order', (tester) async {
    await SettingsService.getInstance();
    await SettingsService.instance.write(SettingsService.librariesSectionExpanded, false);

    final movies = _library(id: '1', title: 'Movies', serverId: ServerId('server-a'), serverName: 'Server A');

    final librariesProvider = LibrariesProvider();
    await librariesProvider.updateLibraryOrder([movies]);
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    addTearDown(hiddenLibrariesProvider.dispose);

    final manager = MultiServerManager();
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    final sideNavKey = GlobalKey<SideNavigationRailState>();
    NavigationTabId? selectedTab;

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SideNavigationRail(
                key: sideNavKey,
                selectedTab: NavigationTabId.discover,
                isSidebarFocused: true,
                alwaysExpanded: true,
                onDestinationSelected: (tab) => selectedTab = tab,
                onLibrarySelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    sideNavKey.currentState!.focusActiveItem();
    await tester.pumpAndSettle();

    // Home -> Libraries -> Search. The Movies row is skipped while collapsed.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);

    expect(selectedTab, NavigationTabId.search);
  });

  testWidgets('collapsed rail with expanded Libraries skips focus-excluded library rows', (tester) async {
    // The library rows render under ExcludeFocus while the rail is collapsed
    // even though the Libraries section pref is expanded; targeting one used
    // to swallow DOWN forever, cutting off everything below the header.
    await SettingsService.getInstance();
    await SettingsService.instance.write(SettingsService.librariesSectionExpanded, true);

    final movies = _library(id: '1', title: 'Movies', serverId: ServerId('server-a'), serverName: 'Server A');

    final librariesProvider = LibrariesProvider();
    await librariesProvider.updateLibraryOrder([movies]);
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    addTearDown(hiddenLibrariesProvider.dispose);

    final manager = MultiServerManager();
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    final sideNavKey = GlobalKey<SideNavigationRailState>();
    NavigationTabId? selectedTab;

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: InputModeTracker(
            child: MaterialApp(
              theme: ThemeData(extensions: const [testMonoTokens]),
              home: Scaffold(
                body: SideNavigationRail(
                  key: sideNavKey,
                  selectedTab: NavigationTabId.discover,
                  isSidebarFocused: false,
                  alwaysExpanded: false,
                  onDestinationSelected: (tab) => selectedTab = tab,
                  onLibrarySelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    sideNavKey.currentState!.focusActiveItem();
    await tester.pumpAndSettle();

    // Home -> Libraries -> Search. The Movies row stays out of D-pad order
    // while the rail is collapsed, so DOWN lands on the next real row.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);

    expect(selectedTab, NavigationTabId.search);
  });

  testWidgets('hover expands the rail as an overlay and collapses on exit', (tester) async {
    await SettingsService.getInstance();

    final librariesProvider = LibrariesProvider();
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    addTearDown(hiddenLibrariesProvider.dispose);

    final manager = MultiServerManager();
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    final scrimReports = <bool>[];

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SideNavigationRail(
                selectedTab: NavigationTabId.discover,
                isSidebarFocused: false,
                alwaysExpanded: false,
                onDestinationSelected: (_) {},
                onFloatingPanelChanged: scrimReports.add,
                onLibrarySelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(rail).width, SideNavigationRailState.collapsedWidth);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: const Offset(799, 599));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(rail));
    await tester.pumpAndSettle();

    // Floating overlays read as an M3E modal panel: extra-rounded trailing
    // corners and an edge shadow, and the shell is told to scrim content.
    final surface = _railSurfaceOpacity(tester).child! as AnimatedContainer;
    final surfaceDecoration = surface.decoration! as BoxDecoration;
    expect(
      surfaceDecoration.borderRadius,
      const BorderRadius.horizontal(right: Radius.circular(SideNavigationRailState.overlayCornerRadius)),
    );
    expect(surfaceDecoration.boxShadow, isNotEmpty);
    expect(scrimReports.last, isTrue);

    expect(tester.getSize(rail).width, SideNavigationRailState.expandedWidth);

    await gesture.moveTo(tester.getBottomRight(rail) + const Offset(100, -10));
    await tester.pumpAndSettle();

    expect(tester.getSize(rail).width, SideNavigationRailState.collapsedWidth);
    expect(scrimReports.last, isFalse);
  });

  /// An always-open rail is docked: hovering it must not report a floating
  /// panel, or the shell scrims the app behind an already-visible sidebar.
  testWidgets('always-open rail reports no floating panel on hover', (tester) async {
    final scrimReports = <bool>[];
    await _pumpBasicRail(tester, alwaysExpanded: true, onFloatingPanelChanged: scrimReports.add);

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(rail).width, SideNavigationRailState.expandedWidth);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: const Offset(799, 599));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(rail));
    await tester.pumpAndSettle();

    expect(scrimReports, isNot(contains(true)));

    // Toggling always-open off while still hovered converts the docked rail
    // into a floating panel — the shell must be told to scrim.
    await _pumpBasicRail(tester, alwaysExpanded: false, onFloatingPanelChanged: scrimReports.add);
    expect(scrimReports.last, isTrue);

    await gesture.moveTo(tester.getBottomRight(rail) + const Offset(100, -10));
    await tester.pumpAndSettle();
    expect(scrimReports.last, isFalse);
  });

  /// #2079: the TV rail is transparent so the full-bleed backdrop shows
  /// through a *docked* rail, which the shell displaces content around. A
  /// hover/touch panel floats over content at the collapsed offset instead,
  /// so a transparent one leaves the menu unreadable on top of the artwork.
  testWidgets('TV hover panel paints a surface over the content it covers', (tester) async {
    await TvDetectionService.getInstance();
    TvDetectionService.setForceTVSync(true);
    expect(PlatformDetector.isTV(), isTrue);

    await _pumpBasicRail(tester);

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(rail).width, SideNavigationRailState.tvCollapsedWidth);
    expect(_railSurfaceOpacity(tester).opacity, 0.0);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: const Offset(799, 599));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(rail));
    await tester.pumpAndSettle();

    expect(tester.getSize(rail).width, SideNavigationRailState.expandedWidth);
    expect(_railSurfaceOpacity(tester).opacity, 1.0);

    await gesture.moveTo(tester.getBottomRight(rail) + const Offset(100, -10));
    // Outlast the hover-exit collapse delay: with nothing animating under the
    // cursor (the trimmed TV rail leaves its centre empty) pumpAndSettle
    // alone would return before the timer fires.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(tester.getSize(rail).width, SideNavigationRailState.tvCollapsedWidth);
    expect(_railSurfaceOpacity(tester).opacity, 0.0);
  });

  /// The surface fade must not outrun the width morph: a shorter fade would
  /// leave a fully grown, fully transparent panel over the content part-way
  /// through the collapse — the #2079 symptom, briefly.
  testWidgets('TV panel keeps a surface for the whole collapse', (tester) async {
    await TvDetectionService.getInstance();
    TvDetectionService.setForceTVSync(true);

    await _pumpBasicRail(tester);

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: const Offset(799, 599));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(rail));
    await tester.pumpAndSettle();

    final surface = _railSurfaceOpacity(tester);
    expect(surface.duration, SideNavigationRailState.expandDuration);
    expect(surface.curve, SideNavigationRailState.expandCurve);
  });

  testWidgets('TV always-open rail stays transparent', (tester) async {
    await TvDetectionService.getInstance();
    TvDetectionService.setForceTVSync(true);

    await _pumpBasicRail(tester, alwaysExpanded: true);

    final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
    expect(tester.getSize(rail).width, SideNavigationRailState.expandedWidth);
    expect(_railSurfaceOpacity(tester).opacity, 0.0);
  });

  testWidgets('Apple TV D-pad focus skips hidden downloads item', (tester) async {
    TvDetectionService.debugSetAppleTVOverride(true);
    addTearDown(() => TvDetectionService.debugSetAppleTVOverride(null));
    await SettingsService.getInstance();

    final librariesProvider = LibrariesProvider();
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    addTearDown(hiddenLibrariesProvider.dispose);

    final manager = MultiServerManager();
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    final sideNavKey = GlobalKey<SideNavigationRailState>();
    NavigationTabId? selectedTab;

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SideNavigationRail(
                key: sideNavKey,
                selectedTab: NavigationTabId.discover,
                isSidebarFocused: true,
                alwaysExpanded: true,
                onDestinationSelected: (tab) => selectedTab = tab,
                onLibrarySelected: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    sideNavKey.currentState!.focusActiveItem();
    await tester.pumpAndSettle();

    // Home -> Libraries -> Search -> Settings. Downloads is hidden on Apple TV.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);

    expect(selectedTab, NavigationTabId.settings);
  });

  testWidgets('D-pad down from a hidden server header focuses that hidden server library', (tester) async {
    await SettingsService.getInstance();

    final visibleServerALibrary = _library(
      id: '1',
      title: 'Visible Server A',
      serverId: ServerId('server-a'),
      serverName: 'Server A',
    );
    final hiddenServerALibrary = _library(
      id: '2',
      title: 'Hidden Server A',
      serverId: ServerId('server-a'),
      serverName: 'Server A',
    );
    final visibleServerBLibrary = _library(
      id: '1',
      title: 'Visible Server B',
      serverId: ServerId('server-b'),
      serverName: 'Server B',
    );

    final librariesProvider = LibrariesProvider();
    await librariesProvider.updateLibraryOrder([visibleServerALibrary, hiddenServerALibrary, visibleServerBLibrary]);
    addTearDown(librariesProvider.dispose);

    final hiddenLibrariesProvider = HiddenLibrariesProvider();
    await hiddenLibrariesProvider.ensureInitialized();
    await hiddenLibrariesProvider.hideLibrary(hiddenServerALibrary.globalKey);
    addTearDown(hiddenLibrariesProvider.dispose);

    final manager = MultiServerManager();
    final multiServerProvider = testMultiServerProvider(manager);
    addTearDown(multiServerProvider.dispose);

    final sideNavKey = GlobalKey<SideNavigationRailState>();
    var selectedLibraryKey = '';

    await tester.pumpWidget(
      TranslationProvider(
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider<LibrariesProvider>.value(value: librariesProvider),
            ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hiddenLibrariesProvider),
            ChangeNotifierProvider<MultiServerProvider>.value(value: multiServerProvider),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: Scaffold(
              body: SideNavigationRail(
                key: sideNavKey,
                selectedTab: NavigationTabId.discover,
                isSidebarFocused: true,
                alwaysExpanded: true,
                onDestinationSelected: (_) {},
                onLibrarySelected: (key) => selectedLibraryKey = key,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    sideNavKey.currentState!.focusActiveItem();
    await tester.pumpAndSettle();

    // Home -> Libraries -> Server A header -> visible A -> Server B header -> visible B -> Hidden Libraries.
    for (var i = 0; i < 6; i++) {
      await _press(tester, LogicalKeyboardKey.arrowDown);
    }
    await _press(tester, LogicalKeyboardKey.enter);

    // Hidden Libraries -> hidden Server A header -> hidden Server A library.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.enter);

    expect(selectedLibraryKey, hiddenServerALibrary.globalKey);
  });

  testWidgets('rail item focus repaints locally without rebuilding its parent', (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    var parentBuilds = 0;

    await tester.pumpWidget(
      InputModeTracker(
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                parentBuilds++;
                return NavigationRailItem(
                  icon: Symbols.home_rounded,
                  label: const Text('Home'),
                  isSelected: false,
                  onTap: () {},
                  focusNode: focusNode,
                );
              },
            ),
          ),
        ),
      ),
    );

    final item = find.byType(NavigationRailItem);
    expect(_railItemDecoration(tester, item)?.color, isNull);
    expect(parentBuilds, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();

    focusNode.requestFocus();
    await tester.pump();

    expect(focusNode.hasFocus, isTrue);
    expect(_railItemDecoration(tester, item)?.color, isNotNull);
    expect(parentBuilds, 1);
  });

  group('TV rail lists libraries as top-level items', () {
    final tvLibraries = [
      for (var i = 1; i <= 6; i++)
        _library(id: '$i', title: 'Library $i', serverId: ServerId('s1'), serverName: 'Server'),
    ];
    Finder railItem(String label) =>
        find.byWidgetPredicate((w) => w is NavigationRailItem && w.collapsedLabel == label);

    Future<void> pumpTvRail(
      WidgetTester tester, {
      bool focused = false,
      GlobalKey<SideNavigationRailState>? key,
      bool settle = true,
    }) async {
      await TvDetectionService.getInstance();
      TvDetectionService.setForceTVSync(true);
      await _pumpBasicRail(
        tester,
        libraries: tvLibraries,
        isSidebarFocused: focused,
        sideNavKey: key,
        height: 800,
        settle: settle,
      );
    }

    testWidgets('no Libraries header, Explore, Search or Downloads', (tester) async {
      await pumpTvRail(tester);

      for (final label in ['Libraries', 'Explore', 'Search', 'Downloads']) {
        expect(railItem(label), findsNothing, reason: label);
      }
      expect(railItem('Home'), findsOneWidget);
      expect(railItem('Settings'), findsOneWidget);
      expect(railItem('Library 1'), findsOneWidget);
    });

    double top(WidgetTester tester, String label) => tester.getRect(railItem(label)).top;
    Rect railRect(WidgetTester tester) => tester.getRect(
      find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first,
    );

    testWidgets('closed rail keeps every library, packed tighter than open', (tester) async {
      await pumpTvRail(tester);

      const pitch = SideNavigationRailState.tvCollapsedItemHeight + 4;
      expect(top(tester, 'Library 1') - top(tester, 'Home'), closeTo(pitch, 0.5));
      expect(top(tester, 'Library 6') - top(tester, 'Home'), closeTo(6 * pitch, 0.5));
    });

    testWidgets('open rail spaces its rows 44 apart', (tester) async {
      await pumpTvRail(tester, focused: true);

      const pitch = SideNavigationRailState.tvExpandedItemHeight + 4;
      expect(top(tester, 'Library 1') - top(tester, 'Home'), closeTo(pitch, 0.5));
      expect(top(tester, 'Library 6') - top(tester, 'Home'), closeTo(6 * pitch, 0.5));
    });

    testWidgets('closed rail centres its destinations above a Settings footer that mirrors the profile', (
      tester,
    ) async {
      await pumpTvRail(tester);

      final rail = railRect(tester);
      final settings = tester.getRect(railItem('Settings'));
      // The profile's row height and edge inset, at the bottom.
      expect(settings.height, NavigationRailItem.collapsedItemHeight);
      expect(rail.bottom - settings.bottom, closeTo(16, 0.5));

      // Home to the last library (and its trailing gap) sits centred in the
      // list's viewport, which ends at the footer (Settings and its gap).
      final viewport = railScrollRect(tester);
      expect(viewport.bottom, closeTo(settings.top - 4, 0.5));
      final itemsCenter = (top(tester, 'Home') + tester.getRect(railItem('Library 6')).bottom + 4) / 2;
      expect(itemsCenter, closeTo(viewport.center.dy, 0.5));
    });

    testWidgets('open rail keeps the Settings footer while the list fits', (tester) async {
      await pumpTvRail(tester, focused: true);

      expect(railRect(tester).bottom - tester.getRect(railItem('Settings')).bottom, closeTo(16, 0.5));
    });

    group('open rail that overflows', () {
      Finder realSettings() => find.byWidgetPredicate(
        (w) => w is NavigationRailItem && w.collapsedLabel == 'Settings' && w.focusNode.canRequestFocus,
      );
      Finder settingsStandIn() => find.byWidgetPredicate(
        (w) => w is NavigationRailItem && w.collapsedLabel == 'Settings' && !w.focusNode.canRequestFocus,
      );

      Future<void> pumpShortTvRail(WidgetTester tester, {required bool focused, bool settle = true}) async {
        await TvDetectionService.getInstance();
        TvDetectionService.setForceTVSync(true);
        // Seven open rows (280) overflow the room left above the footer.
        await _pumpBasicRail(tester, libraries: tvLibraries, isSidebarFocused: focused, height: 300, settle: settle);
      }

      testWidgets('makes Settings the list\'s last row', (tester) async {
        await pumpShortTvRail(tester, focused: true);

        expect(realSettings(), findsOneWidget);
        expect(tester.getRect(realSettings()).top - tester.getRect(railItem('Library 6')).bottom, closeTo(4, 0.5));
        // The footer's stand-in has slid off the rail's bottom edge.
        expect(tester.getRect(settingsStandIn()).top, greaterThanOrEqualTo(railRect(tester).bottom));
      });

      testWidgets('slides the Settings footer down on its own as it opens', (tester) async {
        await pumpShortTvRail(tester, focused: false);
        final closedTop = tester.getRect(railItem('Settings')).top;

        await pumpShortTvRail(tester, focused: true, settle: false);
        var previous = closedTop;
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final standInTop = tester.getRect(settingsStandIn()).top;
          expect(standInTop, greaterThanOrEqualTo(previous - 0.01), reason: 'frame $frame');
          previous = standInTop;
        }
        await tester.pumpAndSettle();
        expect(previous, greaterThanOrEqualTo(railRect(tester).bottom));
      });

      testWidgets('D-pad reaches Settings at the end of the list', (tester) async {
        final key = GlobalKey<SideNavigationRailState>();
        await TvDetectionService.getInstance();
        TvDetectionService.setForceTVSync(true);
        await _pumpBasicRail(tester, libraries: tvLibraries, isSidebarFocused: true, sideNavKey: key, height: 300);

        key.currentState!.focusHomeItem();
        await tester.pumpAndSettle();
        for (var i = 0; i < 7; i++) {
          await _press(tester, LogicalKeyboardKey.arrowDown);
        }
        final settings = tester.widget<NavigationRailItem>(realSettings());
        expect(settings.focusNode.hasFocus, isTrue);
        expect(tester.getRect(realSettings()).bottom, lessThanOrEqualTo(railRect(tester).bottom));
      });
    });

    Future<TestGesture> hoverOpen(WidgetTester tester) async {
      final rail = find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first;
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(gesture.removePointer);
      await gesture.addPointer(location: const Offset(799, 599));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(rail));
      return gesture;
    }

    testWidgets('opening: icons keep their x, so only the labels arrive', (tester) async {
      await pumpTvRail(tester);
      final icon = find.descendant(of: railItem('Home'), matching: find.byIcon(Symbols.home_rounded)).first;
      final closedX = tester.getCenter(icon).dx;

      await hoverOpen(tester);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.getCenter(icon).dx, closeTo(closedX, 0.01), reason: 'frame $frame');
      }
      await tester.pumpAndSettle();
      expect(tester.getCenter(icon).dx, closeTo(closedX, 0.01));
    });

    testWidgets('closing: the labels drop at once', (tester) async {
      await pumpTvRail(tester, focused: true);
      double homeLabelAlpha() => tester
          .widget<RichText>(
            find.descendant(
              of: find.descendant(of: railItem('Home'), matching: find.text('Home')),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style!
          .color!
          .a;
      expect(homeLabelAlpha(), greaterThan(0));

      await pumpTvRail(tester, settle: false);
      await tester.pump(const Duration(milliseconds: 16));
      expect(homeLabelAlpha(), 0.0);
      await tester.pumpAndSettle();
    });

    // Leaving the rail lifts the focused-rail suppression of the selected pill
    // as the close starts; the open layout's side of the morph used to flash
    // Home's pill for the length of the close.
    testWidgets('closing: the selected item never shows its pill', (tester) async {
      await pumpTvRail(tester, focused: true);
      Color? homePill() => _railItemDecoration(tester, railItem('Home'))?.color;
      expect(homePill()?.a ?? 0.0, 0.0, reason: 'open and focused');

      await pumpTvRail(tester, settle: false);
      for (var frame = 0; frame < 20; frame++) {
        expect(homePill()?.a ?? 0.0, 0.0, reason: 'frame $frame');
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(homePill()?.a ?? 0.0, 0.0, reason: 'closed');
    });

    testWidgets('opening: each label moves with its icon as it fades in', (tester) async {
      await pumpTvRail(tester);
      final icon = find.descendant(of: railItem('Settings'), matching: find.byIcon(Symbols.settings_rounded)).first;
      final label = find.descendant(of: railItem('Settings'), matching: find.text('Settings'));
      Offset labelFromIcon() => tester.getRect(label).centerLeft - tester.getRect(icon).centerRight;

      await hoverOpen(tester);
      final frames = <Offset>[];
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        frames.add(labelFromIcon());
      }
      await tester.pumpAndSettle();
      final open = labelFromIcon();

      for (final (frame, offset) in frames.indexed) {
        expect(offset.dx, closeTo(open.dx, 0.5), reason: 'frame $frame');
        expect(offset.dy, closeTo(open.dy, 0.5), reason: 'frame $frame');
      }
    });

    test('labels fade in over the first half of opening and drop at once closing', () {
      expect(NavigationRailItem.tvLabelOpacityFor(0, collapsing: false), 0.0);
      expect(NavigationRailItem.tvLabelOpacityFor(0.25, collapsing: false), closeTo(0.5, 1e-9));
      expect(NavigationRailItem.tvLabelOpacityFor(0.5, collapsing: false), 1.0);
      expect(NavigationRailItem.tvLabelOpacityFor(1, collapsing: true), 0.0);
    });

    test('TV eases out both ways; other platforms ease evenly', () async {
      await TvDetectionService.getInstance();
      TvDetectionService.setForceTVSync(true);
      expect(SideNavigationRailState.curveFor(collapsing: true), Curves.easeOutCubic);
      expect(SideNavigationRailState.curveFor(collapsing: false), Curves.easeOutCubic);

      TvDetectionService.setForceTVSync(false);
      expect(SideNavigationRailState.curveFor(collapsing: true), Curves.easeInOutCubic);
      expect(SideNavigationRailState.curveFor(collapsing: false), Curves.easeInOutCubic);

      expect(SideNavigationRailState.durationFor(collapsing: false), const Duration(milliseconds: 250));
      expect(SideNavigationRailState.durationFor(collapsing: true), const Duration(milliseconds: 275));
    });

    testWidgets('D-pad walks Home, every library, then Settings', (tester) async {
      final key = GlobalKey<SideNavigationRailState>();
      await pumpTvRail(tester, focused: true, key: key);

      key.currentState!.focusHomeItem();
      await tester.pumpAndSettle();
      for (final label in [for (var i = 1; i <= 6; i++) 'Library $i', 'Settings']) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
        expect(tester.widget<NavigationRailItem>(railItem(label)).focusNode.hasFocus, isTrue, reason: label);
      }
    });
  });
}
