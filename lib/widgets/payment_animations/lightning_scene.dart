part of 'payment_animations.dart';

/// Where the Lightning scenes put things, over the whole screen.
class _BoltLayout extends _StageLayout {
  _BoltLayout._({
    required this.size,
    required this.gateway,
    required this.far,
    required this.notes,
    required this.focus,
    required this.captionTop,
  }) : width = _widthFor(size);

  /// Paying: the notes below the gateway, the recipient above it, and the
  /// bolt landing on the recipient.
  factory _BoltLayout.send(Size size) {
    final x = size.width / 2;
    final far = Offset(x, size.height * 0.15);
    return _BoltLayout._(
      size: size,
      gateway: Offset(x, size.height * 0.43),
      far: far,
      notes: Offset(x, size.height * 0.64),
      focus: far,
      captionTop: size.height * 0.745,
    );
  }

  /// Receiving: the bolt coming down from above the screen onto the gateway,
  /// and the notes it mints stacking up below.
  factory _BoltLayout.receive(Size size) {
    final x = size.width / 2;
    final gateway = Offset(x, size.height * 0.29);
    return _BoltLayout._(
      size: size,
      gateway: gateway,
      far: Offset(x + _widthFor(size) * 0.12, -size.height * 0.04),
      notes: Offset(x, size.height * 0.52),
      focus: gateway,
      captionTop: size.height * 0.635,
    );
  }

  // The same measure as the envelope's width, so notes and effects come out
  // the same size in every scene.
  static double _widthFor(Size size) =>
      math.min(math.min(size.width * 0.74, 340.0), size.height * 0.42);

  @override
  final Size size;

  @override
  _Stage get stage => _Stage.fullScreen;

  final double width;
  final Offset gateway;

  /// The other end of the bolt: the recipient when paying, the sky when
  /// receiving.
  final Offset far;

  /// Where the notes start when paying, or stack up when receiving.
  final Offset notes;

  @override
  final Offset focus;

  @override
  final double captionTop;

  /// The gateway's radius.
  @override
  double get unit => width * 0.19;

  double get recipientRadius => unit * 0.62;

  @override
  Offset get glowCenter => gateway;

  @override
  Size get noteSize => Size(width * 0.8, width * 0.36);

  /// How large the notes are drawn, against [noteSize].
  double get noteScale => 0.82;
}

/// A lightning bolt from (0, 0) to (0, 1): x is the sideways displacement and
/// y the distance along, both in fractions of its length. The same seed gives
/// the same bolt.
class _BoltShape {
  _BoltShape(this.points, this.branches) : lengths = _runningLengths(points);

  final List<Offset> points;

  /// The channel's length up to each point; the last is its total.
  final List<double> lengths;
  final List<_Branch> branches;

  static List<double> _runningLengths(List<Offset> points) {
    final lengths = <double>[0];
    for (var i = 1; i < points.length; i++) {
      lengths.add(lengths.last + (points[i] - points[i - 1]).distance);
    }
    return lengths;
  }

  /// The point [fraction] of the way along the channel.
  Offset pointAt(double fraction) {
    final target = fraction.clamp(0.0, 1.0) * lengths.last;
    for (var i = 1; i < points.length; i++) {
      if (lengths[i] < target) continue;
      final f = (target - lengths[i - 1]) / (lengths[i] - lengths[i - 1]);
      return Offset.lerp(points[i - 1], points[i], f)!;
    }
    return points.last;
  }
}

/// A fork off a bolt's main channel.
class _Branch {
  const _Branch(this.at, this.angle, this.length, this.shape);

  /// How far along the main channel it forks off, 0 to 1.
  final double at;

  /// Its angle off the main channel, in radians.
  final double angle;

  /// Its length, as a share of the main channel's.
  final double length;
  final _BoltShape shape;
}

