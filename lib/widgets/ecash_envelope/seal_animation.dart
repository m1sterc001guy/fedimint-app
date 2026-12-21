part of 'ecash_envelope.dart';

/// Plays the seal animation for an ecash send over the whole screen.
///
/// The notes slide into an envelope and the flap is sealed. When the mint has
/// issued the notes, its stamp comes down on the envelope and the imprint
/// shows through onto the note inside. This is Chaum's carbon-paper envelope:
/// the mint signs the outside, and the signature lands on a note it never
/// sees.
///
/// [sealedAmount] completes with the formatted amount once the notes exist.
/// The stamp waits for it, so the animation follows the real send instead of
/// a fixed delay. If it fails, the overlay closes at once and the caller
/// reports the error. Nothing is shown when the platform asks for reduced
/// motion.
Future<void> showEcashSealAnimation({
  required BuildContext context,
  required Future<String> sealedAmount,
  required String federationName,
}) async {
  // The caller handles the send's failure itself, so this copy of the error
  // must not surface as unhandled, including when the overlay never listens.
  sealedAmount.ignore();
  if (MediaQuery.disableAnimationsOf(context)) return;
  await _pushScene(
    context,
    EcashSealAnimation(
      sealedAmount: sealedAmount,
      federationName: federationName,
    ),
  );
}

/// The full-screen scene behind [showEcashSealAnimation]. It closes its own
/// route when the sequence ends, when the send fails, or when tapped after the
/// notes are ready.
class EcashSealAnimation extends StatefulWidget {
  final Future<String> sealedAmount;
  final String federationName;

  const EcashSealAnimation({
    super.key,
    required this.sealedAmount,
    required this.federationName,
  });

  @override
  State<EcashSealAnimation> createState() => _EcashSealAnimationState();
}

// Timeline of the intro, in ms from the start of the animation.
const double _kEnvelopeInStart = 80;
const double _kEnvelopeInEnd = 620;
const double _kNoteStart = 260;
const double _kNoteStagger = 120;
const double _kNoteDuration = 680;
const double _kFlapStart = 1240;
const double _kFlapEnd = 1620;
const double _kTraceStart = 1560;
const double _kTraceEnd = 1880;

/// The earliest the stamp may start, however quickly the mint answers, so the
/// envelope is always sealed before it is stamped.
const double _kIntroEnd = _kTraceEnd;

// Timeline of the stamp, in ms from when it starts.
const double _kApproachEnd = 320;
const double _kWindupEnd = 430;
const double _kImpact = 520;
const double _kLiftStart = 640;
const double _kLiftEnd = 980;

/// When the scene closes on its own.
const double _kDone = 2200;

// Aftermath, in ms from the stamp's impact.
const double _kCaptionDelay = 120;
const double _kXrayInStart = 300;
const double _kXrayInEnd = 520;
const double _kCarbonAt = 420;
const double _kNotePulseAt = 470;
const double _kNotePulseStagger = 85;
const double _kXrayOutStart = 900;
const double _kXrayOutEnd = 1150;
const double _kGlintStart = 1150;
const double _kGlintEnd = 1550;

enum _SealPhase { sealing, waitingForMint, sealed }

class _EcashSealAnimationState extends _EnvelopeSceneState<EcashSealAnimation> {
  _SealPhase _phase = _SealPhase.sealing;
  String? _amount;
  bool _flapFelt = false;
  bool _impactFelt = false;

  @override
  String get federationName => widget.federationName;

  @override
  bool get canSkip => _amount != null;

  @override
  bool get showsResult => _phase == _SealPhase.sealed;

  @override
  void initState() {
    super.initState();
    widget.sealedAmount.then<void>(
      _onSealed,
      onError: (Object _) {
        // The caller shows the error; just get out of the way.
        close();
      },
    );
  }

  void _onSealed(String amount) {
    if (!mounted) return;
    setState(() => _amount = amount);
    clock.endingStart = math.max(_kIntroEnd, clock.t);
  }

