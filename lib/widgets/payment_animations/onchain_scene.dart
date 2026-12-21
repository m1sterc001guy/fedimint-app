part of 'payment_animations.dart';

/// Where the on-chain scenes put things. Both play inside a sheet.
class _ChainLayout extends _StageLayout {
  _ChainLayout._({
    required this.size,
    required this.width,
    required this.coin,
    required this.block,
    required this.blockSize,
    required this.focus,
    required this.glowCenter,
    required this.captionTop,
  });

  /// Withdrawing: the coin forms in the middle, with the slot of the next
  /// block below it and the caption below that.
  factory _ChainLayout.withdraw(Size size, TextScaler textScaler) {
    // In widths: the notes melting into the coin need 0.55 above it, the drop
    // to the block 0.62, the block and the gap to the caption 0.33.
    const span = 0.55 + 0.62 + 0.33;
    final width = _sheetWidth(size, textScaler, span);
    final x = size.width / 2;
    final coin = Offset(x, width * 0.55);
    final block = Offset(x, coin.dy + width * 0.62);
    final blockSize = width * 0.2;
    return _ChainLayout._(
      size: size,
      width: width,
      coin: coin,
      block: block,
      blockSize: blockSize,
      focus: block,
      glowCenter: Offset.lerp(coin, block, 0.5)!,
      captionTop: block.dy + blockSize + width * 0.16,
    );
  }

  /// Depositing: a stack of blocks, the deposit's at the bottom and [slots]
  /// more above it, with room on top for the coin to rise into and melt.
  factory _ChainLayout.deposit(Size size, TextScaler textScaler, int slots) {
    final captionRoom = 50 + textScaler.scale(100);
    final width = math.min(math.min(size.width * 0.74, 340.0), size.height);
    final x = size.width / 2;
    final captionTop = size.height - captionRoom;
    final stackBottom = captionTop - width * 0.06;
    // The coin melts into notes above the stack, so keep a band clear for it.
    final top = width * 0.3;
    final melt = Offset(x, width * 0.24);
    final blockSize = math.max(
      8.0,
      math.min(width * 0.17, (stackBottom - top) / (slots + 2)),
    );
    final base = Offset(x, stackBottom - blockSize);
    return _ChainLayout._(
      size: size,
      width: width,
      coin: melt,
      block: base,
      blockSize: blockSize,
      focus: melt,
      glowCenter: Offset(x, (melt.dy + stackBottom) / 2),
      captionTop: captionTop,
    );
  }

  /// As wide as the sheet allows, leaving [span] widths of height plus the
  /// caption, which grows with the text size.
  static double _sheetWidth(Size size, TextScaler textScaler, double span) {
    final captionRoom = 50 + textScaler.scale(100);
    return math.max(
      48.0,
      math.min(
        math.min(size.width * 0.74, 340.0),
        (size.height - captionRoom) / span,
      ),
    );
  }

  @override
  final Size size;

  @override
  _Stage get stage => _Stage.sheet;

  final double width;

  /// Where the coin forms when withdrawing, or melts when depositing.
  final Offset coin;

  /// The next block's slot when withdrawing; the deposit's own block, at the
  /// bottom of the stack, when depositing.
  final Offset block;

  /// The length of a block's edge.
  final double blockSize;

  @override
  final Offset focus;

  @override
  final double captionTop;

  @override
  double get unit => width * 0.19;

  @override
  final Offset glowCenter;

  @override
  Size get noteSize => Size(width * 0.8, width * 0.36);

  /// The [i]th block of the stack, counting up from the deposit's.
  Offset stacked(int i) => block - Offset(0, i * blockSize);
}

enum _BlockLook {
  /// A mined block.
  solid,

  /// A block still to come: a dashed outline.
  ghost,

  /// A block holding the coin, which shows through its faces.
  glass,
}

/// An isometric block with its three visible faces meeting at [c] and [s]
/// along each edge, so the next one up sits [s] higher.
void _paintBlock(
  Canvas canvas,
  Offset c,
  double s, {
  required _BlockLook look,
  Color edge = _neon,
  double alpha = 1,
  double glow = 0,
}) {
  if (alpha <= 0) return;
  final h = s * math.cos(math.pi / 6);
  final top = c + Offset(0, -s);
  final upperRight = c + Offset(h, -s / 2);
  final lowerRight = c + Offset(h, s / 2);
  final bottom = c + Offset(0, s);
  final lowerLeft = c + Offset(-h, s / 2);
  final upperLeft = c + Offset(-h, -s / 2);
  Path face(List<Offset> points) => Path()..addPolygon(points, true);
  final outline = face([
    top,
    upperRight,
    lowerRight,
    bottom,
    lowerLeft,
    upperLeft,
  ]);

  if (glow > 0) {
    canvas.drawPath(
      outline,
      Paint()
        ..color = edge.withValues(alpha: (0.6 * glow * alpha).clamp(0.0, 1.0))
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.4),
    );
  }

  final edges = [
    (top, upperRight),
    (upperRight, lowerRight),
    (lowerRight, bottom),
    (bottom, lowerLeft),
    (lowerLeft, upperLeft),
    (upperLeft, top),
    (c, upperLeft),
    (c, upperRight),
    (c, bottom),
  ];

  if (look == _BlockLook.ghost) {
    final dash =
        Paint()
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..color = edge.withValues(alpha: 0.45 * alpha);
    for (final (a, b) in edges) {
      _dashedLine(canvas, a, b, dash, s * 0.12);
    }
    return;
  }

  final faces = look == _BlockLook.glass ? 0.45 : 1.0;
  for (final (points, color) in [
    ([top, upperRight, c, upperLeft], const Color(0xFF1A3D55)),
    ([upperLeft, c, bottom, lowerLeft], const Color(0xFF102A3D)),
    ([c, upperRight, lowerRight, bottom], const Color(0xFF0A1B28)),
  ]) {
    canvas.drawPath(
      face(points),
      Paint()..color = color.withValues(alpha: faces * alpha),
    );
  }
  final line =
      Paint()
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round
        ..color = edge.withValues(alpha: 0.85 * alpha);
  for (final (a, b) in edges) {
    canvas.drawLine(a, b, line);
  }
}

