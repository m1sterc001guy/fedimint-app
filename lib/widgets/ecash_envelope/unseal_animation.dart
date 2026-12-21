part of 'ecash_envelope.dart';

/// Plays the unseal animation for an ecash redeem over the whole screen.
///
/// The sealed envelope lands, and a targeting ring checks its seal while the
/// mint works. Once the redeem has gone through, the ring locks on, the seal
/// cracks and shatters, the flap flies open, and the notes rise out and fly
/// into the amount, which counts up as each one lands.
///
/// [redeemed] completes once the mint has reissued the notes; the seal holds
/// until then. If it fails, the overlay closes at once and the caller reports
/// the error.
///
/// Completes once the overlay has closed, so the caller can navigate without
/// popping it by mistake. Returns whether it played: it does not when the
/// platform asks for reduced motion, and the caller can show its plain success
/// screen instead.
Future<bool> showEcashUnsealAnimation({
  required BuildContext context,
  required Future<void> redeemed,
  required BigInt amountMsats,
  required String Function(BigInt msats) formatAmount,
  required String federationName,
}) async {
  // The caller handles the redeem's failure itself, so this copy of the error
  // must not surface as unhandled, including when the overlay never listens.
  redeemed.ignore();
  if (MediaQuery.disableAnimationsOf(context)) return false;
  await _pushScene(
    context,
    EcashUnsealAnimation(
      redeemed: redeemed,
      amountMsats: amountMsats,
      formatAmount: formatAmount,
      federationName: federationName,
    ),
  );
  return true;
}

/// The full-screen scene behind [showEcashUnsealAnimation]. It closes its own
/// route when the sequence ends, when the redeem fails, or when tapped after
/// the redeem has gone through.
class EcashUnsealAnimation extends StatefulWidget {
  final Future<void> redeemed;
  final BigInt amountMsats;
  final String Function(BigInt msats) formatAmount;
  final String federationName;

  const EcashUnsealAnimation({
    super.key,
    required this.redeemed,
    required this.amountMsats,
    required this.formatAmount,
    required this.federationName,
  });

  @override
  State<EcashUnsealAnimation> createState() => _EcashUnsealAnimationState();
}

// Timeline of the intro, in ms from the start of the animation.
const double _kDropEnd = 620;
const double _kLandSettleEnd = 900;
const double _kVerifyStart = 600;

/// The earliest the seal may break, however quickly the mint answers, so the
/// envelope has landed and been checked first.
const double _kUnsealIntroEnd = 1100;

// Timeline of the unsealing, in ms from when the redeem has gone through.
const double _kLockEnd = 240;
const double _kCrackStart = 180;
const double _kBreakAt = 440;
const double _kShatterDuration = 550;
const double _kFlapOpenStart = 520;
const double _kFlapOpenEnd = 980;
const double _kRiseStart = 860;
const double _kRiseStagger = 90;
const double _kRiseDuration = 560;
const double _kFlyStart = 1560;
const double _kFlyStagger = 120;
const double _kFlyDuration = 450;

/// How long the amount takes to count up each note's share.
const double _kTallyDuration = 260;
const double _kEnvelopeOutStart = 1700;
const double _kEnvelopeOutEnd = 2300;

/// The seal breaking is the mint's answer, so the result shows from there.
const double _kRedeemedCaptionAt = _kBreakAt + 150;

/// When the scene closes on its own.
const double _kUnsealDone = 3400;

/// When note [i] lands in the amount, in ms from when the redeem went
/// through. They fly left to right, as they sit in the fan.
double _arrivalAt(int i) => _kFlyStart + i * _kFlyStagger + _kFlyDuration;

/// The top note rises first.
double _riseStartAt(int i) =>
    _kRiseStart + (_kNoteCount - 1 - i) * _kRiseStagger;

enum _UnsealPhase { verifying, redeemed }

