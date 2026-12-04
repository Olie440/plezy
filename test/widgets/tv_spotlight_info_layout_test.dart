import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/layout_constants.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/tv_spotlight_background.dart';

import '../test_helpers/prefs.dart';

const _contentTop = 80.0;
const _contentBottom = 200.0;
const _summary = 'A short summary for the spotlight.';

const _item = MediaItem.plex(id: 'movie_1', kind: MediaKind.movie, title: 'Spotlight Movie', summary: _summary);

Future<void> _pumpSpotlight(WidgetTester tester, {Alignment? infoAlignment, ThemeData? theme}) async {
  await SettingsService.getInstance();
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SizedBox.expand(
            child: infoAlignment == null
                ? const TvSpotlightBackground(
                    item: _item,
                    client: null,
                    allowNetwork: false,
                    compact: true,
                    contentTop: _contentTop,
                    contentBottom: _contentBottom,
                  )
                : TvSpotlightBackground(
                    item: _item,
                    client: null,
                    allowNetwork: false,
                    compact: true,
                    contentTop: _contentTop,
                    contentBottom: _contentBottom,
                    infoAlignment: infoAlignment,
                  ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(true);
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  tearDown(() => TvDetectionService.debugSetAppleTVOverride(null));

  Rect infoRect(WidgetTester tester) =>
      tester.getRect(find.ancestor(of: find.text(_summary), matching: find.byType(Column)).first);

  testWidgets('spotlight info sits on the bottom of its region by default', (tester) async {
    await _pumpSpotlight(tester);

    expect(infoRect(tester).bottom, closeTo(1080 - _contentBottom, 0.5));
  });

  testWidgets('top-aligned spotlight info is pinned to the top of its region', (tester) async {
    await _pumpSpotlight(tester, infoAlignment: Alignment.topLeft);

    expect(infoRect(tester).top, closeTo(_contentTop, 0.5));
  });

  testWidgets('compact spotlight summary uses the smaller body size', (tester) async {
    await _pumpSpotlight(tester);

    final summary = tester.widget<Text>(find.text(_summary));
    expect(summary.style?.fontSize, closeTo(16 * TvLayoutConstants.scaleForSize(const Size(1920, 1080)), 0.01));
  });

  testWidgets('spotlight summary is plain white on a dark theme', (tester) async {
    await _pumpSpotlight(tester, theme: ThemeData.dark());

    expect(tester.widget<Text>(find.text(_summary)).style?.color, Colors.white);
  });
}
