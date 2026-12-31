// The full-screen "a game is starting" screen: its artwork, blurred and
// veiled, behind a large sharp copy, the title, a thin progress indicator
// and the controller hints.
//
// The backdrop costs nothing per frame: the decoded artwork is blurred once
// into a small picture, which is then only blown up. The indicator is the one
// thing that moves, inside its own repaint boundary, and it comes to rest once
// the application has the screen: the launch screen stays mounted behind it.

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:launcher_ui/src/theme/launch_style.dart';
import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:launcher_ui/src/widgets/controller_hints.dart';
import 'package:material_ui/material_ui.dart';

/// Fills the space it is given. Needs a [LauncherStyleScope.modal] above.
class LaunchScreen extends StatefulWidget {
  const LaunchScreen({
    super.key,
    required this.title,
    required this.status,
    required this.artwork,
    required this.fallback,
    required this.hints,
    this.profile,
    this.batteryEstimate,
    this.message,
    this.handedOver = false,
    this.originRect,
  });

  final String title;

  /// "Starting…", under the title.
  final String status;

  /// The artwork; null, or one that cannot be read, shows [fallback] over the
  /// placeholder cover colours of [title].
  final ImageProvider? artwork;

  /// Cover drawn in place of the artwork, in a square box.
  final Widget fallback;

  /// Summary of the performance profile; null or empty hides it.
  final String? profile;

  /// Estimated remaining battery time while discharging; null or empty hides it.
  final String? batteryEstimate;

  /// Confirmation of a request made during the start; it stands in the hint
  /// bar, before [hints], so nothing else moves.
  final String? message;

  /// The application has the screen: the indicator runs out, then nothing
  /// draws any more.
  final bool handedOver;

  /// Right-aligned at the bottom: put the one that must not move last.
  final List<ControllerHint> hints;

  /// Screen rectangle of the tile that started the launch, when known. When
  /// provided (and animations are enabled), the cover flies from this rect into
  /// its centered position as a shared-element Hero transition.
  final Rect? originRect;

  /// What the screen decodes for [artwork], to warm the image cache with.
  static ImageProvider artworkProvider(
    ImageProvider artwork,
    LaunchStyle style,
    double devicePixelRatio,
  ) => ResizeImage(
    artwork,
    width: (style.artworkMaxWidth * devicePixelRatio).round(),
    height: (style.artworkMaxHeight * devicePixelRatio).round(),
    policy: ResizeImagePolicy.fit,
  );

  @override
  State<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends State<LaunchScreen> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ImageInfo? _artwork;
  ui.Image? _backdrop;
  bool _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(LaunchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artwork != widget.artwork) _resolve();
  }

  void _resolve() {
    final artwork = widget.artwork;
    if (artwork == null) {
      _unlisten();
      _release();
      _failed = false;
      return;
    }
    final stream = LaunchScreen.artworkProvider(
      artwork,
      context.style.launch,
      MediaQuery.devicePixelRatioOf(context),
    ).resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _unlisten();
    _release();
    _failed = false;
    _stream = stream;
    stream.addListener(
      _listener = ImageStreamListener(
        _onImage,
        onError: (_, _) {
          if (mounted) setState(() => _failed = true);
        },
      ),
    );
  }

  void _onImage(ImageInfo info, bool synchronous) {
    if (!mounted) {
      info.dispose();
      return;
    }
    setState(() {
      _release();
      _artwork = info;
      _backdrop = _blur(info.image, context.style.launch);
    });
    // The first frame only: an animated artwork would keep decoding, and be
    // blurred again at each frame.
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _listener = null;
  }

  /// [source] shrunk and blurred, once.
  static ui.Image _blur(ui.Image source, LaunchStyle style) {
    final width = style.backdropWidth;
    final height = (width * source.height / source.width).round().clamp(
      1,
      width * 4,
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      source,
      Offset.zero & Size(source.width.toDouble(), source.height.toDouble()),
      Offset.zero & Size(width.toDouble(), height.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: style.backdropSigma,
          sigmaY: style.backdropSigma,
          tileMode: TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    picture.dispose();
    return image;
  }

  void _unlisten() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  void _release() {
    _artwork?.dispose();
    _artwork = null;
    _backdrop?.dispose();
    _backdrop = null;
  }

  @override
  void dispose() {
    _unlisten();
    _release();
    super.dispose();
  }

  bool get _usesFallback => widget.artwork == null || _failed;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final launch = style.launch;
    final profile = widget.profile ?? '';
    final message = widget.message;
    return ColoredBox(
      color: style.colors.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_usesFallback)
                  DecoratedBox(
                    decoration: style.home.placeholderCoverFor(widget.title),
                  )
                else if (_backdrop case final backdrop?)
                  RawImage(image: backdrop, fit: BoxFit.cover),
                ColoredBox(color: style.colors.launchVeil),
              ],
            ),
          ),
          Column(
            children: [
              Expanded(
                child: Padding(
                  padding: launch.contentPadding,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(child: _artworkBox(context)),
                      SizedBox(height: launch.titleGap),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: launch.titleMaxWidth,
                        ),
                        child: Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: style.text.launchTitle,
                        ),
                      ),
                      SizedBox(height: launch.progressGap),
                      LaunchProgressBar(runningOut: widget.handedOver),
                      SizedBox(height: launch.statusGap),
                      Text(widget.status, style: style.text.bodyMuted),
                      SizedBox(height: launch.profileGap),
                      SizedBox(
                        height: launch.profileHeight,
                        child: profile.isEmpty
                            ? null
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Container(
                                  height: launch.profileHeight,
                                  alignment: Alignment.center,
                                  padding: launch.profilePadding,
                                  decoration: launch.profilePill,
                                  child: Text(profile, style: style.text.body),
                                ),
                              ),
                      ),
                      if (widget.batteryEstimate case final estimate?
                          when estimate.isNotEmpty) ...[
                        SizedBox(height: launch.statusGap),
                        Text(estimate, style: style.text.bodyMuted),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: launch.hintsPadding,
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: message == null
                            ? null
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.circleCheck,
                                      size: launch.messageIconSize,
                                      color: style.colors.accent,
                                    ),
                                    SizedBox(width: style.settings.hintGap),
                                    Text(message, style: style.text.value),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    for (final hint in widget.hints) ...[
                      SizedBox(width: launch.hintGap),
                      hint,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The artwork at its own ratio, as large as the box allows.
  Widget _artworkBox(BuildContext context) {
    final launch = context.style.launch;
    final motion = context.motion;
    final image = _artwork?.image;
    final ratio = _usesFallback
        ? 1.0
        : image == null
        ? null
        : image.width / image.height;
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: launch.artworkMaxWidth,
        maxHeight: launch.artworkMaxHeight,
      ),
      // Still decoding: the room is kept, so the title does not jump.
      child: ratio == null
          ? const SizedBox.expand()
          : AspectRatio(
              aspectRatio: ratio,
              child: DecoratedBox(
                decoration: launch.artworkShadow,
                child: ClipRRect(
                  borderRadius: launch.artworkBorder,
                  child: _usesFallback
                      ? widget.fallback
                      : RawImage(image: image, fit: BoxFit.cover),
                ),
              ),
            ),
    );
    final originRect = widget.originRect;
    if (originRect != null && motion.enabled) {
      return TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: motion.slow,
        curve: motion.standard,
        builder: (context, progress, child) => _HeroFlightTransform(
          originRect: originRect,
          progress: progress,
          child: child,
        ),
        child: content,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: launch.entranceScale, end: 1),
      duration: motion.slow,
      curve: motion.standard,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: content,
    );
  }
}

