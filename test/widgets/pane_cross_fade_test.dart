import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/pane_cross_fade.dart';

void main() {
  Future<GlobalKey<PaneCrossFadeState>> pumpPane(WidgetTester tester, String pane) async {
    final key = GlobalKey<PaneCrossFadeState>();
    await tester.pumpWidget(_Pane(fadeKey: key, pane: pane));
    return key;
  }

  testWidgets('fades the outgoing pane out over the incoming one, then drops it', (tester) async {
    final key = await pumpPane(tester, 'Home');
    expect(find.byType(RawImage), findsNothing);

    key.currentState!.begin();
    await tester.pumpWidget(_Pane(fadeKey: key, pane: 'Movies'));

    expect(key.currentState!.isFading, isTrue);
    expect(find.text('Movies'), findsOneWidget, reason: 'the incoming pane builds beneath the fade');
    final overlay = tester.widget<RawImage>(find.byType(RawImage));
    expect(overlay.opacity!.value, 1.0, reason: 'the outgoing pane starts fully opaque');

    await tester.pump(const Duration(milliseconds: 150));
    expect(overlay.opacity!.value, inExclusiveRange(0.0, 1.0));

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(key.currentState!.isFading, isFalse);
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('a switch mid-fade starts over from what is on screen', (tester) async {
    final key = await pumpPane(tester, 'Home');

    key.currentState!.begin();
    await tester.pumpWidget(_Pane(fadeKey: key, pane: 'Movies'));
    await tester.pump(const Duration(milliseconds: 150));

    key.currentState!.begin();
    await tester.pumpWidget(_Pane(fadeKey: key, pane: 'Shows'));
    expect(find.byType(RawImage), findsOneWidget);
    expect(tester.widget<RawImage>(find.byType(RawImage)).opacity!.value, 1.0);

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    expect(find.text('Shows'), findsOneWidget);
  });

  testWidgets('the fading pane does not take taps', (tester) async {
    final key = GlobalKey<PaneCrossFadeState>();
    var taps = 0;
    Widget build() => MaterialApp(
      home: PaneCrossFade(
        key: key,
        child: Center(
          child: TextButton(onPressed: () => taps++, child: const Text('Play')),
        ),
      ),
    );
    await tester.pumpWidget(build());

    key.currentState!.begin();
    await tester.pumpWidget(build());
    await tester.tap(find.text('Play'));
    expect(taps, 1);

    await tester.pumpAndSettle();
  });
}

class _Pane extends StatelessWidget {
  const _Pane({required this.fadeKey, required this.pane});

  final GlobalKey<PaneCrossFadeState> fadeKey;
  final String pane;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: PaneCrossFade(
      key: fadeKey,
      child: ColoredBox(
        color: Colors.black,
        child: Center(child: Text(pane)),
      ),
    ),
  );
}
