import 'dart:async';
import 'dart:math' as math;

import 'package:ecashapp/constants/transaction_key_labels.dart';
import 'package:ecashapp/constants/transaction_keys.dart';
import 'package:ecashapp/db.dart';
import 'package:ecashapp/detail_row.dart';
import 'package:ecashapp/extensions/build_context_l10n.dart';
import 'package:ecashapp/generated/app_localizations.dart';
import 'package:ecashapp/lib.dart';
import 'package:ecashapp/multimint.dart';
import 'package:ecashapp/providers/preferences_provider.dart';
import 'package:ecashapp/utils.dart';
import 'package:ecashapp/widgets/payment_animations/payment_animations.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// The outpoint a deposit event is about, which identifies the deposit.
String depositOutpoint(DepositEventKind event) => switch (event) {
  DepositEventKind_Mempool(field0: final e) => e.outpoint,
  DepositEventKind_AwaitingConfs(field0: final e) => e.outpoint,
  DepositEventKind_Confirmed(field0: final e) => e.outpoint,
  DepositEventKind_Claimed(field0: final e) => e.outpoint,
};

/// Where a deposit is, in a line.
String depositStatusMessage(AppLocalizations l10n, DepositEventKind event) {
  return switch (event) {
    DepositEventKind_Mempool() => l10n.txInMempool,
    // Once the tx is fully confirmed (0 confs left), the on-chain wait is over
    // and we're waiting on the ecash claim (for walletv2 this happens in the
    // background and isn't instant), so showing "0 confs left" would be
    // confusing.
    DepositEventKind_AwaitingConfs(field0: final e) =>
      e.needed == BigInt.zero
          ? l10n.txConfirmedClaimingEcash
          : l10n.txInBlockRemainingConfs(
            e.blockHeight.toString(),
            e.needed.toString(),
          ),
    DepositEventKind_Confirmed() => l10n.txConfirmedClaimingEcash,
    DepositEventKind_Claimed() => l10n.onchainDeposited,
  };
}

/// A pending deposit, followed live from when the sheet opens: the details,
/// and above them the deposit's blocks stacking up until it is claimed, when
/// the sheet closes.
class PendingDepositDetails extends StatefulWidget {
  final Icon icon;

  /// The deposit as it was when the sheet opened.
  final DepositEventKind event;
  final Map<String, String> details;
  final String? txid;
  final FederationSelector fed;

  const PendingDepositDetails({
    super.key,
    required this.icon,
    required this.event,
    required this.details,
    required this.txid,
    required this.fed,
  });

  @override
  State<PendingDepositDetails> createState() => _PendingDepositDetailsState();
}

class _PendingDepositDetailsState extends State<PendingDepositDetails> {
  late DepositEventKind _event = widget.event;
  StreamSubscription<DepositEventKind>? _updates;

  /// How many blocks the federation waits for. Only the awaiting events carry
  /// it, so it is kept for the confirmed and claimed ones after.
  int? _blocksRequired;

  @override
  void initState() {
    super.initState();
    _noteRequired(widget.event);
    final outpoint = depositOutpoint(widget.event);
    _updates = subscribeDeposits(federationId: widget.fed.federationId).listen((
      event,
    ) {
      if (!mounted || depositOutpoint(event) != outpoint) return;
      setState(() {
        _event = event;
        _noteRequired(event);
      });
    });
  }

  void _noteRequired(DepositEventKind event) {
    if (event case DepositEventKind_AwaitingConfs(field0: final e)) {
      _blocksRequired = e.blocksRequired.toInt();
    }
  }

  @override
  void dispose() {
    _updates?.cancel();
    super.dispose();
  }

  /// Claimed: the deposit is in the wallet and off the pending list, so the
  /// sheet goes. Just this sheet, even if something was opened over it.
  void _close() {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  Widget _buildAnimation(BuildContext context) {
    final bitcoinDisplay = context.select<PreferencesProvider, BitcoinDisplay>(
      (prefs) => prefs.bitcoinDisplay,
    );
    final (progress, needed, amount) = switch (_event) {
      DepositEventKind_Mempool(field0: final e) => (
        DepositProgress.mempool,
        0,
        e.amount,
      ),
      DepositEventKind_AwaitingConfs(field0: final e) => (
        e.needed == BigInt.zero
            ? DepositProgress.claiming
            : DepositProgress.confirming,
        e.needed.toInt(),
        e.amount,
      ),
      DepositEventKind_Confirmed(field0: final e) => (
        DepositProgress.claiming,
        0,
        e.amount,
      ),
      DepositEventKind_Claimed(field0: final e) => (
        DepositProgress.claimed,
        0,
        e.amount,
      ),
    };
    return LayoutBuilder(
      builder:
          (context, constraints) => SizedBox(
            height: math.min(
              constraints.maxWidth * 1.3,
              MediaQuery.sizeOf(context).height * 0.55,
            ),
            child: OnchainDepositAnimation(
              progress: progress,
              blocksNeeded: needed,
              blocksRequired: _blocksRequired,
              amountMsats: amount,
              formatAmount:
                  (msats) => formatBalance(msats, false, bitcoinDisplay),
              federationName: widget.fed.federationName,
              onDone: _close,
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final txid = widget.txid;
    final explorerUrl =
        txid != null ? explorerUrlForNetwork(txid, widget.fed.network) : null;
    final animated = !MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (animated) _buildAnimation(context),
        Row(
          children: [
            Icon(widget.icon.icon, color: theme.colorScheme.primary, size: 24),
            const SizedBox(width: 8),
            Text(
              context.l10n.pendingReceive,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          depositStatusMessage(context.l10n, _event),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.colorScheme.primary.withOpacity(0.25),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children:
                widget.details.entries.map((entry) {
                  if (entry.key == TransactionDetailKeys.txid) {
                    return CopyableDetailRow(
                      label: localizedTxLabel(context.l10n, entry.key),
                      value: entry.value,
                      abbreviate: true,
                      additionalAction:
                          explorerUrl != null
                              ? Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: IconButton(
                                  tooltip: context.l10n.viewOnBlockExplorer,
                                  iconSize: 20,
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.open_in_new,
                                    color: theme.colorScheme.secondary,
                                  ),
                                  onPressed:
                                      () async =>
                                          await showExplorerConfirmation(
                                            context,
                                            Uri.parse(explorerUrl),
                                          ),
                                ),
                              )
                              : null,
                    );
                  }

                  return CopyableDetailRow(
                    label: localizedTxLabel(context.l10n, entry.key),
                    value: entry.value,
                  );
                }).toList(),
          ),
        ),
      ],
    );
  }
}
