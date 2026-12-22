// An image file, decoded at the displayed size, with a fallback when there is
// none or the file is missing (no existsSync(): the framework reports a missing
// file through errorBuilder).

import 'dart:io';

import 'package:material_ui/material_ui.dart';

class ArtworkImage extends StatelessWidget {
  const ArtworkImage({
    super.key,
    required this.path,
    required this.fallback,
    this.width,
    this.height,
    this.borderRadius,
    this.fit = BoxFit.cover,
  });

  /// Resolved file path; null shows [fallback].
  final String? path;

  /// Displayed width: the image is decoded at this size (full size when null).
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final Widget fallback;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final path = this.path;
    if (path == null) return _clip(fallback);
    final width = this.width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return _clip(
      Image.file(
        File(path),
        fit: fit,
        width: height == null ? null : width,
        height: height,
        cacheWidth: width == null ? null : (width * dpr).round(),
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }

  Widget _clip(Widget child) => borderRadius == null
      ? child
      : ClipRRect(borderRadius: borderRadius!, child: child);
}
