import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/main_screen_scope.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/profiles/active_profile_provider.dart';
import 'package:plezy/profiles/profile.dart';
import 'package:plezy/profiles/profile_avatar.dart';
import 'package:plezy/providers/hidden_libraries_provider.dart';
import 'package:plezy/providers/libraries_provider.dart';
import 'package:plezy/providers/multi_server_provider.dart';
import 'package:plezy/services/multi_server_manager.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/side_navigation_rail.dart';
import 'package:provider/provider.dart';
import '../test_helpers/multi_server_fixtures.dart';
import '../test_helpers/prefs.dart';
import '../test_helpers/profile_stack.dart';
import '../test_helpers/theme.dart';

const _profileName = 'Olie';

Future<GlobalKey<SideNavigationRailState>> _pumpRail(
  WidgetTester tester, {
  required bool tv,
  VoidCallback? refreshCurrentPage,
}) async {
  resetSharedPreferencesForTest();
  SettingsService.resetForTesting();
  LocaleSettings.setLocaleSync(AppLocale.en);
  TvDetectionService.debugSetAppleTVOverride(tv);
  addTearDown(() => TvDetectionService.debugSetAppleTVOverride(null));
  await SettingsService.getInstance();

  final stack = await ProfileStack.create();
  addTearDown(stack.dispose);
  final profile = Profile.local(id: 'p1', displayName: _profileName, createdAt: DateTime(2026, 1, 1));
  await stack.profiles.upsert(profile);
  await stack.storage.setActiveProfileId(profile.id);
  await stack.active.initialize();

  final libraries = LibrariesProvider();
  addTearDown(libraries.dispose);
  final hidden = HiddenLibrariesProvider();
  await hidden.ensureInitialized();
  addTearDown(hidden.dispose);
  final multiServer = testMultiServerProvider(MultiServerManager());
  addTearDown(multiServer.dispose);

  final railKey = GlobalKey<SideNavigationRailState>();
  await tester.pumpWidget(
    TranslationProvider(
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider<ActiveProfileProvider>.value(value: stack.active),
          ChangeNotifierProvider<LibrariesProvider>.value(value: libraries),
          ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hidden),
          ChangeNotifierProvider<MultiServerProvider>.value(value: multiServer),
        ],
        child: MaterialApp(
          theme: ThemeData(extensions: const [testMonoTokens]),
          home: Scaffold(
            body: SizedBox(
              height: 800,
              child: MainScreenFocusScope(
                focusSidebar: () {},
                sideNavigationWidth: 0,
                refreshCurrentPage: refreshCurrentPage,
                child: SideNavigationRail(
                  key: railKey,
                  selectedTab: NavigationTabId.discover,
                  isSidebarFocused: false,
                  onDestinationSelected: (_) {},
                  onLibrarySelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return railKey;
}

Finder _railItem(String label) => find.byWidgetPredicate((w) => w is NavigationRailItem && w.collapsedLabel == label);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('closed TV rail pins the profile above the centered destinations', (tester) async {
    await _pumpRail(tester, tv: true);

    final profileRect = tester.getRect(_railItem(_profileName));
    final homeRect = tester.getRect(_railItem('Home'));
    // Pinned near the top, clear of the vertically centered list below it.
    expect(profileRect.top, lessThan(100));
    expect(homeRect.top - profileRect.bottom, greaterThan(100));
  });

  testWidgets('D-pad up from Home reaches the profile item', (tester) async {
    final railKey = await _pumpRail(tester, tv: true);

    railKey.currentState!.focusHomeItem();
    await tester.pumpAndSettle();
    final home = tester.widget<NavigationRailItem>(_railItem('Home'));
    final profile = tester.widget<NavigationRailItem>(_railItem(_profileName));
    expect(home.focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(profile.focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(home.focusNode.hasFocus, isTrue);
  });

  testWidgets('profile item opens the profile menu with the moved toolbar actions', (tester) async {
    await _pumpRail(tester, tv: true);

    // Remote SELECT on the focused item (a tap on the closed rail only
    // expands it for touch).
    tester.widget<NavigationRailItem>(_railItem(_profileName)).focusNode.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text(t.common.refresh), findsOneWidget);
    expect(find.text(t.watchTogether.title), findsOneWidget);
    expect(find.text(t.companionRemote.title), findsOneWidget);
    expect(find.text(t.common.logout), findsOneWidget);
  });

  testWidgets('profile menu Refresh reloads the current page', (tester) async {
    var refreshes = 0;
    await _pumpRail(tester, tv: true, refreshCurrentPage: () => refreshes++);

    tester.widget<NavigationRailItem>(_railItem(_profileName)).focusNode.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.refresh));
    await tester.pumpAndSettle();

    expect(refreshes, 1);
  });

  testWidgets('non-TV rail has no profile item (the toolbar keeps its menu)', (tester) async {
    await _pumpRail(tester, tv: false);

    expect(_railItem(_profileName), findsNothing);
  });

  testWidgets('profile avatar keeps one size through the open/close morph', (tester) async {
    final railKey = await _pumpRail(tester, tv: true);
    Size avatarSize() => tester.getSize(find.byType(ProfileAvatar));
    expect(avatarSize(), const Size.square(NavigationRailItem.defaultIconSize));

    // Focusing a rail item opens the TV rail; then hand focus back out.
    railKey.currentState!.focusHomeItem();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(avatarSize(), const Size.square(NavigationRailItem.defaultIconSize), reason: 'opening frame $i');
    }
  });
}
