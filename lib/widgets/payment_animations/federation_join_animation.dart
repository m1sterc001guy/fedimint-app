part of 'payment_animations.dart';

/// A guardian as the join animation shows it.
typedef JoinGuardian = ({String name, bool online});

/// The animation for joining a federation, played on the federation's screen
/// while the wallet joins it.
///
/// The federation's guardians stand in a ring. The wallet reaches out to each
/// of them, and those that answer light up: the ones its live status shows
/// online. Once the join has gone through, the guardians link up, each sends
/// its part to the middle, and when enough of them have, the federation's
/// seal forms there.
///
/// [guardians] is the federation's guardians, in order, kept up to date by
/// the parent. [joined] turns true once the join has gone through; the seal
/// waits for it. [onDone] is called once, when the sequence ends or a tap
/// skips it after the join. If the join fails, the parent stops showing it.
class FederationJoinAnimation extends StatefulWidget {
  final String federationName;
  final List<JoinGuardian> guardians;

  /// How many guardians it takes to run the federation.
  final int threshold;
  final bool joined;
  final VoidCallback onDone;

  const FederationJoinAnimation({
    super.key,
    required this.federationName,
    required this.guardians,
    required this.threshold,
    required this.joined,
    required this.onDone,
  });

  @override
  State<FederationJoinAnimation> createState() =>
      _FederationJoinAnimationState();
}

// Timeline of the intro, in ms from the start of the animation.
const double _kJoinCenterInEnd = 500;
const double _kGuardianInStart = 120;
const double _kGuardianInDuration = 350;

/// The time over which all the guardians appear, however many there are.
const double _kGuardianInSpread = 700;
const double _kPacketDelay = 200;
const double _kPacketTravel = 380;

/// How often the wallet reaches out to each guardian again while it waits.
const double _kPacketPeriod = 1400;

/// The earliest the seal may form, however quickly the join goes through.
const double _kJoinMinIntro = 1200;

// Timeline of the finale, in ms from when the join went through.
const double _kMeshDuration = 450;
const double _kBeamStart = 250;
const double _kBeamStagger = 90;
const double _kBeamTravel = 260;
const double _kSealAfterBeams = 60;
const double _kSealSlam = 140;
const double _kJoinCaptionDelay = 120;

/// How long after the seal forms the scene closes on its own.
const double _kJoinDoneAfterSeal = 2000;

/// Names are left off when there are more guardians than fit them.
const int _kMaxNamedGuardians = 12;

enum _JoinPhase { connecting, joined }

