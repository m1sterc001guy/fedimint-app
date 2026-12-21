import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/multimint.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:ecashapp/widgets/pending_deposit_item.dart';
import 'package:ecashapp/widgets/rolling_amount.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

Widget app(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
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
    home: Scaffold(body: Center(child: child)),
  );
}

DepositEventKind awaiting(int needed, int required) =>
    DepositEventKind.awaitingConfs(
      AwaitingConfsEvent(
        amount: BigInt.from(250000000),
        outpoint: 'tx:0',
        blockHeight: BigInt.from(870000),
        needed: BigInt.from(needed),
        blocksRequired: BigInt.from(required),
        txid: 'tx',
      ),
    );

void main() {
  group('PendingDepositStatus', () {
    testWidgets('waits for a block before it is mined', (tester) async {
      await tester.pumpWidget(
        app(
          PendingDepositStatus(
            event: DepositEventKind.mempool(
              MempoolEvent(
                amount: BigInt.from(250000000),
                outpoint: 'tx:0',
                txid: 'tx',
              ),
            ),
          ),
        ),
      );
      expect(find.text(l10n.onchainWaitingForBlock), findsOneWidget);
      expect(find.byType(DepositBlockBar), findsNothing);
    });

    testWidgets('shows the blocks so far and how many are left', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(PendingDepositStatus(event: awaiting(3, 10))),
      );
      final bar = tester.widget<DepositBlockBar>(find.byType(DepositBlockBar));
      expect((bar.filled, bar.total), (7, 10));
      expect(find.text(l10n.onchainBlocksToGo(3)), findsOneWidget);
    });

    test('estimates the wait only while blocks are to come', () {
      expect(
        depositWaitEstimateFor(l10n, awaiting(3, 10)),
        l10n.onchainEtaMinutes(30),
      );
      expect(depositWaitEstimateFor(l10n, awaiting(0, 10)), isNull);
    });

    testWidgets('counts a federation running behind as more to come', (
      tester,
    ) async {
      await tester.pumpWidget(app(PendingDepositStatus(event: awaiting(9, 7))));
      final bar = tester.widget<DepositBlockBar>(find.byType(DepositBlockBar));
      expect((bar.filled, bar.total), (0, 9));
    });

    testWidgets('says the ecash is being minted once confirmed', (
      tester,
    ) async {
      await tester.pumpWidget(app(PendingDepositStatus(event: awaiting(0, 7))));
      expect(find.text(l10n.onchainMintingEcash), findsOneWidget);
    });

    test('puts long waits in hours', () {
      expect(depositWaitEstimate(l10n, 40), l10n.onchainEtaMinutes(40));
      expect(depositWaitEstimate(l10n, 120), l10n.onchainEtaHours(2));
      expect(
        depositWaitEstimate(l10n, 100),
        l10n.onchainEtaHoursMinutes(1, 40),
      );
    });
  });

  group('DepositBlockBar', () {
    testWidgets('draws a long wait with no more than its most blocks', (
      tester,
    ) async {
      await tester.pumpWidget(app(const DepositBlockBar(filled: 3, total: 40)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      final width = tester.getSize(find.byType(DepositBlockBar)).width;
      await tester.pumpWidget(app(const DepositBlockBar(filled: 3, total: 12)));
      expect(tester.getSize(find.byType(DepositBlockBar)).width, width);
    });

    testWidgets('pops in a block as it arrives', (tester) async {
      final filled = ValueNotifier(2);
      await tester.pumpWidget(
        app(
          ValueListenableBuilder(
            valueListenable: filled,
            builder: (_, f, _) => DepositBlockBar(filled: f, total: 7),
          ),
        ),
      );
      filled.value = 3;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });
  });

  group('RollingAmount', () {
    String sats(BigInt? msats) =>
        msats == null ? '-' : '${msats ~/ BigInt.from(1000)} sats';

    Future<ValueNotifier<BigInt?>> launch(
      WidgetTester tester, {
      bool reduceMotion = false,
    }) async {
      final value = ValueNotifier<BigInt?>(BigInt.from(1000000));
      await tester.pumpWidget(
        app(
          ValueListenableBuilder(
            valueListenable: value,
            builder:
                (_, msats, _) => RollingAmount(
                  msats: msats,
                  format: sats,
                  glowColor: Colors.blue,
                ),
          ),
          reduceMotion: reduceMotion,
        ),
      );
      return value;
    }

    testWidgets('counts up to a larger balance', (tester) async {
      final value = await launch(tester);
      expect(find.text('1000 sats'), findsOneWidget);

      value.value = BigInt.from(21000000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final halfway = tester.widget<Text>(find.byType(Text)).data!;
      expect(halfway, isNot('1000 sats'));
      expect(halfway, isNot('21000 sats'));

      await tester.pump(RollingAmount.duration);
      expect(find.text('21000 sats'), findsOneWidget);
    });

    testWidgets('shows a smaller balance at once', (tester) async {
      final value = await launch(tester);
      value.value = BigInt.from(400000);
      await tester.pump();
      expect(find.text('400 sats'), findsOneWidget);
    });

    testWidgets('shows a larger balance at once with reduced motion', (
      tester,
    ) async {
      final value = await launch(tester, reduceMotion: true);
      value.value = BigInt.from(21000000);
      await tester.pump();
      expect(find.text('21000 sats'), findsOneWidget);
    });
  });

  group('showDepositArrival', () {
    /// Opens the app and returns how to claim, and how often it has landed.
    Future<(Future<void> Function(), int Function())> launch(
      WidgetTester tester, {
      bool reduceMotion = false,
    }) async {
      var landed = 0;
      await tester.pumpWidget(
        app(
          Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => showDepositArrival(
                        context: context,
                        from: const Offset(80, 500),
                        to: const Rect.fromLTWH(100, 100, 200, 60),
                        onLanded: () => landed++,
                      ),
                  child: const Text('claim'),
                ),
          ),
          reduceMotion: reduceMotion,
        ),
      );
      Future<void> claim() async {
        await tester.tap(find.text('claim'));
        await tester.pump();
      }

      return (claim, () => landed);
    }

    testWidgets('lands once, then gets out of the way', (tester) async {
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
      final (claim, landed) = await launch(tester);
      final overlays = find.byType(IgnorePointer);
      final before = tester.widgetList(overlays).length;
      await claim();
      expect(tester.widgetList(overlays).length, before + 1);

      await tester.pump(const Duration(milliseconds: 900));
      expect(landed(), 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(landed(), 1);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(landed(), 1);
      expect(tester.widgetList(overlays).length, before);
      expect(haptics, [
        'HapticFeedbackType.lightImpact',
        for (var i = 0; i < 4; i++) 'HapticFeedbackType.selectionClick',
      ]);
    });

    testWidgets('lands at once with reduced motion', (tester) async {
      final (claim, landed) = await launch(tester, reduceMotion: true);
      await claim();
      expect(landed(), 1);
    });
  });
}
