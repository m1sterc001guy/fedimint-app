import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ecashapp/extensions/build_context_l10n.dart';
import 'package:ecashapp/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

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
  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 250),
      reverseTransitionDuration: const Duration(milliseconds: 450),
      pageBuilder:
          (context, animation, secondaryAnimation) => EcashSealAnimation(
            sealedAmount: sealedAmount,
            federationName: federationName,
          ),
      transitionsBuilder:
          (context, animation, secondaryAnimation, child) => FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          ),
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
const int _kNoteCount = 4;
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

/// The angle the stamp lands at, so the imprint looks hand-placed.
const double _kImprintRotation = -0.10;

const Color _neon = vibrantBlue;
const Color _ice = Color(0xFFE8FBFF);
const Color _paperInside = Color(0xFF07131D);
const Color _paperDark = Color(0xFF0A1B28);
const Color _paperMid = Color(0xFF102A3D);
const Color _paperLight = Color(0xFF1A3D55);

enum _Phase { sealing, waitingForMint, sealed }

class _EcashSealAnimationState extends State<EcashSealAnimation>
    with SingleTickerProviderStateMixin {
  final _SceneClock _clock = _SceneClock();
  late final Ticker _ticker;
  _Phase _phase = _Phase.sealing;
  String? _amount;
  bool _closing = false;
  bool _flapFelt = false;
  bool _impactFelt = false;

  _SceneArt? _art;
  Size? _artSize;
  double? _artDpr;
  String? _artFont;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
    widget.sealedAmount.then<void>(
      _onSealed,
      onError: (Object _) {
        // The caller shows the error; just get out of the way.
        _close();
      },
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    _art?.dispose();
    super.dispose();
  }

  void _onSealed(String amount) {
    if (!mounted) return;
    setState(() => _amount = amount);
    _clock.stampStart = math.max(_kIntroEnd, _clock.t);
  }

  void _onTick(Duration elapsed) {
    final t = elapsed.inMicroseconds / 1000;
    _clock.tick(t);

    final stampStart = _clock.stampStart;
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

    if (stampStart != null && t >= stampStart + _kDone) _close();
  }

  _Phase _phaseAt(double t, double? stampStart) {
    if (stampStart != null && t >= stampStart + _kImpact + _kCaptionDelay) {
      return _Phase.sealed;
    }
    if (stampStart == null && t >= _kIntroEnd) return _Phase.waitingForMint;
    return _phase;
  }

  void _close() {
    if (_closing || !mounted) return;
    _closing = true;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    // Something may have been pushed on top meanwhile (a tap-to-send success
    // pops everything instead); remove just this overlay either way.
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  _SceneArt? _artFor(_SceneLayout layout, double dpr, String? font) {
    if (_art != null &&
        _artSize == layout.size &&
        _artDpr == dpr &&
        _artFont == font) {
      return _art;
    }
    _art?.dispose();
    _art = null;
    if (layout.size.isEmpty) return null;
    _art = _SceneArt.bake(layout, dpr, widget.federationName, font);
    _artSize = layout.size;
    _artDpr = dpr;
    _artFont = font;
    return _art;
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // The lettering baked into the artwork matches the rest of the app's text.
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Skippable once there is something to skip to.
        onTap: () {
          if (_amount != null) _close();
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = _SceneLayout(constraints.biggest);
            final art = _artFor(layout, dpr, font);
            return Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _SealScenePainter(
                        clock: _clock,
                        layout: layout,
                        art: art,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  top: layout.captionTop,
                  child: _buildCaption(context),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: bottomInset + 28,
                  child: AnimatedOpacity(
                    opacity: _phase == _Phase.sealed ? 1 : 0,
                    duration: const Duration(milliseconds: 600),
                    child: Text(
                      context.l10n.tapToContinue,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 13,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCaption(BuildContext context) {
    final Widget child = switch (_phase) {
      _Phase.sealing => _status(context.l10n.sealingEcashNotes),
      _Phase.waitingForMint => _status(context.l10n.gettingChangeFromMint),
      _Phase.sealed => Column(
        key: const ValueKey(_Phase.sealed),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.l10n.ecashSignedAndSealed.toUpperCase(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _neon,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 3,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _amount ?? '',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              shadows: [
                Shadow(color: _neon.withValues(alpha: 0.7), blurRadius: 22),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.federationName,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 13),
          ),
        ],
      ),
    };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
      // Clear the old line quickly so the two never read as one.
      reverseDuration: const Duration(milliseconds: 140),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder:
          (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
      transitionBuilder:
          (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.25),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
      child: child,
    );
  }

  Widget _status(String text) {
    return Text(
      text,
      key: ValueKey(text),
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Colors.white70,
        fontSize: 15,
        letterSpacing: 0.3,
      ),
    );
  }
}

/// The time the painter draws, plus when the stamp sequence started (null
/// until the mint has issued the notes). Notifies on every tick.
class _SceneClock extends ChangeNotifier {
  double t = 0;
  double? stampStart;

  void tick(double ms) {
    t = ms;
    notifyListeners();
  }
}

/// Where everything sits, derived from the screen size alone so the painter
/// and the captions agree.
class _SceneLayout {
  _SceneLayout(this.size) : envelope = _envelopeFor(size);

  final Size size;
  final Rect envelope;

  static Rect _envelopeFor(Size size) {
    // Capped by height too, so the open flap and captions fit in landscape.
    final width = math.min(
      math.min(size.width * 0.74, 340.0),
      size.height * 0.42,
    );
    return Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.42),
      width: width,
      height: width * 0.64,
    );
  }

  double get sealRadius => envelope.width * 0.19;
  Offset get sealCenter =>
      Offset(envelope.center.dx, envelope.top + envelope.height * 0.54);

  /// How far the flap reaches from the top edge, up when open, down when shut.
  double get flapDepth => envelope.height * 0.6;

  /// Where the pocket's opening dips to, at the middle.
  Offset get pocketDip =>
      Offset(envelope.center.dx, envelope.top + envelope.height * 0.52);

  Size get noteSize => Size(envelope.width * 0.8, envelope.width * 0.36);
  RRect get envelopeShape =>
      RRect.fromRectAndRadius(envelope, Radius.circular(envelope.width * 0.02));
  double get captionTop => envelope.bottom + envelope.height * 0.3;
}

/// The static artwork, rasterised once per screen size so each frame only
/// transforms and composites images.
class _SceneArt {
  _SceneArt._({
    required this.seal,
    required this.sealExtent,
    required this.sealGlow,
    required this.sealGlowExtent,
    required this.stamp,
    required this.stampExtent,
    required this.notes,
  });

  /// The stamp's imprint, in white so it can be tinted as it is drawn.
  final ui.Image seal;
  final double sealExtent;
  final ui.Image sealGlow;
  final double sealGlowExtent;

  /// The stamp's handle, seen from above.
  final ui.Image stamp;
  final double stampExtent;

  final List<ui.Image> notes;

  static _SceneArt bake(
    _SceneLayout layout,
    double dpr,
    String federation,
    String? font,
  ) {
    final r = layout.sealRadius;
    final sealExtent = r * 2.04;
    final seal = _bake(
      Size.square(sealExtent),
      dpr,
      (canvas) => _paintSealArt(
        canvas,
        Offset(sealExtent / 2, sealExtent / 2),
        r,
        federation,
        font,
      ),
    );
    final glowPad = r * 0.35;
    final stampExtent = r * 2.12;
    final noteSize = layout.noteSize;
    return _SceneArt._(
      seal: seal,
      sealExtent: sealExtent,
      sealGlow: _bakeBlurred(seal, sigma: r * 0.09 * dpr, pad: glowPad * dpr),
      sealGlowExtent: sealExtent + glowPad * 2,
      stamp: _bake(
        Size.square(stampExtent),
        dpr,
        (canvas) =>
            _paintStampArt(canvas, Offset(stampExtent / 2, stampExtent / 2), r),
      ),
      stampExtent: stampExtent,
      notes: [
        for (var i = 0; i < _kNoteCount; i++)
          _bake(noteSize, dpr, (canvas) => _paintNoteArt(canvas, noteSize, i)),
      ],
    );
  }

  void dispose() {
    seal.dispose();
    sealGlow.dispose();
    stamp.dispose();
    for (final note in notes) {
      note.dispose();
    }
  }
}

ui.Image _bake(Size size, double dpr, void Function(Canvas canvas) draw) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(dpr);
  draw(canvas);
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(
      math.max(1, (size.width * dpr).ceil()),
      math.max(1, (size.height * dpr).ceil()),
    );
  } finally {
    picture.dispose();
  }
}

