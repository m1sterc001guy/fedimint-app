part of 'payment_animations.dart';

/// The Lightning receive animation, played once a payment has arrived.
///
/// A bolt strikes the gateway out of the sky: that is the Lightning payment
/// reaching it. The gateway then mints the payment into ecash notes, which
/// drop onto a stack below it while the amount counts up.
///
/// [onDone] is called once, when the sequence ends or a tap skips it.
class LightningReceiveAnimation extends StatefulWidget {
  final BigInt amountMsats;
  final String Function(BigInt msats) formatAmount;
  final String federationName;
  final VoidCallback onDone;

  const LightningReceiveAnimation({
    super.key,
    required this.amountMsats,
    required this.formatAmount,
    required this.federationName,
    required this.onDone,
  });

  @override
  State<LightningReceiveAnimation> createState() =>
      _LightningReceiveAnimationState();
}

// Timeline, in ms from the start of the animation.
const double _kRecvGatewayInEnd = 480;

/// Faint leaders reaching down before the strike: when each starts, and how
/// far it gets.
const List<(double, double)> _kRecvLeaders = [(110, 0.3), (260, 0.55)];
const double _kRecvLeaderLife = 140;
const double _kRecvStrikeStart = 400;
const double _kRecvConnect = 480;
const double _kRecvFadeStart = 850;
const double _kRecvFadeEnd = 1250;
const double _kMintStart = 820;
const double _kMintStagger = 220;
const double _kMintDuration = 520;
const double _kRecvCaptionAt = 620;

/// When the scene closes on its own.
const double _kRecvDone = 3400;

/// When note [i] lands on the stack, in ms from the start.
double _mintLandAt(int i) => _kMintStart + i * _kMintStagger + _kMintDuration;

class _LightningReceiveAnimationState
    extends _SceneState<LightningReceiveAnimation, _BoltLayout> {
  bool _showsResult = false;
  bool _strikeFelt = false;
  int _landingsFelt = 0;

  @override
  String get federationName => widget.federationName;

  // The payment has already arrived, so there is nothing to wait for.
  @override
  bool get canSkip => true;

  @override
  bool get showsResult => _showsResult;

  @override
  _Stage get stage => _Stage.fullScreen;

  @override
  void onFinished() => widget.onDone();

  @override
  void onTick(double t) {
    if (!_strikeFelt && t >= _kRecvConnect) {
      _strikeFelt = true;
      HapticFeedback.heavyImpact();
    }
    // A tick for each note landing on the stack.
    while (_landingsFelt < _kNoteCount && t >= _mintLandAt(_landingsFelt)) {
      _landingsFelt++;
      HapticFeedback.selectionClick();
    }
    if (!_showsResult && t >= _kRecvCaptionAt) {
      setState(() => _showsResult = true);
    }
    if (t >= _kRecvDone) close();
  }

  @override
  _BoltLayout createLayout(Size size, TextScaler textScaler) =>
      _BoltLayout.receive(size);

  @override
  CustomPainter createPainter(
    BuildContext context,
    _BoltLayout layout,
    _SceneArt? art,
  ) => _LightningReceivePainter(clock: clock, layout: layout, art: art);

  @override
  Widget buildCaption(BuildContext context) {
    return captionSwitcher(
      _showsResult
          ? resultCaption(
            title: context.l10n.lightningReceived,
            amount: _CountingAmount(
              clock: clock,
              time: () => clock.t,
              arrivalAt: _mintLandAt,
              total: widget.amountMsats,
              format: widget.formatAmount,
            ),
          )
          : const SizedBox.shrink(key: ValueKey('waiting')),
    );
  }
}

/// Where note [i] comes to rest, the later ones on top.
_Pose _stackPose(int i, _BoltLayout l) => _Pose(
  l.notes +
      Offset(
        (i - (_kNoteCount - 1) / 2) * l.width * 0.018,
        -i * l.width * 0.03,
      ),
  _noteRestRot[i],
  l.noteScale,
  1,
);

/// Note [i] at [t]: null before it is minted; otherwise its pose, its heat,
/// and how long ago it landed (negative while still in the air).
(_Pose, double, double)? _mintPose(int i, double t, _BoltLayout l) {
  final land = _mintLandAt(i);
  final start = land - _kMintDuration;
  if (t < start) return null;
  final rest = _stackPose(i, l);
  if (t >= land) {
    // A small squash as it lands.
    final squash = math.sin(math.pi * _progress(t, land, land + 200));
    return (
      _Pose(rest.center, rest.rotation, rest.scale * (1 - 0.04 * squash), 1),
      0.0,
      t - land,
    );
  }
  final q = (t - start) / _kMintDuration;
  final side = i.isEven ? -1.0 : 1.0;
  final control = Offset(
    l.gateway.dx + side * l.width * 0.45,
    _lerp(l.gateway.dy, rest.center.dy, 0.2),
  );
  return (
    _Pose(
      _bezier(
        l.gateway,
        control,
        rest.center,
        Curves.easeInOutCubic.transform(q),
      ),
      _lerp(side * 1.2, rest.rotation, Curves.easeOutBack.transform(q)),
      _lerp(0.12, rest.scale, Curves.easeOutCubic.transform(q)),
      _progress(q, 0, 0.15),
    ),
    // Minted white hot, cooling as it falls.
    1 - _progress(q, 0.1, 0.8),
    t - land,
  );
}