  @override
  void onTick(double t) {
    final stampStart = clock.endingStart;
    if (!_flapFelt && t >= _kFlapEnd) {
      _flapFelt = true;
      HapticFeedback.lightImpact();
    }
    if (!_impactFelt && stampStart != null && t >= stampStart + _kImpact) {
      _impactFelt = true;
      HapticFeedback.heavyImpact();
    }

    final phase = _phaseAt(t, stampStart);
    if (phase != _phase) setState(() => _phase = phase);

    if (stampStart != null && t >= stampStart + _kDone) close();
  }

  _SealPhase _phaseAt(double t, double? stampStart) {
    if (stampStart != null && t >= stampStart + _kImpact + _kCaptionDelay) {
      return _SealPhase.sealed;
    }
    if (stampStart == null && t >= _kIntroEnd) {
      return _SealPhase.waitingForMint;
    }
    return _phase;
  }

  @override
  CustomPainter createPainter(
    BuildContext context,
    _SceneLayout layout,
    _SceneArt? art,
  ) => _SealScenePainter(clock: clock, layout: layout, art: art);

  @override
  Widget buildCaption(BuildContext context) {
    return captionSwitcher(switch (_phase) {
      _SealPhase.sealing => statusCaption(context.l10n.sealingEcashNotes),
      _SealPhase.waitingForMint => statusCaption(
        context.l10n.gettingChangeFromMint,
      ),
      _SealPhase.sealed => resultCaption(
        title: context.l10n.ecashSignedAndSealed,
        amount: Text(
          _amount ?? '',
          textAlign: TextAlign.center,
          style: _amountStyle(),
        ),
      ),
    });
  }
}

// Per note: where it flies in from (x as a fraction of the envelope's width
// from its centre) and at what angle, and where it hovers over the opening
// before it drops in.
const List<double> _noteFromDx = [-0.75, 0.7, -0.45, 0.5];
const List<double> _noteFromRot = [-0.75, 0.65, -0.45, 0.55];
const List<double> _noteHoverDx = [-0.03, 0.03, -0.015, 0.01];
const List<double> _noteHoverRot = [-0.07, 0.06, -0.035, 0.02];

_Pose? _notePose(int i, double t, _SceneLayout l) {
  final start = _kNoteStart + i * _kNoteStagger;
  if (t <= start) return null;
  final p = ((t - start) / _kNoteDuration).clamp(0.0, 1.0);
  final env = l.envelope;
  final noteHeight = l.noteSize.height;
  final from = Offset(env.center.dx + _noteFromDx[i] * env.width, -noteHeight);
  final hover = Offset(
    env.center.dx + _noteHoverDx[i] * env.width,
    env.top - noteHeight * 0.3,
  );
  final rest = _noteRestCenter(i, l);
  // Fly in and settle over the opening, then slide down into the pocket.
  const split = 0.6;
  if (p < split) {
    final q = p / split;
    final x = _lerp(from.dx, hover.dx, Curves.easeOutCubic.transform(q));
    final y = _lerp(from.dy, hover.dy, Curves.easeOutQuart.transform(q));
    return _Pose(
      Offset(x, y),
      _lerp(_noteFromRot[i], _noteHoverRot[i], Curves.easeOutBack.transform(q)),
      _lerp(1.3, 1.0, Curves.easeOutCubic.transform(q)),
      (q / 0.25).clamp(0.0, 1.0),
    );
  }
  final q = Curves.easeInOutCubic.transform((p - split) / (1 - split));
  return _Pose(
    Offset.lerp(hover, rest, q)!,
    _lerp(_noteHoverRot[i], _noteRestRot[i], q),
    1,
    1,
  );
}