/// A blurred copy of [source] with [pad] physical pixels of room on each side
/// for the blur to spread into.
ui.Image _bakeBlurred(
  ui.Image source, {
  required double sigma,
  required double pad,
}) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImage(
    source,
    Offset(pad, pad),
    Paint()
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: sigma,
        sigmaY: sigma,
        tileMode: TileMode.decal,
      ),
  );
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(
      source.width + (pad * 2).ceil(),
      source.height + (pad * 2).ceil(),
    );
  } finally {
    picture.dispose();
  }
}

class _Pose {
  const _Pose(this.center, this.rotation, this.scale, this.opacity);

  final Offset center;
  final double rotation;
  final double scale;
  final double opacity;
}

// Per note: where it flies in from (x as a fraction of the envelope's width
// from its centre) and at what angle, where it hovers over the opening, and
// where it rests inside, so the stack looks dropped in by hand.
const List<double> _noteFromDx = [-0.75, 0.7, -0.45, 0.5];
const List<double> _noteFromRot = [-0.75, 0.65, -0.45, 0.55];
const List<double> _noteHoverDx = [-0.03, 0.03, -0.015, 0.01];
const List<double> _noteHoverRot = [-0.07, 0.06, -0.035, 0.02];
const List<double> _noteRestDx = [-0.025, 0.03, -0.012, 0.008];
const List<double> _noteRestDy = [0.03, 0.0, -0.02, 0.01];
const List<double> _noteRestRot = [-0.05, 0.045, -0.02, 0.012];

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
  final rest = Offset(
    env.center.dx + _noteRestDx[i] * env.width,
    env.top + env.height * (0.56 + _noteRestDy[i]),
  );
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

class _Spark {
  const _Spark(this.angle, this.speed, this.drag, this.life, this.width);

  final double angle;

  /// Initial speed, in seal radii per ms.
  final double speed;

  /// Exponential slow-down per ms.
  final double drag;
  final double life;
  final double width;
}

// Deterministic, so the painter stays a pure function of time.
final List<_Spark> _sparks = () {
  final random = math.Random(42);
  return [
    for (var i = 0; i < 56; i++)
      _Spark(
        (i / 56) * math.pi * 2 + random.nextDouble() * 0.2,
        0.012 + random.nextDouble() * 0.02,
        0.004 + random.nextDouble() * 0.004,
        380 + random.nextDouble() * 520,
        0.02 + random.nextDouble() * 0.03,
      ),
    // A few slow, fat embers that linger.
    for (var i = 0; i < 12; i++)
      _Spark(
        random.nextDouble() * math.pi * 2,
        0.006 + random.nextDouble() * 0.006,
        0.003,
        900 + random.nextDouble() * 400,
        0.06,
      ),
  ];
}();

class _Mote {
  const _Mote(this.x, this.y, this.speed, this.radius, this.phase);

  final double x;
  final double y;
  final double speed;
  final double radius;
  final double phase;
}

