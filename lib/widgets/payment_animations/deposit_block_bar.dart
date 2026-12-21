part of 'payment_animations.dart';

/// A deposit's confirmations as a row of small blocks: [filled] of [total]
/// mined, the next one pulsing, and each new one popping into place as it
/// arrives. Still when the platform asks for reduced motion.
class DepositBlockBar extends StatefulWidget {
  final int filled;
  final int total;

  const DepositBlockBar({super.key, required this.filled, required this.total});

  /// A block's edge length.
  static const double blockSize = 5;

  /// The most blocks shown; past that, each stands for several.
  static const int maxBlocks = 12;

  @override
  State<DepositBlockBar> createState() => _DepositBlockBarState();
}

class _DepositBlockBarState extends State<DepositBlockBar>
    with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  /// The newest block popping into place, from 0 as it arrives to 1.
  late final AnimationController _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
    value: 1,
  );
  int _popped = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void didUpdateWidget(DepositBlockBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final (filled, _) = _shown(widget.filled, widget.total);
    final (before, _) = _shown(oldWidget.filled, oldWidget.total);
    if (filled > before && !MediaQuery.disableAnimationsOf(context)) {
      _popped = filled - 1;
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    _pop.dispose();
    super.dispose();
  }

  /// How many blocks to fill, and of how many, scaled down past the most
  /// that are shown.
  static (int, int) _shown(int filled, int total) {
    final count = total.clamp(1, DepositBlockBar.maxBlocks);
    if (total <= DepositBlockBar.maxBlocks) {
      return (filled.clamp(0, count), count);
    }
    return ((filled * count / total).floor().clamp(0, count), count);
  }

  @override
  Widget build(BuildContext context) {
    final (filled, count) = _shown(widget.filled, widget.total);
    const s = DepositBlockBar.blockSize;
    final step = s * math.cos(math.pi / 6) * 2 + 2;
    return RepaintBoundary(
      child: SizedBox(
        width: step * count,
        height: s * 2 + 2,
        child: AnimatedBuilder(
          animation: Listenable.merge([_pulse, _pop]),
          builder:
              (context, _) => CustomPaint(
                painter: _BlockBarPainter(
                  filled: filled,
                  count: count,
                  step: step,
                  pulse: _pulse.isAnimating ? _pulse.value : 0.5,
                  popped: _popped,
                  pop: 1 - _pop.value,
                ),
              ),
        ),
      ),
    );
  }
}

class _BlockBarPainter extends CustomPainter {
  _BlockBarPainter({
    required this.filled,
    required this.count,
    required this.step,
    required this.pulse,
    required this.popped,
    required this.pop,
  });

  final int filled;
  final int count;
  final double step;
  final double pulse;
  final int popped;

  /// How far the newest block still has to settle, 1 as it arrives to 0.
  final double pop;

  @override
  void paint(Canvas canvas, Size size) {
    const s = DepositBlockBar.blockSize;
    final glow = 0.5 + 0.5 * math.sin(pulse * math.pi * 2);
    for (var i = 0; i < count; i++) {
      final c = Offset(step * (i + 0.5), size.height / 2);
      if (i < filled) {
        // The newest pops in from a little larger, with a flash.
        final pop = i == popped ? this.pop : 0.0;
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.scale(1 + 0.5 * pop);
        _paintBlock(
          canvas,
          Offset.zero,
          s,
          look: _BlockLook.solid,
          edge: _amber,
          glow: pop,
        );
        canvas.restore();
      } else {
        _paintBlock(
          canvas,
          c,
          s,
          look: _BlockLook.ghost,
          edge: _amber,
          alpha: i == filled ? 0.5 + 0.5 * glow : 0.45,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BlockBarPainter oldDelegate) => true;
}
