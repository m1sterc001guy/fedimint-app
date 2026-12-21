import 'package:ecashapp/db.dart';
import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/providers/preferences_provider.dart';
import 'package:ecashapp/success.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/utils.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

String sats(BigInt msats) => '${msats ~/ BigInt.from(1000)} sats';

/// Records haptics for the rest of the test.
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

Widget app(Widget home, {bool reduceMotion = false}) {
  return ChangeNotifierProvider(
    create: (_) => PreferencesProvider(),
    child: MaterialApp(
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
      home: home,
    ),
  );
}

/// Stands in for the payment screen: the scene, given the amount once the
/// payment goes through, and gone once it is done or the payment failed.
class SendHarness {
  final paid = ValueNotifier<String?>(null);
  final refunded = ValueNotifier<String?>(null);
  final showing = ValueNotifier<bool>(true);
  int doneCalls = 0;

  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(
      app(
        ListenableBuilder(
          listenable: Listenable.merge([paid, refunded, showing]),
          builder:
              (context, _) =>
                  showing.value
                      ? LightningSendAnimation(
                        paidAmount: paid.value,
                        refundedAmount: refunded.value,
                        federationName: 'Test Federation',
                        onDone: () => doneCalls++,
                      )
                      : const Text('failure'),
        ),
      ),
    );
  }
}

final sendScene = find.byType(LightningSendAnimation);
final paidCaption = find.text(l10n.lightningPaid.toUpperCase());

