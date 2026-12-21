import 'dart:async';

import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

String sats(BigInt msats) => '${msats ~/ BigInt.from(1000)} sats';

/// Opens the animation from a sheet-like route, as the redeem prompt does, and
/// records what the call returned.
class Harness {
  final Completer<void> mint = Completer<void>();
  bool? played;

  Future<void> launch(WidgetTester tester, {bool reduceMotion = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: cypherpunkNinjaTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(disableAnimations: reduceMotion),
              child: child!,
            ),
        home: Builder(
          builder:
              (context) => TextButton(
                onPressed:
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('sheet')),
                      ),
                    ),
                child: const Text('open'),
              ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final sheet = tester.element(find.text('sheet'));
    showEcashUnsealAnimation(
      context: sheet,
      redeemed: mint.future,
      amountMsats: BigInt.from(1000000),
      formatAmount: sats,
      federationName: 'Test Federation',
    ).then((value) => played = value);
    await tester.pump();
  }
}

final overlay = find.byType(EcashUnsealAnimation);
final redeemedCaption = find.text(l10n.ecashVerifiedAndRedeemed.toUpperCase());

void main() {
  testWidgets('breaks the seal once redeemed, counts up, then closes', (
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
    expect(overlay, findsOneWidget);
    expect(find.text(l10n.redeemingWithMint), findsOneWidget);

    // The mint answers at once, but the envelope lands and is checked first.
    harness.mint.complete();
    await tester.pump(const Duration(milliseconds: 500));
    expect(redeemedCaption, findsNothing);

    await tester.pump(const Duration(milliseconds: 1000));
    await tester.pump(const Duration(milliseconds: 400));
    expect(redeemedCaption, findsOneWidget);
    expect(find.text('Test Federation'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2000));
    expect(find.text('+1000 sats'), findsOneWidget);
    expect(haptics, [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.heavyImpact',
      for (var i = 0; i < 4; i++) 'HapticFeedbackType.selectionClick',
    ]);

    await tester.pumpAndSettle();
    expect(overlay, findsNothing);
    expect(harness.played, isTrue);
  });

  testWidgets('holds the seal while the mint is slow', (tester) async {
    final harness = Harness();
    await harness.launch(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text(l10n.redeemingWithMint), findsOneWidget);

    // There is nothing to skip to yet.
    await tester.tap(overlay);
    await tester.pump(const Duration(seconds: 1));
    expect(overlay, findsOneWidget);

    harness.mint.complete();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 400));
    expect(redeemedCaption, findsOneWidget);
    expect(overlay, findsOneWidget);
  });

  testWidgets('a tap skips the rest once redeemed', (tester) async {
    final harness = Harness();
    await harness.launch(tester);
    harness.mint.complete();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(overlay);
    await tester.pump();
    // Well before the sequence would have ended on its own.
    await tester.pump(const Duration(milliseconds: 500));
    expect(overlay, findsNothing);
    expect(harness.played, isTrue);
  });

  testWidgets('is gone before the caller navigates after a failure', (
    tester,
  ) async {
    final harness = Harness();
    await harness.launch(tester);
    await tester.pump(const Duration(milliseconds: 300));

    harness.mint.completeError(Exception('already spent'));
    await tester.pump();
    expect(harness.played, isTrue);

    // What the redeem prompt does next: close its own sheet. That must take
    // the sheet, not the overlay above it.
    Navigator.of(tester.element(find.text('sheet'))).pop();
    await tester.pumpAndSettle();
    expect(overlay, findsNothing);
    expect(find.text('sheet'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('is skipped when the platform asks for reduced motion', (
    tester,
  ) async {
    final harness = Harness();
    await harness.launch(tester, reduceMotion: true);
    expect(overlay, findsNothing);
    // So the caller falls back to its plain success screen.
    expect(harness.played, isFalse);

    // Nobody listens to the redeem any more, and its failure must not surface
    // as an unhandled error.
    harness.mint.completeError(Exception('already spent'));
    await tester.pump();
  });
}
