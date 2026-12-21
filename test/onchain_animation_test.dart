import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

const tick = 'HapticFeedbackType.selectionClick';
const thud = 'HapticFeedbackType.lightImpact';
const heavy = 'HapticFeedbackType.heavyImpact';

List<Object?> recordHaptics(WidgetTester tester) {
  final haptics = <Object?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return haptics;
}

/// In a scroll view, as in a sheet, so the scenes size themselves.
Widget sheet(Widget child) {
  return MaterialApp(
    theme: cypherpunkNinjaTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: child,
      ),
    ),
  );
}

class WithdrawHarness {
  final sent = ValueNotifier<String?>(null);
  final showing = ValueNotifier<bool>(true);
  int doneCalls = 0;

  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(
      sheet(
        ListenableBuilder(
          listenable: Listenable.merge([sent, showing]),
          builder:
              (context, _) =>
                  showing.value
                      ? OnchainSendAnimation(
                        sentAmount: sent.value,
                        federationName: 'Test Federation',
                        onDone: () => doneCalls++,
                      )
                      : const Text('form'),
        ),
      ),
    );
  }
}

class DepositHarness {
  final progress = ValueNotifier<DepositProgress>(DepositProgress.mempool);
  final needed = ValueNotifier<int>(0);
  int? required;
  int doneCalls = 0;

  void update(DepositProgress p, [int n = 0]) {
    needed.value = n;
    progress.value = p;
  }

  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(
      sheet(
        SizedBox(
          height: 460,
          child: ListenableBuilder(
            listenable: Listenable.merge([progress, needed]),
            builder:
                (context, _) => OnchainDepositAnimation(
                  progress: progress.value,
                  blocksNeeded: needed.value,
                  blocksRequired: required,
                  amountMsats: BigInt.from(250000000),
                  formatAmount: (m) => '${m ~/ BigInt.from(1000)} sats',
                  federationName: 'Test Federation',
                  onDone: () => doneCalls++,
                ),
          ),
        ),
      ),
    );
  }
}

void main() {
  group('OnchainSendAnimation', () {
    final withdrawScene = find.byType(OnchainSendAnimation);

    testWidgets('melts the notes, waits for the signing, then drops the coin', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final harness = WithdrawHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(l10n.onchainMeltingNotes), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.text(l10n.onchainGuardiansSigning), findsOneWidget);
      expect(haptics, List.filled(4, tick));

      harness.sent.value = '250,000 sats';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(l10n.onchainSent.toUpperCase()), findsOneWidget);
      expect(find.text('250,000 sats'), findsOneWidget);
      expect(find.text(l10n.onchainWaitingForConfirmation), findsOneWidget);
      expect(haptics.last, heavy);

      await tester.pump(const Duration(seconds: 2));
      expect(harness.doneCalls, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(harness.doneCalls, 1);
    });

    testWidgets('waits for the federation however long it takes', (
      tester,
    ) async {
      final harness = WithdrawHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(seconds: 20));
      expect(find.text(l10n.onchainGuardiansSigning), findsOneWidget);

      await tester.tap(withdrawScene);
      await tester.pump(const Duration(seconds: 1));
      expect(harness.doneCalls, 0);
    });

    testWidgets('a tap skips the rest once the transaction is out', (
      tester,
    ) async {
      final harness = WithdrawHarness();
      await harness.launch(tester);
      harness.sent.value = '250,000 sats';
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(withdrawScene);
      await tester.pump();
      expect(harness.doneCalls, 1);
    });

    testWidgets('can be dropped midway when the withdrawal fails', (
      tester,
    ) async {
      final harness = WithdrawHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(seconds: 2));

      harness.showing.value = false;
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(withdrawScene, findsNothing);
      expect(find.text('form'), findsOneWidget);
      expect(harness.doneCalls, 0);
    });
  });

  group('OnchainDepositAnimation', () {
    final depositScene = find.byType(OnchainDepositAnimation);

    testWidgets('follows a deposit from the mempool into the wallet', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final harness = DepositHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text(l10n.onchainWaitingForBlock), findsOneWidget);

      // Mined, three blocks to go.
      harness.update(DepositProgress.confirming, 3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text(l10n.onchainBlocksToGo(3)), findsOneWidget);
      expect(haptics, isEmpty);

      // A block arrives: one thud.
      harness.update(DepositProgress.confirming, 2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(l10n.onchainBlocksToGo(2)), findsOneWidget);
      expect(haptics, [thud]);

      // Counted: the last two land at once.
      harness.update(DepositProgress.claiming);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text(l10n.onchainMintingEcash), findsOneWidget);
      expect(haptics, [thud, thud, thud]);
      // Nothing to skip to yet.
      await tester.tap(depositScene);
      await tester.pump();
      expect(harness.doneCalls, 0);

      harness.update(DepositProgress.claimed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 1000));
      expect(find.text(l10n.onchainDeposited.toUpperCase()), findsOneWidget);
      // Counted up once every note has landed.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('+250000 sats'), findsOneWidget);
      expect(haptics.skip(3), [heavy, tick, tick, tick, tick]);

      await tester.pump(const Duration(seconds: 2));
      expect(harness.doneCalls, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(harness.doneCalls, 1);
    });

    testWidgets('fills no slots until a long wait is within range', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final harness = DepositHarness();
      harness.update(DepositProgress.confirming, 12);
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.text(l10n.onchainBlocksToGo(12)), findsOneWidget);

      // Ten slots: still more to come than there are.
      harness.update(DepositProgress.confirming, 11);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(haptics, isEmpty);

      // Within range: one slot's worth has arrived.
      harness.update(DepositProgress.confirming, 9);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(haptics, [thud]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the blocks that came before it opened as in place', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final harness = DepositHarness()..required = 7;
      // Three of seven blocks are in: they are there, not dropped in again.
      harness.update(DepositProgress.confirming, 4);
      await harness.launch(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(l10n.onchainBlocksToGo(4)), findsOneWidget);
      expect(haptics, isEmpty);

      // The next one is seen landing.
      harness.update(DepositProgress.confirming, 3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(haptics, [thud]);
    });

    testWidgets('a tap skips the finale once claimed', (tester) async {
      final harness = DepositHarness();
      harness.update(DepositProgress.claiming);
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 700));
      harness.update(DepositProgress.claimed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(depositScene);
      await tester.pump();
      expect(harness.doneCalls, 1);
    });
  });
}
