part of 'payment_animations.dart';

/// The Lightning send animation, played on the payment screen while the
/// gateway pays.
///
/// The notes fly into the gateway and burn up, charging it: that is the
/// ecash the gateway is paid with. While it pays, faint bolts feel their way
/// out toward the recipient, as the payment finds a route. Once it has gone
/// through, a bolt races from the gateway to the recipient and lights it up.
///
/// If the payment fails and the gateway gives the ecash back, the bolt
/// reaches for the recipient but falls short and fizzles, and the gateway
/// mints the notes back into the hand they came from.
///
/// [paidAmount] is null while the payment is in flight, then the formatted
/// amount once it has gone through; the bolt waits for it. [refundedAmount]
/// is set instead, to the payment's formatted amount, once a failed payment's
/// ecash is back in the wallet. [onDone] is called once, when the sequence
/// ends or a tap skips it after either. Any other failure, the parent shows
/// its own way.
class LightningSendAnimation extends StatefulWidget {
  final String? paidAmount;
  final String? refundedAmount;
  final String federationName;
  final VoidCallback onDone;

  const LightningSendAnimation({
    super.key,
    required this.paidAmount,
    this.refundedAmount,
    required this.federationName,
    required this.onDone,
  });

  @override
  State<LightningSendAnimation> createState() => _LightningSendAnimationState();
}

// Timeline of the intro, in ms from the start of the animation.
const double _kSendNotesInEnd = 520;
const double _kSendGatewayInStart = 120;
const double _kSendGatewayInEnd = 620;
const double _kSendRecipientInStart = 280;
const double _kSendRecipientInEnd = 780;

/// The top note burns first.
const double _kBurnStart = 760;
const double _kBurnStagger = 190;
const double _kBurnDuration = 520;

/// The earliest the bolt may go, however quickly the payment settles, so the
/// notes have all burned first.
const double _kSendIntroEnd = 1900;

// Timeline of the strike, in ms from when it starts.
const double _kLeaderTime = 170;
const double _kSendFadeStart = 560;
const double _kSendFadeEnd = 980;
const double _kDrainEnd = 650;
const double _kTickStart = 260;
const double _kTickEnd = 560;
const double _kSendCaptionDelay = 110;

/// When the scene closes on its own.
const double _kSendDone = 2500;

// A refund's timeline, in ms from when the strike starts.
/// The leader stalls short of the recipient, and fizzles.
const double _kFizzleAt = 260;
const double _kFizzleReach = 0.7;
const double _kFizzleOut = 220;
const double _kReturnStart = 480;
const double _kReturnStagger = 150;
const double _kReturnDuration = 520;
const double _kRefundCaptionAt = 520;

/// When the scene closes on its own after a refund.
const double _kRefundDone = 3200;

/// When note [i] lands back in the hand, in ms into a refund.
double _returnLandAt(int i) =>
    _kReturnStart + i * _kReturnStagger + _kReturnDuration;

/// When note [i] reaches the gateway, in ms from the start.
double _burnEndAt(int i) =>
    _kBurnStart + (_kNoteCount - 1 - i) * _kBurnStagger + _kBurnDuration;

enum _SendPhase { burning, routing, paid, refunded }

