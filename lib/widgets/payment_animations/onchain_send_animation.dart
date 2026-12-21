part of 'payment_animations.dart';

/// The on-chain withdrawal animation, played in the send sheet while the
/// federation pays out.
///
/// The notes melt into a bitcoin: the federation takes the ecash and pays the
/// same value out on-chain. While its guardians sign the transaction, a ring
/// of signatures fills around the coin. Once it is broadcast, the coin drops
/// into the slot of the next block, where it waits to be mined, and rings
/// spread from it across the network.
///
/// [sentAmount] is null while the federation works, then the formatted
/// amount once the transaction is out; the coin waits for it. [onDone] is
/// called once, when the sequence ends or a tap skips it after the broadcast.
/// If the withdrawal fails, the parent stops showing it.
///
/// Give it a bounded width. If the height is left open, as in a sheet's scroll
/// view, it takes one that suits the width.
class OnchainSendAnimation extends StatefulWidget {
  final String? sentAmount;
  final String federationName;
  final VoidCallback onDone;

  const OnchainSendAnimation({
    super.key,
    required this.sentAmount,
    required this.federationName,
    required this.onDone,
  });

  @override
  State<OnchainSendAnimation> createState() => _OnchainSendAnimationState();
}

// Timeline of the intro, in ms from the start of the animation.
const double _kMeltNotesInEnd = 450;

/// The top note melts first.
const double _kMeltStart = 500;
const double _kMeltStagger = 170;
const double _kMeltDuration = 420;

/// The earliest the coin may drop, however quickly the transaction is out,
/// so the notes have all melted first.
const double _kWithdrawIntroEnd = 1600;

// Timeline of the drop, in ms from when it starts.
const double _kSignLock = 200;
const double _kCoinLands = 560;
const double _kWithdrawCaptionDelay = 120;

/// When the scene closes on its own, after the drop starts.
const double _kWithdrawDone = 2700;

/// How many signatures the ring around the coin shows.
const int _kSignatures = 7;

/// When note [i] has melted into the coin, in ms from the start.
double _meltEndAt(int i) =>
    _kMeltStart + (_kNoteCount - 1 - i) * _kMeltStagger + _kMeltDuration;

enum _WithdrawPhase { melting, signing, sent }

class _OnchainSendAnimationState
    extends _SceneState<OnchainSendAnimation, _ChainLayout> {
  _WithdrawPhase _phase = _WithdrawPhase.melting;
  int _meltsFelt = 0;
  bool _landFelt = false;

  @override
  String get federationName => widget.federationName;

  @override
  bool get canSkip => widget.sentAmount != null;

  @override
  bool get showsResult => _phase == _WithdrawPhase.sent;

  @override
  _Stage get stage => _Stage.sheet;

  @override
  void onFinished() => widget.onDone();

  @override
  void initState() {
    super.initState();
    if (widget.sentAmount != null) _startDrop();
  }

  @override
  void didUpdateWidget(OnchainSendAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sentAmount == null && widget.sentAmount != null) {
      _startDrop();
    }
  }

  void _startDrop() {
    clock.endingStart = math.max(_kWithdrawIntroEnd, clock.t);
  }

  @override
  void onTick(double t) {
    // A tick for each note melting into the coin.
    while (_meltsFelt < _kNoteCount &&
        t >= _meltEndAt(_kNoteCount - 1 - _meltsFelt)) {
      _meltsFelt++;
      HapticFeedback.selectionClick();
    }
    final drop = clock.endingStart;
    if (!_landFelt && drop != null && t >= drop + _kCoinLands) {
      _landFelt = true;
      HapticFeedback.heavyImpact();
    }
    final phase = switch (drop) {
      final d? when t >= d + _kCoinLands + _kWithdrawCaptionDelay =>
        _WithdrawPhase.sent,
      _ when t >= _kWithdrawIntroEnd && _phase == _WithdrawPhase.melting =>
        _WithdrawPhase.signing,
      _ => _phase,
    };
    if (phase != _phase) setState(() => _phase = phase);
    if (drop != null && t >= drop + _kWithdrawDone) close();
  }

  @override
  _ChainLayout createLayout(Size size, TextScaler textScaler) =>
      _ChainLayout.withdraw(size, textScaler);

  @override
  CustomPainter createPainter(
    BuildContext context,
    _ChainLayout layout,
    _SceneArt? art,
  ) => _OnchainSendPainter(clock: clock, layout: layout, art: art);

  @override
  Widget buildCaption(BuildContext context) {
    return captionSwitcher(switch (_phase) {
      _WithdrawPhase.melting => statusCaption(context.l10n.onchainMeltingNotes),
      _WithdrawPhase.signing => statusCaption(
        context.l10n.onchainGuardiansSigning,
      ),
      _WithdrawPhase.sent => resultCaption(
        title: context.l10n.onchainSent,
        amount: Text(
          widget.sentAmount ?? '',
          textAlign: TextAlign.center,
          style: _amountStyle(),
        ),
        subtitle: context.l10n.onchainWaitingForConfirmation,
      ),
    });
  }
}

