part of 'payment_animations.dart';

/// The stage: a glow behind the envelope, a dot grid and drifting motes. Over
/// the whole screen it fills it; in a sheet it has no edges, everything fading
/// into the sheet's own background before the stage's bounds.
void _paintBackdrop(Canvas canvas, _StageLayout l, double t, double? ti) {
  final sheet = l.stage == _Stage.sheet;
  final bounds = Offset.zero & l.size;
  if (!sheet) canvas.drawRect(bounds, Paint()..color = Colors.black);

  final center = l.glowCenter;
  final boost = ti == null ? 0.0 : 0.35 * math.exp(-ti / 450);
  // In a sheet the glow fades out by the stage's top edge, and may spill past
  // its sides, which are within the sheet's.
  final glowRadius = sheet ? center.dy : l.size.longestSide * 0.7;
  canvas.drawRect(
    sheet ? Rect.fromCircle(center: center, radius: glowRadius) : bounds,
    Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(
            0xFF0E3D5A,
          ).withValues(alpha: (0.5 + boost).clamp(0.0, 1.0)),
          const Color(0x000E3D5A),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius)),
  );

  _paintGrid(canvas, l, t, ti);

  for (final mote in _motes) {
    final y = (mote.y * l.size.height - t * mote.speed) % l.size.height;
    final position = Offset(mote.x * l.size.width, y);
    final twinkle = 0.5 + 0.5 * math.sin(t * 0.002 + mote.phase);
    var alpha = 0.06 + 0.16 * twinkle;
    if (sheet) alpha *= _sheetFade(l, position);
    if (alpha <= 0) continue;
    canvas.drawCircle(
      position,
      mote.radius,
      Paint()..color = _neon.withValues(alpha: alpha),
    );
  }

  if (sheet) return;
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
void _paintGrid(Canvas canvas, _StageLayout l, double t, double? ti) {
  const spacing = 26.0;
  const levels = 8;
  const maxAlpha = 0.8;
  final buckets = List.generate(levels + 1, (_) => <Offset>[]);
  final waveRadius = ti == null ? null : _shockwaveRadius(l, ti);
  final waveFade = ti == null ? 0.0 : (1 - ti / 900).clamp(0.0, 1.0);
  final seal = l.focus;
  final reach = l.size.longestSide * 0.8;
  final sheet = l.stage == _Stage.sheet;
  final x0 = (l.size.width % spacing) / 2;
  final y0 = (l.size.height % spacing) / 2;
  for (var x = x0; x <= l.size.width; x += spacing) {
    for (var y = y0; y <= l.size.height; y += spacing) {
      final distance = (Offset(x, y) - seal).distance;
      final sheetFade = sheet ? _sheetFade(l, Offset(x, y)) : 1.0;
      if (sheetFade <= 0) continue;
      var alpha =
          (0.05 + 0.03 * math.sin(t * 0.0015 + x * 0.03 + y * 0.02)) *
          (1 - distance / reach).clamp(0.25, 1.0);
      if (waveRadius != null) {
        final k = (distance - waveRadius) / (spacing * 1.6);
        alpha += 0.65 * waveFade * math.exp(-k * k);
      }
      if (sheet) alpha *= sheetFade;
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

/// In a sheet, how much of the backdrop shows at [p]: fading out with distance
/// from the seal, to nothing at the stage's edges.
double _sheetFade(_StageLayout l, Offset p) =>
    (1 - (p - l.focus).distance / l.sheetReach).clamp(0.0, 1.0);

/// Screen shake and a small punch-in when the stamp lands.
void _applyCamera(Canvas canvas, _StageLayout l, double? ti) {
  if (ti == null || ti > 700) return;
  final amplitude = l.unit * 0.16 * math.exp(-ti / 110);
  final shake = Offset(
    math.sin(ti * 0.13) * amplitude,
    math.cos(ti * 0.17) * amplitude * 0.8,
  );
  final punch = 1 + 0.035 * (ti < 50 ? ti / 50 : math.exp(-(ti - 50) / 170));
  final c = l.focus;
  canvas.translate(c.dx + shake.dx, c.dy + shake.dy);
  canvas.scale(punch);
  canvas.translate(-c.dx, -c.dy);
}

/// A note at [pose]. [pulse] flashes its edges and [heat] makes it glow white
/// hot, both from 0 to 1.
void _paintNote(
  Canvas canvas,
  _StageLayout l,
  ui.Image image,
  _Pose pose,
  double pulse, {
  double heat = 0,
}) {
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
    shape.shift(Offset(size.height * 0.05, size.height * 0.1) * (1 + lift * 4)),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.5 * pose.opacity)
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        size.height * 0.06 * (1 + lift * 3),
      ),
  );
  if (heat > 0.01) {
    canvas.drawRRect(
      shape.inflate(size.height * 0.06),
      Paint()
        ..color = _neon.withValues(alpha: 0.75 * heat * pose.opacity)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.height * 0.14),
    );
  }
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    rect,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Colors.white.withValues(alpha: pose.opacity),
  );
  if (heat > 0.01) {
    // Only partly white, so the note still reads as one.
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      rect,
      _tint(_ice, 0.5 * heat * pose.opacity),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = _ice.withValues(alpha: heat * pose.opacity),
    );
  }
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