/// The stamp seen from above: it swoops in close to the camera, rises for a
/// moment, slams down, and lifts away. [_Pose.center] is the drift from the
/// seal's centre, in seal radii.
_Pose? _stampPose(double ts) {
  if (ts < 0 || ts >= _kLiftEnd) return null;
  if (ts < _kApproachEnd) {
    final q = Curves.easeOutCubic.transform(ts / _kApproachEnd);
    return _Pose(
      Offset.zero,
      _lerp(-0.6, -0.16, q),
      _lerp(3.2, 1.45, q),
      (ts / 160).clamp(0.0, 1.0),
    );
  }
  if (ts < _kWindupEnd) {
    final q = Curves.easeOutSine.transform(
      (ts - _kApproachEnd) / (_kWindupEnd - _kApproachEnd),
    );
    return _Pose(Offset.zero, _lerp(-0.16, -0.19, q), _lerp(1.45, 1.62, q), 1);
  }
  if (ts < _kImpact) {
    final q = Curves.easeInCubic.transform(
      (ts - _kWindupEnd) / (_kImpact - _kWindupEnd),
    );
    return _Pose(
      Offset.zero,
      _lerp(-0.19, _kImprintRotation, q),
      _lerp(1.62, 1.0, q),
      1,
    );
  }
  if (ts < _kLiftStart) {
    // Pressed into the paper.
    final q = (ts - _kImpact) / (_kLiftStart - _kImpact);
    return _Pose(
      Offset.zero,
      _kImprintRotation,
      1 - 0.035 * math.sin(math.pi * q),
      1,
    );
  }
  final q = Curves.easeInCubic.transform(
    (ts - _kLiftStart) / (_kLiftEnd - _kLiftStart),
  );
  return _Pose(
    Offset(0, -0.4 * q),
    _lerp(_kImprintRotation, -0.02, q),
    _lerp(1.0, 2.1, q),
    1 - q,
  );
}

/// The envelope at time [t]; [ts] is the time into the stamp sequence and
/// [ti] the time since the stamp landed, once they have started.
_EnvelopeFrame _sealFrame(_SceneLayout l, double t, double? ts, double? ti) {
  final env = l.envelope;
  final enter = _progress(t, _kEnvelopeInStart, _kEnvelopeInEnd);
  final enterScale = _lerp(0.82, 1, Curves.easeOutBack.transform(enter));
  final enterDy = _lerp(
    env.height * 0.5,
    0,
    Curves.easeOutCubic.transform(enter),
  );
  // Pushed into the desk by the stamp.
  final press =
      ti == null ? 0.0 : (ti < 45 ? ti / 45 : math.exp(-(ti - 45) / 120));

  // How see-through the envelope is while the signature carries through.
  var xray = 0.0;
  if (ti != null) {
    xray =
        _ease(Curves.easeOutCubic, ti, _kXrayInStart, _kXrayInEnd) -
        _ease(Curves.easeInOutCubic, ti, _kXrayOutStart, _kXrayOutEnd);
  }

  final notes = <_NoteLayer>[];
  for (var i = 0; i < _kNoteCount; i++) {
    final pose = _notePose(i, t, l);
    if (pose == null) continue;
    var pulse = 0.0;
    if (ti != null) {
      final peak = _kNotePulseAt + (_kNoteCount - 1 - i) * _kNotePulseStagger;
      final k = (ti - peak) / 70;
      pulse = math.exp(-k * k);
    }
    notes.add(_NoteLayer(i, pose, pulse: pulse));
  }

  _CarbonCopy? carbon;
  if (ti != null && ti >= _kCarbonAt) {
    final top = _notePose(_kNoteCount - 1, t, l);
    if (top != null) {
      carbon = _CarbonCopy(
        top,
        _ease(Curves.easeOut, ti, _kCarbonAt, _kCarbonAt + 140),
        _progress(ti, _kCarbonAt, _kCarbonAt + 320),
      );
    }
  }

  _ScanBand? band;
  if (ti != null && xray > 0) {
    final sweep = _progress(ti, _kXrayInStart, _kXrayInStart + 380);
    if (sweep < 1) band = _ScanBand(sweep, 0.45 * xray);
  } else {
    band = _waitingScan(t, _kIntroEnd, ts);
  }

  _Imprint? imprint;
  if (ti != null) {
    final alpha = 1 - 0.7 * xray;
    imprint = _Imprint(
      scale: _lerp(1.06, 1, _ease(Curves.easeOutCubic, ti, 0, 110)),
      alpha: alpha,
      bloom:
          (0.32 + 0.68 * math.exp(-ti / 320) + 0.06 * math.sin(t * 0.004)) *
          alpha,
      heat: math.exp(-ti / 160),
    );
  }

  var reticle = _progress(t, _kTraceEnd - 150, _kTraceEnd + 250);
  if (ts != null) reticle *= 1 - _progress(ts, _kApproachEnd, _kImpact);

  return _EnvelopeFrame(
    offset: Offset(0, enterDy + _waitingBob(l, t, _kIntroEnd, ts)),
    scale: enterScale * (1 - 0.03 * press),
    opacity: (enter * 1.6).clamp(0.0, 1.0),
    // Easing past both ends: the flap opens a touch further before it swings
    // shut, and flops past closed before settling.
    flap: _ease(Curves.easeInOutBack, t, _kFlapStart, _kFlapEnd),
    xray: xray,
    band: band,
    notes: notes,
    carbon: carbon,
    trace: _ease(Curves.easeInOutCubic, t, _kTraceStart, _kTraceEnd),
    flare: _progress(t, _kTraceEnd - 40, _kTraceEnd + 360),
    imprint: imprint,
    glint: ti == null ? null : _progress(ti, _kGlintStart, _kGlintEnd),
    reticle: _Reticle(reticle),
  );
}

