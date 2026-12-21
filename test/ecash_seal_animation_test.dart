import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

/// Stands in for the send sheet: the scene in a scroll view, replaced by the
/// token once it is done, as the send screen does.
class Harness {
  final amount = ValueNotifier<String?>(null);
  final showing = ValueNotifier<bool>(true);
  int doneCalls = 0;

  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: cypherpunkNinjaTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ListenableBuilder(
              listenable: Listenable.merge([amount, showing]),
              builder:
                  (context, _) =>
                      showing.value
                          ? EcashSealAnimation(
                            sealedAmount: amount.value,
                            federationName: 'Test Federation',
                            onDone: () {
                              doneCalls++;
                              showing.value = false;
                            },
                          )
                          : const Text('token'),
            ),
          ),
        ),
      ),
    );
  }
}

final scene = find.byType(EcashSealAnimation);
final sealedCaption = find.text(l10n.ecashSignedAndSealed.toUpperCase());

void main() {
  testWidgets('stamps once the notes exist, then hands over by itself', (
    tester,
  ) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final harness = Harness();
    await harness.launch(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l10n.sealingEcashNotes), findsOneWidget);

    // The mint answers quickly, but the envelope is still sealed first.
    harness.amount.value = '1,000 sats';
    await tester.pump(const Duration(milliseconds: 1000));
    expect(sealedCaption, findsNothing);

    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(sealedCaption, findsOneWidget);
    expect(find.text('1,000 sats'), findsOneWidget);
    expect(find.text('Test Federation'), findsOneWidget);
    expect(haptics, [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.heavyImpact',
    ]);

    await tester.pump(const Duration(seconds: 3));
    expect(harness.doneCalls, 1);
    expect(find.text('token'), findsOneWidget);
  });

  testWidgets('holds the stamp until a slow mint answers', (tester) async {
    final harness = Harness();
    await harness.launch(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text(l10n.gettingChangeFromMint), findsOneWidget);

    // There is nothing to skip to yet.
    await tester.tap(scene);
    await tester.pump(const Duration(seconds: 1));
    expect(harness.doneCalls, 0);

    harness.amount.value = '1,000 sats';
    // The stamp starts from the frame that delivers the amount.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 400));
    expect(sealedCaption, findsOneWidget);
    expect(harness.doneCalls, 0);
  });

  testWidgets('a tap skips the rest once the notes exist', (tester) async {
    final harness = Harness();
    await harness.launch(tester);
    harness.amount.value = '1,000 sats';
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(scene);
    await tester.pump();
    expect(harness.doneCalls, 1);
    expect(find.text('token'), findsOneWidget);
  });

  testWidgets('can be dropped midway when the send fails', (tester) async {
    final harness = Harness();
    await harness.launch(tester);
    await tester.pump(const Duration(milliseconds: 800));

    harness.showing.value = false;
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(scene, findsNothing);
    expect(harness.doneCalls, 0);
  });

  // Screen sizes in logical pixels: a small phone, a common one, a large one;
  // and the small one again with the text size turned up.
  for (final (screen, textScale) in const [
    (Size(360, 640), 1.0),
    (Size(390, 844), 1.0),
    (Size(412, 915), 1.0),
    (Size(360, 640), 1.5),
  ]) {
    testWidgets('fits a sheet on a $screen screen at text size $textScale', (
      tester,
    ) async {
      tester.view.physicalSize = screen;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final harness = Harness();
      // Wide enough to wrap in the test font, which gives every glyph a full
      // em, if nothing stopped it.
      harness.amount.value = '1,000,000 sats';
      await harness.launch(tester);
      // Until the caption has settled.
      await tester.pump(const Duration(milliseconds: 3200));
      expect(tester.takeException(), isNull);

      // The send sheet is 80% of the screen, less its grab handle.
      final box = tester.getRect(scene);
      expect(box.width, screen.width - 32);
      expect(box.height, lessThan(screen.height * 0.8 - 28));

      final rows =
          [
            l10n.ecashSignedAndSealed.toUpperCase(),
            '1,000,000 sats',
            'Test Federation',
            l10n.tapToContinue,
          ].map((text) => tester.getRect(find.text(text))).toList();
      for (var i = 1; i < rows.length; i++) {
        expect(rows[i - 1].bottom, lessThanOrEqualTo(rows[i].top));
      }
      for (final row in rows) {
        expect(box.contains(row.topLeft), isTrue);
        expect(row.right, lessThanOrEqualTo(box.right));
        expect(row.bottom, lessThanOrEqualTo(box.bottom));
      }
    });
  }
}