/// A jagged channel by midpoint displacement: each pass splits every segment
/// and pushes its middle sideways, half as far as the pass before.
_BoltShape _makeBolt(
  int seed, {
  int levels = 6,
  double roughness = 0.16,
  int branches = 3,
}) {
  final random = math.Random(seed);
  var points = const [Offset.zero, Offset(0, 1)];
  var amplitude = roughness;
  for (var level = 0; level < levels; level++) {
    final next = <Offset>[points.first];
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final d = b - a;
      final normal = Offset(-d.dy, d.dx) / d.distance;
      next
        ..add(
          (a + b) / 2 + normal * ((random.nextDouble() * 2 - 1) * amplitude),
        )
        ..add(b);
    }
    points = next;
    amplitude *= 0.5;
  }
  return _BoltShape(points, [
    for (var k = 0; k < branches; k++)
      _Branch(
        0.12 + random.nextDouble() * 0.6,
        (k.isEven ? 1 : -1) * (0.35 + random.nextDouble() * 0.5),
        0.15 + random.nextDouble() * 0.22,
        _makeBolt(seed * 7919 + k + 1, levels: 4, roughness: 0.2, branches: 0),
      ),
  ]);
}

// Fixed seeds, so every payment's bolts look alike and the painters stay a
// pure function of time.
final List<_BoltShape> _strikeBolts = [
  for (var i = 0; i < 2; i++) _makeBolt(101 + i),
];
final List<_BoltShape> _leaderBolts = [
  for (var i = 0; i < 6; i++) _makeBolt(201 + i, branches: 1),
];
final List<_BoltShape> _crackleBolts = [
  for (var i = 0; i < 8; i++)
    _makeBolt(301 + i, levels: 4, roughness: 0.25, branches: 0),
];

/// The line a bolt runs along, mapping its unit space onto the screen.
class _Span {
  _Span(this.from, Offset to)
    : length = (to - from).distance,
      along = (to - from) / (to - from).distance;

  final Offset from;
  final double length;
  final Offset along;

  Offset map(Offset p) =>
      from +
      along * (p.dy * length) +
      Offset(-along.dy, along.dx) * (p.dx * length);

  /// [along] turned by [angle].
  Offset turned(double angle) => Offset(
    along.dx * math.cos(angle) - along.dy * math.sin(angle),
    along.dx * math.sin(angle) + along.dy * math.cos(angle),
  );
}

/// [shape] from [span]'s start, as far as [reveal] of its length, and the
/// point it has reached.
(Path, Offset) _boltPath(_BoltShape shape, _Span span, double reveal) {
  final cut = reveal.clamp(0.0, 1.0) * shape.lengths.last;
  final path = Path()..moveTo(span.from.dx, span.from.dy);
  var tip = span.from;
  for (var i = 1; i < shape.points.length; i++) {
    if (shape.lengths[i] <= cut) {
      tip = span.map(shape.points[i]);
      path.lineTo(tip.dx, tip.dy);
      continue;
    }
    final f =
        (cut - shape.lengths[i - 1]) /
        (shape.lengths[i] - shape.lengths[i - 1]);
    tip = span.map(Offset.lerp(shape.points[i - 1], shape.points[i], f)!);
    path.lineTo(tip.dx, tip.dy);
    break;
  }
  return (path, tip);
}

/// A bolt from [from] to [to], grown [reveal] of the way, at [intensity] (above
/// 1 for the flash of a return stroke). [width] is its white core's width.
void _paintBolt(
  Canvas canvas,
  _BoltShape shape,
  Offset from,
  Offset to, {
  double reveal = 1,
  required double intensity,
  required double width,
  bool branches = true,
}) {
  if (intensity <= 0.005 || reveal <= 0 || from == to) return;
  final span = _Span(from, to);
  final (path, tip) = _boltPath(shape, span, reveal);
  _strokeBolt(canvas, path, intensity, width);
  if (branches) {
    for (final branch in shape.branches) {
      // Each fork grows once the main channel has passed it.
      final grown = (reveal - branch.at) / 0.2;
      if (grown <= 0) continue;
      final start = span.map(shape.pointAt(branch.at));
      final end =
          start + span.turned(branch.angle) * (branch.length * span.length);
      final (forkPath, _) = _boltPath(branch.shape, _Span(start, end), grown);
      _strokeBolt(canvas, forkPath, intensity * 0.7, width * 0.55);
    }
  }
  if (reveal < 1) {
    // The leader's bright head.
    canvas.drawCircle(
      tip,
      width * 5,
      Paint()
        ..color = _neon.withValues(alpha: (0.7 * intensity).clamp(0.0, 1.0))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 3),
    );
    canvas.drawCircle(
      tip,
      width * 1.4,
      Paint()..color = _ice.withValues(alpha: intensity.clamp(0.0, 1.0)),
    );
  }
}