final List<_Mote> _motes = () {
  final random = math.Random(1000);
  return [
    for (var i = 0; i < 28; i++)
      _Mote(
        random.nextDouble(),
        random.nextDouble(),
        0.006 + random.nextDouble() * 0.014,
        0.6 + random.nextDouble() * 1.4,
        random.nextDouble() * math.pi * 2,
      ),
  ];
}();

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
    final stampStart = clock.stampStart;
    // Time into the stamp sequence, and since the stamp landed.
    final ts = stampStart == null ? null : t - stampStart;
    final ti = ts == null ? null : ts - _kImpact;
    final impact = ti != null && ti >= 0 ? ti : null;

    _paintBackdrop(canvas, l, t, impact);

    canvas.save();
    _applyCamera(canvas, l, impact);
    _paintEnvelope(canvas, l, art, t, ts, impact);
    if (ts != null) _paintStamp(canvas, l, art, ts);
    if (impact != null) _paintImpact(canvas, l, impact);
    canvas.restore();
  }

  void _paintBackdrop(Canvas canvas, _SceneLayout l, double t, double? ti) {
    final bounds = Offset.zero & l.size;
    canvas.drawRect(bounds, Paint()..color = Colors.black);

    final center = l.envelope.center;
    final boost = ti == null ? 0.0 : 0.35 * math.exp(-ti / 450);
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(
              0xFF0E3D5A,
            ).withValues(alpha: (0.5 + boost).clamp(0.0, 1.0)),
            const Color(0x000E3D5A),
          ],
        ).createShader(
          Rect.fromCircle(center: center, radius: l.size.longestSide * 0.7),
        ),
    );

    _paintGrid(canvas, l, t, ti);

    for (final mote in _motes) {
      final y = (mote.y * l.size.height - t * mote.speed) % l.size.height;
      final twinkle = 0.5 + 0.5 * math.sin(t * 0.002 + mote.phase);
      canvas.drawCircle(
        Offset(mote.x * l.size.width, y),
        mote.radius,
        Paint()..color = _neon.withValues(alpha: 0.06 + 0.16 * twinkle),
      );
    }

    canvas.drawRect(
      bounds,
      Paint()
        ..shader = RadialGradient(
          colors: const [Color(0x00000000), Color(0xC0000000)],
          stops: const [0.55, 1],
        ).createShader(
          Rect.fromCircle(center: center, radius: l.size.longestSide * 0.75),
        ),
    );
  }

  /// A faint dot grid that the stamp's shockwave lights up as it passes.
  void _paintGrid(Canvas canvas, _SceneLayout l, double t, double? ti) {
    const spacing = 26.0;
    const levels = 8;
    const maxAlpha = 0.8;
    final buckets = List.generate(levels + 1, (_) => <Offset>[]);
    final waveRadius = ti == null ? null : _shockwaveRadius(l, ti);
    final waveFade = ti == null ? 0.0 : (1 - ti / 900).clamp(0.0, 1.0);
    final seal = l.sealCenter;
    final reach = l.size.longestSide * 0.8;
    final x0 = (l.size.width % spacing) / 2;
    final y0 = (l.size.height % spacing) / 2;
    for (var x = x0; x <= l.size.width; x += spacing) {
      for (var y = y0; y <= l.size.height; y += spacing) {
        final distance = (Offset(x, y) - seal).distance;
        var alpha =
            (0.05 + 0.03 * math.sin(t * 0.0015 + x * 0.03 + y * 0.02)) *
            (1 - distance / reach).clamp(0.25, 1.0);
        if (waveRadius != null) {
          final k = (distance - waveRadius) / (spacing * 1.6);
          alpha += 0.65 * waveFade * math.exp(-k * k);
        }
        final level = (alpha.clamp(0.0, maxAlpha) / maxAlpha * levels).round();
        if (level > 0) buckets[level].add(Offset(x, y));
      }
    }
    final paint =
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round;
    for (var level = 1; level <= levels; level++) {
      if (buckets[level].isEmpty) continue;
      paint.color = _neon.withValues(alpha: level / levels * maxAlpha);
      canvas.drawPoints(ui.PointMode.points, buckets[level], paint);
    }
  }

  /// Screen shake and a small punch-in when the stamp lands.
  void _applyCamera(Canvas canvas, _SceneLayout l, double? ti) {
    if (ti == null || ti > 700) return;
    final amplitude = l.sealRadius * 0.16 * math.exp(-ti / 110);
    final shake = Offset(
      math.sin(ti * 0.13) * amplitude,
      math.cos(ti * 0.17) * amplitude * 0.8,
    );
    final punch = 1 + 0.035 * (ti < 50 ? ti / 50 : math.exp(-(ti - 50) / 170));
    final c = l.sealCenter;
    canvas.translate(c.dx + shake.dx, c.dy + shake.dy);
    canvas.scale(punch);
    canvas.translate(-c.dx, -c.dy);
  }

  void _paintEnvelope(
    Canvas canvas,
    _SceneLayout l,
    _SceneArt art,
    double t,
    double? ts,
    double? ti,
  ) {
    final env = l.envelope;
    final enter = _progress(t, _kEnvelopeInStart, _kEnvelopeInEnd);
    final enterScale = _lerp(0.82, 1, Curves.easeOutBack.transform(enter));
    final enterDy = _lerp(
      env.height * 0.5,
      0,
      Curves.easeOutCubic.transform(enter),
    );
    final enterAlpha = (enter * 1.6).clamp(0.0, 1.0);

    // Float while the mint works, settling before the stamp lands.
    var bob = 0.0;
    if (t > _kIntroEnd) {
      final amplitude =
          env.height *
          0.025 *
          _progress(t, _kIntroEnd, _kIntroEnd + 400) *
          (ts == null ? 1 : 1 - _progress(ts, 0, 250));
      bob = math.sin((t - _kIntroEnd) * 0.0032) * amplitude;
    }

    // Pushed into the desk by the stamp.
    final press =
        ti == null ? 0.0 : (ti < 45 ? ti / 45 : math.exp(-(ti - 45) / 120));

    canvas.save();
    canvas.translate(env.center.dx, env.center.dy + enterDy + bob);
    canvas.scale(enterScale * (1 - 0.03 * press));
    canvas.translate(-env.center.dx, -env.center.dy);
    final fading = enterAlpha < 1;
    if (fading) {
      canvas.saveLayer(
        null,
        Paint()..color = Colors.black.withValues(alpha: enterAlpha),
      );
    }

    // How see-through the envelope is while the signature carries through.
    var xray = 0.0;
    if (ti != null) {
      xray =
          _ease(Curves.easeOutCubic, ti, _kXrayInStart, _kXrayInEnd) -
          _ease(Curves.easeInOutCubic, ti, _kXrayOutStart, _kXrayOutEnd);
    }
    final front = 1 - 0.78 * xray;

    // Easing past both ends: the flap opens a touch further before it swings
    // shut, and flops past closed before settling.
    final flap = _ease(Curves.easeInOutBack, t, _kFlapStart, _kFlapEnd);
    final shape = l.envelopeShape;

    canvas.drawRRect(
      shape.shift(Offset(0, env.height * 0.08)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.7)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, env.height * 0.09),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = _neon.withValues(alpha: 0.3)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, env.height * 0.05),
    );

    _paintBackPanel(canvas, l);
    if (flap < 0.5) _paintOpenFlap(canvas, l, 1 - flap * 2);

    for (var i = 0; i < _kNoteCount; i++) {
      final pose = _notePose(i, t, l);
      if (pose == null) continue;
      var pulse = 0.0;
      if (ti != null) {
        final peak = _kNotePulseAt + (_kNoteCount - 1 - i) * _kNotePulseStagger;
        final k = (ti - peak) / 70;
        pulse = math.exp(-k * k);
      }
      _paintNote(canvas, l, art.notes[i], pose, pulse);
    }
    if (ti != null && ti >= _kCarbonAt) _paintCarbonCopy(canvas, l, art, t, ti);

    _paintPocket(canvas, l, front);
    if (flap >= 0.5) _paintClosedFlap(canvas, l, flap * 2 - 1, front);

    if (xray > 0) _paintScanlines(canvas, l, xray, ti!);
    _paintWaitingScan(canvas, l, t, ts);

    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = _neon.withValues(alpha: 0.9),
    );

    _paintSealTrace(canvas, l, t);
    if (ti != null) _paintImprint(canvas, l, art, t, ti, xray);
    if (ti != null) _paintGlint(canvas, l, ti);
    _paintReticle(canvas, l, t, ts);

    if (fading) canvas.restore();
    canvas.restore();
  }

  /// The inside of the envelope's back, with a security tint as on real
  /// envelopes that keep their contents private.
  void _paintBackPanel(Canvas canvas, _SceneLayout l) {
    final env = l.envelope;
    final shape = l.envelopeShape;
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_paperInside, Color(0xFF040B11)],
        ).createShader(env),
    );
    canvas.save();
    canvas.clipRRect(shape);
    _paintHatch(canvas, env, 0.06);
    canvas.restore();
  }

  void _paintHatch(Canvas canvas, Rect area, double alpha) {
    final hatch =
        Paint()
          ..strokeWidth = 1
          ..color = _neon.withValues(alpha: alpha);
    final step = area.width * 0.028;
    for (var x = area.left; x < area.right + area.height; x += step) {
      canvas.drawLine(
        Offset(x, area.top),
        Offset(x - area.height, area.bottom),
        hatch,
      );
    }
  }

  /// [open] runs from 1 (flat open, pointing up) to 0 (edge on).
  void _paintOpenFlap(Canvas canvas, _SceneLayout l, double open) {
    final env = l.envelope;
    final path =
        Path()
          ..moveTo(env.left, env.top)
          ..lineTo(env.center.dx, env.top - l.flapDepth * open)
          ..lineTo(env.right, env.top)
          ..close();
    final face = Color.lerp(_paperInside, _paperDark, open.clamp(0.0, 1.0))!;
    canvas.drawPath(path, Paint()..color = face);
    canvas.save();
    canvas.clipPath(path);
    _paintHatch(
      canvas,
      Rect.fromLTRB(env.left, env.top - l.flapDepth * 1.2, env.right, env.top),
      0.06,
    );
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = _neon.withValues(alpha: 0.65),
    );
  }

  /// The front of the pocket: everything below the V of the opening.
  void _paintPocket(Canvas canvas, _SceneLayout l, double front) {
    final env = l.envelope;
    final dip = l.pocketDip;
    final path =
        Path()
          ..moveTo(env.left, env.top)
          ..lineTo(dip.dx, dip.dy)
          ..lineTo(env.right, env.top)
          ..lineTo(env.right, env.bottom)
          ..lineTo(env.left, env.bottom)
          ..close();
    canvas.save();
    canvas.clipRRect(l.envelopeShape);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _paperMid.withValues(alpha: front),
            _paperDark.withValues(alpha: front),
          ],
        ).createShader(env),
    );
    // Where the bottom flap overlaps the side flaps.
    final folds =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _neon.withValues(alpha: 0.22);
    final meet = Offset(env.center.dx, env.top + env.height * 0.62);
    canvas.drawLine(env.bottomLeft, meet, folds);
    canvas.drawLine(env.bottomRight, meet, folds);
    canvas.restore();
    canvas.drawPath(
      Path()
        ..moveTo(env.left, env.top)
        ..lineTo(dip.dx, dip.dy)
        ..lineTo(env.right, env.top),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = _neon.withValues(alpha: 0.55),
    );
  }

  /// [closed] runs from 0 (edge on) to 1 (shut); a little past 1 while it
  /// flops down.
  void _paintClosedFlap(
    Canvas canvas,
    _SceneLayout l,
    double closed,
    double front,
  ) {
    final env = l.envelope;
    final apex = Offset(env.center.dx, env.top + l.flapDepth * closed);
    final path =
        Path()
          ..moveTo(env.left, env.top)
          ..lineTo(apex.dx, apex.dy)
          ..lineTo(env.right, env.top)
          ..close();
    canvas.drawPath(
      path.shift(Offset(0, env.height * 0.025)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45 * front)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, env.height * 0.03),
    );
    // Lit as it swings toward the light.
    final lit = 0.35 + 0.65 * closed.clamp(0.0, 1.0);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(_paperDark, _paperLight, lit)!.withValues(alpha: front),
            Color.lerp(_paperDark, _paperMid, lit)!.withValues(alpha: front),
          ],
        ).createShader(Rect.fromPoints(env.topLeft, apex)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeJoin = StrokeJoin.round
        ..color = _neon.withValues(alpha: 0.85),
    );
  }

  void _paintNote(
    Canvas canvas,
    _SceneLayout l,
    ui.Image image,
    _Pose pose,
    double pulse,
  ) {
    final size = l.noteSize;
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: size.width,
      height: size.height,
    );
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height * 0.08),
    );
    final lift = (pose.scale - 1).clamp(0.0, 1.0);

    canvas.save();
    canvas.translate(pose.center.dx, pose.center.dy);
    canvas.rotate(pose.rotation);
    canvas.scale(pose.scale);
    canvas.drawRRect(
      shape.shift(
        Offset(size.height * 0.05, size.height * 0.1) * (1 + lift * 4),
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.5 * pose.opacity)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          size.height * 0.06 * (1 + lift * 3),
        ),
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Colors.white.withValues(alpha: pose.opacity),
    );
    if (pulse > 0.01) {
      canvas.drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = _neon.withValues(alpha: pulse)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = _ice.withValues(alpha: pulse),
      );
    }
    canvas.restore();
  }

  /// The signature carried through the envelope onto the top note, cut off at
  /// the note's edges as a real carbon copy would be.
  void _paintCarbonCopy(
    Canvas canvas,
    _SceneLayout l,
    _SceneArt art,
    double t,
    double ti,
  ) {
    final top = _notePose(_kNoteCount - 1, t, l);
    if (top == null) return;
    final size = l.noteSize;
    final appear = _ease(Curves.easeOut, ti, _kCarbonAt, _kCarbonAt + 140);

    canvas.save();
    canvas.translate(top.center.dx, top.center.dy);
    canvas.rotate(top.rotation);
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset.zero,
          width: size.width,
          height: size.height,
        ),
        Radius.circular(size.height * 0.08),
      ),
    );
    canvas.rotate(-top.rotation);
    canvas.translate(-top.center.dx, -top.center.dy);
    _drawImageCentered(
      canvas,
      art.sealGlow,
      l.sealCenter,
      art.sealGlowExtent,
      rotation: _kImprintRotation,
      scale: 0.92,
      paint: _tint(_neon, 0.6 * appear),
    );
    _drawImageCentered(
      canvas,
      art.seal,
      l.sealCenter,
      art.sealExtent,
      rotation: _kImprintRotation,
      scale: 0.92,
      paint: _tint(_ice, 0.95 * appear),
    );
    canvas.restore();

    final ring = _progress(ti, _kCarbonAt, _kCarbonAt + 320);
    if (ring < 1) {
      canvas.drawCircle(
        l.sealCenter,
        l.sealRadius * (0.85 + 0.8 * ring),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = l.sealRadius * 0.06 * (1 - ring) + 0.5
          ..blendMode = BlendMode.plus
          ..color = _ice.withValues(alpha: 0.8 * (1 - ring)),
      );
    }
  }

  void _paintScanlines(Canvas canvas, _SceneLayout l, double xray, double ti) {
    final env = l.envelope;
    canvas.save();
    canvas.clipRRect(l.envelopeShape);
    final lines =
        Paint()
          ..strokeWidth = 1
          ..color = _neon.withValues(alpha: 0.09 * xray);
    for (var y = env.top; y < env.bottom; y += 3) {
      canvas.drawLine(Offset(env.left, y), Offset(env.right, y), lines);
    }
    canvas.restore();
    final sweep = _progress(ti, _kXrayInStart, _kXrayInStart + 380);
    if (sweep < 1) _paintScanBand(canvas, l, sweep, 0.45 * xray);
  }

  /// A scanner pass down the sealed envelope every so often while the mint
  /// works, so a slow answer still looks like progress.
  void _paintWaitingScan(Canvas canvas, _SceneLayout l, double t, double? ts) {
    var strength = _progress(t, _kIntroEnd, _kIntroEnd + 300);
    if (ts != null) strength *= 1 - _progress(ts, 0, 200);
    if (strength <= 0) return;
    const period = 1800.0;
    const sweepTime = 1000.0;
    final phase = (t - _kIntroEnd) % period;
    if (phase >= sweepTime) return;
    _paintScanBand(
      canvas,
      l,
      Curves.easeInOut.transform(phase / sweepTime),
      0.28 * strength,
    );
  }

  /// A band of light at [progress] of the way down the envelope.
  void _paintScanBand(
    Canvas canvas,
    _SceneLayout l,
    double progress,
    double alpha,
  ) {
    final env = l.envelope;
    final y = _lerp(env.top, env.bottom, progress);
    final band = Rect.fromLTRB(
      env.left,
      y - env.height * 0.12,
      env.right,
      y + env.height * 0.02,
    );
    canvas.save();
    canvas.clipRRect(l.envelopeShape);
    canvas.drawRect(
      band,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_neon.withValues(alpha: 0), _neon.withValues(alpha: alpha)],
        ).createShader(band),
    );
    canvas.drawLine(
      Offset(env.left, y + env.height * 0.02),
      Offset(env.right, y + env.height * 0.02),
      Paint()
        ..strokeWidth = 1.2
        ..blendMode = BlendMode.plus
        ..color = _ice.withValues(alpha: alpha),
    );
    canvas.restore();
  }

  /// Two seams of light run down the flap's edges and meet at its tip.
  void _paintSealTrace(Canvas canvas, _SceneLayout l, double t) {
    final p = _ease(Curves.easeInOutCubic, t, _kTraceStart, _kTraceEnd);
    if (p <= 0) return;
    final env = l.envelope;
    final apex = Offset(env.center.dx, env.top + l.flapDepth);
    final pulse = 0.75 + 0.25 * math.sin(t * 0.004);
    final glow =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..color = _neon.withValues(alpha: 0.6 * pulse)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final core =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..color = _ice.withValues(alpha: 0.9);
    for (final corner in [env.topLeft, env.topRight]) {
      final seam = Offset.lerp(corner, apex, p)!;
      canvas.drawLine(corner, seam, glow);
      canvas.drawLine(corner, seam, core);
      if (p < 1) {
        canvas.drawCircle(
          seam,
          7,
          Paint()
            ..color = _neon.withValues(alpha: 0.8)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        canvas.drawCircle(seam, 2.2, Paint()..color = _ice);
      }
    }
    final flare = _progress(t, _kTraceEnd - 40, _kTraceEnd + 360);
    if (flare > 0 && flare < 1) {
      final radius = l.sealRadius * (0.25 + 0.6 * flare);
      canvas.drawCircle(
        apex,
        radius,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              _ice.withValues(alpha: 0.9 * (1 - flare)),
              _neon.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: apex, radius: radius)),
      );
    }
  }

  /// A targeting ring over the seal's spot while the mint is signing.
  void _paintReticle(Canvas canvas, _SceneLayout l, double t, double? ts) {
    var alpha = _progress(t, _kTraceEnd - 150, _kTraceEnd + 250);
    if (ts != null) alpha *= 1 - _progress(ts, _kApproachEnd, _kImpact);
    if (alpha <= 0) return;
    final c = l.sealCenter;
    final radius = l.sealRadius * 1.22;
    final dash =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = _neon.withValues(alpha: 0.5 * alpha);
    const dashes = 12;
    const sweep = math.pi * 2 / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: radius),
        t * 0.0005 + i * sweep,
        sweep * 0.55,
        false,
        dash,
      );
    }
    final bracket =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = _neon.withValues(alpha: 0.75 * alpha);
    for (var i = 0; i < 4; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: radius * 1.12),
        -t * 0.0008 + i * math.pi / 2 - 0.18,
        0.36,
        false,
        bracket,
      );
    }
    canvas.drawCircle(
      c,
      l.sealRadius * (0.95 + 0.05 * math.sin(t * 0.006)),
      Paint()..color = _neon.withValues(alpha: 0.07 * alpha),
    );
  }

  /// The mint's mark on the flap: white hot on impact, cooling to the app's
  /// blue, and faded while the envelope is see-through.
  void _paintImprint(
    Canvas canvas,
    _SceneLayout l,
    _SceneArt art,
    double t,
    double ti,
    double xray,
  ) {
    final inkIn = _ease(Curves.easeOutCubic, ti, 0, 110);
    final scale = _lerp(1.06, 1, inkIn);
    final alpha = 1 - 0.7 * xray;
    final bloom =
        (0.32 + 0.68 * math.exp(-ti / 320) + 0.06 * math.sin(t * 0.004)) *
        alpha;
    _drawImageCentered(
      canvas,
      art.sealGlow,
      l.sealCenter,
      art.sealGlowExtent,
      rotation: _kImprintRotation,
      scale: scale,
      paint: _tint(_neon, bloom.clamp(0.0, 1.0)),
    );
    _drawImageCentered(
      canvas,
      art.seal,
      l.sealCenter,
      art.sealExtent,
      rotation: _kImprintRotation,
      scale: scale,
      paint: _tint(_neon, alpha),
    );
    final heat = math.exp(-ti / 160);
    if (heat > 0.01) {
      _drawImageCentered(
        canvas,
        art.seal,
        l.sealCenter,
        art.sealExtent,
        rotation: _kImprintRotation,
        scale: scale,
        paint: _tint(_ice, heat * alpha),
      );
    }
  }

  /// A sheen across the envelope once it is sealed.
  void _paintGlint(Canvas canvas, _SceneLayout l, double ti) {
    final g = _progress(ti, _kGlintStart, _kGlintEnd);
    if (g <= 0 || g >= 1) return;
    final env = l.envelope;
    final x = _lerp(
      env.left - env.width * 0.4,
      env.right + env.width * 0.4,
      Curves.easeInOut.transform(g),
    );
    final band = Rect.fromCenter(
      center: Offset(x, env.center.dy),
      width: env.width * 0.3,
      height: env.height * 3,
    );
    canvas.save();
    canvas.clipRRect(l.envelopeShape);
    canvas.translate(x, env.center.dy);
    canvas.rotate(0.45);
    canvas.translate(-x, -env.center.dy);
    canvas.drawRect(
      band,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(band),
    );
    canvas.restore();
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

  void _paintImpact(Canvas canvas, _SceneLayout l, double ti) {
    final c = l.sealCenter;
    final r = l.sealRadius;

    if (ti < 260) {
      final q = ti / 260;
      final a = (1 - q) * (1 - q);
      final radius = r * (1.1 + 1.6 * q);
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = RadialGradient(
            colors: [
              _ice.withValues(alpha: 0.9 * a),
              _neon.withValues(alpha: 0.5 * a),
              _neon.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: radius)),
      );
    }

    for (final (delay, width, color) in [
      (0.0, 0.14, _neon),
      (70.0, 0.05, _ice),
    ]) {
      final tw = ti - delay;
      final p = tw / 700;
      if (tw < 0 || p >= 1) continue;
      final radius = _shockwaveRadius(l, tw);
      final fade = math.pow(1 - p, 1.6).toDouble();
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * width * (1 - p) * 2 + 1
          ..color = color.withValues(alpha: 0.5 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * width * (1 - p) + 0.5
          ..color = color.withValues(alpha: fade),
      );
    }

    final spark =
        Paint()
          ..blendMode = BlendMode.plus
          ..strokeCap = StrokeCap.round;
    for (final s in _sparks) {
      if (ti >= s.life) continue;
      final direction = Offset(math.cos(s.angle), math.sin(s.angle));
      final travel = s.speed / s.drag * (1 - math.exp(-s.drag * ti));
      final speed = s.speed * math.exp(-s.drag * ti);
      final head = c + direction * r * (0.95 + travel);
      final tail = head - direction * r * math.max(speed * 22, 0.02);
      final fade = 1 - ti / s.life;
      spark
        ..strokeWidth = r * s.width * fade + 0.6
        ..color = Color.lerp(_ice, _neon, ti / s.life)!.withValues(alpha: fade);
      canvas.drawLine(tail, head, spark);
    }

    // A brief lift of the whole screen, like a camera flash.
    if (ti < 180) {
      canvas.drawRect(
        Offset.zero & l.size,
        Paint()
          ..blendMode = BlendMode.plus
          ..color = _neon.withValues(alpha: 0.1 * (1 - ti / 180)),
      );
    }
  }

  @override
  bool shouldRepaint(_SealScenePainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.art != art ||
      oldDelegate.layout.size != layout.size;
}