class _FederationJoinAnimationState
    extends _SceneState<FederationJoinAnimation, _JoinLayout> {
  _JoinPhase _phase = _JoinPhase.connecting;

  /// When each guardian was first seen online, in scene time; null while it is
  /// offline.
  List<double?> _onlineSince = const [];

  /// The guardians that send their part to the seal: those online when the
  /// join went through.
  List<int> _beaming = const [];
  bool _sealFelt = false;
  final Set<int> _litFelt = {};
  final _GuardianLabels _labels = _GuardianLabels();

  @override
  String get federationName => widget.federationName;

  @override
  bool get canSkip => widget.joined;

  @override
  bool get showsResult => _phase == _JoinPhase.joined;

  @override
  _Stage get stage => _Stage.fullScreen;

  @override
  void onFinished() => widget.onDone();

  @override
  void initState() {
    super.initState();
    _trackOnline();
    if (widget.joined) _startFinale();
  }

  @override
  void didUpdateWidget(FederationJoinAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    _trackOnline();
    if (!oldWidget.joined && widget.joined) _startFinale();
  }

  @override
  void dispose() {
    _labels.dispose();
    super.dispose();
  }

  void _trackOnline() {
    final guardians = widget.guardians;
    _onlineSince = [
      for (var i = 0; i < guardians.length; i++)
        guardians[i].online
            ? (i < _onlineSince.length ? _onlineSince[i] : null) ?? clock.t
            : null,
    ];
  }

  void _startFinale() {
    _beaming = [
      for (var i = 0; i < _onlineSince.length; i++)
        if (_onlineSince[i] != null) i,
    ];
    clock.endingStart = math.max(_introEnd(widget.guardians.length), clock.t);
  }

  @override
  void onTick(double t) {
    final count = widget.guardians.length;
    // A tick for each guardian as it lights up.
    for (var i = 0; i < _onlineSince.length; i++) {
      if (_litFelt.contains(i)) continue;
      final lit = _litAt(i, count, _onlineSince[i]);
      if (lit != null && t >= lit) {
        _litFelt.add(i);
        HapticFeedback.selectionClick();
      }
    }
    final finale = clock.endingStart;
    if (finale == null) return;
    final seal = finale + _sealAt(_beaming.length);
    if (!_sealFelt && t >= seal) {
      _sealFelt = true;
      HapticFeedback.heavyImpact();
    }
    if (_phase != _JoinPhase.joined && t >= seal + _kJoinCaptionDelay) {
      setState(() => _phase = _JoinPhase.joined);
    }
    if (t >= seal + _kJoinDoneAfterSeal) close();
  }

  @override
  _JoinLayout createLayout(Size size, TextScaler textScaler) =>
      _JoinLayout(size, widget.guardians.length);

  @override
  CustomPainter createPainter(
    BuildContext context,
    _JoinLayout layout,
    _SceneArt? art,
  ) {
    final labels = _labels.labelsFor(
      [for (final g in widget.guardians) g.name],
      layout,
      Theme.of(context).textTheme.bodyMedium?.fontFamily,
      MediaQuery.devicePixelRatioOf(context),
    );
    return _JoinPainter(
      clock: clock,
      layout: layout,
      art: art,
      labels: labels,
      onlineSince: _onlineSince,
      beaming: _beaming,
      threshold: widget.threshold,
    );
  }

  @override
  Widget buildCaption(BuildContext context) {
    final count = widget.guardians.length;
    return captionSwitcher(switch (_phase) {
      _JoinPhase.connecting => statusCaption(
        context.l10n.joinConnectingToGuardians,
      ),
      _JoinPhase.joined => resultCaption(
        title: context.l10n.federationJoined,
        amount: Text(
          widget.federationName,
          textAlign: TextAlign.center,
          style: _amountStyle(),
        ),
        subtitle: count > 0 ? context.l10n.joinSecuredByGuardians(count) : '',
      ),
    });
  }
}

/// When guardian [i] of [count] appears, in ms from the start.
double _guardianInAt(int i, int count) =>
    _kGuardianInStart + i * math.min(110.0, _kGuardianInSpread / count);

/// When the wallet's first reach-out arrives at guardian [i].
double _firstPacketAt(int i, int count) =>
    _guardianInAt(i, count) + _kPacketDelay + _kPacketTravel;

/// When guardian [i] lights up: once the wallet has reached it and it is
/// online. Null while it is offline.
double? _litAt(int i, int count, double? onlineSince) =>
    onlineSince == null
        ? null
        : math.max(_firstPacketAt(i, count), onlineSince);

double _introEnd(int count) =>
    count == 0
        ? _kJoinMinIntro
        : math.max(_kJoinMinIntro, _firstPacketAt(count - 1, count) + 100);

/// When the seal forms, in ms from when the join went through, with
/// [beaming] guardians sending their part.
double _sealAt(int beaming) =>
    beaming == 0
        ? 400
        : _kBeamStart +
            (beaming - 1) * _kBeamStagger +
            _kBeamTravel +
            _kSealAfterBeams;

/// Where the join scene puts things, over the whole screen.
class _JoinLayout extends _StageLayout {
  _JoinLayout(this.size, this.count)
    : width = math.min(math.min(size.width * 0.74, 340.0), size.height * 0.42),
      ringRadius = math.min(size.width * 0.37, size.height * 0.22);

  @override
  final Size size;
  final int count;
  final double width;
  final double ringRadius;