void _strokeBolt(Canvas canvas, Path path, double intensity, double width) {
  final paint =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
  canvas.drawPath(
    path,
    paint
      ..strokeWidth = width * 7
      ..color = _neon.withValues(alpha: (0.22 * intensity).clamp(0.0, 1.0))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 4),
  );
  canvas.drawPath(
    path,
    paint
      ..strokeWidth = width * 2.6
      ..color = _neon.withValues(alpha: (0.85 * intensity).clamp(0.0, 1.0))
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 0.8),
  );
  canvas.drawPath(
    path,
    paint
      ..strokeWidth = width
      ..color = Colors.white.withValues(alpha: intensity.clamp(0.0, 1.0))
      ..maskFilter = null,
  );
}

/// How bright a strike is [tc] ms after it connects: a flash for each return
/// stroke down the same channel, then an afterglow fading from [fadeStart] to
/// [fadeEnd].
double _strikeIntensity(double tc, double fadeStart, double fadeEnd) {
  if (tc < 0) return 0;
  var intensity = 0.55 * (1 - _progress(tc, fadeStart, fadeEnd));
  for (final (at, peak) in const [(0.0, 1.7), (70.0, 1.25), (160.0, 0.95)]) {
    if (tc >= at) {
      intensity = math.max(intensity, peak * math.exp(-(tc - at) / 55));
    }
  }
  return intensity;
}

/// Which channel a strike shows [tc] ms after it connects: the second return
/// stroke jumps to a slightly different one, for a flicker.
_BoltShape _strikeShape(double tc) =>
    tc >= 70 && tc < 130 ? _strikeBolts[1] : _strikeBolts[0];

/// Faint bolts feeling their way out from [from] toward [to] and falling back,
/// like a payment looking for a route.
void _paintLeaders(
  Canvas canvas,
  Offset from,
  Offset to,
  double t,
  double strength,
  double width,
) {
  if (strength <= 0) return;
  const period = 380.0;
  final slot = (t / period).floor();
  final phase = (t - slot * period) / period;
  final random = math.Random(slot * 13 + 5);
  final reach = 0.3 + random.nextDouble() * 0.4;
  final span = _Span(from, to);
  // A little off the direct line: it is searching.
  final aim =
      to +
      Offset(-span.along.dy, span.along.dx) *
          ((random.nextDouble() - 0.5) * span.length * 0.5);
  final grow = Curves.easeOutCubic.transform((phase / 0.45).clamp(0.0, 1.0));
  final fade = 1 - _progress(phase, 0.45, 1);
  _paintBolt(
    canvas,
    _leaderBolts[slot % _leaderBolts.length],
    from,
    aim,
    reveal: reach * grow,
    intensity: 0.55 * strength * fade,
    width: width,
  );
}