class _LightningSendAnimationState
    extends _SceneState<LightningSendAnimation, _BoltLayout> {
  _SendPhase _phase = _SendPhase.burning;
  int _burnsFelt = 0;
  bool _strikeFelt = false;
  int _returnsFelt = 0;

  @override
  String get federationName => widget.federationName;

  bool get _settled =>
      widget.paidAmount != null || widget.refundedAmount != null;

  @override
  bool get canSkip => _settled;

  @override
  bool get showsResult =>
      _phase == _SendPhase.paid || _phase == _SendPhase.refunded;

  @override
  _Stage get stage => _Stage.fullScreen;

  @override
  void onFinished() => widget.onDone();

  @override
  void initState() {
    super.initState();
    if (_settled) _startStrike();
  }

  @override
  void didUpdateWidget(LightningSendAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasSettled =
        oldWidget.paidAmount != null || oldWidget.refundedAmount != null;
    if (!wasSettled && _settled) _startStrike();
  }

  void _startStrike() {
    clock.endingStart = math.max(_kSendIntroEnd, clock.t);
  }

  @override
  void onTick(double t) {
    // A tick for each note the gateway takes.
    while (_burnsFelt < _kNoteCount &&
        t >= _burnEndAt(_kNoteCount - 1 - _burnsFelt)) {
      _burnsFelt++;
      HapticFeedback.selectionClick();
    }
    final strike = clock.endingStart;
    final refunded = widget.refundedAmount != null;
    if (strike != null && refunded) {
      _onRefundTick(t - strike);
      return;
    }
    if (!_strikeFelt && strike != null && t >= strike + _kLeaderTime) {
      _strikeFelt = true;
      HapticFeedback.heavyImpact();
    }

    final phase = switch (strike) {
      final s? when t >= s + _kLeaderTime + _kSendCaptionDelay =>
        _SendPhase.paid,
      _ when t >= _kSendIntroEnd && _phase == _SendPhase.burning =>
        _SendPhase.routing,
      _ => _phase,
    };
    if (phase != _phase) setState(() => _phase = phase);

    if (strike != null && t >= strike + _kSendDone) close();
  }

  /// [ts] ms into a refund.
  void _onRefundTick(double ts) {
    if (!_strikeFelt && ts >= _kFizzleAt) {
      _strikeFelt = true;
      HapticFeedback.mediumImpact();
    }
    // A tick for each note back in the hand.
    while (_returnsFelt < _kNoteCount && ts >= _returnLandAt(_returnsFelt)) {
      _returnsFelt++;
      HapticFeedback.selectionClick();
    }
    if (_phase != _SendPhase.refunded && ts >= _kRefundCaptionAt) {
      setState(() => _phase = _SendPhase.refunded);
    }
    if (ts >= _kRefundDone) close();
  }

  @override
  _BoltLayout createLayout(Size size, TextScaler textScaler) =>
      _BoltLayout.send(size);

  @override
  CustomPainter createPainter(
    BuildContext context,
    _BoltLayout layout,
    _SceneArt? art,
  ) => _LightningSendPainter(
    clock: clock,
    layout: layout,
    art: art,
    refunded: widget.refundedAmount != null,
  );

  @override
  Widget buildCaption(BuildContext context) {
    return captionSwitcher(switch (_phase) {
      _SendPhase.burning => statusCaption(
        context.l10n.lightningSendingToGateway,
      ),
      _SendPhase.routing => statusCaption(context.l10n.lightningFindingRoute),
      _SendPhase.paid => resultCaption(
        title: context.l10n.lightningPaid,
        amount: Text(
          widget.paidAmount ?? '',
          textAlign: TextAlign.center,
          style: _amountStyle(),
        ),
      ),
      // The payment's amount, not what came back: the fees already paid to
      // the federation for it are not returned.
      _SendPhase.refunded => resultCaption(
        title: context.l10n.lightningPaymentFailed,
        titleColor: _refusedRed,
        amount: Text(
          widget.refundedAmount ?? '',
          textAlign: TextAlign.center,
          style: _amountStyle(),
        ),
        subtitle: context.l10n.lightningEcashReturned,
      ),
    });
  }
}

/// Where note [i] waits before it burns: fanned like a hand of cards.
_Pose _handPose(int i, _BoltLayout l) {
  final k = i - (_kNoteCount - 1) / 2;
  return _Pose(
    l.notes + Offset(k * l.width * 0.05, (k * k) * l.width * 0.012),
    k * 0.09,
    l.noteScale,
    1,
  );
}