double _shockwaveRadius(_SceneLayout l, double ti) =>
    l.sealRadius * (1.02 + ti * 0.016);

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _progress(double t, double start, double end) =>
    ((t - start) / (end - start)).clamp(0.0, 1.0);

double _ease(Curve curve, double t, double start, double end) =>
    curve.transform(_progress(t, start, end));

Paint _tint(Color color, double alpha) =>
    Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.mode(
        color.withValues(alpha: alpha.clamp(0.0, 1.0)),
        BlendMode.srcIn,
      );

void _drawImageCentered(
  Canvas canvas,
  ui.Image image,
  Offset center,
  double extent, {
  double rotation = 0,
  double scale = 1,
  required Paint paint,
}) {
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(rotation);
  canvas.scale(scale);
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Rect.fromCenter(center: Offset.zero, width: extent, height: extent),
    paint,
  );
  canvas.restore();
}

/// The app's logo mark, three slanted bars between two tabs, [height] tall.
void _paintEcashMark(Canvas canvas, Offset center, double height, Paint paint) {
  // In the units of the 512px app icon, whose mark is about 380 tall.
  final unit = height / 380;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(15 * math.pi / 180);
  canvas.scale(unit);
  for (final y in const [-97.0, 0.0, 97.0]) {
    canvas.drawRect(
      Rect.fromCenter(center: Offset(0, y), width: 250, height: 46),
      paint,
    );
  }
  for (final y in const [-186.0, 186.0]) {
    canvas.drawRect(
      Rect.fromCenter(center: Offset(0, y), width: 44, height: 52),
      paint,
    );
  }
  canvas.restore();
}

