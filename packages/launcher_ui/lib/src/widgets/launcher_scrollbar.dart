// A scrollbar that obeys [LauncherMotion]: when animations are turned off,
// its fade duration is zero so scrolling never starts a ticker.

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

class LauncherScrollbar extends StatelessWidget {
  const LauncherScrollbar({super.key, required this.child, this.controller});

  final ScrollController? controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return RawScrollbar(
      controller: controller,
      fadeDuration: context.motion.slow,
      thumbColor: style.colors.scrollbarThumb,
      radius: Radius.circular(style.radii.sm),
      child: child,
    );
  }
}