class _EcashUnsealAnimationState
    extends _EnvelopeSceneState<EcashUnsealAnimation> {
  _UnsealPhase _phase = _UnsealPhase.verifying;
  bool _redeemed = false;
  bool _landFelt = false;
  bool _lockFelt = false;
  bool _breakFelt = false;
  int _arrivalsFelt = 0;

  @override
  String get federationName => widget.federationName;

  @override
  bool get canSkip => _redeemed;

  @override
  bool get showsResult => _phase == _UnsealPhase.redeemed;

  @override
  _Stage get stage => _Stage.fullScreen;

  @override
  void onFinished() => _closeOwnRoute(context);

  @override
  void initState() {
    super.initState();
    widget.redeemed.then<void>(
      (_) {
        if (!mounted) return;
        _redeemed = true;
        clock.endingStart = math.max(_kUnsealIntroEnd, clock.t);
      },
      onError: (Object _) {
        // The caller shows the error; just get out of the way.
        close();
      },
    );
  }

  @override
  void onTick(double t) {
    if (!_landFelt && t >= _kDropEnd) {
      _landFelt = true;
      HapticFeedback.lightImpact();
    }
    final start = clock.endingStart;
    if (start == null) return;
    final us = t - start;
    if (!_lockFelt && us >= _kLockEnd) {
      _lockFelt = true;
      HapticFeedback.mediumImpact();
    }
    if (!_breakFelt && us >= _kBreakAt) {
      _breakFelt = true;
      HapticFeedback.heavyImpact();
    }
    // A tick for each note landing in the wallet.
    while (_arrivalsFelt < _kNoteCount && us >= _arrivalAt(_arrivalsFelt)) {
      _arrivalsFelt++;
      HapticFeedback.selectionClick();
    }
    if (_phase != _UnsealPhase.redeemed && us >= _kRedeemedCaptionAt) {
      setState(() => _phase = _UnsealPhase.redeemed);
    }
    if (us >= _kUnsealDone) close();
  }

  @override
  CustomPainter createPainter(
    BuildContext context,
    _SceneLayout layout,
    _SceneArt? art,
  ) {
    // Where the amount's text sits, so the notes fly into it.
    final scaler = MediaQuery.textScalerOf(context);
    final anchor = Offset(
      layout.envelope.center.dx,
      layout.captionTop +
          scaler.scale(_kTitleFontSize) * 1.2 +
          _kTitleGap +
          scaler.scale(_kAmountFontSize) * 0.6,
    );
    return _UnsealScenePainter(
      clock: clock,
      layout: layout,
      art: art,
      anchor: anchor,
    );
  }

  @override
  Widget buildCaption(BuildContext context) {
    return captionSwitcher(switch (_phase) {
      _UnsealPhase.verifying => statusCaption(context.l10n.redeemingWithMint),
      _UnsealPhase.redeemed => resultCaption(
        title: context.l10n.ecashVerifiedAndRedeemed,
        amount: AnimatedBuilder(
          animation: clock,
          builder: (context, _) {
            final start = clock.endingStart;
            final us = start == null ? 0.0 : clock.t - start;
            final (fraction, bump) = _tally(us);
            final total = widget.amountMsats;
            // Exact once every note is in, rather than trusting the fraction.
            final shown =
                fraction >= 1
                    ? total
                    : total *
                        BigInt.from((fraction * 10000).floor()) ~/
                        BigInt.from(10000);
            // Hidden, but laid out, until the first note lands in it.
            return Opacity(
              opacity: us >= _arrivalAt(0) ? 1 : 0,
              child: Transform.scale(
                scale: 1 + 0.08 * bump,
                child: Text(
                  '+${widget.formatAmount(shown)}',
                  textAlign: TextAlign.center,
                  style: _amountStyle(glow: bump),
                ),
              ),
            );
          },
        ),
      ),
    });
  }
}

/// How much of the amount has been counted at [us], 0 to 1, and how strongly
/// it is pulsing from a note that just landed.
(double, double) _tally(double us) {
  var fraction = 0.0;
  var bump = 0.0;
  for (var i = 0; i < _kNoteCount; i++) {
    final arrival = _arrivalAt(i);
    fraction +=
        _ease(Curves.easeOutCubic, us, arrival, arrival + _kTallyDuration) /
        _kNoteCount;
    final k = (us - arrival) / 90;
    if (us >= arrival) bump += math.exp(-k * k);
  }
  return (fraction, bump.clamp(0.0, 1.0));
}

/// Where note [i] sits once out of the envelope: fanned like a hand of cards
/// above it, left to right.
_Pose _fanPose(int i, _SceneLayout l) {
  final env = l.envelope;
  final height = l.noteSize.height;
  final angle = (i - (_kNoteCount - 1) / 2) * 0.16;
  final pivot = Offset(env.center.dx, env.top + height * 0.7);
  return _Pose(
    pivot + Offset(math.sin(angle), -math.cos(angle)) * height * 1.6,
    angle,
    1.05,
    1,
  );
}

