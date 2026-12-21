part of 'payment_animations.dart';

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
    required this.coin,
    required this.coinExtent,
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

  /// A bitcoin, for the on-chain scenes; [_coinRadius] of the unit across.
  final ui.Image coin;
  final double coinExtent;

  static _SceneArt bake(
    _StageLayout layout,
    double dpr,
    String federation,
    String? font,
  ) {
    final r = layout.unit;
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
    final coinExtent = r * _coinRadius * 2;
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
      coin: _bake(
        Size.square(coinExtent),
        dpr,
        (canvas) => _paintCoinArt(
          canvas,
          Offset(coinExtent / 2, coinExtent / 2),
          coinExtent / 2,
          font,
        ),
      ),
      coinExtent: coinExtent,
    );
  }

  void dispose() {
    seal.dispose();
    sealGlow.dispose();
    stamp.dispose();
    for (final note in notes) {
      note.dispose();
    }
    coin.dispose();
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

/// The coin's radius, in units.
const double _coinRadius = 0.72;

const Color _amber = Color(0xFFF7931A);

/// A bitcoin: an orange coin with a reeded rim and the tilted ₿ on its face.
void _paintCoinArt(Canvas canvas, Offset c, double r, String? font) {
  canvas.drawCircle(
    c,
    r,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.3, -0.35),
        colors: [Color(0xFFFFD58A), _amber, Color(0xFFB45F08)],
        stops: [0, 0.55, 1],
      ).createShader(Rect.fromCircle(center: c, radius: r)),
  );
  final reed =
      Paint()
        ..strokeWidth = r * 0.025
        ..color = const Color(0xFF7A3E04).withValues(alpha: 0.45);
  for (var i = 0; i < 60; i++) {
    final a = i / 60 * math.pi * 2;
    final d = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(c + d * r * 0.88, c + d * r * 0.98, reed);
  }
  canvas.drawCircle(
    c,
    r * 0.84,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.3, 0.35),
        colors: [Color(0xFFFFB347), Color(0xFFE07F0E)],
      ).createShader(Rect.fromCircle(center: c, radius: r * 0.84)),
  );
  canvas.drawCircle(
    c,
    r * 0.84,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.03
      ..color = const Color(0xFFFFE2A8).withValues(alpha: 0.7),
  );

  // The ₿: a B with two strokes through its top and bottom, tilted like the
  // logo. Drawn from a plain B, which every font has.
  canvas.save();
  canvas.translate(c.dx, c.dy);
  canvas.rotate(14 * math.pi / 180);
  final b = TextPainter(
    text: TextSpan(
      text: 'B',
      style: TextStyle(
        fontFamily: font,
        fontSize: r * 1.05,
        fontWeight: FontWeight.w900,
        color: const Color(0xFFFFF4DE),
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final ink = Paint()..color = const Color(0xFFFFF4DE);
  for (final x in [-0.17, 0.05]) {
    for (final (y, h) in [(-0.56, 0.16), (0.4, 0.16)]) {
      canvas.drawRect(Rect.fromLTWH(r * x, r * y, r * 0.08, r * h), ink);
    }
  }
  b.paint(canvas, Offset(-b.width / 2 + r * 0.02, -b.height / 2));
  b.dispose();
  canvas.restore();

  canvas.drawOval(
    Rect.fromCenter(
      center: c + Offset(-r * 0.36, -r * 0.42),
      width: r * 0.7,
      height: r * 0.38,
    ),
    Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.1),
  );
}