/// Note [i] at [t]: rising in, waiting in the hand, or flying into the gateway
/// and burning up. Null once it has burned. The second value is its heat.
(_Pose, double)? _burnPose(int i, double t, _BoltLayout l) {
  final hand = _handPose(i, l);
  final rise = _ease(Curves.easeOutCubic, t, i * 40, _kSendNotesInEnd);
  final start = _burnEndAt(i) - _kBurnDuration;
  if (t < start) {
    return (
      _Pose(
        hand.center + Offset(0, l.size.height * 0.2 * (1 - rise)),
        hand.rotation,
        hand.scale,
        rise,
      ),
      0.0,
    );
  }
  final q = (t - start) / _kBurnDuration;
  if (q >= 1) return null;
  final e = Curves.easeInCubic.transform(q);
  final side = i.isEven ? -1.0 : 1.0;
  final control = Offset(
    hand.center.dx + side * l.width * 0.4,
    _lerp(hand.center.dy, l.gateway.dy, 0.4),
  );
  return (
    _Pose(
      _bezier(hand.center, control, l.gateway, e),
      hand.rotation + side * 1.4 * e,
      _lerp(hand.scale, 0.12, e),
      // Fading as its motes carry it into the gateway.
      1 - _progress(q, 0.5, 0.95),
    ),
    _progress(q, 0.15, 0.55),
  );
}

Offset _bezier(Offset a, Offset control, Offset b, double t) =>
    a * ((1 - t) * (1 - t)) + control * (2 * (1 - t) * t) + b * (t * t);

/// Note [i] coming back out of the gateway into the hand it left, [ts] ms into
/// a refund: null before it leaves; otherwise its pose, its heat, and how long
/// ago it landed (negative while still in the air).
(_Pose, double, double)? _returnPose(int i, double ts, _BoltLayout l) {
  final land = _returnLandAt(i);
  final leave = land - _kReturnDuration;
  if (ts < leave) return null;
  final hand = _handPose(i, l);
  if (ts >= land) {
    final squash = math.sin(math.pi * _progress(ts, land, land + 200));
    return (
      _Pose(hand.center, hand.rotation, hand.scale * (1 - 0.04 * squash), 1),
      0.0,
      ts - land,
    );
  }
  final q = (ts - leave) / _kReturnDuration;
  final side = i.isEven ? -1.0 : 1.0;
  final control = Offset(
    l.gateway.dx + side * l.width * 0.4,
    _lerp(l.gateway.dy, hand.center.dy, 0.3),
  );
  return (
    _Pose(
      _bezier(
        l.gateway,
        control,
        hand.center,
        Curves.easeInOutCubic.transform(q),
      ),
      _lerp(side * 1.2, hand.rotation, Curves.easeOutBack.transform(q)),
      _lerp(0.12, hand.scale, Curves.easeOutCubic.transform(q)),
      _progress(q, 0, 0.15),
    ),
    1 - _progress(q, 0.1, 0.8),
    ts - land,
  );
}