  @override
  _Stage get stage => _Stage.fullScreen;

  @override
  Offset get focus => Offset(size.width / 2, size.height * 0.39);

  /// The seal's radius.
  @override
  double get unit => width * 0.19;

  @override
  Offset get glowCenter => focus;

  @override
  Size get noteSize => Size(width * 0.8, width * 0.36);

  /// Smaller when there are many guardians, so neighbours don't touch.
  double get nodeRadius => math.min(
    width * 0.075,
    count < 2 ? width : ringRadius * math.sin(math.pi / count) * 0.6,
  );

  /// The widest a guardian's name may be before it is cut short.
  double get labelWidth => math.min(
    110,
    count < 2 ? 110 : 2 * ringRadius * math.sin(math.pi / count) * 0.9,
  );

  @override
  double get captionTop => focus.dy + ringRadius + nodeRadius + 48;

  Offset guardian(int i) {
    final angle = -math.pi / 2 + i * math.pi * 2 / math.max(count, 1);
    return focus + Offset(math.cos(angle), math.sin(angle)) * ringRadius;
  }
}

/// A piece of text baked into an image, in white for tinting as it is drawn.
class _Label {
  _Label(this.image, this.size);

  final ui.Image image;

  /// In logical pixels.
  final Size size;

  void paint(Canvas canvas, Offset center, Color color) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(center: center, width: size.width, height: size.height),
      _tint(color, color.a),
    );
  }
}

_Label _bakeText(TextPainter painter, double dpr) {
  final size = Size(painter.width, painter.height);
  final image = _bake(
    size,
    dpr,
    (canvas) => painter.paint(canvas, Offset.zero),
  );
  painter.dispose();
  return _Label(image, size);
}

/// Each guardian's initial and name, baked once rather than laid out every
/// frame.
class _GuardianLabels {
  List<String>? _names;
  double? _nodeRadius;
  double? _labelWidth;
  String? _font;
  double? _dpr;
  List<(_Label, _Label?)> _labels = const [];

