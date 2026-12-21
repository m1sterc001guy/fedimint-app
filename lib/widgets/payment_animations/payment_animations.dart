/// The payment animations, painted in code.
///
/// Ecash: notes sealed into an envelope and stamped by the mint when sending,
/// played inside the send sheet, and the seal broken and the notes taken out
/// when redeeming, played over the whole screen. Each envelope scene turns its
/// timeline into an [_EnvelopeFrame] per frame, which `envelope_scene.dart`
/// draws.
///
/// Lightning: notes burned into a bolt that the gateway sends on when paying,
/// and a bolt struck into the gateway and minted into notes when receiving.
///
/// Joining a federation: its guardians answering the wallet, linking up and
/// forming the federation's seal.
///
/// On-chain: notes melted into a bitcoin that drops into the next block when
/// withdrawing, and a deposit's blocks stacking up until its bitcoin turns
/// into notes.
///
/// All of them share the stage in `stage.dart`: the backdrop, the camera, the
/// impact and its sparks.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:ecashapp/extensions/build_context_l10n.dart';
import 'package:ecashapp/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

part 'deposit_arrival.dart';
part 'deposit_block_bar.dart';
part 'envelope_art.dart';
part 'envelope_scene.dart';
part 'federation_join_animation.dart';
part 'lightning_receive_animation.dart';
part 'lightning_scene.dart';
part 'lightning_send_animation.dart';
part 'onchain_deposit_animation.dart';
part 'onchain_scene.dart';
part 'onchain_send_animation.dart';
part 'seal_animation.dart';
part 'stage.dart';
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

/// Where a scene plays: over the whole screen, or inside a bottom sheet with
/// the sheet's own background around it.
enum _Stage { fullScreen, sheet }

/// A scene in a sheet is this tall for each unit of width, when its parent
/// leaves the height open...
const double _kSheetSceneAspect = 1.45;

/// ...but no taller than this share of the screen, so it fits inside the
/// sheet.
const double _kSheetSceneMaxScreenShare = 0.66;

/// Shows [scene] over everything, fading in and out. Completes when the scene
/// has closed its route with [_closeOwnRoute].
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

/// Removes the route [context] is in, even if something has been pushed on
/// top of it meanwhile.
void _closeOwnRoute(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  if (route.isCurrent) {
    Navigator.of(context).pop();
  } else {
    Navigator.of(context).removeRoute(route);
  }
}

