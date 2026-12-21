import 'package:ecashapp/db.dart';
import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/providers/preferences_provider.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/utils.dart';
import 'package:ecashapp/widgets/dashboard_balance.dart';
import 'package:ecashapp/widgets/rolling_amount.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  // The real balance, as the dashboard shows it, with preferences from a
  // provider. Its amount is formatted inside the rolling amount's build.
  testWidgets('counts the dashboard balance up as funds arrive', (
    tester,
  ) async {
    final balance = ValueNotifier<BigInt?>(BigInt.from(1500000000));
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PreferencesProvider(),
        child: MaterialApp(
          theme: cypherpunkNinjaTheme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: balance,
              builder:
                  (_, msats, _) => DashboardBalance(
                    balanceMsats: msats,
                    isLoading: false,
                    recovering: false,
                    btcPrices: const {},
                    isLoadingPrices: false,
                    pricesFailed: false,
                  ),
            ),
          ),
        ),
      ),
    );
    String shown(int msats) =>
        formatBalance(BigInt.from(msats), false, BitcoinDisplay.bip177);
    expect(tester.takeException(), isNull);
    expect(find.text(shown(1500000000)), findsOneWidget);

    balance.value = BigInt.from(1750000000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text(shown(1750000000)), findsNothing);

    await tester.pump(RollingAmount.duration);
    expect(tester.takeException(), isNull);
    expect(find.text(shown(1750000000)), findsOneWidget);
  });
}
