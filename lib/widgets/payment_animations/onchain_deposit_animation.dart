part of 'payment_animations.dart';

/// How far an on-chain deposit has got on its way into the wallet.
enum DepositProgress {
  /// Broadcast, waiting to be mined.
  mempool,

  /// Mined, waiting for enough blocks on top before the federation counts it.
  confirming,

  /// Counted, and the federation is issuing the ecash.
  claiming,

  /// In the wallet.
  claimed,
}

/// The on-chain deposit animation, following a deposit live.
///
/// The bitcoin waits over an empty block until it is mined, then sits inside
/// its block at the bottom of a stack of slots, one for each block the
/// federation waits for. Those that came before the scene opened are already
/// in place; each one that arrives while it is open drops into the next slot. Once the federation
/// counts the deposit, the stack glows while it issues the ecash, and when it
/// has, the coin rises out of the stack, turns from bitcoin to ecash and
/// bursts into notes, while the amount counts up.
///
/// [progress] and [blocksNeeded] follow the deposit as it goes;
/// [blocksRequired] is how many blocks the federation waits for in all, once
/// known. [onDone] is called once, when the claim's finale ends or a tap skips
/// it.
class OnchainDepositAnimation extends StatefulWidget {
  final DepositProgress progress;

  /// Blocks still to come, while [DepositProgress.confirming].
  final int blocksNeeded;
  final int? blocksRequired;
  final BigInt amountMsats;
  final String Function(BigInt msats) formatAmount;
  final String federationName;
  final VoidCallback onDone;

  const OnchainDepositAnimation({
    super.key,
    required this.progress,
    required this.blocksNeeded,
    this.blocksRequired,
    required this.amountMsats,
    required this.formatAmount,
    required this.federationName,
    required this.onDone,
  });

  @override
  State<OnchainDepositAnimation> createState() =>
      _OnchainDepositAnimationState();
}

/// The most slots shown, enough for walletv1's mainnet finality delay of 10;
/// a deposit needing more fills the slots as it gets within range.
const int _kMaxSlots = 10;

const double _kDepositIntroEnd = 600;
const double _kCoinIntoBlock = 380;
const double _kBlockDrop = 300;

/// Blocks that arrive together drop one after another, this far apart.
const double _kBlockStagger = 250;

// The claim's finale, in ms from when it starts.
const double _kRiseEnd = 450;
const double _kBurstAt = 550;
const double _kNoteSpread = 300;
const double _kNoteStaggerOut = 90;
const double _kDepositCaptionAt = 650;
const double _kDepositDone = 3400;

/// When note [i] settles after the burst, in ms from the finale's start.
double _depositNoteAt(int i) => _kBurstAt + i * _kNoteStaggerOut + _kNoteSpread;

