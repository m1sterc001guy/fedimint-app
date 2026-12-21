import 'dart:async';
import 'package:ecashapp/db.dart';
import 'package:ecashapp/extensions/build_context_l10n.dart';
import 'package:ecashapp/providers/preferences_provider.dart';
import 'package:ecashapp/utils.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

/// The screen that ends a payment. A Lightning receive plays its animation,
/// given the federation's name to show; everything else, and everything when
/// the platform asks for reduced motion, gets a tick and the amount.
class Success extends StatefulWidget {
  final bool lightning;
  final bool received;
  final BigInt amountMsats;
  final String? txid;
  final String? federationName;
  final VoidCallback? onCompleted;

  const Success({
    super.key,
    required this.lightning,
    required this.received,
    required this.amountMsats,
    this.txid,
    this.federationName,
    this.onCompleted,
  });

  @override
  State<Success> createState() => _SuccessState();
}

class _SuccessState extends State<Success> {
  Timer? _autoDismissTimer;

  /// Decided once, on the first build.
  bool? _animated;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_animated != null) return;
    _animated =
        widget.lightning &&
        widget.received &&
        widget.federationName != null &&
        !MediaQuery.disableAnimationsOf(context);
    // The animation ends itself; the plain screen goes after a moment.
    if (!_animated!) _startAutoDismissTimer();
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    super.dispose();
  }

  void _startAutoDismissTimer() {
    _autoDismissTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        widget.onCompleted?.call();
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
  }

  void _dismissNow() {
    _autoDismissTimer?.cancel();
    widget.onCompleted?.call();
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final bitcoinDisplay = context.select<PreferencesProvider, BitcoinDisplay>(
      (prefs) => prefs.bitcoinDisplay,
    );
    if (_animated!) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: LightningReceiveAnimation(
          amountMsats: widget.amountMsats,
          formatAmount: (msats) => formatBalance(msats, false, bitcoinDisplay),
          federationName: widget.federationName!,
          onDone: _dismissNow,
        ),
      );
    }
    final displayAmount = formatBalance(
      widget.amountMsats,
      false,
      bitcoinDisplay,
    );
    final successMessage =
        widget.received
            ? context.l10n.youReceived(displayAmount)
            : context.l10n.youSent(displayAmount);

    return Scaffold(
      body: GestureDetector(
        onTap: _dismissNow,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Main Animated Success Content (centered)
            Center(
              child: Animate(
                effects: [
                  ScaleEffect(duration: 600.ms, curve: Curves.easeOutBack),
                  FadeEffect(duration: 600.ms, curve: Curves.easeIn),
                ],
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Blue Circle with Check Icon
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withOpacity(0.8),
                      ),
                      padding: const EdgeInsets.all(24),
                      child: const Icon(
                        Icons.check,
                        size: 64,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Success message
                    Text(
                      successMessage,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    if (widget.txid != null) ...[
                      Text(
                        context.l10n.transactionId,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey[600],
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        widget.txid!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[400],
                          fontFamily: 'monospace',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