void _paintImpact(Canvas canvas, _StageLayout l, double ti) {
  final c = l.focus;
  final r = l.unit;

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

  _paintSparkBurst(canvas, c, r, ti);

  // A brief lift of the whole screen, like a camera flash. In a sheet, a
  // pool of light with no edges instead.
  if (ti < 180) {
    final alpha = 0.1 * (1 - ti / 180);
    switch (l.stage) {
      case _Stage.fullScreen:
        canvas.drawRect(
          Offset.zero & l.size,
          Paint()
            ..blendMode = BlendMode.plus
            ..color = _neon.withValues(alpha: alpha),
        );
      case _Stage.sheet:
        final radius = l.sheetReach * 1.4;
        canvas.drawCircle(
          c,
          radius,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(
              colors: [
                _neon.withValues(alpha: alpha * 1.5),
                _neon.withValues(alpha: 0),
              ],
            ).createShader(Rect.fromCircle(center: c, radius: radius)),
        );
    }
  }
}

/// Sparks flying out from a ring of radius [r] around [c], [ti] ms after the
/// burst. A [timeScale] below 1 makes a quicker burst, and a [stride] above 1
/// a sparser one.
void _paintSparkBurst(
  Canvas canvas,
  Offset c,
  double r,
  double ti, {
  double timeScale = 1,
  int stride = 1,
}) {
  ti /= timeScale;
  final spark =
      Paint()
        ..blendMode = BlendMode.plus
        ..strokeCap = StrokeCap.round;
  // Every [stride]th spark, so a sparse burst still goes all the way round.
  for (var i = 0; i < _sparks.length; i += stride) {
    final s = _sparks[i];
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

double _shockwaveRadius(_StageLayout l, double ti) =>
    l.unit * (1.02 + ti * 0.016);

/// How long the amount takes to count up each note's share.
const double _kTallyDuration = 260;

/// How much of the amount has been counted at [t], 0 to 1, when the notes land
/// at [arrivalAt], and how strongly it is pulsing from one that just landed.
(double, double) _tally(double t, double Function(int note) arrivalAt) {
  var fraction = 0.0;
  var bump = 0.0;
  for (var i = 0; i < _kNoteCount; i++) {
    final arrival = arrivalAt(i);
    fraction +=
        _ease(Curves.easeOutCubic, t, arrival, arrival + _kTallyDuration) /
        _kNoteCount;
    final k = (t - arrival) / 90;
    if (t >= arrival) bump += math.exp(-k * k);
  }
  return (fraction, bump.clamp(0.0, 1.0));
}

/// The amount counting up as the notes land at [arrivalAt], pulsing with
/// each one, and hidden (but laid out) until the first lands.
class _CountingAmount extends StatelessWidget {
  const _CountingAmount({
    required this.clock,
    required this.time,
    required this.arrivalAt,
    required this.total,
    required this.format,
  });

  final _SceneClock clock;

  /// The scene time the notes' arrivals are measured in.
  final double Function() time;
  final double Function(int note) arrivalAt;
  final BigInt total;
  final String Function(BigInt msats) format;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        final t = time();
        final (fraction, bump) = _tally(t, arrivalAt);
        // Exact once every note is in, rather than trusting the fraction.
        final shown =
            fraction >= 1
                ? total
                : total *
                    BigInt.from((fraction * 10000).floor()) ~/
                    BigInt.from(10000);
        return Opacity(
          opacity: t >= arrivalAt(0) ? 1 : 0,
          child: Transform.scale(
            scale: 1 + 0.08 * bump,
            child: Text(
              '+${format(shown)}',
              textAlign: TextAlign.center,
              style: _amountStyle(glow: bump),
            ),
          ),
        );
      },
    );
  }
}
