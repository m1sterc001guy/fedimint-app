part of 'ecash_envelope.dart';

/// A note inside or behind the envelope's pocket.
class _NoteLayer {
  const _NoteLayer(this.index, this.pose, {this.pulse = 0});

  final int index;
  final _Pose pose;

  /// A flash of its edges, 0 to 1.
  final double pulse;
}

/// The mint's mark on the flap.
class _Imprint {
  const _Imprint({
    this.scale = 1,
    this.alpha = 1,
    required this.bloom,
    this.heat = 0,
    this.crack = 0,
    this.shatter = 0,
  });

  final double scale;
  final double alpha;

  /// Strength of its glow.
  final double bloom;

  /// How white-hot it is, 0 to 1.
  final double heat;

  /// How far the cracks have spread, 0 to 1.
  final double crack;

  /// How far the pieces have flown once it breaks, 0 to 1.
  final double shatter;
}

/// The seal seen through the envelope, on the note under it.
class _CarbonCopy {
  const _CarbonCopy(this.note, this.appear, this.ring);

  final _Pose note;
  final double appear;

  /// A ring of light spreading from it, 0 to 1.
  final double ring;
}

class _ScanBand {
  const _ScanBand(this.progress, this.alpha);

  final double progress;
  final double alpha;
}

class _Reticle {
  const _Reticle(this.alpha, {this.lock = 0});

  final double alpha;

  /// 0 while searching, 1 once locked onto the seal.
  final double lock;
}

/// Everything about the envelope in one frame. Each scene works this out from
/// its own timeline; [_paintEnvelope] draws it.
class _EnvelopeFrame {
  const _EnvelopeFrame({
    this.offset = Offset.zero,
    this.scale = 1,
    this.rotation = 0,
    this.opacity = 1,
    this.lift = 0,
    required this.flap,
    this.xray = 0,
    this.band,
    this.notes = const [],
    this.carbon,
    this.trace = 0,
    this.flare,
    this.traceAlpha = 1,
    this.imprint,
    this.glint,
    this.reticle,
  });

  final Offset offset;
  final double scale;
  final double rotation;
  final double opacity;

  /// Height above the desk, 0 to 1, for the shadow.
  final double lift;

  /// 0 open, 1 shut; eases a little past both.
  final double flap;

  /// How see-through the envelope is, 0 to 1.
  final double xray;
  final _ScanBand? band;

  /// The notes behind the pocket's front, bottom first.
  final List<_NoteLayer> notes;
  final _CarbonCopy? carbon;

  /// The seams of light along the shut flap, 0 to 1.
  final double trace;
  final double? flare;
  final double traceAlpha;
  final _Imprint? imprint;

  /// A sheen across the envelope, 0 to 1.
  final double? glint;
  final _Reticle? reticle;

  double get front => 1 - 0.78 * xray;
}

void _paintEnvelope(
  Canvas canvas,
  _SceneLayout l,
  _SceneArt art,
  _EnvelopeFrame f,
  double t,
) {
  final env = l.envelope;
  canvas.save();
  canvas.translate(env.center.dx + f.offset.dx, env.center.dy + f.offset.dy);
  if (f.rotation != 0) canvas.rotate(f.rotation);
  canvas.scale(f.scale);
  canvas.translate(-env.center.dx, -env.center.dy);
  final fading = f.opacity < 1;
  if (fading) {
    canvas.saveLayer(
      null,
      Paint()..color = Colors.black.withValues(alpha: f.opacity),
    );
  }

  final shape = l.envelopeShape;
  final front = f.front;
  // The shadow drifts away and softens as the envelope rises off the desk.
  canvas.drawRRect(
    shape.shift(
      Offset(env.height * 0.25 * f.lift, env.height * (0.08 + 0.3 * f.lift)),
    ),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.7 / (1 + f.lift))
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        env.height * 0.09 * (1 + 2 * f.lift),
      ),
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
  if (f.flap < 0.5) _paintOpenFlap(canvas, l, 1 - f.flap * 2);
  for (final note in f.notes) {
    _paintNote(canvas, l, art.notes[note.index], note.pose, note.pulse);
  }
  final carbon = f.carbon;
  if (carbon != null) _paintCarbonCopy(canvas, l, art, carbon);
  _paintPocket(canvas, l, front);
  if (f.flap >= 0.5) _paintClosedFlap(canvas, l, f.flap * 2 - 1, front);

  if (f.xray > 0) _paintScanlines(canvas, l, f.xray);
  final band = f.band;
  if (band != null) _paintScanBand(canvas, l, band.progress, band.alpha);

  canvas.drawRRect(
    shape,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = _neon.withValues(alpha: 0.9),
  );

  _paintSealTrace(canvas, l, t, f.trace, f.flare, alpha: f.traceAlpha);
  final imprint = f.imprint;
  if (imprint != null) _paintImprint(canvas, l, art, imprint);
  final glint = f.glint;
  if (glint != null) _paintGlint(canvas, l, glint);
  final reticle = f.reticle;
  if (reticle != null) _paintReticle(canvas, l, t, reticle);

  if (fading) canvas.restore();
  canvas.restore();
}

