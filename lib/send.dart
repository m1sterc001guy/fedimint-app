import 'package:ecashapp/app_error.dart';
import 'package:ecashapp/error_helper.dart';
import 'package:ecashapp/extensions/build_context_l10n.dart';
import 'package:ecashapp/failure.dart';
import 'package:ecashapp/lib.dart';
import 'package:ecashapp/multimint.dart';
import 'package:ecashapp/providers/preferences_provider.dart';
import 'package:ecashapp/success.dart';
import 'package:ecashapp/utils.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class SendPayment extends StatefulWidget {
  final FederationSelector fed;
  final String invoice;

  /// Set when the invoice was resolved from a Lightning Address, so the
  /// destination can be shown in the transaction details.
  final String? lnAddress;
  final BigInt amountMsats;
  final String gateway;
  final bool isLnv2;
  final BigInt amountMsatsWithFees;
  final BigInt federationFeeMsats;
  final BigInt gatewayFeeMsats;

  const SendPayment({
    super.key,
    required this.fed,
    required this.amountMsats,
    required this.gateway,
    required this.isLnv2,
    required this.invoice,
    required this.amountMsatsWithFees,
    required this.federationFeeMsats,
    required this.gatewayFeeMsats,
    this.lnAddress,
  });

  @override
  State<SendPayment> createState() => _SendPaymentState();
}

class _SendPaymentState extends State<SendPayment> {
  bool _isSending = true;

  /// The amount paid, once the payment has gone through, for the animation's
  /// finale.
  String? _paidAmount;

  /// The payment's amount, once it has failed and its ecash is back in the
  /// wallet, for the animation's refund.
  String? _refundedAmount;

  @override
  void initState() {
    super.initState();
    _payInvoice();
  }

  Future<OperationId> _sendPayment() async {
    return await send(
      federationId: widget.fed.federationId,
      invoice: widget.invoice,
      gateway: widget.gateway,
      isLnv2: widget.isLnv2,
      amountWithFees: widget.amountMsatsWithFees,
      federationFeeMsats: widget.federationFeeMsats,
      gatewayFeeMsats: widget.gatewayFeeMsats,
      lnAddress: widget.lnAddress,
    );
  }

  void _payInvoice() async {
    try {
      final operationId = await _sendPayment();
      final finalState = await awaitSend(
        federationId: widget.fed.federationId,
        operationId: operationId,
      );

      if (!mounted) return;

      if (finalState is LightningSendOutcome_Success) {
        if (!MediaQuery.disableAnimationsOf(context)) {
          // The animation plays its finale and then leaves the screen itself.
          setState(() {
            _paidAmount = formatBalance(
              widget.amountMsats,
              false,
              context.read<PreferencesProvider>().bitcoinDisplay,
            );
          });
          return;
        }

        // Navigate to Success screen
        Navigator.push(
          context,
          MaterialPageRoute(
            builder:
                (context) => Success(
                  lightning: true,
                  received: false,
                  amountMsats: widget.amountMsats,
                ),
          ),
        );

        await Future.delayed(const Duration(seconds: 4));

        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      } else if (finalState is LightningSendOutcome_Failure) {
        AppLogger.instance.error(
          'Payment was unsuccessful: ${finalState.field0}',
        );

        // Refunded: the ecash is back in the wallet, which the animation can
        // show. Any other failure gets the failure screen, which says why.
        if (finalState.field0 is EcashAppError_PaymentRefunded &&
            !MediaQuery.disableAnimationsOf(context)) {
          setState(() {
            _refundedAmount = formatBalance(
              widget.amountMsats,
              false,
              context.read<PreferencesProvider>().bitcoinDisplay,
            );
          });
          return;
        }

        // Navigate to Failure screen with the typed error so the screen can
        // render a specific reason.
        Navigator.push(
          context,
          MaterialPageRoute(
            builder:
                (context) => Failure(
                  amountMsats: widget.amountMsats,
                  error: finalState.field0,
                ),
          ),
        );

        await Future.delayed(const Duration(seconds: 4));

        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      }
    } catch (e) {
      AppLogger.instance.error('Error while sending payment: $e');
      if (!mounted) return;
      showErrorToast(context, e);
      Navigator.of(context).pop(); // Close modal on failure
    }

    if (mounted) {
      setState(() {
        _isSending = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Plays while the gateway pays; a failure is pushed over it as before.
    if (!MediaQuery.disableAnimationsOf(context)) {
      return LightningSendAnimation(
        paidAmount: _paidAmount,
        refundedAmount: _refundedAmount,
        federationName: widget.fed.federationName,
        onDone: () => Navigator.of(context).popUntil((route) => route.isFirst),
      );
    }

    final theme = Theme.of(context);

    return Center(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        child:
            _isSending
                ? Column(
                  key: const ValueKey('sending'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 24),
                    CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation(
                        theme.colorScheme.primary,
                      ),
                      strokeWidth: 3,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      context.l10n.sendingPayment,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                )
                : const SizedBox.shrink(), // Replaced by Success screen
      ),
    );
  }
}