/// Small arcs jumping off the gateway's edge while it holds a charge.
void _paintCrackle(
  Canvas canvas,
  Offset c,
  double r,
  double t,
  double strength,
) {
  if (strength <= 0.01) return;
  const period = 140.0;
  final slot = (t / period).floor();
  final life = (t - slot * period) / period;
  for (var k = 0; k < 2; k++) {
    final n = slot * 2 + k;
    final random = math.Random(n * 7 + 3);
    final angle = random.nextDouble() * math.pi * 2;
    final out = angle + (random.nextDouble() - 0.5) * 0.7;
    _paintBolt(
      canvas,
      _crackleBolts[n % _crackleBolts.length],
      c + Offset(math.cos(angle), math.sin(angle)) * r * 0.95,
      c +
          Offset(math.cos(out), math.sin(out)) *
              r *
              (1.45 + random.nextDouble() * 0.6),
      intensity: 0.9 * strength * (1 - life),
      width: r * 0.018,
      branches: false,
    );
  }
}

/// The Lightning gateway: a hexagonal node with a bolt on its face, and a
/// ring around it showing its charge.
void _paintGateway(
  Canvas canvas,
  Offset c,
  double r,
  double t, {
  required double appear,
  required double charge,
  double flash = 0,
}) {
  if (appear <= 0) return;
  final fading = appear < 1;
  if (fading) {
    canvas.saveLayer(
      null,
      Paint()..color = Colors.black.withValues(alpha: appear),
    );
  }
  canvas.save();
  canvas.translate(c.dx, c.dy);
  canvas.scale(_lerp(0.6, 1, Curves.easeOutBack.transform(appear)));

  final halo = r * (1.9 + 0.4 * charge);
  canvas.drawCircle(
    Offset.zero,
    halo,
    Paint()
      ..shader = RadialGradient(
        colors: [
          _neon.withValues(
            alpha: (0.1 + 0.25 * charge + 0.5 * flash).clamp(0.0, 1.0),
          ),
          _neon.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: halo)),
  );

  // Turning dashes, slowly.
  const dashes = 18;
  const sweep = math.pi * 2 / dashes;
  final dash =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = _neon.withValues(alpha: 0.35);
  for (var i = 0; i < dashes; i++) {
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: r * 1.42),
      t * 0.0004 + i * sweep,
      sweep * 0.5,
      false,
      dash,
    );
  }

  // The charge: a track, and an arc filling it from the top.
  final ring = Rect.fromCircle(center: Offset.zero, radius: r * 1.2);
  canvas.drawCircle(
    Offset.zero,
    r * 1.2,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.06
      ..color = _neon.withValues(alpha: 0.12),
  );
  if (charge > 0.005) {
    for (final (width, color, blur) in [
      (r * 0.14, _neon.withValues(alpha: 0.5), r * 0.08),
      (r * 0.06, _ice, 0.0),
    ]) {
      canvas.drawArc(
        ring,
        -math.pi / 2,
        math.pi * 2 * charge.clamp(0.0, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..color = color
          ..maskFilter =
              blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null,
      );
    }
  }

  final hex = _hexagon(r);
  canvas.drawPath(
    hex,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.3, -0.4),
        colors: [Color(0xFF1A3D55), _paperDark, Color(0xFF050E16)],
        stops: [0, 0.6, 1],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
  );
  canvas.drawPath(
    hex,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.1
      ..strokeJoin = StrokeJoin.round
      ..color = _neon.withValues(alpha: 0.35 + 0.3 * charge)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.06),
  );
  canvas.drawPath(
    hex,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.04
      ..strokeJoin = StrokeJoin.round
      ..color = _neon,
  );
  canvas.drawPath(
    _hexagon(r * 0.8),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _neon.withValues(alpha: 0.25),
  );

  final glyph = _boltGlyph(r * 0.6);
  canvas.drawPath(
    glyph,
    Paint()
      ..color = _neon.withValues(
        alpha: (0.35 + 0.5 * charge + 0.5 * flash).clamp(0.0, 1.0),
      )
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.12),
  );
  canvas.drawPath(
    glyph,
    Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_ice, Color.lerp(_neon, _ice, flash.clamp(0.0, 1.0))!],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 0.6)),
  );
  canvas.restore();
  if (fading) canvas.restore();
}