/// The stamp's face: the logo mark inside a ring of the federation's name,
/// with the worn speckle of a rubber stamp. Drawn in white for tinting.
void _paintSealArt(
  Canvas canvas,
  Offset c,
  double r,
  String federation,
  String? font,
) {
  canvas.saveLayer(Rect.fromCircle(center: c, radius: r * 1.02), Paint());
  final ink = Paint()..color = Colors.white;
  final ring =
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white;
  canvas.drawCircle(c, r * 0.93, ring..strokeWidth = r * 0.07);
  canvas.drawCircle(c, r * 0.69, ring..strokeWidth = r * 0.025);
  const beads = 36;
  for (var i = 0; i < beads; i++) {
    final a = i / beads * math.pi * 2;
    canvas.drawCircle(
      c + Offset(math.cos(a), math.sin(a)) * r * 0.62,
      r * 0.018,
      ink,
    );
  }
  final name = federation.trim().isEmpty ? 'ECASH' : federation.trim();
  _paintRingText(canvas, c, r * 0.8, r * 0.135, name.toUpperCase(), font);
  _paintEcashMark(canvas, c, r * 0.92, ink);

  final random = math.Random(7);
  final punch = Paint()..blendMode = BlendMode.dstOut;
  for (var i = 0; i < 170; i++) {
    final distance = r * math.sqrt(random.nextDouble());
    final a = random.nextDouble() * math.pi * 2;
    punch.color = Colors.black.withValues(
      alpha: 0.35 + random.nextDouble() * 0.65,
    );
    canvas.drawCircle(
      c + Offset(math.cos(a), math.sin(a)) * distance,
      r * (0.004 + random.nextDouble() * 0.016),
      punch,
    );
  }
  canvas.restore();
}

