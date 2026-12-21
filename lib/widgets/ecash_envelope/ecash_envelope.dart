/// The ecash envelope animations: notes sealed into an envelope and stamped
/// by the mint when sending, and the seal broken and the notes taken out when
/// redeeming.
///
/// Both scenes are painted in code. Each turns its own timeline into an
/// [_EnvelopeFrame] per frame, and the shared painting in
/// `envelope_scene.dart` draws it.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ecashapp/extensions/build_context_l10n.dart';
import 'package:ecashapp/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

part 'envelope_art.dart';
part 'envelope_scene.dart';
part 'seal_animation.dart';
part 'unseal_animation.dart';

const int _kNoteCount = 4;

/// The angle the stamp lands at, so the imprint looks hand-placed.
const double _kImprintRotation = -0.10;

const Color _neon = vibrantBlue;
const Color _ice = Color(0xFFE8FBFF);
const Color _paperInside = Color(0xFF07131D);
const Color _paperDark = Color(0xFF0A1B28);
const Color _paperMid = Color(0xFF102A3D);
const Color _paperLight = Color(0xFF1A3D55);

/// Shows [scene] over everything, fading in and out. Completes when the scene
/// has closed its route.
Future<void> _pushScene(BuildContext context, Widget scene) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 250),
      reverseTransitionDuration: const Duration(milliseconds: 450),
      pageBuilder: (context, animation, secondaryAnimation) => scene,
      transitionsBuilder:
          (context, animation, secondaryAnimation, child) => FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          ),
    ),
  );
}

/// What both scenes share: a ticking clock, the baked artwork, the captions,
/// and closing their own route.
abstract class _EnvelopeSceneState<T extends StatefulWidget> extends State<T>
    with SingleTickerProviderStateMixin<T> {
  final _SceneClock clock = _SceneClock();
  late final Ticker _ticker;
  bool _closing = false;

  _SceneArt? _art;
  Size? _artSize;
  double? _artDpr;
  String? _artFont;

  /// Printed around the seal.
  String get federationName;

  /// Whether the outcome is known, so a tap may skip to the end.
  bool get canSkip;

  /// Whether the final caption is up.
  bool get showsResult;

  void onTick(double t);

  CustomPainter createPainter(
    BuildContext context,
    _SceneLayout layout,
    _SceneArt? art,
  );

  Widget buildCaption(BuildContext context);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final t = elapsed.inMicroseconds / 1000;
      clock.tick(t);
      onTick(t);
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    clock.dispose();
    _art?.dispose();
    super.dispose();
  }

  void close() {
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
    _art = _SceneArt.bake(layout, dpr, federationName, font);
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
          if (canSkip) close();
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
                      painter: createPainter(context, layout, art),
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  top: layout.captionTop,
                  child: buildCaption(context),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: bottomInset + 28,
                  child: AnimatedOpacity(
                    opacity: showsResult ? 1 : 0,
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

  /// Crossfades caption changes, clearing the old line quickly so the two
  /// never read as one.
  Widget captionSwitcher(Widget child) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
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

  Widget statusCaption(String text) {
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

  /// The final caption: a title over the amount and the federation.
  Widget resultCaption({required String title, required Widget amount}) {
    return Column(
      key: const ValueKey('result'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title.toUpperCase(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _neon,
            fontSize: _kTitleFontSize,
            fontWeight: FontWeight.w700,
            letterSpacing: 3,
          ),
        ),
        const SizedBox(height: _kTitleGap),
        amount,
        const SizedBox(height: 6),
        Text(
          federationName,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white54, fontSize: 13),
        ),
      ],
    );
  }
}

// The result caption's measurements, shared with the redeem scene so notes
// can fly into the amount.
const double _kTitleFontSize = 14;
const double _kTitleGap = 10;
const double _kAmountFontSize = 34;

TextStyle _amountStyle({double glow = 0}) {
  return TextStyle(
    color: Colors.white,
    fontSize: _kAmountFontSize,
    fontWeight: FontWeight.w800,
    shadows: [
      Shadow(
        color: _neon.withValues(alpha: (0.7 + 0.3 * glow).clamp(0.0, 1.0)),
        blurRadius: 22 + 18 * glow,
      ),
    ],
  );
}

/// The time the painters draw, plus when the scene's ending started (null
/// until the mint has answered). Notifies on every tick.
class _SceneClock extends ChangeNotifier {
  double t = 0;
  double? endingStart;

  void tick(double ms) {
    t = ms;
    notifyListeners();
  }
}

/// Where everything sits, derived from the screen size alone so the painters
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

class _Pose {
  const _Pose(this.center, this.rotation, this.scale, this.opacity);

  final Offset center;
  final double rotation;
  final double scale;
  final double opacity;
}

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