/// A hexagon of radius [r] around the origin, point up.
Path _hexagon(double r) {
  final path = Path();
  for (var k = 0; k < 6; k++) {
    final a = -math.pi / 2 + k * math.pi / 3;
    final p = Offset(math.cos(a), math.sin(a)) * r;
    k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  return path..close();
}

/// The red the app shows errors in.
const Color _refusedRed = Colors.redAccent;

/// The bolt symbol, [r] from its centre to its tips.
Path _boltGlyph(double r) {
  const points = [
    Offset(0.2, -1),
    Offset(-0.45, 0.12),
    Offset(-0.04, 0.12),
    Offset(-0.2, 1),
    Offset(0.45, -0.14),
    Offset(0.04, -0.14),
  ];
  final path = Path()..moveTo(points[0].dx * r, points[0].dy * r);
  for (final p in points.skip(1)) {
    path.lineTo(p.dx * r, p.dy * r);
  }
  return path..close();
}

/// Where a payment goes: dim and waiting until the bolt connects, then lit,
/// with a tick drawn across it. [refused] flashes it red when the bolt can't
/// reach it.
void _paintRecipient(
  Canvas canvas,
  Offset c,
  double r,
  double t, {
  required double appear,
  required double lit,
  required double tick,
  double refused = 0,
}) {
  if (appear <= 0) return;
  if (refused > 0.01) {
    canvas.drawCircle(
      c,
      r * 1.08,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = _refusedRed.withValues(alpha: refused * appear)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.15),
    );
    final cross =
        Paint()
          ..strokeWidth = r * 0.12
          ..strokeCap = StrokeCap.round
          ..color = _refusedRed.withValues(alpha: refused * appear);
    for (final d in const [Offset(1, 1), Offset(1, -1)]) {
      canvas.drawLine(c - d * r * 0.3, c + d * r * 0.3, cross);
    }
  }
  final idle = appear * (1 - lit);
  if (idle > 0.01) {
    const dashes = 10;
    const sweep = math.pi * 2 / dashes;
    final dash =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = _neon.withValues(alpha: 0.5 * idle);
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -t * 0.0006 + i * sweep,
        sweep * 0.55,
        false,
        dash,
      );
    }
    final pulse = 0.5 + 0.5 * math.sin(t * 0.005);
    canvas.drawCircle(
      c,
      r * 0.16 * (1 + 0.25 * pulse),
      Paint()..color = _neon.withValues(alpha: (0.3 + 0.3 * pulse) * idle),
    );
  }
  if (lit <= 0) return;

  final grow = _lerp(0.5, 1, Curves.easeOutBack.transform(lit));
  final halo = r * 2.4;
  canvas.drawCircle(
    c,
    halo,
    Paint()
      ..shader = RadialGradient(
        colors: [
          _neon.withValues(alpha: 0.45 * lit),
          _neon.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: halo)),
  );
  canvas.drawCircle(
    c,
    r * grow,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.35, -0.4),
        radius: 1.05,
        colors: [
          Color(0xFFBDF1FF),
          Color(0xFF42CFFF),
          Color(0xFF1366A0),
          Color(0xFF082238),
        ],
        stops: [0, 0.3, 0.75, 1],
      ).createShader(Rect.fromCircle(center: c, radius: r * grow)),
  );
  canvas.drawCircle(
    c,
    r * grow,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = _ice.withValues(alpha: lit),
  );

  if (tick <= 0) return;
  // Down the short stroke, then up the long one.
  const points = [Offset(-0.42, 0.02), Offset(-0.12, 0.32), Offset(0.45, -0.3)];
  final first = (tick / 0.35).clamp(0.0, 1.0);
  final second = ((tick - 0.35) / 0.65).clamp(0.0, 1.0);
  final path = Path()..moveTo(c.dx + points[0].dx * r, c.dy + points[0].dy * r);
  final corner = Offset.lerp(points[0], points[1], first)!;
  path.lineTo(c.dx + corner.dx * r, c.dy + corner.dy * r);
  if (second > 0) {
    final end = Offset.lerp(points[1], points[2], second)!;
    path.lineTo(c.dx + end.dx * r, c.dy + end.dy * r);
  }
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.17
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF04121D),
  );
}

