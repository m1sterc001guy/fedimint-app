part of 'payment_animations.dart';

/// Shows a deposit arriving in the wallet, over whatever is on screen without
/// blocking it: the bitcoin pops out at [from], turns into ecash and bursts
/// into notes that fly into [to], the balance.
///
/// [onLanded] is called once, as the first note lands, so the balance can
/// count up as they arrive. With reduced motion nothing is shown and it is
/// called at once.
void showDepositArrival({
  required BuildContext context,
  required Offset from,
  required Rect to,
  required VoidCallback onLanded,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    onLanded();
    return;
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder:
        (_) => IgnorePointer(
          child: _DepositArrival(
            from: from,
            to: to,
            onLanded: onLanded,
            onFinished: () {
              if (entry.mounted) entry.remove();
            },
          ),
        ),
  );
  overlay.insert(entry);
}

/// When the coin bursts into notes, after [showDepositArrival] is called.
const Duration depositArrivalBurst = Duration(milliseconds: 480);

// Timeline, in ms from the start.
const double _kArrivalPop = 260;
const double _kArrivalTurnStart = 220;
const double _kArrivalTurnEnd = 460;
final double _kArrivalBurst = depositArrivalBurst.inMilliseconds.toDouble();
const double _kArrivalStagger = 70;
const double _kArrivalFlight = 560;

/// How long after the last note lands the overlay goes.
const double _kArrivalLinger = 500;

/// When note [i] lands in the balance.
double _arrivalLandAt(int i) =>
    _kArrivalBurst + i * _kArrivalStagger + _kArrivalFlight;

class _DepositArrival extends StatefulWidget {
  const _DepositArrival({
    required this.from,
    required this.to,
    required this.onLanded,
    required this.onFinished,
  });

  final Offset from;
  final Rect to;
  final VoidCallback onLanded;
  final VoidCallback onFinished;

  @override
  State<_DepositArrival> createState() => _DepositArrivalState();
}

class _DepositArrivalState extends State<_DepositArrival>
    with SingleTickerProviderStateMixin {
  final _SceneClock _clock = _SceneClock();
  late final Ticker _ticker;
  _SceneArt? _art;
  bool _burstFelt = false;
  int _landingsFelt = 0;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    final t = elapsed.inMicroseconds / 1000;
    _clock.tick(t);
    if (!_burstFelt && t >= _kArrivalBurst) {
      _burstFelt = true;
      HapticFeedback.lightImpact();
    }
    while (_landingsFelt < _kNoteCount && t >= _arrivalLandAt(_landingsFelt)) {
      if (_landingsFelt == 0) widget.onLanded();
      _landingsFelt++;
      HapticFeedback.selectionClick();
    }
    if (!_finished && t >= _arrivalLandAt(_kNoteCount - 1) + _kArrivalLinger) {
      _finished = true;
      widget.onFinished();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    _art?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final layout = _ArrivalLayout(size);
    _art ??= _SceneArt.bake(
      layout,
      MediaQuery.devicePixelRatioOf(context),
      '',
      Theme.of(context).textTheme.bodyMedium?.fontFamily,
    );
    return RepaintBoundary(
      child: CustomPaint(
        size: size,
        painter: _DepositArrivalPainter(
          clock: _clock,
          layout: layout,
          art: _art!,
          from: widget.from,
          to: widget.to,
        ),
      ),
    );
  }
}

/// Sizes the arrival's coin to the pending row's icon, and its notes to fly
/// small.
class _ArrivalLayout extends _StageLayout {
  _ArrivalLayout(this.size);

  @override
  final Size size;

  /// Gives a coin of about the row's icon.
  static const double _width = 132;

  @override
  _Stage get stage => _Stage.fullScreen;

  @override
  Offset get focus => Offset.zero;

  @override
  double get unit => _width * 0.19;

  @override
  Offset get glowCenter => Offset.zero;

  @override
  Size get noteSize => const Size(_width * 0.8, _width * 0.36);

  @override
  double get captionTop => 0;
}

class _DepositArrivalPainter extends CustomPainter {
  _DepositArrivalPainter({
    required this.clock,
    required this.layout,
    required this.art,
    required this.from,
    required this.to,
  }) : super(repaint: clock);

  final _SceneClock clock;
  final _ArrivalLayout layout;
  final _SceneArt art;
  final Offset from;
  final Rect to;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.t;
    final burstAt = from - const Offset(0, 14);
    if (t < _kArrivalBurst + 60) {
      final pop = Curves.easeOutBack.transform(_progress(t, 0, _kArrivalPop));
      _paintCoin(
        canvas,
        art,
        Offset.lerp(from, burstAt, pop)!,
        scale:
            _lerp(0.6, 1.15, pop) *
            (1 - _progress(t, _kArrivalBurst, _kArrivalBurst + 60)),
        spin: t * 0.01,
        blue: _progress(t, _kArrivalTurnStart, _kArrivalTurnEnd),
        heat: math.sin(
          math.pi * _progress(t, _kArrivalTurnStart + 60, _kArrivalBurst + 60),
        ),
        glow: 0.7,
      );
    }
    if (t >= _kArrivalBurst) {
      _paintSparkBurst(
        canvas,
        burstAt,
        layout.unit * 0.8,
        t - _kArrivalBurst,
        timeScale: 0.5,
        stride: 3,
      );
    }

    final target = to.center;
    for (var i = 0; i < _kNoteCount; i++) {
      final depart = _kArrivalBurst + i * _kArrivalStagger;
      final q = (t - depart) / _kArrivalFlight;
      if (q > 0 && q < 1) {
        // Out to the side, then curving up into the balance.
        final side = i.isEven ? -1.0 : 1.0;
        final control = Offset(
          burstAt.dx + side * (60 + 30 * i),
          _lerp(burstAt.dy, target.dy, 0.35),
        );
        for (final (lag, alpha) in const [(0.08, 0.2), (0.0, 1.0)]) {
          final p = Curves.easeInOutCubic.transform(math.max(0, q - lag));
          final scale = _lerp(0.35, 0.12, p);
          _paintNote(
            canvas,
            layout,
            art.notes[i],
            _Pose(
              _bezier(burstAt, control, target, p),
              side * 0.6 * (1 - p),
              scale,
              alpha * (1 - _progress(q, 0.85, 1)),
            ),
            0,
            heat: 0.6 * (1 - p),
          );
        }
      }
      final landed = t - _arrivalLandAt(i);
      if (landed >= 0 && landed < 500) {
        final p = landed / 380;
        if (p < 1) {
          canvas.drawCircle(
            target,
            _lerp(8, to.height * 0.9, Curves.easeOutCubic.transform(p)),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5 * (1 - p) + 0.5
              ..blendMode = BlendMode.plus
              ..color = _ice.withValues(alpha: 0.7 * (1 - p)),
          );
        }
        _paintSparkBurst(
          canvas,
          target,
          to.height * 0.3,
          landed,
          timeScale: 0.5,
          stride: 4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DepositArrivalPainter oldDelegate) =>
      oldDelegate.clock != clock || oldDelegate.art != art;
}