/// Sets [text] around a circle, repeated to close the ring, reading clockwise
/// from the top.
void _paintRingText(
  Canvas canvas,
  Offset c,
  double radius,
  double fontSize,
  String text,
  String? font,
) {
  const separator = '  •  ';
  final circumference = math.pi * 2 * radius;
  // Long names are cut down rather than set too small to read.
  var unit =
      text.characters.length > 34
          ? '${text.characters.take(32)}…$separator'
          : '$text$separator';

  TextPainter layout(String glyph, double size) => TextPainter(
    text: TextSpan(
      text: glyph,
      style: TextStyle(
        fontFamily: font,
        color: Colors.white,
        fontSize: size,
        fontWeight: FontWeight.w800,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  double widthOf(String s, double size) {
    final painter = layout(s, size);
    final width = painter.width;
    painter.dispose();
    return width;
  }

  var size = fontSize;
  final unitWidth = widthOf(unit, size);
  if (unitWidth > circumference) {
    size *= circumference / unitWidth;
  } else {
    final repeats = (circumference / unitWidth).floor();
    unit = List.filled(repeats, unit).join();
  }

  final glyphs = [for (final g in unit.characters) layout(g, size)];
  final total = glyphs.fold(0.0, (sum, g) => sum + g.width);
  // Spread what is left over evenly, so the text closes the ring exactly.
  final gap = math.max(0.0, (circumference - total) / glyphs.length);
  var angle = -math.pi / 2;
  for (final glyph in glyphs) {
    final advance = glyph.width + gap;
    final mid = angle + advance / 2 / radius;
    canvas.save();
    canvas.translate(
      c.dx + math.cos(mid) * radius,
      c.dy + math.sin(mid) * radius,
    );
    canvas.rotate(mid + math.pi / 2);
    glyph.paint(canvas, Offset(-glyph.width / 2, -glyph.height / 2));
    canvas.restore();
    angle += advance / radius;
    glyph.dispose();
  }
}

/// The stamp's handle from above: a knurled base with a neon rim, a collar,
/// and a glossy knob with the logo pressed into it.
void _paintStampArt(Canvas canvas, Offset c, double r) {
  final base = r * 1.04;
  canvas.drawCircle(
    c,
    base,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.35, -0.45),
        colors: [Color(0xFF2A4458), Color(0xFF122230), Color(0xFF070E15)],
        stops: [0, 0.55, 1],
      ).createShader(Rect.fromCircle(center: c, radius: base)),
  );
  final knurl =
      Paint()
        ..strokeWidth = r * 0.012
        ..color = Colors.white.withValues(alpha: 0.1);
  for (var i = 0; i < 72; i++) {
    final a = i / 72 * math.pi * 2;
    final d = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(c + d * r * 0.86, c + d * r * 0.99, knurl);
  }
  canvas.drawCircle(
    c,
    base - r * 0.02,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.035
      ..color = _neon.withValues(alpha: 0.95),
  );
  canvas.drawArc(
    Rect.fromCircle(center: c, radius: base - r * 0.07),
    math.pi * 1.05,
    math.pi * 0.45,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.02
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.35),
  );

  final collar = r * 0.72;
  canvas.drawCircle(
    c + Offset(r * 0.02, r * 0.05),
    collar,
    Paint()
      ..color = Colors.black.withValues(alpha: 0.5)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.05),
  );
  canvas.drawCircle(
    c,
    collar,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF34556E), Color(0xFF15283A), Color(0xFF0B1621)],
      ).createShader(Rect.fromCircle(center: c, radius: collar)),
  );
  canvas.drawCircle(
    c,
    collar,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.015
      ..color = _neon.withValues(alpha: 0.35),
  );

  final knob = r * 0.42;
  canvas.drawCircle(
    c + Offset(r * 0.03, r * 0.07),
    knob,
    Paint()
      ..color = Colors.black.withValues(alpha: 0.55)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.06),
  );
  canvas.drawCircle(
    c,
    knob,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.4, -0.45),
        radius: 1.05,
        colors: [
          Color(0xFFBDF1FF),
          Color(0xFF42CFFF),
          Color(0xFF1366A0),
          Color(0xFF082238),
        ],
        stops: [0, 0.25, 0.7, 1],
      ).createShader(Rect.fromCircle(center: c, radius: knob)),
  );
  _paintEcashMark(
    canvas,
    c,
    knob * 1.1,
    Paint()..color = const Color(0xFF04121D).withValues(alpha: 0.35),
  );
  canvas.drawOval(
    Rect.fromCenter(
      center: c + Offset(-knob * 0.38, -knob * 0.45),
      width: knob * 0.55,
      height: knob * 0.32,
    ),
    Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, knob * 0.08),
  );
}