/// Where note [i] waits before it melts: a small hand around the coin.
_Pose _meltHandPose(int i, _ChainLayout l) {
  final k = i - (_kNoteCount - 1) / 2;
  return _Pose(
    l.coin +
        Offset(k * l.width * 0.1, -l.width * 0.16 + k * k * 0.012 * l.width),
    k * 0.14,
    0.55,
    1,
  );
}

/// Note [i] at [t] and its heat, or null once it has melted.
(_Pose, double)? _meltPose(int i, double t, _ChainLayout l) {
  final hand = _meltHandPose(i, l);
  final appear = _ease(Curves.easeOutCubic, t, i * 50, _kMeltNotesInEnd);
  final start = _meltEndAt(i) - _kMeltDuration;
  if (t < start) {
    return (
      _Pose(
        hand.center - Offset(0, l.width * 0.3 * (1 - appear)),
        hand.rotation,
        hand.scale,
        appear,
      ),
      0.0,
    );
  }
  final q = (t - start) / _kMeltDuration;
  if (q >= 1) return null;
  final e = Curves.easeInCubic.transform(q);
  return (
    _Pose(
      Offset.lerp(hand.center, l.coin, e)!,
      hand.rotation * (1 - e),
      _lerp(hand.scale, 0.08, e),
      1 - _progress(q, 0.55, 0.95),
    ),
    _progress(q, 0.1, 0.5),
  );
}