void _dashedLine(Canvas canvas, Offset a, Offset b, Paint paint, double dash) {
  final length = (b - a).distance;
  if (length == 0) return;
  final step = (b - a) / length;
  for (var d = 0.0; d < length; d += dash * 2) {
    canvas.drawLine(a + step * d, a + step * math.min(d + dash, length), paint);
  }
}

/// The coin at [c]. [spin] is its turn about the upright, in radians; [blue]
/// how far it has turned from bitcoin to ecash, and [heat] how white hot it
/// is, both 0 to 1.
void _paintCoin(
  Canvas canvas,
  _SceneArt art,
  Offset c, {
  double scale = 1,
  double spin = 0,
  double blue = 0,
  double heat = 0,
  double alpha = 1,
  double glow = 0.5,
}) {
  if (alpha <= 0 || scale <= 0) return;
  final radius = art.coinExtent / 2 * scale;
  final halo = radius * 2;
  final color = Color.lerp(_amber, _neon, blue)!;
  canvas.drawCircle(
    c,
    halo,
    Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: (glow * alpha).clamp(0.0, 1.0)),
          color.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: c, radius: halo)),
  );
  canvas.save();
  canvas.translate(c.dx, c.dy);
  // Seen edge on, a coin is still a sliver.
  canvas.scale(math.max(0.06, math.cos(spin).abs()) * scale, scale);
  final dst = Rect.fromCircle(center: Offset.zero, radius: art.coinExtent / 2);
  final src = Rect.fromLTWH(
    0,
    0,
    art.coin.width.toDouble(),
    art.coin.height.toDouble(),
  );
  canvas.drawImageRect(
    art.coin,
    src,
    dst,
    Paint()
      ..filterQuality = FilterQuality.medium
      ..color = Colors.white.withValues(alpha: alpha),
  );
  if (blue > 0.01) {
    canvas.drawImageRect(
      art.coin,
      src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = _toEcashBlue
        ..color = Colors.white.withValues(alpha: blue * alpha),
    );
  }
  if (heat > 0.01) {
    canvas.drawImageRect(art.coin, src, dst, _tint(_ice, 0.7 * heat * alpha));
  }
  canvas.restore();
}

/// Recolours to the app's blue by brightness, keeping the alpha, so the coin
/// turns from bitcoin to ecash without losing its detail. A blend mode would
/// fill its transparent corners too.
final ColorFilter _toEcashBlue = () {
  // Brighter than plain brightness, as the coin's orange is darker than the
  // blue it becomes.
  const gain = 1.5;
  final row = [0.2126 * gain, 0.7152 * gain, 0.0722 * gain];
  final rgb = [_neon.r, _neon.g, _neon.b];
  return ColorFilter.matrix([
    for (final channel in rgb) ...[for (final w in row) w * channel, 0, 0],
    0,
    0,
    0,
    1,
    0,
  ]);
}();

/// Rings spreading from [c] every so often, as a transaction spreads across
/// the network. [strength] fades them in.
void _paintBroadcast(
  Canvas canvas,
  Offset c,
  double s,
  double t,
  double strength,
) {
  if (strength <= 0) return;
  const period = 900.0;
  const life = 1500.0;
  for (var k = 0; k < 2; k++) {
    final age = (t + k * period) % (period * 2);
    if (age > life) continue;
    final p = age / life;
    canvas.drawCircle(
      c,
      s * (1.2 + 3.2 * Curves.easeOutCubic.transform(p)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = _amber.withValues(alpha: 0.5 * (1 - p) * strength),
    );
  }
}

/// A small thud where a block lands: a ring and a few sparks.
void _paintThud(Canvas canvas, Offset c, double s, double ta) {
  if (ta < 0 || ta > 600) return;
  final p = ta / 380;
  if (p < 1) {
    canvas.drawCircle(
      c,
      s * (1 + 1.4 * Curves.easeOutCubic.transform(p)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * (1 - p) + 0.5
        ..blendMode = BlendMode.plus
        ..color = _ice.withValues(alpha: 0.7 * (1 - p)),
    );
  }
  _paintSparkBurst(canvas, c, s, ta, timeScale: 0.45, stride: 5);
}