  List<(_Label, _Label?)> labelsFor(
    List<String> names,
    _JoinLayout layout,
    String? font,
    double dpr,
  ) {
    if (_names != null &&
        _names!.length == names.length &&
        _names!.indexed.every((e) => e.$2 == names[e.$1]) &&
        _nodeRadius == layout.nodeRadius &&
        _labelWidth == layout.labelWidth &&
        _font == font &&
        _dpr == dpr) {
      return _labels;
    }
    dispose();
    _names = names;
    _nodeRadius = layout.nodeRadius;
    _labelWidth = layout.labelWidth;
    _font = font;
    _dpr = dpr;
    final named = names.length <= _kMaxNamedGuardians;
    _labels = [
      for (final name in names)
        (
          _bakeText(
            TextPainter(
              text: TextSpan(
                text: _initial(name),
                style: TextStyle(
                  fontFamily: font,
                  fontSize: layout.nodeRadius * 0.95,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout(),
            dpr,
          ),
          named && name.trim().isNotEmpty
              ? _bakeText(
                TextPainter(
                  text: TextSpan(
                    text: name.trim(),
                    style: TextStyle(
                      fontFamily: font,
                      fontSize: 11,
                      color: Colors.white,
                    ),
                  ),
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  ellipsis: '…',
                )..layout(maxWidth: layout.labelWidth),
                dpr,
              )
              : null,
        ),
    ];
    return _labels;
  }

  void dispose() {
    for (final (initial, name) in _labels) {
      initial.image.dispose();
      name?.image.dispose();
    }
    _labels = const [];
  }
}

String _initial(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
}

class _JoinPainter extends CustomPainter {
  _JoinPainter({
    required this.clock,
    required this.layout,
    required this.art,
    required this.labels,
    required this.onlineSince,
    required this.beaming,
    required this.threshold,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _JoinLayout layout;
  final _SceneArt? art;
  final List<(_Label, _Label?)> labels;
  final List<double?> onlineSince;
  final List<int> beaming;
  final int threshold;

  @override
  void paint(Canvas canvas, Size size) {
    final art = this.art;
    if (art == null) return;
    final l = layout;
    final t = clock.t;
    final count = onlineSince.length;
    final finale = clock.endingStart;
    // Time into the finale, and since the seal formed.
    final tf = finale == null ? null : t - finale;
    final sealAt = _sealAt(beaming.length);
    final ts = tf == null ? null : tf - sealAt;
    final formed = ts != null && ts >= 0 ? ts : null;

    _paintBackdrop(canvas, l, t, formed);
    canvas.save();
    _applyCamera(canvas, l, formed);

    // How lit each guardian is, 0 to 1.
    final lit = [
      for (var i = 0; i < count; i++)
        switch (_litAt(i, count, onlineSince[i])) {
          final at? => _ease(Curves.easeOut, t, at, at + 260),
          null => 0.0,
        },
    ];

    _paintSpokes(canvas, l, t, tf, lit);
    if (tf != null) {
      _paintMesh(canvas, l, tf);
      _paintBeams(canvas, l, tf);
    }
    _paintThresholdRing(canvas, l, t, tf, formed);
    if (formed == null) {
      var reticle = _progress(t, 0, _kJoinCenterInEnd);
      var lock = 0.0;
      if (tf != null) {
        lock = _ease(Curves.easeOutBack, tf, sealAt - 220, sealAt - 40);
        reticle *= 1 - _progress(tf, sealAt - 40, sealAt);
      }
      _paintReticle(canvas, l.focus, l.unit, t, _Reticle(reticle, lock: lock));
    } else {
      _paintImprint(
        canvas,
        l,
        art,
        _Imprint(
          rotation: 0,
          scale: _lerp(
            1.35,
            1,
            Curves.easeInCubic.transform(_progress(formed, 0, _kSealSlam)),
          ),
          alpha: _progress(formed, 0, 60),
          bloom:
              0.32 +
              0.68 * math.exp(-formed / 320) +
              0.06 * math.sin(t * 0.004),
          heat: math.exp(-formed / 200),
        ),
      );
    }

    for (var i = 0; i < count; i++) {
      _paintGuardian(canvas, l, t, i, lit[i]);
    }
    if (formed != null) _paintImpact(canvas, l, formed);
    canvas.restore();
  }

  /// The lines from the wallet in the middle out to each guardian, with the
  /// wallet's reach-outs travelling along them while it waits, and the
  /// answers of the guardians that are online coming back.
  void _paintSpokes(
    Canvas canvas,
    _JoinLayout l,
    double t,
    double? tf,
    List<double> lit,
  ) {
    final count = onlineSince.length;
    // The reach-outs stop once the join is through and the beams take over.
    final active = tf == null ? 1.0 : 1 - _progress(tf, 0, 200);
    final line =
        Paint()
          ..strokeWidth = 1
          ..color = _neon;
    final packet = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < count; i++) {
      final appear = _progress(
        t,
        _guardianInAt(i, count) + 100,
        _guardianInAt(i, count) + 400,
      );
      if (appear <= 0) continue;
      final g = l.guardian(i);
      final inner = l.focus + (g - l.focus) * (l.unit * 1.5 / l.ringRadius);
      final outer = g - (g - l.focus) * (l.nodeRadius * 1.3 / l.ringRadius);
      line.color = _neon.withValues(alpha: (0.1 + 0.2 * lit[i]) * appear);
      canvas.drawLine(inner, outer, line);
      if (active <= 0) continue;

      final first = _guardianInAt(i, count) + _kPacketDelay;
      if (t < first) continue;
      final phase = (t - first) % _kPacketPeriod;
      // Out to the guardian...
      if (phase < _kPacketTravel) {
        final p = Curves.easeInOut.transform(phase / _kPacketTravel);
        _paintPacket(canvas, Offset.lerp(inner, outer, p)!, packet, active);
      }
      // ...and back, if it is online to answer.
      final back = phase - _kPacketTravel - 120;
      if (onlineSince[i] != null && back > 0 && back < _kPacketTravel) {
        final p = Curves.easeInOut.transform(back / _kPacketTravel);
        _paintPacket(
          canvas,
          Offset.lerp(outer, inner, p)!,
          packet,
          active * 0.7,
        );
      }
    }
  }

  void _paintPacket(Canvas canvas, Offset at, Paint paint, double alpha) {
    canvas.drawCircle(
      at,
      5,
      paint
        ..color = _neon.withValues(alpha: 0.5 * alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(
      at,
      1.8,
      paint
        ..color = _ice.withValues(alpha: alpha)
        ..maskFilter = null,
    );
  }

  /// The guardians that are online linking up with each other, once the join
  /// has gone through.
  void _paintMesh(Canvas canvas, _JoinLayout l, double tf) {
    final edges = [
      for (var a = 0; a < beaming.length; a++)
        for (var b = a + 1; b < beaming.length; b++) (beaming[a], beaming[b]),
    ];
    if (edges.isEmpty) return;
    final fadeOut = 1 - 0.6 * _progress(tf, _sealAt(beaming.length), 1600);
    final glow =
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    final core =
        Paint()
          ..strokeWidth = 1
          ..strokeCap = StrokeCap.round;
    // Kept clear of the seal and its ring, which the lines across would
    // otherwise run behind.
    canvas.save();
    canvas.clipPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & l.size),
        Path()
          ..addOval(Rect.fromCircle(center: l.focus, radius: l.unit * 1.55)),
      ),
    );
    for (final (k, (a, b)) in edges.indexed) {
      final start = k * (_kMeshDuration * 0.5 / edges.length);
      final draw = _ease(Curves.easeOutCubic, tf, start, start + 260);
      if (draw <= 0) continue;
      final from = l.guardian(a);
      final to = Offset.lerp(from, l.guardian(b), draw)!;
      glow.color = _neon.withValues(alpha: 0.35 * fadeOut);
      core.color = _ice.withValues(alpha: 0.6 * fadeOut);
      canvas.drawLine(from, to, glow);
      canvas.drawLine(from, to, core);
    }
    canvas.restore();
  }

  /// Each online guardian sending its part to the middle, one after another.
  void _paintBeams(Canvas canvas, _JoinLayout l, double tf) {
    for (final (k, i) in beaming.indexed) {
      final depart = _kBeamStart + k * _kBeamStagger;
      final q = (tf - depart) / _kBeamTravel;
      if (q <= 0) continue;
      final g = l.guardian(i);
      final end = l.focus + (g - l.focus) * (l.unit * 1.25 / l.ringRadius);
      if (q < 1) {
        final head = Offset.lerp(g, end, Curves.easeInCubic.transform(q))!;
        final tail =
            Offset.lerp(
              g,
              end,
              Curves.easeInCubic.transform(math.max(0, q - 0.35)),
            )!;
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..strokeWidth = 6
            ..strokeCap = StrokeCap.round
            ..color = _neon.withValues(alpha: 0.6)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..color = _ice,
        );
      } else {
        // A spark where it lands on the ring.
        _paintSparkBurst(
          canvas,
          end,
          l.unit * 0.2,
          tf - depart - _kBeamTravel,
          timeScale: 0.4,
          stride: 6,
        );
      }
    }
  }

  /// A ring around the seal with a segment for each guardian, filling as their
  /// parts arrive, and a mark where enough of them have to run the federation.
  void _paintThresholdRing(
    Canvas canvas,
    _JoinLayout l,
    double t,
    double? tf,
    double? formed,
  ) {
    final count = onlineSince.length;
    final appear = _progress(t, 200, _kJoinCenterInEnd + 200);
    if (count == 0 || appear <= 0) return;
    final rect = Rect.fromCircle(center: l.focus, radius: l.unit * 1.25);
    const gap = 0.06;
    final segment = math.pi * 2 / count;
    final arrived = <int>{};
    if (tf != null) {
      for (final (k, i) in beaming.indexed) {
        if (tf >= _kBeamStart + k * _kBeamStagger + _kBeamTravel) {
          arrived.add(i);
        }
      }
    }
    final met = arrived.length >= threshold;
    for (var i = 0; i < count; i++) {
      // Centred on the guardian's own direction.
      final start = -math.pi / 2 + i * segment - segment / 2 + gap / 2;
      final filled = arrived.contains(i);
      canvas.drawArc(
        rect,
        start,
        segment - gap,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = l.unit * 0.07
          ..color =
              filled
                  ? (met ? _ice : _neon)
                  : _neon.withValues(alpha: 0.15 * appear),
      );
      if (filled) {
        canvas.drawArc(
          rect,
          start,
          segment - gap,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = l.unit * 0.16
            ..color = _neon.withValues(alpha: met ? 0.6 : 0.35)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, l.unit * 0.08),
        );
      }
    }
    // The threshold: the segment that, once filled, makes enough.
    if (threshold > 0 && threshold <= count) {
      final angle = -math.pi / 2 + (threshold - 1) * segment + segment / 2;
      final d = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        l.focus + d * (l.unit * 1.13),
        l.focus + d * (l.unit * 1.37),
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = (met ? _ice : _neon).withValues(alpha: 0.8 * appear),
      );
    }
  }