/// What every scene shares: a ticking clock, the baked artwork, the captions,
/// and finishing once.
abstract class _SceneState<T extends StatefulWidget, L extends _StageLayout>
    extends State<T>
    with SingleTickerProviderStateMixin<T> {
  final _SceneClock clock = _SceneClock();
  late final Ticker _ticker;
  bool _closing = false;

  _SceneArt? _art;
  (double, Size)? _artScale;
  double? _artDpr;
  String? _artFont;

  /// Printed around the seal.
  String get federationName;

  /// Whether the outcome is known, so a tap may skip to the end.
  bool get canSkip;

  /// Whether the final caption is up.
  bool get showsResult;

  _Stage get stage;

  void onTick(double t);

  /// Called once, when the scene ends or is skipped.
  void onFinished();

  L createLayout(Size size, TextScaler textScaler);

  CustomPainter createPainter(BuildContext context, L layout, _SceneArt? art);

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
    onFinished();
  }

  _SceneArt? _artFor(L layout, double dpr, String? font) {
    // The artwork is sized to the layout, which the text size can change in a
    // sheet.
    final scale = (layout.unit, layout.noteSize);
    if (_art != null &&
        _artScale == scale &&
        _artDpr == dpr &&
        _artFont == font) {
      return _art;
    }
    _art?.dispose();
    _art = null;
    if (layout.size.isEmpty) return null;
    _art = _SceneArt.bake(layout, dpr, federationName, font);
    _artScale = scale;
    _artDpr = dpr;
    _artFont = font;
    return _art;
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // The lettering baked into the artwork matches the rest of the app's text.
    final font = Theme.of(context).textTheme.bodyMedium?.fontFamily;
    final hintBottom = switch (stage) {
      _Stage.fullScreen => MediaQuery.paddingOf(context).bottom + 28,
      _Stage.sheet => 12.0,
    };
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
            // In a sheet's scroll view the height is open, so take one that
            // suits the width.
            final size = Size(
              constraints.maxWidth,
              constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : math.min(
                    constraints.maxWidth * _kSheetSceneAspect,
                    MediaQuery.sizeOf(context).height *
                        _kSheetSceneMaxScreenShare,
                  ),
            );
            final layout = createLayout(size, MediaQuery.textScalerOf(context));
            final art = _artFor(layout, dpr, font);
            final scene = SizedBox.fromSize(
              size: size,
              child: Stack(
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
                    bottom: hintBottom,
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
              ),
            );
            return switch (stage) {
              _Stage.fullScreen => scene,
              // Notes fly in from above and the shockwave spreads past the
              // stage, but must not cross the top of the sheet's content onto
              // its grab handle and the screen behind. The sides are the
              // screen's, and the bottom has the sheet below it.
              _Stage.sheet => ClipRect(
                clipper: const _BelowTopClipper(),
                child: scene,
              ),
            };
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

  /// The final caption: a title over the amount and, unless told otherwise,
  /// the federation.
  Widget resultCaption({
    required String title,
    required Widget amount,
    String? subtitle,
    Color titleColor = _neon,
  }) {
    return Column(
      key: const ValueKey('result'),
      mainAxisSize: MainAxisSize.min,
      children: [
        // One line each, shrunk to fit rather than wrapped, so a long amount
        // or a large text size can't push into what is below.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title.toUpperCase(),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: titleColor,
              fontSize: _kTitleFontSize,
              fontWeight: FontWeight.w700,
              letterSpacing: 3,
            ),
          ),
        ),
        const SizedBox(height: _kTitleGap),
        FittedBox(fit: BoxFit.scaleDown, child: amount),
        const SizedBox(height: 6),
        Text(
          subtitle ?? federationName,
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

/// Clips only what is above the top edge.
class _BelowTopClipper extends CustomClipper<Rect> {
  const _BelowTopClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-size.width, 0, size.width * 2, size.height * 3);

  @override
  bool shouldReclip(_BelowTopClipper oldClipper) => false;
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

/// Where a scene puts things, as far as the shared stage needs to know.
abstract class _StageLayout {
  Size get size;
  _Stage get stage;

  /// Where the climax lands: the shockwave, its sparks and the camera's punch
  /// centre here.
  Offset get focus;

  /// The scene's unit of size: the radius of the seal, or of the gateway.
  double get unit;

  /// The centre of the backdrop's glow.
  Offset get glowCenter;

  Size get noteSize;
  double get captionTop;

  /// In a sheet, how far from [focus] the backdrop reaches before it has
  /// faded into the sheet's background: no further than the stage's sides or
  /// top.
  double get sheetReach => math.min(size.width / 2, focus.dy);
}

/// Where the envelope scenes put everything, derived from the screen size
/// alone so the painters and the captions agree.
class _SceneLayout extends _StageLayout {
  _SceneLayout(this.size, this.stage, TextScaler textScaler)
    : envelope = _envelopeFor(size, stage, textScaler);

  @override
  final Size size;
  @override
  final _Stage stage;
  final Rect envelope;

  static Rect _envelopeFor(Size size, _Stage stage, TextScaler textScaler) {
    switch (stage) {
      case _Stage.fullScreen:
        // Capped by height too, so the open flap and captions fit in
        // landscape.
        final width = math.min(
          math.min(size.width * 0.74, 340.0),
          size.height * 0.42,
        );
        return Rect.fromCenter(
          center: Offset(size.width / 2, size.height * 0.42),
          width: width,
          height: width * 0.64,
        );
      case _Stage.sheet:
        // A sheet has no margins to borrow, so the envelope sits as high as
        // the open flap allows. In envelope widths: the flap and the notes
        // hovering over it need 0.42 above, the envelope is 0.64 tall, and the
        // caption starts 0.19 below it.
        const above = 0.42;
        const span = above + 0.64 + 0.19;
        // In pixels: the caption and "tap to continue", which grow with the
        // text size, and the gaps around them, which don't.
        final captionRoom = 50 + textScaler.scale(100);
        final width = math.max(
          48.0,
          math.min(
            math.min(size.width * 0.74, 340.0),
            (size.height - captionRoom) / span,
          ),
        );
        return Rect.fromLTWH(
          (size.width - width) / 2,
          width * above + 8,
          width,
          width * 0.64,
        );
    }
  }

  double get sealRadius => envelope.width * 0.19;
  Offset get sealCenter =>
      Offset(envelope.center.dx, envelope.top + envelope.height * 0.54);

  @override
  Offset get focus => sealCenter;

  @override
  double get unit => sealRadius;

  @override
  Offset get glowCenter => envelope.center;

  /// How far the flap reaches from the top edge, up when open, down when shut.
  double get flapDepth => envelope.height * 0.6;

  /// Where the pocket's opening dips to, at the middle.
  Offset get pocketDip =>
      Offset(envelope.center.dx, envelope.top + envelope.height * 0.52);

  @override
  Size get noteSize => Size(envelope.width * 0.8, envelope.width * 0.36);
  RRect get envelopeShape =>
      RRect.fromRectAndRadius(envelope, Radius.circular(envelope.width * 0.02));
  @override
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