class _HeroFlightTransform extends SingleChildRenderObjectWidget {
  const _HeroFlightTransform({
    required this.originRect,
    required this.progress,
    super.child,
  });

  final Rect originRect;
  final double progress;

  @override
  _RenderHeroFlight createRenderObject(BuildContext context) =>
      _RenderHeroFlight(originRect: originRect, progress: progress);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHeroFlight renderObject,
  ) {
    renderObject
      ..originRect = originRect
      ..progress = progress;
  }
}

class _RenderHeroFlight extends RenderProxyBox {
  _RenderHeroFlight({required Rect originRect, required double progress})
    : _originRect = originRect,
      _progress = progress;

  Rect _originRect;
  double _progress;

  set originRect(Rect value) {
    if (_originRect == value) return;
    _originRect = value;
    markNeedsPaint();
  }

  set progress(double value) {
    if (_progress == value) return;
    _progress = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    if (_progress >= 1.0 || size.isEmpty || _originRect.isEmpty) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final targetOrigin = localToGlobal(Offset.zero);
    final current = Rect.lerp(_originRect, targetOrigin & size, _progress)!;
    final sx = current.width / size.width;
    final sy = current.height / size.height;
    final dx = current.left - targetOrigin.dx;
    final dy = current.top - targetOrigin.dy;
    final transform = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(sx, sy, 1, 1);
    layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }
}

/// A thin track with a segment sliding along it. With animations disabled the
/// segment rests in the middle.
class LaunchProgressBar extends StatefulWidget {
  const LaunchProgressBar({super.key, this.runningOut = false});

  /// A few more passes, then the segment rests: an application's window can be
  /// there a while before it draws anything.
  final bool runningOut;

  @override
  State<LaunchProgressBar> createState() => _LaunchProgressBarState();
}

class _LaunchProgressBarState extends State<LaunchProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  var _runningOut = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LaunchProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.runningOut != widget.runningOut) _sync();
  }

  void _sync() {
    final launch = context.style.launch;
    final period = launch.progressPeriod;
    if (!context.motion.enabled) {
      _runningOut = false;
      _controller
        ..stop()
        ..value = .5;
    } else if (widget.runningOut) {
      if (_runningOut) return;
      _runningOut = true;
      _controller
        ..duration = period
        ..repeat(count: launch.progressRunOutPasses).whenComplete(() {
          if (mounted && !_controller.isAnimating) _controller.value = .5;
        });
    } else if (_runningOut ||
        !_controller.isAnimating ||
        _controller.duration != period) {
      _runningOut = false;
      _controller
        ..duration = period
        ..repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final launch = style.launch;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(launch.progressWidth, launch.progressHeight),
        painter: _ProgressPainter(
          position: _controller,
          curve: context.motion.smooth,
          segment: launch.progressSegment,
          track: launch.progressTrack,
          color: style.colors.accent,
        ),
      ),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter({
    required this.position,
    required this.curve,
    required this.segment,
    required this.track,
    required this.color,
  }) : super(repaint: position);

  /// 0: the segment is about to enter on the left; 1: it has left on the right.
  final Animation<double> position;
  final Curve curve;
  final double segment;
  final Color track;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ends = Radius.circular(size.height / 2);
    final bounds = RRect.fromRectAndRadius(Offset.zero & size, ends);
    canvas
      ..drawRRect(bounds, Paint()..color = track)
      ..clipRRect(bounds);
    final length = size.width * segment;
    final eased = curve.transform(position.value);
    final left = eased * (size.width + length) - length;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, 0, length, size.height),
        ends,
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) =>
      oldDelegate.curve != curve ||
      oldDelegate.segment != segment ||
      oldDelegate.track != track ||
      oldDelegate.color != color;
}