void main() {
  group('LightningSendAnimation', () {
    testWidgets('burns the notes, finds a route, then strikes once paid', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final harness = SendHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(l10n.lightningSendingToGateway), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 2000));
      expect(find.text(l10n.lightningFindingRoute), findsOneWidget);
      // One tick for each note the gateway took.
      expect(haptics, [
        for (var i = 0; i < 4; i++) 'HapticFeedbackType.selectionClick',
      ]);

      harness.paid.value = '21,000 sats';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(paidCaption, findsOneWidget);
      expect(find.text('21,000 sats'), findsOneWidget);
      expect(find.text('Test Federation'), findsOneWidget);
      expect(haptics.last, 'HapticFeedbackType.heavyImpact');

      await tester.pump(const Duration(seconds: 3));
      expect(harness.doneCalls, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(harness.doneCalls, 1);
    });

    testWidgets('waits for the payment however long it takes', (tester) async {
      final harness = SendHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(seconds: 20));
      expect(find.text(l10n.lightningFindingRoute), findsOneWidget);

      // There is nothing to skip to yet.
      await tester.tap(sendScene);
      await tester.pump(const Duration(seconds: 1));
      expect(harness.doneCalls, 0);
      expect(paidCaption, findsNothing);
    });

    testWidgets('brings the notes back when the payment is refunded', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final harness = SendHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 2500));
      expect(find.text(l10n.lightningFindingRoute), findsOneWidget);

      harness.refunded.value = '21,000 sats';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.text(l10n.lightningPaymentFailed.toUpperCase()),
        findsOneWidget,
      );
      expect(find.text('21,000 sats'), findsOneWidget);
      expect(find.text(l10n.lightningEcashReturned), findsOneWidget);
      expect(paidCaption, findsNothing);

      await tester.pump(const Duration(milliseconds: 800));
      // The four notes the gateway took, the fizzle (no heavy thud: nothing
      // landed), and the four coming back.
      expect(haptics, [
        for (var i = 0; i < 4; i++) 'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.mediumImpact',
        for (var i = 0; i < 4; i++) 'HapticFeedbackType.selectionClick',
      ]);

      await tester.pump(const Duration(seconds: 2));
      expect(harness.doneCalls, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(harness.doneCalls, 1);
    });

    testWidgets('a tap skips the rest once refunded', (tester) async {
      final harness = SendHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(seconds: 3));
      harness.refunded.value = '21,000 sats';
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(sendScene);
      await tester.pump();
      expect(harness.doneCalls, 1);
    });

    testWidgets('a tap skips the rest once paid', (tester) async {
      final harness = SendHarness();
      await harness.launch(tester);
      harness.paid.value = '21,000 sats';
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(sendScene);
      await tester.pump();
      expect(harness.doneCalls, 1);
    });

    testWidgets('can be dropped midway when the payment fails', (tester) async {
      final harness = SendHarness();
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 2500));

      harness.showing.value = false;
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(sendScene, findsNothing);
      expect(find.text('failure'), findsOneWidget);
      expect(harness.doneCalls, 0);
    });
  });

  group('LightningReceiveAnimation', () {
    Future<int Function()> launch(WidgetTester tester) async {
      var doneCalls = 0;
      await tester.pumpWidget(
        app(
          LightningReceiveAnimation(
            amountMsats: BigInt.from(21000000),
            formatAmount: sats,
            federationName: 'Test Federation',
            onDone: () => doneCalls++,
          ),
        ),
      );
      return () => doneCalls;
    }

    testWidgets('strikes, mints the notes and counts up to the amount', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final doneCalls = await launch(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(l10n.lightningReceived.toUpperCase()), findsNothing);

      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(l10n.lightningReceived.toUpperCase()), findsOneWidget);
      expect(find.text('Test Federation'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.text('+21000 sats'), findsOneWidget);
      expect(haptics, [
        'HapticFeedbackType.heavyImpact',
        for (var i = 0; i < 4; i++) 'HapticFeedbackType.selectionClick',
      ]);

      await tester.pump(const Duration(seconds: 1));
      expect(doneCalls(), 1);
      await tester.pump(const Duration(seconds: 1));
      expect(doneCalls(), 1);
    });

    testWidgets('a tap skips it at any point', (tester) async {
      final doneCalls = await launch(tester);
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.byType(LightningReceiveAnimation));
      await tester.pump();
      expect(doneCalls(), 1);
    });
  });

  group('Success', () {
    // As the screen formats it with the default preferences.
    final shown = formatBalance(
      BigInt.from(21000000),
      false,
      BitcoinDisplay.bip177,
    );

    Future<void> open(
      WidgetTester tester,
      Success success, {
      bool reduceMotion = false,
    }) async {
      await tester.pumpWidget(
        app(
          Builder(
            builder:
                (context) => TextButton(
                  onPressed:
                      () => Navigator.of(
                        context,
                      ).push(MaterialPageRoute<void>(builder: (_) => success)),
                  child: const Text('home'),
                ),
          ),
          reduceMotion: reduceMotion,
        ),
      );
      await tester.tap(find.text('home'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    final receive = Success(
      lightning: true,
      received: true,
      amountMsats: BigInt.from(21000000),
      federationName: 'Test Federation',
    );

    testWidgets('plays the animation for a Lightning receive, then leaves', (
      tester,
    ) async {
      await open(tester, receive);
      expect(find.byType(LightningReceiveAnimation), findsOneWidget);

      // Past the old fixed four seconds: the animation decides when to go.
      await tester.pump(const Duration(milliseconds: 2500));
      expect(find.byType(LightningReceiveAnimation), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();
      expect(find.byType(Success), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('shows the plain screen when asked for reduced motion', (
      tester,
    ) async {
      await open(tester, receive, reduceMotion: true);
      expect(find.byType(LightningReceiveAnimation), findsNothing);
      expect(find.text(l10n.youReceived(shown)), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.byType(Success), findsNothing);
    });

    testWidgets('shows the plain screen for other payments', (tester) async {
      await open(
        tester,
        Success(
          lightning: false,
          received: false,
          amountMsats: BigInt.from(21000000),
        ),
      );
      expect(find.byType(LightningReceiveAnimation), findsNothing);
      expect(find.text(l10n.youSent(shown)), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  });
}
