import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final l10n = lookupAppLocalizations(const Locale('en'));

const fiveGuardians = <JoinGuardian>[
  (name: 'Alice', online: true),
  (name: 'Bob', online: true),
  (name: 'Carol', online: false),
  (name: 'Dave', online: true),
  (name: 'Erin', online: true),
];

/// Stands in for the federation screen: the scene, fed the guardians and the
/// join's progress, and gone once it is done or the join failed.
class Harness {
  Harness(List<JoinGuardian> guardians) : guardians = ValueNotifier(guardians);

  final ValueNotifier<List<JoinGuardian>> guardians;
  final joined = ValueNotifier<bool>(false);
  final showing = ValueNotifier<bool>(true);
  int doneCalls = 0;

  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: cypherpunkNinjaTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ListenableBuilder(
          listenable: Listenable.merge([guardians, joined, showing]),
          builder:
              (context, _) =>
                  showing.value
                      ? FederationJoinAnimation(
                        federationName: 'Test Federation',
                        guardians: guardians.value,
                        threshold: 4,
                        joined: joined.value,
                        onDone: () => doneCalls++,
                      )
                      : const Text('preview'),
        ),
      ),
    );
  }
}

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

final scene = find.byType(FederationJoinAnimation);
final joinedCaption = find.text(l10n.federationJoined.toUpperCase());
const tick = 'HapticFeedbackType.selectionClick';

void main() {
  testWidgets('lights the online guardians, then forms the seal once joined', (
    tester,
  ) async {
    final haptics = recordHaptics(tester);
    final harness = Harness(fiveGuardians);
    await harness.launch(tester);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text(l10n.joinConnectingToGuardians), findsOneWidget);
    // Carol is offline, so only four light up.
    expect(haptics, List.filled(4, tick));

    harness.joined.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 600));
    expect(joinedCaption, findsOneWidget);
    expect(find.text('Test Federation'), findsOneWidget);
    expect(find.text(l10n.joinSecuredByGuardians(5)), findsOneWidget);
    expect(haptics.last, 'HapticFeedbackType.heavyImpact');

    await tester.pump(const Duration(seconds: 2));
    expect(harness.doneCalls, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(harness.doneCalls, 1);
  });

  testWidgets('waits for the join however long it takes', (tester) async {
    final harness = Harness(fiveGuardians);
    await harness.launch(tester);
    await tester.pump(const Duration(seconds: 15));
    expect(find.text(l10n.joinConnectingToGuardians), findsOneWidget);

    // There is nothing to skip to yet.
    await tester.tap(scene);
    await tester.pump(const Duration(seconds: 1));
    expect(harness.doneCalls, 0);
    expect(joinedCaption, findsNothing);
  });

  testWidgets('lights a guardian that comes online while joining', (
    tester,
  ) async {
    final haptics = recordHaptics(tester);
    final harness = Harness(fiveGuardians);
    await harness.launch(tester);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(haptics, List.filled(4, tick));

    harness.guardians.value = [
      for (final g in fiveGuardians) (name: g.name, online: true),
    ];
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(haptics, List.filled(5, tick));
  });

  testWidgets('a tap skips the rest once joined', (tester) async {
    final harness = Harness(fiveGuardians);
    await harness.launch(tester);
    harness.joined.value = true;
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(scene);
    await tester.pump();
    expect(harness.doneCalls, 1);
  });

  testWidgets('can be dropped midway when the join fails', (tester) async {
    final harness = Harness(fiveGuardians);
    await harness.launch(tester);
    await tester.pump(const Duration(milliseconds: 1500));

    harness.showing.value = false;
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(scene, findsNothing);
    expect(find.text('preview'), findsOneWidget);
    expect(harness.doneCalls, 0);
  });

  for (final (label, guardians, secured) in [
    ('no guardians known yet', const <JoinGuardian>[], null),
    ('one guardian', const [(name: 'Solo', online: true)], 1),
    (
      'more guardians than fit their names',
      [for (var i = 0; i < 16; i++) (name: 'Guardian $i', online: i.isEven)],
      16,
    ),
  ]) {
    testWidgets('plays through with $label', (tester) async {
      final harness = Harness(guardians);
      await harness.launch(tester);
      await tester.pump(const Duration(milliseconds: 1500));
      harness.joined.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      expect(joinedCaption, findsOneWidget);
      if (secured != null) {
        expect(find.text(l10n.joinSecuredByGuardians(secured)), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 3));
      expect(harness.doneCalls, 1);
    });
  }
}
