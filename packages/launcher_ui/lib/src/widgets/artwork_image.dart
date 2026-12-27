// An image, decoded at the displayed size, with a fallback when there is
// none or the file is missing (no existsSync(): the framework reports a missing
// file through errorBuilder).

import 'package:material_ui/material_ui.dart';

class ArtworkImage extends StatelessWidget {
  const ArtworkImage({
    super.key,
    required this.image,
    required this.fallback,
    this.width,
    this.height,
    this.borderRadius,
    this.overlay,
    this.fit = BoxFit.cover,
  });

  /// What to decode; null shows [fallback].
  final ImageProvider? image;

  /// Displayed width: the image is decoded at this size (full size when null).
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final Widget fallback;

  /// Drawn over the picture, never over [fallback].
  final Widget? overlay;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    if (image == null) return _clip(fallback);
    final width = this.width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return _clip(
      Image(
        image: ResizeImage.resizeIfNeeded(
          width == null ? null : (width * dpr).round(),
          null,
          image,
        ),
        fit: fit,
        width: height == null ? null : width,
        height: height,
        frameBuilder: switch (overlay) {
          null => null,
          final overlay => (_, child, _, _) => Stack(
            fit: StackFit.passthrough,
            children: [
              child,
              Positioned.fill(child: overlay),
            ],
          ),
        },
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }

  Widget _clip(Widget child) => borderRadius == null
      ? child
      : ClipRRect(borderRadius: borderRadius!, child: child);
}