  void _paintGuardian(
    Canvas canvas,
    _JoinLayout l,
    double t,
    int i,
    double lit,
  ) {
    final count = onlineSince.length;
    final appear = _progress(
      t,
      _guardianInAt(i, count),
      _guardianInAt(i, count) + _kGuardianInDuration,
    );
    if (appear <= 0) return;
    final g = l.guardian(i);
    final r = l.nodeRadius;
    final scale = _lerp(0.4, 1, Curves.easeOutBack.transform(appear));
    final shape = RRect.fromRectAndRadius(
      Rect.fromCircle(center: g, radius: r * scale),
      Radius.circular(r * 0.5 * scale),
    );

    if (lit > 0) {
      canvas.drawCircle(
        g,
        r * 2.2,
        Paint()
          ..shader = RadialGradient(
            colors: [
              _neon.withValues(alpha: 0.35 * lit * appear),
              _neon.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: g, radius: r * 2.2)),
      );
    }
    canvas.drawRRect(
      shape,
      Paint()
        ..color = Color.lerp(
          const Color(0xFF0B1621),
          const Color(0xFF123A55),
          lit,
        )!.withValues(alpha: appear),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Color.lerp(
          Colors.white24,
          _neon,
          lit,
        )!.withValues(alpha: appear * (0.6 + 0.4 * lit)),
    );
    // A flash as it lights up.
    final flash = lit > 0 && lit < 1 ? math.sin(math.pi * lit) : 0.0;
    if (flash > 0) {
      canvas.drawRRect(
        shape.inflate(3 * flash),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _ice.withValues(alpha: flash),
      );
    }

    if (i >= labels.length) return;
    final (initial, name) = labels[i];
    final ink = Color.lerp(Colors.white38, _ice, lit)!;
    canvas.save();
    canvas.translate(g.dx, g.dy);
    canvas.scale(scale);
    initial.paint(canvas, Offset.zero, ink.withValues(alpha: ink.a * appear));
    canvas.restore();
    name?.paint(
      canvas,
      Offset(g.dx, g.dy + r + 6 + name.size.height / 2),
      Colors.white.withValues(alpha: (0.4 + 0.3 * lit) * appear),
    );
  }

  @override
  bool shouldRepaint(_JoinPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.art != art ||
      oldDelegate.labels != labels ||
      oldDelegate.onlineSince != onlineSince ||
      oldDelegate.beaming != beaming ||
      oldDelegate.threshold != threshold ||
      oldDelegate.layout.size != layout.size;
}
