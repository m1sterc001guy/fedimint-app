import 'dart:async';

import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/widgets/ecash_envelope/ecash_envelope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

/// Opens the animation from a button, as the send screen does, and reports
/// when the call returns (the overlay has closed, or was never shown).
class Harness {
  final Completer<String> mint = Completer<String>();
  bool closed = false;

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
              (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed:
                        () => showEcashSealAnimation(
                          context: context,
                          sealedAmount: mint.future,
                          federationName: 'Test Federation',
                        ).then((_) => closed = true),
                    child: const Text('send'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('send'));
    await tester.pump();
  }
}

final overlay = find.byType(EcashSealAnimation);
final sealedCaption = find.text(l10n.ecashSignedAndSealed.toUpperCase());

void main() {
  testWidgets('stamps once the notes exist, then closes by itself', (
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
    expect(find.text(l10n.sealingEcashNotes), findsOneWidget);

    // The mint answers quickly, but the envelope is still sealed first.
    harness.mint.complete('1,000 sats');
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

    await tester.pumpAndSettle();
    expect(overlay, findsNothing);
    expect(harness.closed, isTrue);
  });

  testWidgets('holds the stamp until a slow mint answers', (tester) async {
    final harness = Harness();
    await harness.launch(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text(l10n.gettingChangeFromMint), findsOneWidget);

    // There is nothing to skip to yet.
    await tester.tap(overlay);
    await tester.pump(const Duration(seconds: 1));
    expect(overlay, findsOneWidget);

    harness.mint.complete('1,000 sats');
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pump(const Duration(milliseconds: 400));
    expect(sealedCaption, findsOneWidget);
    expect(overlay, findsOneWidget);
  });

  testWidgets('a tap skips the rest once the notes exist', (tester) async {
    final harness = Harness();
    await harness.launch(tester);
    harness.mint.complete('1,000 sats');
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(overlay);
    await tester.pump();
    // Well before the sequence would have ended on its own.
    await tester.pump(const Duration(milliseconds: 500));
    expect(overlay, findsNothing);
    expect(harness.closed, isTrue);
  });

  testWidgets('gets out of the way at once when the send fails', (
    tester,
  ) async {
    final harness = Harness();
    await harness.launch(tester);
    await tester.pump(const Duration(milliseconds: 300));

    harness.mint.completeError(Exception('mint unreachable'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(overlay, findsNothing);
    expect(harness.closed, isTrue);
  });

  testWidgets('is skipped when the platform asks for reduced motion', (
    tester,
  ) async {
    final harness = Harness();
    await harness.launch(tester, reduceMotion: true);
    expect(overlay, findsNothing);
    expect(harness.closed, isTrue);

    // Nobody listens to the send any more, and its failure must not surface
    // as an unhandled error.
    harness.mint.completeError(Exception('mint unreachable'));
    await tester.pump();
  });
}
