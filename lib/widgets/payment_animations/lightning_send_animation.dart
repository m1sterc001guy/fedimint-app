part of 'payment_animations.dart';

/// The Lightning send animation, played on the payment screen while the
/// gateway pays.
///
/// The notes fly into the gateway and burn up, charging it: that is the
/// ecash the gateway is paid with. While it pays, faint bolts feel their way
/// out toward the recipient, as the payment finds a route. Once it has gone
/// through, a bolt races from the gateway to the recipient and lights it up.
///
/// [paidAmount] is null while the payment is in flight, then the formatted
/// amount once it has gone through; the bolt waits for it. [onDone] is called
/// once, when the sequence ends or a tap skips it after the payment. If the
/// payment fails, the parent shows its failure instead.
class LightningSendAnimation extends StatefulWidget {
  final String? paidAmount;
  final String federationName;
  final VoidCallback onDone;

  const LightningSendAnimation({
    super.key,
    required this.paidAmount,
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

/// When note [i] reaches the gateway, in ms from the start.
double _burnEndAt(int i) =>
    _kBurnStart + (_kNoteCount - 1 - i) * _kBurnStagger + _kBurnDuration;

enum _SendPhase { burning, routing, paid }

class _LightningSendAnimationState
    extends _SceneState<LightningSendAnimation, _BoltLayout> {
  _SendPhase _phase = _SendPhase.burning;
  int _burnsFelt = 0;
  bool _strikeFelt = false;

  @override
  String get federationName => widget.federationName;

  @override
  bool get canSkip => widget.paidAmount != null;

  @override
  bool get showsResult => _phase == _SendPhase.paid;

  @override
  _Stage get stage => _Stage.fullScreen;

  @override
  void onFinished() => widget.onDone();

  @override
  void initState() {
    super.initState();
    if (widget.paidAmount != null) _startStrike();
  }

  @override
  void didUpdateWidget(LightningSendAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paidAmount == null && widget.paidAmount != null) {
      _startStrike();
    }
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

  @override
  _BoltLayout createLayout(Size size, TextScaler textScaler) =>
      _BoltLayout.send(size);

  @override
  CustomPainter createPainter(
    BuildContext context,
    _BoltLayout layout,
    _SceneArt? art,
  ) => _LightningSendPainter(clock: clock, layout: layout, art: art);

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

class _LightningSendPainter extends CustomPainter {
  _LightningSendPainter({
    required this.clock,
    required this.layout,
    required this.art,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _BoltLayout layout;
  final _SceneArt? art;

  @override
  void paint(Canvas canvas, Size size) {
    final art = this.art;
    if (art == null) return;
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
      oldDelegate.layout.size != layout.size;
}