/// Note [i] rising out of the pocket into the fan, [us] ms after the redeem
/// went through. It stays at rest until its turn.
_Pose _risePose(int i, double us, _SceneLayout l) {
  final q = _progress(us, _riseStartAt(i), _riseStartAt(i) + _kRiseDuration);
  final rest = _noteRestCenter(i, l);
  final fan = _fanPose(i, l);
  // Straight up out of the pocket first, then out into the fan.
  return _Pose(
    Offset(
      _lerp(rest.dx, fan.center.dx, Curves.easeInOutCubic.transform(q)),
      _lerp(rest.dy, fan.center.dy, Curves.easeOutCubic.transform(q)),
    ),
    _lerp(_noteRestRot[i], fan.rotation, Curves.easeOutBack.transform(q)),
    _lerp(1, fan.scale, q),
    1,
  );
}

/// Note [i] flying from the fan into the amount at [anchor], [q] of the way.
_Pose _flyPose(int i, double q, _SceneLayout l, Offset anchor) {
  final fan = _fanPose(i, l);
  final e = Curves.easeInQuad.transform(q);
  // A curve that swings out to the side before sweeping into the amount.
  final control = Offset(
    fan.center.dx + (fan.center.dx - l.envelope.center.dx) * 0.9,
    _lerp(fan.center.dy, anchor.dy, 0.25),
  );
  final position =
      fan.center * ((1 - e) * (1 - e)) +
      control * (2 * (1 - e) * e) +
      anchor * (e * e);
  return _Pose(
    position,
    _lerp(fan.rotation, 0, e) + math.sin(e * math.pi) * 0.5 * fan.rotation.sign,
    _lerp(fan.scale, 0.12, e),
    1 - _progress(q, 0.85, 1),
  );
}

/// The envelope at time [t]; [us] is the time since the redeem went through.
_EnvelopeFrame _unsealFrame(_SceneLayout l, double t, double? us) {
  final env = l.envelope;
  // Tossed onto the desk: it starts close to the camera and turned, and
  // lands with a small bounce.
  final drop = _ease(Curves.easeInQuad, t, 0, _kDropEnd);
  final settle = _progress(t, _kDropEnd, _kLandSettleEnd);
  var scale = _lerp(1.6, 1, drop) * (1 - 0.035 * math.sin(math.pi * settle));
  var opacity = _progress(t, 0, 180);

  _Imprint? imprint = _Imprint(bloom: 0.32 + 0.06 * math.sin(t * 0.004));
  var flap = 1.0;
  var traceAlpha = 1.0;
  var reticle = _progress(t, _kVerifyStart, _kVerifyStart + 400);
  var lock = 0.0;
  final notes = <_NoteLayer>[];

  if (us == null) {
    for (var i = 0; i < _kNoteCount; i++) {
      notes.add(
        _NoteLayer(i, _Pose(_noteRestCenter(i, l), _noteRestRot[i], 1, 1)),
      );
    }
  } else {
    lock = _ease(Curves.easeOutBack, us, 0, _kLockEnd);
    reticle *= 1 - _progress(us, _kBreakAt - 80, _kBreakAt + 60);
    traceAlpha = 1 - _progress(us, _kBreakAt - 40, _kBreakAt + 160);
    // Pressing down a touch, then flipping open past flat before settling.
    flap = 1 - _ease(Curves.easeInOutBack, us, _kFlapOpenStart, _kFlapOpenEnd);

    final crack = _ease(Curves.easeIn, us, _kCrackStart, _kBreakAt);
    final shatter = _progress(us, _kBreakAt, _kBreakAt + _kShatterDuration);
    final broke = us - _kBreakAt;
    imprint =
        shatter >= 1
            ? null
            : _Imprint(
              bloom: 0.32 + 0.5 * crack,
              heat: broke < 0 ? 0.85 * crack : 0.85 * math.exp(-broke / 200),
              crack: crack,
              shatter: shatter,
            );
    if (broke >= 0) {
      final press = broke < 45 ? broke / 45 : math.exp(-(broke - 45) / 120);
      scale *= 1 - 0.03 * press;
    }

    for (var i = 0; i < _kNoteCount; i++) {
      // Out of the pocket and in front of everything once flying.
      if (us >= _kFlyStart + i * _kFlyStagger) continue;
      notes.add(_NoteLayer(i, _risePose(i, us, l)));
    }

    // Emptied, it sinks away.
    final out = _ease(
      Curves.easeInCubic,
      us,
      _kEnvelopeOutStart,
      _kEnvelopeOutEnd,
    );
    scale *= _lerp(1, 0.86, out);
    opacity *= 1 - out;
  }

  return _EnvelopeFrame(
    offset: Offset(
      0,
      _lerp(-env.height * 0.6, 0, drop) +
          _waitingBob(l, t, _kUnsealIntroEnd, us),
    ),
    scale: scale,
    rotation: _lerp(-0.35, 0, drop),
    opacity: opacity,
    lift: 1 - drop,
    flap: flap,
    band: _waitingScan(t, _kUnsealIntroEnd, us),
    notes: notes,
    trace: 1,
    traceAlpha: traceAlpha,
    imprint: imprint,
    // A sheen as the seal checks out.
    glint: us == null ? null : _progress(us, 0, 420),
    reticle: _Reticle(reticle, lock: lock),
  );
}

