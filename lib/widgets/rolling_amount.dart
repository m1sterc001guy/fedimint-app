import 'dart:math' as math;

import 'package:flutter/material.dart';

/// [msats], formatted, counting up to its new value with a glow when it grows,
/// as when funds arrive. A decrease, the first value, and every change when
/// the platform asks for reduced motion show at once.
class RollingAmount extends StatefulWidget {
  final BigInt? msats;
  final String Function(BigInt? msats) format;
  final TextStyle? style;
  final TextAlign? textAlign;
  final Color glowColor;

  const RollingAmount({
    super.key,
    required this.msats,
    required this.format,
    required this.glowColor,
    this.style,
    this.textAlign,
  });

  static const Duration duration = Duration(milliseconds: 900);

  @override
  State<RollingAmount> createState() => _RollingAmountState();
}

class _RollingAmountState extends State<RollingAmount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _roll = AnimationController(
    vsync: this,
    duration: RollingAmount.duration,
    value: 1,
  );
  late BigInt? _from = widget.msats;
  late BigInt? _to = widget.msats;

  @override
  void didUpdateWidget(RollingAmount oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.msats;
    if (next == _to) return;
    final shown = _shown;
    if (shown != null &&
        next != null &&
        next > shown &&
        !MediaQuery.disableAnimationsOf(context)) {
      // From whatever is showing, so a second arrival mid-roll carries on.
      _from = shown;
      _to = next;
      _roll.forward(from: 0);
    } else {
      _roll.value = 1;
      _from = next;
      _to = next;
    }
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  BigInt? get _shown {
    final from = _from;
    final to = _to;
    if (from == null || to == null || _roll.value >= 1) return to;
    final eased = Curves.easeOutCubic.transform(_roll.value);
    return from +
        (to - from) *
            BigInt.from((eased * 10000).floor()) ~/
            BigInt.from(10000);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _roll,
      builder: (context, _) {
        final glow = _roll.value >= 1 ? 0.0 : math.sin(math.pi * _roll.value);
        final style = widget.style;
        return Text(
          widget.format(_shown),
          textAlign: widget.textAlign,
          style:
              glow <= 0
                  ? style
                  : (style ?? const TextStyle()).copyWith(
                    shadows: [
                      Shadow(
                        color: widget.glowColor.withValues(alpha: 0.8 * glow),
                        blurRadius: 24 * glow,
                      ),
                    ],
                  ),
        );
      },
    );
  }
}