class _SealScenePainter extends CustomPainter {
  _SealScenePainter({
    required this.clock,
    required this.layout,
    required this.art,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _SceneLayout layout;
  final _SceneArt? art;

  @override
  void paint(Canvas canvas, Size size) {
    final art = this.art;
    if (art == null) return;
    final l = layout;
    final t = clock.t;
    final stampStart = clock.endingStart;
    // Time into the stamp sequence, and since the stamp landed.
    final ts = stampStart == null ? null : t - stampStart;
    final ti = ts == null ? null : ts - _kImpact;
    final impact = ti != null && ti >= 0 ? ti : null;

    _paintBackdrop(canvas, l, t, impact);

    canvas.save();
    _applyCamera(canvas, l, impact);
    _paintEnvelope(canvas, l, art, _sealFrame(l, t, ts, impact), t);
    if (ts != null) _paintStamp(canvas, l, art, ts);
    if (impact != null) _paintImpact(canvas, l, impact);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SealScenePainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.art != art ||
      oldDelegate.layout.size != layout.size;
}

void _paintStamp(Canvas canvas, _SceneLayout l, _SceneArt art, double ts) {
  final pose = _stampPose(ts);
  if (pose == null) return;
  final r = l.sealRadius;
  final center = l.sealCenter + pose.center * r;
  // Height above the paper: the shadow drifts away and softens with it.
  final height = math.max(0.0, pose.scale - 1);
  canvas.drawCircle(
    l.sealCenter + const Offset(0.22, 0.38) * r * height * 1.3,
    r * 1.04 * (1 + 0.1 * height),
    Paint()
      ..color = Colors.black.withValues(
        alpha: 0.65 * pose.opacity / (1 + 0.9 * height),
      )
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        r * (0.05 + 0.16 * height),
      ),
  );
  // Motion trails on the way down.
  if (ts > _kWindupEnd && ts < _kImpact) {
    for (var k = 1; k <= 2; k++) {
      _drawImageCentered(
        canvas,
        art.stamp,
        center,
        art.stampExtent,
        rotation: pose.rotation - 0.03 * k,
        scale: pose.scale * (1 + 0.09 * k),
        paint: Paint()..color = Colors.white.withValues(alpha: 0.22 / k),
      );
    }
  }
  _drawImageCentered(
    canvas,
    art.stamp,
    center,
    art.stampExtent,
    rotation: pose.rotation,
    scale: pose.scale,
    paint:
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Colors.white.withValues(alpha: pose.opacity),
  );
}
