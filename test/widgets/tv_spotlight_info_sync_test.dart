import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/cycling_media_backdrop.dart';
import 'package:plezy/widgets/tv_spotlight_background.dart';

import '../test_helpers/prefs.dart';

// No artwork: the backdrop fades to its fallback colour at once, so the item
// counts as shown on the next frame.
const _first = MediaItem.plex(id: 'movie_1', kind: MediaKind.movie, title: 'First Movie');
const _second = MediaItem.plex(id: 'movie_2', kind: MediaKind.movie, title: 'Second Movie');

// Artwork whose local file check never completes under fake async: its
// backdrop stays pending, so it never counts as shown.
final _slowArtwork = JellyfinMediaItem(
  id: 'show_1',
  kind: MediaKind.show,
  title: 'Slow Artwork Show',
  artPath: '/never/resolves.png',
  backdropPaths: const ['/never/resolves.png'],
  serverId: 'server-1',
);

Future<void> _pumpSpotlight(WidgetTester tester, MediaItem item) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    TranslationProvider(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(
            child: TvSpotlightBackground(
              item: item,
              client: null,
              allowNetwork: false,
              contentTop: 80,
              contentBottom: 200,
              localArtworkPathResolver: (path) => path,
            ),
          ),
        ),
      ),
    ),
  );
}

double _opacityOf(WidgetTester tester, String title) {
  final fade = tester.widget<FadeTransition>(
    find.ancestor(of: find.text(title), matching: find.byType(FadeTransition)).first,
  );
  return fade.opacity.value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    LocaleSettings.setLocaleSync(AppLocale.en);
    await SettingsService.getInstance();
  });

  testWidgets('info changes as the new artwork starts showing, cross-fading with it', (tester) async {
    await _pumpSpotlight(tester, _first);
    await tester.pump(const Duration(seconds: 1));

    await _pumpSpotlight(tester, _second);
    await tester.pump();
    await tester.pump();
    expect(find.text('Second Movie'), findsOneWidget, reason: 'well before the 300 ms fallback');
    expect(find.text('First Movie'), findsOneWidget, reason: 'the old info fades out, not cuts');

    // Mid-fade the two opacities sum to one, like the artwork's layers.
    await tester.pump(CyclingMediaBackdrop.defaultFadeDuration ~/ 2);
    expect(_opacityOf(tester, 'First Movie') + _opacityOf(tester, 'Second Movie'), closeTo(1, 0.001));

    await tester.pump(CyclingMediaBackdrop.defaultFadeDuration);
    expect(find.text('First Movie'), findsNothing);
    expect(_opacityOf(tester, 'Second Movie'), 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('info holds the previous item until slow artwork shows, at most 300 ms', (tester) async {
    await _pumpSpotlight(tester, _first);
    await tester.pump(const Duration(seconds: 1));

    await _pumpSpotlight(tester, _slowArtwork);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Slow Artwork Show'), findsNothing);
    expect(find.text('First Movie'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.text('Slow Artwork Show'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