class _OnchainDepositAnimationState
    extends _SceneState<OnchainDepositAnimation, _ChainLayout> {
  /// Slots above the deposit's block. Fixed once known, so the stack doesn't
  /// change size as blocks arrive.
  late int _slots;

  /// When the deposit's block was mined, in scene time; far in the past if it
  /// already was when the scene began, null while it is in the mempool.
  double? _minedAt;

  /// When each filled slot's block landed, in scene time; far in the past for
  /// those already there when the scene began.
  final List<double> _arrivals = [];
  double? _claimingAt;
  bool _shownResult = false;
  int _landingsFelt = 0;
  bool _burstFelt = false;
  int _notesFelt = 0;

  @override
  String get federationName => widget.federationName;

  @override
  bool get canSkip => widget.progress == DepositProgress.claimed;

  @override
  bool get showsResult => _shownResult;

  @override
  _Stage get stage => _Stage.sheet;

  @override
  void onFinished() => widget.onDone();

  @override
  void initState() {
    super.initState();
    final progress = widget.progress;
    _slots = _slotsFor(progress);
    if (progress != DepositProgress.mempool) _minedAt = _longAgo;
    _follow(opening: true);
  }

  /// Far enough in the past that whatever happened then has finished.
  static const double _longAgo = -1e9;

  /// How many slots to show. Not yet mined, it is unknown how many blocks it
  /// will need, so there are none until it is.
  int _slotsFor(DepositProgress progress) {
    if (progress == DepositProgress.mempool) return 0;
    final needed =
        progress == DepositProgress.confirming ? widget.blocksNeeded : 0;
    final slots = math.max(widget.blocksRequired ?? 0, needed);
    return slots.clamp(
      progress == DepositProgress.confirming ? 1 : 0,
      _kMaxSlots,
    );
  }

  @override
  void didUpdateWidget(OnchainDepositAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  /// Catches the scene up with where the deposit is now. On [opening], the
  /// blocks already there are put in place rather than dropped in.
  void _follow({bool opening = false}) {
    final t = clock.t;
    final progress = widget.progress;
    if (progress != DepositProgress.mempool && _minedAt == null) {
      _minedAt = t;
      _slots = _slotsFor(progress);
    }
    if (progress == DepositProgress.confirming) {
      // Every slot not still to come is filled. With more blocks to come than
      // there are slots, none fill until the deposit gets within range.
      final filled = _slots - widget.blocksNeeded;
      if (filled > _arrivals.length) {
        _land(filled - _arrivals.length, already: opening);
      }
    }
    if (progress.index >= DepositProgress.claiming.index) {
      _claimingAt ??= opening ? _longAgo : t;
      // Whatever slots are left fill now: the federation has counted it.
      _land(_slots - _arrivals.length, already: opening);
    }
    if (progress == DepositProgress.claimed && clock.endingStart == null) {
      final lastLanding =
          _arrivals.isEmpty ? 0.0 : _arrivals.last + _kBlockDrop + 300;
      clock.endingStart = math.max(
        math.max(t, lastLanding),
        math.max(_kDepositIntroEnd, (_minedAt ?? t) + _kCoinIntoBlock + 200),
      );
    }
  }

  /// [count] more blocks landing, one after another, or [already] there.
  void _land(int count, {bool already = false}) {
    for (var k = 0; k < count && _arrivals.length < _slots; k++) {
      if (already) {
        _arrivals.add(_longAgo);
        continue;
      }
      final after =
          _arrivals.isEmpty ? clock.t : _arrivals.last + _kBlockStagger;
      _arrivals.add(math.max(clock.t, after) + _kBlockDrop);
    }
  }

  @override
  void onTick(double t) {
    while (_landingsFelt < _arrivals.length && t >= _arrivals[_landingsFelt]) {
      // Only the blocks seen landing.
      if (_arrivals[_landingsFelt] > _longAgo) HapticFeedback.lightImpact();
      _landingsFelt++;
    }
    final start = clock.endingStart;
    if (start == null) return;
    if (!_burstFelt && t >= start + _kBurstAt) {
      _burstFelt = true;
      HapticFeedback.heavyImpact();
    }
    while (_notesFelt < _kNoteCount &&
        t >= start + _depositNoteAt(_notesFelt)) {
      _notesFelt++;
      HapticFeedback.selectionClick();
    }
    if (!_shownResult && t >= start + _kDepositCaptionAt) {
      setState(() => _shownResult = true);
    }
    if (t >= start + _kDepositDone) close();
  }

  @override
  _ChainLayout createLayout(Size size, TextScaler textScaler) =>
      _ChainLayout.deposit(size, textScaler, _slots);

  @override
  CustomPainter createPainter(
    BuildContext context,
    _ChainLayout layout,
    _SceneArt? art,
  ) => _OnchainDepositPainter(
    clock: clock,
    layout: layout,
    art: art,
    slots: _slots,
    minedAt: _minedAt,
    arrivals: List.of(_arrivals),
    claimingAt: _claimingAt,
  );

  @override
  Widget buildCaption(BuildContext context) {
    final l10n = context.l10n;
    if (_shownResult) {
      return captionSwitcher(
        resultCaption(
          title: l10n.onchainDeposited,
          amount: _CountingAmount(
            clock: clock,
            time: () => clock.t - (clock.endingStart ?? clock.t),
            arrivalAt: _depositNoteAt,
            total: widget.amountMsats,
            format: widget.formatAmount,
          ),
        ),
      );
    }
    return captionSwitcher(
      statusCaption(switch (widget.progress) {
        DepositProgress.mempool => l10n.onchainWaitingForBlock,
        DepositProgress.confirming => l10n.onchainBlocksToGo(
          widget.blocksNeeded,
        ),
        DepositProgress.claiming ||
        DepositProgress.claimed => l10n.onchainMintingEcash,
      }),
    );
  }
}

class _OnchainDepositPainter extends CustomPainter {
  _OnchainDepositPainter({
    required this.clock,
    required this.layout,
    required this.art,
    required this.slots,
    required this.minedAt,
    required this.arrivals,
    required this.claimingAt,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _ChainLayout layout;
  final _SceneArt? art;
  final int slots;
  final double? minedAt;
  final List<double> arrivals;
  final double? claimingAt;

  @override
  void paint(Canvas canvas, Size size) {
    final art = this.art;
    if (art == null) return;
    final l = layout;
    final t = clock.t;
    final start = clock.endingStart;
    final te = start == null ? null : t - start;
    final burst = te != null && te >= _kBurstAt ? te - _kBurstAt : null;

    _paintBackdrop(canvas, l, t, burst);
    canvas.save();
    _applyCamera(canvas, l, burst);

    final appear = _ease(Curves.easeOut, t, 0, _kDepositIntroEnd);
    // The stack steps back once the coin has left it.
    final stackAlpha =
        appear * (te == null ? 1 : 1 - 0.65 * _progress(te, 0, _kBurstAt));
    final s = l.blockSize;
    final pulse = 0.5 + 0.5 * math.sin(t * 0.004);
    final claiming =
        claimingAt == null ? 0.0 : _progress(t, claimingAt!, claimingAt! + 400);
    // The slots appear once the deposit is mined and it is known how many.
    final slotsIn =
        minedAt == null ? 0.0 : _progress(t, minedAt!, minedAt! + 500);

    // The slots above, the next one to fill pulsing; drawn top down, so each
    // block covers the one above's lower faces.
    for (var i = slots; i >= 1; i--) {
      final filled = i <= arrivals.length;
      final c = l.stacked(i);
      if (!filled) {
        final next = i == arrivals.length + 1 && minedAt != null;
        _paintBlock(
          canvas,
          c,
          s,
          look: _BlockLook.ghost,
          edge: _amber,
          alpha: stackAlpha * slotsIn * (next ? 0.55 + 0.45 * pulse : 0.45),
        );
        continue;
      }
      final landsAt = arrivals[i - 1];
      final drop = Curves.easeInCubic.transform(
        _progress(t, landsAt - _kBlockDrop, landsAt),
      );
      if (drop <= 0) {
        _paintBlock(
          canvas,
          c,
          s,
          look: _BlockLook.ghost,
          edge: _amber,
          alpha: stackAlpha * 0.45,
        );
        continue;
      }
      _paintBlock(
        canvas,
        c - Offset(0, s * 3 * (1 - drop)),
        s,
        look: _BlockLook.solid,
        edge: _amber,
        alpha: stackAlpha * _progress(drop, 0, 0.3),
        glow: 0.3 * claiming * (0.6 + 0.4 * pulse),
      );
    }

    _paintBase(canvas, l, art, t, te, stackAlpha, claiming, pulse);
    for (final (k, landsAt) in arrivals.indexed) {
      _paintThud(canvas, l.stacked(k + 1), s, t - landsAt);
    }
    if (minedAt != null) {
      _paintThud(canvas, l.block, s, t - minedAt! - _kCoinIntoBlock);
    }
    if (te != null) _paintFinale(canvas, l, art, t, te);
    canvas.restore();
  }

  /// The deposit's own block, holding the coin once it is mined.
  void _paintBase(
    Canvas canvas,
    _ChainLayout l,
    _SceneArt art,
    double t,
    double? te,
    double alpha,
    double claiming,
    double pulse,
  ) {
    final s = l.blockSize;
    final insideScale = s * 0.62 / (art.coinExtent / 2);
    final hover = l.block - Offset(0, s * 2.6 + s * 0.15 * math.sin(t * 0.003));
    final mined = minedAt;
    if (mined == null) {
      _paintBlock(
        canvas,
        l.block,
        s,
        look: _BlockLook.ghost,
        edge: _amber,
        alpha: alpha * (0.55 + 0.45 * pulse),
      );
      _paintCoin(
        canvas,
        art,
        hover,
        scale: insideScale * 1.4,
        spin: t * 0.002,
        alpha: alpha,
      );
      return;
    }
    final into = Curves.easeInCubic.transform(
      _progress(t, mined, mined + _kCoinIntoBlock),
    );
    // Once the finale starts, the coin is the finale's to draw.
    if (te == null) {
      _paintCoin(
        canvas,
        art,
        Offset.lerp(hover, l.block, into)!,
        scale: _lerp(insideScale * 1.4, insideScale, into),
        spin: (1 - into) * t * 0.002,
        alpha: alpha,
        glow: 0.5 + 0.3 * claiming,
      );
    }
    _paintBlock(
      canvas,
      l.block,
      s,
      look: into >= 1 ? _BlockLook.glass : _BlockLook.ghost,
      edge: _amber,
      alpha: alpha,
      glow: into >= 1 ? 0.35 + 0.4 * claiming * pulse : 0,
    );
  }

  /// The coin rising out of the stack, turning to ecash and bursting into
  /// notes.
  void _paintFinale(
    Canvas canvas,
    _ChainLayout l,
    _SceneArt art,
    double t,
    double te,
  ) {
    final s = l.blockSize;
    final insideScale = s * 0.62 / (art.coinExtent / 2);
    if (te < _kBurstAt + 60) {
      final rise = Curves.easeInOutCubic.transform(_progress(te, 0, _kRiseEnd));
      _paintCoin(
        canvas,
        art,
        Offset.lerp(l.block, l.coin, rise)!,
        scale:
            _lerp(insideScale, 0.8, rise) *
            (1 - _progress(te, _kBurstAt, _kBurstAt + 60)),
        spin: te * 0.012,
        blue: _progress(te, 350, _kBurstAt),
        heat: _progress(te, 420, _kBurstAt),
        glow: 0.6,
      );
    }
    for (var i = 0; i < _kNoteCount; i++) {
      final out = _kBurstAt + i * _kNoteStaggerOut;
      final p = _progress(te, out, out + _kNoteSpread);
      if (p <= 0) continue;
      final k = i - (_kNoteCount - 1) / 2;
      final fan = _Pose(
        l.coin + Offset(k * l.width * 0.17, k * k * l.width * 0.015),
        k * 0.12,
        0.5,
        1,
      );
      final e = Curves.easeOutBack.transform(p);
      final settled = te - _depositNoteAt(i);
      _paintNote(
        canvas,
        l,
        art.notes[i],
        _Pose(
          Offset.lerp(l.coin, fan.center, e)!,
          fan.rotation * e,
          _lerp(0.1, fan.scale, Curves.easeOutCubic.transform(p)),
          _progress(p, 0, 0.3),
        ),
        settled >= 0 ? 0.8 * math.exp(-settled / 160) : 0,
        heat: 1 - _progress(p, 0.2, 1),
      );
    }
    if (te >= _kBurstAt) _paintImpact(canvas, l, te - _kBurstAt);
  }

  @override
  bool shouldRepaint(_OnchainDepositPainter oldDelegate) => true;
}
