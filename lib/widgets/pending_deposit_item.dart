import 'package:flutter/material.dart';
import 'package:ecashapp/constants/transaction_keys.dart';
import 'package:ecashapp/db.dart';
import 'package:ecashapp/extensions/build_context_l10n.dart';
import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/lib.dart';
import 'package:ecashapp/multimint.dart';
import 'package:ecashapp/providers/preferences_provider.dart';
import 'package:ecashapp/theme.dart';
import 'package:ecashapp/utils.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:ecashapp/widgets/pending_deposit_details.dart';
import 'package:provider/provider.dart';

/// Mainnet's average time between blocks, for a rough estimate of the wait.
const int _kMainnetBlockMinutes = 10;

class PendingDepositItem extends StatelessWidget {
  final DepositEventKind event;
  final FederationSelector fed;

  /// On the coin at the start of the row, so a deposit arriving can be shown
  /// leaving from it.
  final GlobalKey? coinKey;

  const PendingDepositItem({
    super.key,
    required this.event,
    required this.fed,
    this.coinKey,
  });

  /// ppm → percentage: 10,000 ppm equals 1%. Mirrors the receive screen.
  String _formatRate(BigInt partsPerMillion) {
    final percent = partsPerMillion.toDouble() / 10000.0;
    return '${percent.toStringAsFixed(2)}% ($partsPerMillion ppm)';
  }

  void _onTap(
    BuildContext context,
    BigInt amount,
    String? txid,
    BitcoinDisplay bitcoinDisplay,
  ) {
    // Resolved before the await below so the async builder never reaches back
    // into a BuildContext across an async gap.
    final noFeeConfigured = context.l10n.noFeeConfigured;
    showAppModalBottomSheet(
      context: context,
      childBuilder: () async {
        final feeQuote = await getPeginFeeQuote(federationId: fed.federationId);
        return PendingDepositDetails(
          icon: const Icon(Icons.link, color: Colors.yellowAccent),
          event: event,
          txid: txid,
          fed: fed,
          details: {
            TransactionDetailKeys.amount: formatBalance(
              amount,
              false,
              bitcoinDisplay,
            ),
            if (txid != null) TransactionDetailKeys.txid: txid,
            // The peg-in fee has no single total: walletv2 scales the
            // federation fee with the deposit amount and adds a dynamic claim
            // fee, so surface the same components the receive screen does
            // rather than presenting a computed figure as authoritative.
            TransactionDetailKeys.federationBaseFee:
                feeQuote.baseFeeMsats == BigInt.zero
                    ? noFeeConfigured
                    : formatBalance(
                      feeQuote.baseFeeMsats,
                      false,
                      bitcoinDisplay,
                    ),
            if (feeQuote.partsPerMillion > BigInt.zero)
              TransactionDetailKeys.federationRate: _formatRate(
                feeQuote.partsPerMillion,
              ),
            if (feeQuote.onchainClaimFeeSats != null)
              TransactionDetailKeys.onchainClaimFee: formatBalance(
                feeQuote.onchainClaimFeeSats! * BigInt.from(1000),
                false,
                bitcoinDisplay,
              ),
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bitcoinDisplay = context.select<PreferencesProvider, BitcoinDisplay>(
      (prefs) => prefs.bitcoinDisplay,
    );
    final BigInt amount;
    final String? txid;
    switch (event) {
      case DepositEventKind_Mempool(field0: final e):
        (amount, txid) = (e.amount, e.txid);
      case DepositEventKind_AwaitingConfs(field0: final e):
        (amount, txid) = (e.amount, e.txid);
      case DepositEventKind_Confirmed(field0: final e):
        (amount, txid) = (e.amount, e.txid);
      case DepositEventKind_Claimed():
        return const SizedBox.shrink();
    }

    final formatted = formatBalance(amount, false, bitcoinDisplay);
    // A signet federation may be on a test chain with fast blocks, and the
    // network's name can't tell which, so only mainnet gets a time.
    final estimate =
        fed.network?.toLowerCase() == 'bitcoin'
            ? depositWaitEstimateFor(context.l10n, event)
            : null;
    final amountStyle = TextStyle(
      fontWeight: FontWeight.bold,
      color: Theme.of(context).colorScheme.primary,
    );

    return Card(
      elevation: 4,
      margin: const EdgeInsets.symmetric(vertical: 6),
      color: Theme.of(context).colorScheme.surface,
      child: ListTile(
        onTap: () => _onTap(context, amount, txid, bitcoinDisplay),
        leading: CircleAvatar(
          key: coinKey,
          backgroundColor: Theme.of(
            context,
          ).colorScheme.primary.withOpacity(0.1),
          child: const Icon(Icons.link, color: Colors.yellowAccent),
        ),
        title: Text(
          context.l10n.pendingReceive,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        subtitle: PendingDepositStatus(event: event),
        trailing:
            estimate == null
                ? Text(formatted, style: amountStyle)
                : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(formatted, style: amountStyle),
                    const SizedBox(height: 2),
                    Text(
                      estimate,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: Colors.grey),
                    ),
                  ],
                ),
      ),
    );
  }
}

/// Where a pending deposit is, at a glance: while it waits for blocks, a row of
/// them filling and how many are left.
class PendingDepositStatus extends StatelessWidget {
  final DepositEventKind event;

  const PendingDepositStatus({super.key, required this.event});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.bodyMedium;
    switch (event) {
      case DepositEventKind_Mempool():
        return Text(l10n.onchainWaitingForBlock, style: style);
      case DepositEventKind_AwaitingConfs(field0: final e)
          when e.needed > BigInt.zero:
        final needed = e.needed.toInt();
        // The federation can trail the chain by more than it should, so
        // there may be more to come than it normally waits for.
        final total =
            e.blocksRequired.toInt() > needed
                ? e.blocksRequired.toInt()
                : needed;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            DepositBlockBar(filled: total - needed, total: total),
            const SizedBox(height: 4),
            Text(l10n.onchainBlocksToGo(needed), style: style),
          ],
        );
      case DepositEventKind_AwaitingConfs():
      case DepositEventKind_Confirmed():
        return Text(l10n.onchainMintingEcash, style: style);
      case DepositEventKind_Claimed():
        return const SizedBox.shrink();
    }
  }
}

/// Roughly how long until [event]'s deposit is counted, at mainnet's pace;
/// null unless it is waiting for blocks.
String? depositWaitEstimateFor(AppLocalizations l10n, DepositEventKind event) {
  if (event case DepositEventKind_AwaitingConfs(
    field0: final e,
  ) when e.needed > BigInt.zero) {
    return depositWaitEstimate(l10n, e.needed.toInt() * _kMainnetBlockMinutes);
  }
  return null;
}

/// About [minutes], in minutes or hours as reads best.
String depositWaitEstimate(AppLocalizations l10n, int minutes) {
  if (minutes < 60) return l10n.onchainEtaMinutes(minutes);
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0
      ? l10n.onchainEtaHours(hours)
      : l10n.onchainEtaHoursMinutes(hours, rest);
}