/// An ecash note styled as a banknote: guilloché waves, a rosette around the
/// logo, a hologram patch and a serial number.
void _paintNoteArt(Canvas canvas, Size size, int index) {
  final w = size.width;
  final h = size.height;
  final rect = Offset.zero & size;
  final shape = RRect.fromRectAndRadius(rect, Radius.circular(h * 0.08));
  canvas.drawRRect(
    shape,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF124262), Color(0xFF0A2235), Color(0xFF0D2F48)],
      ).createShader(rect),
  );

  final emblem = Offset(h * 0.52, h * 0.5);
  canvas.save();
  canvas.clipRRect(shape);
  final wave =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = _neon.withValues(alpha: 0.14);
  for (var k = 0; k < 9; k++) {
    final path = Path();
    for (var x = 0.0; x <= w + 3; x += 3) {
      final u = x / w;
      final y =
          h * 0.5 +
          math.sin(u * math.pi * 3 + k * 0.38 + index) *
              h *
              0.3 *
              (0.55 + 0.45 * math.cos(u * math.pi * 2 + k * 0.21));
      x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, wave);
  }
  final rosette =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = _neon.withValues(alpha: 0.3);
  for (var ring = 0; ring < 3; ring++) {
    final base = h * (0.34 + ring * 0.045);
    final path = Path();
    for (var i = 0; i <= 180; i++) {
      final a = i / 180 * math.pi * 2;
      final radius = base + h * 0.028 * math.sin(a * 14 + ring * 0.9);
      final p = emblem + Offset(math.cos(a), math.sin(a)) * radius;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), rosette);
  }
  _paintEcashMark(
    canvas,
    Offset(h * 1.5, h * 0.56),
    h * 0.8,
    Paint()..color = _neon.withValues(alpha: 0.07),
  );
  canvas.restore();

  canvas.drawRRect(
    shape.deflate(0.6),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = _neon.withValues(alpha: 0.9),
  );
  canvas.drawRRect(
    shape.deflate(h * 0.07),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = _neon.withValues(alpha: 0.3),
  );

  final emblemRadius = h * 0.27;
  canvas.drawCircle(
    emblem,
    emblemRadius,
    Paint()..color = const Color(0xFF06131E),
  );
  canvas.drawCircle(
    emblem,
    emblemRadius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = _neon,
  );
  _paintEcashMark(
    canvas,
    emblem,
    emblemRadius * 1.25,
    Paint()..color = Colors.white,
  );

  final holo = Rect.fromLTWH(w - h * 0.38, h * 0.17, h * 0.2, h * 0.2);
  canvas.drawRRect(
    RRect.fromRectAndRadius(holo, Radius.circular(h * 0.04)),
    Paint()
      ..shader = SweepGradient(
        colors: const [
          _neon,
          Color(0xFF8B7CF6),
          Color(0xFF3DDBB4),
          Color(0xFFE8FBFF),
          _neon,
        ],
        transform: GradientRotation(index * 0.8),
      ).createShader(holo),
  );

  final print =
      Paint()
        ..strokeWidth = h * 0.028
        ..strokeCap = StrokeCap.round;
  canvas.drawLine(
    Offset(h, h * 0.24),
    Offset(h + w * 0.3, h * 0.24),
    print..color = _neon.withValues(alpha: 0.45),
  );
  canvas.drawLine(
    Offset(h, h * 0.36),
    Offset(h + w * 0.2, h * 0.36),
    print..color = _neon.withValues(alpha: 0.28),
  );

  final serial = TextPainter(
    text: TextSpan(
      text: _serial(index),
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: h * 0.105,
        letterSpacing: h * 0.012,
        color: _neon.withValues(alpha: 0.75),
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  serial.paint(
    canvas,
    Offset(w - h * 0.16 - serial.width, h * 0.84 - serial.height),
  );
  serial.dispose();
}

/// A made-up serial for note [index], the same every time.
String _serial(int index) {
  final random = math.Random(0x5EA1 + index);
  final digits =
      [
        for (var i = 0; i < 12; i++)
          random.nextInt(16).toRadixString(16).toUpperCase(),
      ].join();
  return '${digits.substring(0, 4)} ${digits.substring(4, 8)} ${digits.substring(8)}';
}