class _UnsealScenePainter extends CustomPainter {
  _UnsealScenePainter({
    required this.clock,
    required this.layout,
    required this.art,
    required this.anchor,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _SceneLayout layout;
  final _SceneArt? art;

  /// Where the amount is, which the notes fly into.
  final Offset anchor;

  @override
  void paint(Canvas canvas, Size size) {
    final art = this.art;
    if (art == null) return;
    final l = layout;
    final t = clock.t;
    final start = clock.endingStart;
    // Time since the redeem went through, and since the seal broke.
    final us = start == null ? null : t - start;
    final bi = us == null ? null : us - _kBreakAt;
    final broke = bi != null && bi >= 0 ? bi : null;

    _paintBackdrop(canvas, l, t, broke);

    canvas.save();
    _applyCamera(canvas, l, broke);
    _paintLanding(canvas, l, t);
    _paintEnvelope(canvas, l, art, _unsealFrame(l, t, us), t);
    if (broke != null) _paintImpact(canvas, l, broke);
    if (us != null) _paintFlyingNotes(canvas, l, art, us);
    canvas.restore();
  }

  /// A soft ring of air pushed out as the envelope lands.
  void _paintLanding(Canvas canvas, _SceneLayout l, double t) {
    final p = _progress(t, _kDropEnd, _kDropEnd + 600);
    if (p <= 0 || p >= 1) return;
    final fade = (1 - p) * (1 - p);
    canvas.drawCircle(
      l.envelope.center,
      l.envelope.width * (0.5 + 0.5 * Curves.easeOutCubic.transform(p)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 + 6 * (1 - p)
        ..color = _neon.withValues(alpha: 0.3 * fade)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  void _paintFlyingNotes(
    Canvas canvas,
    _SceneLayout l,
    _SceneArt art,
    double us,
  ) {
    for (var i = 0; i < _kNoteCount; i++) {
      final start = _kFlyStart + i * _kFlyStagger;
      final q = (us - start) / _kFlyDuration;
      if (q < 0) continue;
      if (q < 1) {
        // Faint copies just behind it, for a sense of speed.
        for (final (lag, alpha) in const [(0.08, 0.15), (0.04, 0.3)]) {
          if (q - lag <= 0.1) continue;
          final ghost = _flyPose(i, q - lag, l, anchor);
          _paintNote(
            canvas,
            l,
            art.notes[i],
            _Pose(ghost.center, ghost.rotation, ghost.scale, alpha),
            0,
          );
        }
        _paintNote(canvas, l, art.notes[i], _flyPose(i, q, l, anchor), 0);
      }
      _paintArrival(canvas, l, us - _arrivalAt(i));
    }
  }

  /// A spark and a ring where a note lands in the amount.
  void _paintArrival(Canvas canvas, _SceneLayout l, double ta) {
    if (ta < 0) return;
    _paintSparkBurst(
      canvas,
      anchor,
      l.sealRadius * 0.3,
      ta,
      timeScale: 0.6,
      stride: 3,
    );
    final p = _progress(ta, 0, 380);
    if (p >= 1) return;
    canvas.drawCircle(
      anchor,
      _lerp(6, l.sealRadius * 0.9, Curves.easeOutCubic.transform(p)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * (1 - p) + 0.5
        ..blendMode = BlendMode.plus
        ..color = _ice.withValues(alpha: 0.8 * (1 - p)),
    );
  }

  @override
  bool shouldRepaint(_UnsealScenePainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.art != art ||
      oldDelegate.layout.size != layout.size ||
      oldDelegate.anchor != anchor;
}