class _LightningReceivePainter extends CustomPainter {
  _LightningReceivePainter({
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
    final tc = t - _kRecvConnect;
    final connected = tc >= 0 ? tc : null;
    final strike =
        connected == null
            ? 0.0
            : _strikeIntensity(
              connected,
              _kRecvFadeStart - _kRecvConnect,
              _kRecvFadeEnd - _kRecvConnect,
            );

    _paintBackdrop(canvas, l, t, connected);
    _paintSky(canvas, l, math.min(strike, 1.2), _progress(t, 0, 300));
    canvas.save();
    _applyCamera(canvas, l, connected);

    final width = l.unit * 0.045;
    for (final (at, reach) in _kRecvLeaders) {
      final since = t - at;
      if (since < 0 || since > _kRecvLeaderLife) continue;
      final p = since / _kRecvLeaderLife;
      _paintBolt(
        canvas,
        _leaderBolts[(at ~/ 100) % _leaderBolts.length],
        l.far,
        l.gateway,
        reveal: reach * Curves.easeOutCubic.transform((p / 0.5).clamp(0, 1)),
        intensity: 0.5 * (1 - _progress(p, 0.5, 1)),
        width: width * 0.7,
      );
    }
    if (t >= _kRecvStrikeStart) {
      _paintBolt(
        canvas,
        _strikeShape(connected ?? 0),
        l.far,
        l.gateway,
        reveal: Curves.easeIn.transform(
          _progress(t, _kRecvStrikeStart, _kRecvConnect),
        ),
        intensity: connected == null ? 1 : strike,
        width: width * 1.4,
      );
    }

    // Filled by the strike, then spent on each note it mints.
    var charge = connected == null ? 0.0 : _ease(Curves.easeOut, tc, 0, 120);
    for (var i = 0; i < _kNoteCount; i++) {
      final start = _mintLandAt(i) - _kMintDuration;
      charge -= _ease(Curves.easeIn, t, start, start + 200) / _kNoteCount;
    }
    var spawn = 0.0;
    for (var i = 0; i < _kNoteCount; i++) {
      final since = t - (_mintLandAt(i) - _kMintDuration);
      if (since >= 0) spawn = math.max(spawn, math.exp(-since / 110));
    }
    _paintCrackle(canvas, l.gateway, l.unit, t, charge.clamp(0.0, 1.0));
    _paintGateway(
      canvas,
      l.gateway,
      l.unit,
      t,
      appear: _ease(Curves.easeOut, t, 0, _kRecvGatewayInEnd),
      charge: charge.clamp(0.0, 1.0),
      flash: math.max(
        spawn * 0.8,
        connected == null ? 0 : math.exp(-connected / 160),
      ),
    );

    _paintMintedNotes(canvas, l, art, t);
    if (connected != null) _paintImpact(canvas, l, connected);
    canvas.restore();
  }

  void _paintMintedNotes(
    Canvas canvas,
    _BoltLayout l,
    _SceneArt art,
    double t,
  ) {
    final landed = <(int, _Pose, double)>[];
    final flying = <(int, _Pose, double)>[];
    for (var i = 0; i < _kNoteCount; i++) {
      final note = _mintPose(i, t, l);
      if (note == null) continue;
      final (pose, heat, sinceLanding) = note;
      (sinceLanding >= 0 ? landed : flying).add((i, pose, heat));
    }
    for (var i = 0; i < _kNoteCount; i++) {
      final start = _mintLandAt(i) - _kMintDuration;
      // Streaming out of the gateway and building the note as it goes.
      _paintMotes(
        canvas,
        t,
        leaveAt: (order) => start - 120 + order * 0.55 * _kMintDuration,
        from: (_, _) => l.gateway,
        to:
            (local, arrivesAt) =>
                _onNote(_mintPose(i, arrivesAt, l)!.$1, l.noteSize, local),
        curve: Curves.easeOutCubic,
        width: l.unit * 0.05,
      );
    }
    // Notes in the air pass in front of the stack.
    for (final (i, pose, heat) in [...landed, ...flying]) {
      final sinceLanding = t - _mintLandAt(i);
      final pulse =
          sinceLanding >= 0 ? math.exp(-sinceLanding / 140) * 0.8 : 0.0;
      _paintNote(canvas, l, art.notes[i], pose, pulse, heat: heat);
      if (sinceLanding >= 0) {
        _paintSparkBurst(
          canvas,
          pose.center,
          l.unit * 0.6,
          sinceLanding,
          timeScale: 0.5,
          stride: 4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LightningReceivePainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.art != art ||
      oldDelegate.layout.size != layout.size;
}