/// A glow across the top of the screen, as under a storm, brightening with
/// [flash].
void _paintSky(Canvas canvas, _BoltLayout l, double flash, double appear) {
  final c = Offset(l.size.width / 2, 0);
  final radius = l.size.height * 0.55;
  canvas.drawCircle(
    c,
    radius,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = RadialGradient(
        colors: [
          _neon.withValues(
            alpha: ((0.1 + 0.3 * flash) * appear).clamp(0.0, 1.0),
          ),
          _neon.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: radius)),
  );
}

// Where each mote of a note's energy sits on the note, from -0.5 to 0.5
// across it, and its place in the stream, 0 to 1.
final List<(double, Offset)> _streamMotes = () {
  final random = math.Random(77);
  return [
    for (var k = 0; k < 22; k++)
      (
        random.nextDouble(),
        Offset(random.nextDouble() - 0.5, random.nextDouble() - 0.5),
      ),
  ];
}();

/// How long a mote takes between a note and the gateway.
const double _kMoteTravel = 260;

/// The point [local] of a note at [pose], where [local] runs from -0.5 to 0.5
/// across it.
Offset _onNote(_Pose pose, Size noteSize, Offset local) {
  final p =
      Offset(local.dx * noteSize.width, local.dy * noteSize.height) *
      pose.scale;
  return pose.center +
      Offset(
        p.dx * math.cos(pose.rotation) - p.dy * math.sin(pose.rotation),
        p.dx * math.sin(pose.rotation) + p.dy * math.cos(pose.rotation),
      );
}

/// Motes of energy streaming between a note and the gateway. Mote k leaves at
/// [leaveAt] of its place in the stream, from [from] its point on the note
/// (or the gateway), and arrives [_kMoteTravel] ms later at [to].
void _paintMotes(
  Canvas canvas,
  double t, {
  required double Function(double order) leaveAt,
  required Offset Function(Offset local, double leftAt) from,
  required Offset Function(Offset local, double arrivesAt) to,
  required Curve curve,
  required double width,
}) {
  final paint =
      Paint()
        ..blendMode = BlendMode.plus
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width;
  for (final (order, local) in _streamMotes) {
    final leave = leaveAt(order);
    final q = (t - leave) / _kMoteTravel;
    if (q <= 0 || q >= 1) continue;
    final a = from(local, leave);
    final b = to(local, leave + _kMoteTravel);
    final head = Offset.lerp(a, b, curve.transform(q))!;
    final tail = Offset.lerp(a, b, curve.transform(math.max(0, q - 0.14)))!;
    paint.color = Color.lerp(
      _ice,
      _neon,
      q,
    )!.withValues(alpha: math.sin(math.pi * q));
    canvas.drawLine(tail, head, paint);
  }
}

/// The route a payment took, left open after the bolt: a faint channel with
/// sparks of value running up it. [open] fades it in.
void _paintChannel(
  Canvas canvas,
  _BoltShape shape,
  Offset from,
  Offset to,
  double t,
  double open,
  double width,
) {
  if (open <= 0) return;
  _paintBolt(
    canvas,
    shape,
    from,
    to,
    intensity: 0.16 * open,
    width: width,
    branches: false,
  );
  final span = _Span(from, to);
  const sparks = 5;
  for (var k = 0; k < sparks; k++) {
    final f = (t * 0.0005 + k / sparks) % 1;
    final p = span.map(shape.pointAt(f));
    final alpha = open * math.sin(math.pi * f);
    canvas.drawCircle(
      p,
      width * 3,
      Paint()
        ..color = _neon.withValues(alpha: 0.6 * alpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, width * 2),
    );
    canvas.drawCircle(p, width, Paint()..color = _ice.withValues(alpha: alpha));
  }
}
