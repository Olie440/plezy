import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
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
import '../test_helpers/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final tv in [true, false]) {
    testWidgets('closing ${tv ? 'TV' : 'desktop'} rail hides labels before the strip narrows', (tester) async {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      LocaleSettings.setLocaleSync(AppLocale.en);
      TvDetectionService.debugSetAppleTVOverride(tv);
      addTearDown(() => TvDetectionService.debugSetAppleTVOverride(null));
      await SettingsService.getInstance();
      final lp = LibrariesProvider();
      final hp = HiddenLibrariesProvider();
      await hp.ensureInitialized();
      final mp = testMultiServerProvider(MultiServerManager());
      final focused = ValueNotifier(true);

      await tester.pumpWidget(
        TranslationProvider(
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<LibrariesProvider>.value(value: lp),
              ChangeNotifierProvider<HiddenLibrariesProvider>.value(value: hp),
              ChangeNotifierProvider<MultiServerProvider>.value(value: mp),
            ],
            child: MaterialApp(
              theme: ThemeData(extensions: const [testMonoTokens]),
              home: Scaffold(
                body: ValueListenableBuilder<bool>(
                  valueListenable: focused,
                  builder: (context, f, _) => SideNavigationRail(
                    selectedTab: NavigationTabId.discover,
                    isSidebarFocused: f,
                    onDestinationSelected: (_) {},
                    onLibrarySelected: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      double railWidth() => tester
          .getSize(find.descendant(of: find.byType(SideNavigationRail), matching: find.byType(AnimatedContainer)).first)
          .width;
      double homeAlpha() {
        final home = find.text('Home');
        if (home.evaluate().isEmpty) return 0;
        return tester.renderObject<RenderParagraph>(home.first).text.style?.color?.a ?? 1;
      }

      expect(homeAlpha(), 1.0);
      focused.value = false;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        // A label lingering at the strip's edge while it narrows reads as a
        // flash of "Home" on close (most visibly on the transparent TV rail).
        if (railWidth() < 130) expect(homeAlpha(), 0.0, reason: 'rail ${railWidth()}px wide at frame $i');
      }
      await tester.pumpAndSettle();
      // Closed, the label stays laid out (so opening needn't build it on its
      // first frame) but fully transparent.
      expect(homeAlpha(), 0.0);
      lp.dispose();
      hp.dispose();
      mp.dispose();
    });
  }
}