class _LightningSendPainter extends CustomPainter {
  _LightningSendPainter({
    required this.clock,
    required this.layout,
    required this.art,
    required this.refunded,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _BoltLayout layout;
  final _SceneArt? art;

  /// The payment failed and the ecash came back: the bolt fizzles, and the
  /// notes return.
  final bool refunded;

  @override
  void paint(Canvas canvas, Size size) {
    final art = this.art;
    if (art == null) return;
    if (refunded && clock.endingStart != null) {
      _paintRefund(canvas, art);
      return;
    }
    final l = layout;
    final t = clock.t;
    final strike = clock.endingStart;
    // Time into the strike, and since the bolt connected.
    final ts = strike == null ? null : t - strike;
    final tc = ts == null ? null : ts - _kLeaderTime;
    final connected = tc != null && tc >= 0 ? tc : null;

    _paintBackdrop(canvas, l, t, connected);
    canvas.save();
    _applyCamera(canvas, l, connected);

    var charge = 0.0;
    for (var i = 0; i < _kNoteCount; i++) {
      final at = _burnEndAt(i);
      charge += _ease(Curves.easeOut, t, at, at + 200) / _kNoteCount;
    }
    if (ts != null) charge *= 1 - _progress(ts, _kLeaderTime, _kDrainEnd);
    final waiting = _progress(t, _kSendIntroEnd - 300, _kSendIntroEnd + 200);
    final width = l.unit * 0.045;

    // Searching for a route until the real leader takes over.
    if (ts == null) {
      _paintLeaders(canvas, l.gateway, l.far, t, waiting, width * 0.7);
    } else {
      final shape = _strikeShape(connected ?? 0);
      _paintBolt(
        canvas,
        shape,
        l.gateway,
        l.far,
        reveal: Curves.easeIn.transform(_progress(ts, 0, _kLeaderTime)),
        intensity:
            connected == null
                ? 1
                : _strikeIntensity(
                  connected,
                  _kSendFadeStart - _kLeaderTime,
                  _kSendFadeEnd - _kLeaderTime,
                ),
        width: width * 1.25,
      );
      if (connected != null) {
        _paintChannel(
          canvas,
          _strikeBolts[0],
          l.gateway,
          l.far,
          t,
          _progress(
            connected,
            _kSendFadeStart - _kLeaderTime,
            _kSendFadeEnd - _kLeaderTime,
          ),
          width * 0.6,
        );
      }
    }

    _paintRecipient(
      canvas,
      l.far,
      l.recipientRadius,
      t,
      appear: _progress(t, _kSendRecipientInStart, _kSendRecipientInEnd),
      lit:
          ts == null
              ? 0
              : _ease(Curves.easeOut, ts, _kLeaderTime, _kLeaderTime + 220),
      tick:
          ts == null ? 0 : _ease(Curves.easeInOut, ts, _kTickStart, _kTickEnd),
    );

    _paintCrackle(
      canvas,
      l.gateway,
      l.unit,
      t,
      math.max(0.5 * charge, waiting * charge),
    );
    // The gateway gulps as each note reaches it.
    var gulp = 0.0;
    for (var i = 0; i < _kNoteCount; i++) {
      final since = t - _burnEndAt(i);
      if (since >= 0) gulp = math.max(gulp, math.exp(-since / 120));
    }
    _paintGateway(
      canvas,
      l.gateway,
      l.unit,
      t,
      appear: _ease(
        Curves.easeOut,
        t,
        _kSendGatewayInStart,
        _kSendGatewayInEnd,
      ),
      charge: charge * (1 + 0.04 * math.sin(t * 0.008) * waiting),
      flash: math.max(gulp, connected == null ? 0 : math.exp(-connected / 140)),
    );

    _paintNotes(canvas, l, art, t);
    if (connected != null) _paintImpact(canvas, l, connected);
    canvas.restore();
  }

  /// The bolt falling short and the notes coming back.
  void _paintRefund(Canvas canvas, _SceneArt art) {
    final l = layout;
    final t = clock.t;
    final ts = t - clock.endingStart!;
    // No shockwave or shake: nothing landed.
    _paintBackdrop(canvas, l, t, null);
    final width = l.unit * 0.045;
    final shape = _strikeBolts[0];

    // Reaching for the recipient, then flickering out where it stalled.
    final reach = Curves.easeOutCubic.transform(_progress(ts, 0, _kFizzleAt));
    final dying = _progress(ts, _kFizzleAt, _kFizzleAt + _kFizzleOut);
    _paintBolt(
      canvas,
      shape,
      l.gateway,
      l.far,
      reveal: _kFizzleReach * reach,
      intensity:
          dying <= 0
              ? 1
              : (1 - dying) * (0.55 + 0.45 * math.sin(ts * 0.09).abs()),
      width: width * 1.1,
    );
    if (ts >= _kFizzleAt) {
      _paintSparkBurst(
        canvas,
        _Span(l.gateway, l.far).map(shape.pointAt(_kFizzleReach)),
        l.unit * 0.3,
        ts - _kFizzleAt,
        timeScale: 0.5,
        stride: 4,
      );
    }
    _paintRecipient(
      canvas,
      l.far,
      l.recipientRadius,
      t,
      appear: 1,
      lit: 0,
      tick: 0,
      refused: math.sin(math.pi * _progress(ts, _kFizzleAt, _kFizzleAt + 600)),
    );

    // The gateway spends its charge minting the notes back.
    var charge = 1.0;
    var release = 0.0;
    for (var i = 0; i < _kNoteCount; i++) {
      final leave = _returnLandAt(i) - _kReturnDuration;
      charge -= _ease(Curves.easeIn, ts, leave, leave + 200) / _kNoteCount;
      if (ts >= leave) {
        release = math.max(release, math.exp(-(ts - leave) / 110));
      }
    }
    _paintCrackle(canvas, l.gateway, l.unit, t, 0.5 * charge);
    _paintGateway(
      canvas,
      l.gateway,
      l.unit,
      t,
      appear: 1,
      charge: charge.clamp(0.0, 1.0),
      flash: 0.8 * release,
    );

    for (var i = 0; i < _kNoteCount; i++) {
      final leave = _returnLandAt(i) - _kReturnDuration;
      _paintMotes(
        canvas,
        ts,
        leaveAt: (order) => leave - 120 + order * 0.55 * _kReturnDuration,
        from: (_, _) => l.gateway,
        to:
            (local, arrivesAt) =>
                _onNote(_returnPose(i, arrivesAt, l)!.$1, l.noteSize, local),
        curve: Curves.easeOutCubic,
        width: l.unit * 0.05,
      );
    }
    for (var i = 0; i < _kNoteCount; i++) {
      final note = _returnPose(i, ts, l);
      if (note == null) continue;
      final (pose, heat, sinceLanding) = note;
      _paintNote(
        canvas,
        l,
        art.notes[i],
        pose,
        sinceLanding >= 0 ? 0.8 * math.exp(-sinceLanding / 140) : 0,
        heat: heat,
      );
    }
  }

  void _paintNotes(Canvas canvas, _BoltLayout l, _SceneArt art, double t) {
    for (var i = 0; i < _kNoteCount; i++) {
      final start = _burnEndAt(i) - _kBurnDuration;
      // Burning off the note and sucked into the gateway.
      _paintMotes(
        canvas,
        t,
        leaveAt: (order) => start + (0.3 + 0.62 * order) * _kBurnDuration,
        from:
            (local, leftAt) =>
                _onNote(_burnPose(i, leftAt, l)!.$1, l.noteSize, local),
        to: (_, _) => l.gateway,
        curve: Curves.easeInCubic,
        width: l.unit * 0.05,
      );
      final note = _burnPose(i, t, l);
      if (note != null) {
        final (pose, heat) = note;
        // Embers trailing a burning note.
        if (heat > 0) {
          for (var j = 1; j <= 7; j++) {
            final behind = _burnPose(i, t - j * 22, l);
            if (behind == null || t - j * 22 < start) continue;
            canvas.drawCircle(
              behind.$1.center,
              math.max(0.6, 2.6 - j * 0.28),
              Paint()
                ..blendMode = BlendMode.plus
                ..color = Color.lerp(_ice, _neon, j / 7)!.withValues(
                  alpha: (heat * (1 - j / 8) * pose.opacity).clamp(0.0, 1.0),
                ),
            );
          }
        }
        _paintNote(canvas, l, art.notes[i], pose, 0, heat: heat);
      }
      final since = t - _burnEndAt(i);
      if (since >= 0) {
        _paintSparkBurst(
          canvas,
          l.gateway,
          l.unit * 0.9,
          since,
          timeScale: 0.45,
          stride: 4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LightningSendPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.art != art ||
      oldDelegate.refunded != refunded ||
      oldDelegate.layout.size != layout.size;
}