class _OnchainSendPainter extends CustomPainter {
  _OnchainSendPainter({
    required this.clock,
    required this.layout,
    required this.art,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _ChainLayout layout;
  final _SceneArt? art;

  @override
  void paint(Canvas canvas, Size size) {
    final art = this.art;
    if (art == null) return;
    final l = layout;
    final t = clock.t;
    final drop = clock.endingStart;
    // Time into the drop, and since the coin landed.
    final td = drop == null ? null : t - drop;
    final tl = td == null ? null : td - _kCoinLands;
    final landed = tl != null && tl >= 0 ? tl : null;

    _paintBackdrop(canvas, l, t, landed);
    canvas.save();
    _applyCamera(canvas, l, landed);

    // How much of the coin has formed, as the notes melt into it.
    var formed = 0.0;
    for (var i = 0; i < _kNoteCount; i++) {
      final at = _meltEndAt(i);
      formed += _ease(Curves.easeOut, t, at - 120, at + 120) / _kNoteCount;
    }

    // The next block: an outline waiting for the coin, then holding it.
    final slotIn = _progress(t, 200, 700);
    final pulse = 0.5 + 0.5 * math.sin(t * 0.004);
    if (landed == null) {
      _paintBlock(
        canvas,
        l.block,
        l.blockSize,
        look: _BlockLook.ghost,
        edge: _amber,
        alpha: slotIn * (0.6 + 0.4 * pulse),
      );
    } else {
      _paintBroadcast(
        canvas,
        l.block,
        l.blockSize,
        landed,
        _progress(landed, 200, 600),
      );
    }

    _paintSignatures(canvas, l, t, td, formed);

    // The coin: forming, turning while it is signed, then dropping into the
    // block.
    if (formed > 0) {
      var center = l.coin;
      var scale = _lerp(0.3, 1, Curves.easeOutBack.transform(formed));
      var spin = formed >= 1 ? (t - _kWithdrawIntroEnd) * 0.003 : 0.0;
      // A white-hot flash as it turns from ecash to bitcoin, rather than the
      // muddy colour halfway between.
      var heat = 0.9 * math.sin(math.pi * _progress(formed, 0.5, 1));
      if (td != null) {
        // Squared away to face on as the signing completes.
        spin *= 1 - _progress(td, 0, _kSignLock);
        heat = math.max(
          heat,
          math.sin(math.pi * _progress(td, _kSignLock - 80, _kSignLock + 160)),
        );
        final fall = Curves.easeInCubic.transform(
          _progress(td, _kSignLock, _kCoinLands),
        );
        center = Offset.lerp(l.coin, l.block, fall)!;
        scale *= _lerp(1, 0.55, fall);
      }
      _paintCoin(
        canvas,
        art,
        center,
        scale: scale,
        spin: spin,
        // Still blue while it forms from the notes.
        blue: 1 - _progress(formed, 0.5, 1),
        heat: heat,
        glow: 0.35 + 0.25 * formed,
      );
    }
    if (landed != null) {
      _paintBlock(
        canvas,
        l.block,
        l.blockSize,
        look: _BlockLook.glass,
        edge: _amber,
        glow: 0.4 + 0.6 * math.exp(-landed / 400) + 0.15 * pulse,
      );
    }

    _paintMeltingNotes(canvas, l, art, t);
    if (landed != null) _paintImpact(canvas, l, landed);
    canvas.restore();
  }

  /// A ring of signatures around the coin, lighting one after another while
  /// the federation signs, and all at once as it finishes.
  void _paintSignatures(
    Canvas canvas,
    _ChainLayout l,
    double t,
    double? td,
    double formed,
  ) {
    final appear = _progress(t, _kWithdrawIntroEnd - 400, _kWithdrawIntroEnd);
    var alpha = appear;
    if (td != null) {
      alpha *= 1 - _progress(td, _kSignLock + 60, _kSignLock + 260);
    }
    if (alpha <= 0) return;
    final lock = td == null ? 0.0 : _progress(td, 0, _kSignLock);
    final radius = l.unit * _coinRadius * 1.45;
    final rect = Rect.fromCircle(center: l.coin, radius: radius);
    const segment = math.pi * 2 / _kSignatures;
    // The one lighting now, going round.
    final current = (t / 260).floor() % _kSignatures;
    for (var k = 0; k < _kSignatures; k++) {
      final lit = lock > 0 ? lock : (k == current ? 1.0 : 0.25);
      canvas.drawArc(
        rect,
        -math.pi / 2 + k * segment + 0.08,
        segment - 0.16,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..color = Color.lerp(
            _amber,
            _ice,
            lock,
          )!.withValues(alpha: lit * alpha),
      );
    }
    _paintReticle(
      canvas,
      l.coin,
      l.unit * _coinRadius * 1.1,
      t,
      _Reticle(0.6 * alpha, lock: lock),
    );
  }

  void _paintMeltingNotes(
    Canvas canvas,
    _ChainLayout l,
    _SceneArt art,
    double t,
  ) {
    for (var i = 0; i < _kNoteCount; i++) {
      final start = _meltEndAt(i) - _kMeltDuration;
      _paintMotes(
        canvas,
        t,
        leaveAt: (order) => start + (0.25 + 0.65 * order) * _kMeltDuration,
        from:
            (local, leftAt) =>
                _onNote(_meltPose(i, leftAt, l)!.$1, l.noteSize, local),
        to: (_, _) => l.coin,
        curve: Curves.easeInCubic,
        width: l.unit * 0.04,
      );
      final note = _meltPose(i, t, l);
      if (note == null) continue;
      final (pose, heat) = note;
      _paintNote(canvas, l, art.notes[i], pose, 0, heat: heat);
    }
  }

  @override
  bool shouldRepaint(_OnchainSendPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.art != art ||
      oldDelegate.layout.size != layout.size;
}