/// The stage: a glow behind the envelope, a dot grid and drifting motes. Over
/// the whole screen it fills it; in a sheet it has no edges, everything fading
/// into the sheet's own background before the stage's bounds.
void _paintBackdrop(Canvas canvas, _SceneLayout l, double t, double? ti) {
  final sheet = l.stage == _Stage.sheet;
  final bounds = Offset.zero & l.size;
  if (!sheet) canvas.drawRect(bounds, Paint()..color = Colors.black);

  final center = l.envelope.center;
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
void _paintGrid(Canvas canvas, _SceneLayout l, double t, double? ti) {
  const spacing = 26.0;
  const levels = 8;
  const maxAlpha = 0.8;
  final buckets = List.generate(levels + 1, (_) => <Offset>[]);
  final waveRadius = ti == null ? null : _shockwaveRadius(l, ti);
  final waveFade = ti == null ? 0.0 : (1 - ti / 900).clamp(0.0, 1.0);
  final seal = l.sealCenter;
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
double _sheetFade(_SceneLayout l, Offset p) =>
    (1 - (p - l.sealCenter).distance / l.sheetReach).clamp(0.0, 1.0);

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
    shape.shift(Offset(size.height * 0.05, size.height * 0.1) * (1 + lift * 4)),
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
  _CarbonCopy copy,
) {
  final top = copy.note;
  final size = l.noteSize;
  final appear = copy.appear;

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

  final ring = copy.ring;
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

void _paintScanlines(Canvas canvas, _SceneLayout l, double xray) {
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

/// Two seams of light run down the flap's edges and meet at its tip. [p] is
/// how far they have got, and [flare] the burst where they meet.
void _paintSealTrace(
  Canvas canvas,
  _SceneLayout l,
  double t,
  double p,
  double? flare, {
  double alpha = 1,
}) {
  if (p <= 0 || alpha <= 0) return;
  final env = l.envelope;
  final apex = Offset(env.center.dx, env.top + l.flapDepth);
  final pulse = 0.75 + 0.25 * math.sin(t * 0.004);
  final glow =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..color = _neon.withValues(alpha: 0.6 * pulse * alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
  final core =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = _ice.withValues(alpha: 0.9 * alpha);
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
  if (flare != null && flare > 0 && flare < 1) {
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

/// A targeting ring over the seal while the mint works. As it locks on, it
/// closes in on the seal, its dashes join up and it turns white.
void _paintReticle(Canvas canvas, _SceneLayout l, double t, _Reticle reticle) {
  final alpha = reticle.alpha;
  if (alpha <= 0) return;
  final lock = reticle.lock;
  final color = Color.lerp(_neon, _ice, lock.clamp(0.0, 1.0))!;
  final c = l.sealCenter;
  final radius = l.sealRadius * _lerp(1.22, 1.04, lock);
  final dash =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = color.withValues(alpha: 0.5 * alpha);
  const dashes = 12;
  const sweep = math.pi * 2 / dashes;
  for (var i = 0; i < dashes; i++) {
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: radius),
      t * 0.0005 + i * sweep,
      sweep * _lerp(0.55, 1, lock),
      false,
      dash,
    );
  }
  final bracket =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.75 * alpha);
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

/// A sheen across the envelope once it is sealed.
void _paintGlint(Canvas canvas, _SceneLayout l, double g) {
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

/// The mint's mark on the flap: white hot as it lands, cooling to the app's
/// blue. When a redeem breaks it, it cracks and then flies apart.
void _paintImprint(
  Canvas canvas,
  _SceneLayout l,
  _SceneArt art,
  _Imprint imprint,
) {
  if (imprint.shatter > 0) {
    _paintShards(canvas, l, art, imprint);
    return;
  }
  _drawImageCentered(
    canvas,
    art.sealGlow,
    l.sealCenter,
    art.sealGlowExtent,
    rotation: _kImprintRotation,
    scale: imprint.scale,
    paint: _tint(_neon, imprint.bloom.clamp(0.0, 1.0)),
  );
  _drawImageCentered(
    canvas,
    art.seal,
    l.sealCenter,
    art.sealExtent,
    rotation: _kImprintRotation,
    scale: imprint.scale,
    paint: _tint(_neon, imprint.alpha),
  );
  if (imprint.heat > 0.01) {
    _drawImageCentered(
      canvas,
      art.seal,
      l.sealCenter,
      art.sealExtent,
      rotation: _kImprintRotation,
      scale: imprint.scale,
      paint: _tint(_ice, imprint.heat * imprint.alpha),
    );
  }
  if (imprint.crack > 0) _paintCracks(canvas, l, imprint.crack);
}

/// One line the seal breaks along, in seal radii from its centre.
class _Crack {
  const _Crack(this.angle, this.points);

  final double angle;
  final List<Offset> points;
}

// Where the seal breaks: jagged lines from just off its centre to its rim, the same every time. The pieces between them are what fly apart.
final List<_Crack> _cracks = () {
  final random = math.Random(9);
  const count = 7;
  const origin = Offset(0.08, -0.05);
  return [
    for (var k = 0; k < count; k++)
      () {
        final angle =
            k / count * math.pi * 2 + (random.nextDouble() - 0.5) * 0.5;
        final direction = Offset(math.cos(angle), math.sin(angle));
        final normal = Offset(-direction.dy, direction.dx);
        return _Crack(angle, [
          origin,
          for (final r in const [0.22, 0.45, 0.68, 0.88, 1.0])
            origin +
                direction * r +
                normal * ((random.nextDouble() - 0.5) * 0.14),
        ]);
      }(),
  ];
}();

// How fast, and which way, each piece spins away.
final List<(double, double)> _shardMotion = () {
  final random = math.Random(11);
  return [
    for (var k = 0; k < _cracks.length; k++)
      (0.8 + random.nextDouble() * 0.4, (random.nextDouble() - 0.5) * 2.8),
  ];
}();

void _paintCracks(Canvas canvas, _SceneLayout l, double crack) {
  final r = l.sealRadius;
  final glow =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = _ice.withValues(alpha: 0.8)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
  final core =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white;
  canvas.save();
  canvas.translate(l.sealCenter.dx, l.sealCenter.dy);
  canvas.rotate(_kImprintRotation);
  for (final c in _cracks) {
    // Each crack runs out from the centre as [crack] grows.
    final reach = crack * (c.points.length - 1);
    final path = Path()..moveTo(c.points[0].dx * r, c.points[0].dy * r);
    for (var i = 1; i < c.points.length; i++) {
      final part = (reach - (i - 1)).clamp(0.0, 1.0);
      if (part <= 0) break;
      final p = Offset.lerp(c.points[i - 1], c.points[i], part)! * r;
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, glow);
    canvas.drawPath(path, core);
  }
  canvas.restore();
}

/// The piece of the seal between crack [k] and the next, in seal-local
/// pixels.
Path _shardPath(int k, double r) {
  final a = _cracks[k];
  final b = _cracks[(k + 1) % _cracks.length];
  var sweep = b.angle - a.angle;
  if (sweep <= 0) sweep += math.pi * 2;
  final path = Path()..moveTo(a.points[0].dx * r, a.points[0].dy * r);
  for (final p in a.points.skip(1)) {
    path.lineTo(p.dx * r, p.dy * r);
  }
  path.arcTo(
    Rect.fromCircle(center: Offset.zero, radius: r),
    a.angle,
    sweep,
    false,
  );
  for (final p in b.points.reversed) {
    path.lineTo(p.dx * r, p.dy * r);
  }
  return path..close();
}

void _paintShards(
  Canvas canvas,
  _SceneLayout l,
  _SceneArt art,
  _Imprint imprint,
) {
  final r = l.sealRadius;
  final s = imprint.shatter;
  final fly = Curves.easeOutCubic.transform(s);
  final alpha = math.pow(1 - s, 2).toDouble() * imprint.alpha;
  final edge =
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _ice.withValues(alpha: 0.6 * alpha);
  for (var k = 0; k < _cracks.length; k++) {
    final a = _cracks[k].angle;
    var sweep = _cracks[(k + 1) % _cracks.length].angle - a;
    if (sweep <= 0) sweep += math.pi * 2;
    final mid = a + sweep / 2;
    final direction = Offset(math.cos(mid), math.sin(mid));
    final centroid = direction * r * 0.55;
    final (speed, spin) = _shardMotion[k];
    final away = direction * r * (0.1 + 2.4 * fly) * speed;
    final shard = _shardPath(k, r);

    canvas.save();
    canvas.translate(l.sealCenter.dx, l.sealCenter.dy);
    canvas.rotate(_kImprintRotation);
    canvas.translate(away.dx + centroid.dx, away.dy + centroid.dy);
    canvas.rotate(spin * fly);
    // Popping up toward the camera as they go.
    canvas.scale(1 + 0.25 * fly);
    canvas.translate(-centroid.dx, -centroid.dy);
    canvas.save();
    canvas.clipPath(shard);
    _drawImageCentered(
      canvas,
      art.seal,
      Offset.zero,
      art.sealExtent,
      paint: _tint(_neon, alpha),
    );
    if (imprint.heat > 0.01) {
      _drawImageCentered(
        canvas,
        art.seal,
        Offset.zero,
        art.sealExtent,
        paint: _tint(_ice, imprint.heat * alpha),
      );
    }
    canvas.restore();
    canvas.drawPath(shard, edge);
    canvas.restore();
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

// Where each note lies inside the envelope, so the stack looks dropped in by
// hand.
const List<double> _noteRestDx = [-0.025, 0.03, -0.012, 0.008];
const List<double> _noteRestDy = [0.03, 0.0, -0.02, 0.01];
const List<double> _noteRestRot = [-0.05, 0.045, -0.02, 0.012];

Offset _noteRestCenter(int i, _SceneLayout l) => Offset(
  l.envelope.center.dx + _noteRestDx[i] * l.envelope.width,
  l.envelope.top + l.envelope.height * (0.56 + _noteRestDy[i]),
);

double _shockwaveRadius(_SceneLayout l, double ti) =>
    l.sealRadius * (1.02 + ti * 0.016);

/// The envelope floats while the mint works, settling before anything
/// happens to it. [ts] is the time into the scene's ending, once it starts.
double _waitingBob(_SceneLayout l, double t, double introEnd, double? ts) {
  if (t <= introEnd) return 0;
  final amplitude =
      l.envelope.height *
      0.025 *
      _progress(t, introEnd, introEnd + 400) *
      (ts == null ? 1 : 1 - _progress(ts, 0, 250));
  return math.sin((t - introEnd) * 0.0032) * amplitude;
}

/// A scanner pass down the envelope every so often while the mint works, so
/// a slow answer still looks like progress.
_ScanBand? _waitingScan(double t, double introEnd, double? ts) {
  var strength = _progress(t, introEnd, introEnd + 300);
  if (ts != null) strength *= 1 - _progress(ts, 0, 200);
  if (strength <= 0) return null;
  const period = 1800.0;
  const sweepTime = 1000.0;
  final phase = (t - introEnd) % period;
  if (phase >= sweepTime) return null;
  return _ScanBand(
    Curves.easeInOut.transform(phase / sweepTime),
    0.28 * strength,
  );
}
