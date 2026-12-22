// The `animations` setting, as the one switch every animation obeys:
// `MediaQuery.disableAnimations`, read through `context.motion`. Mounted at
// the root of each view (main window and Guide window).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

class MotionGate extends ConsumerWidget {
  const MotionGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animations = ref.watch(settingsProvider.select((s) => s.animations));
    final data = MediaQuery.of(context);
    // Always the same tree, so flipping the setting remounts nothing. The
    // system's own accessibility flag still wins.
    return MediaQuery(
      data: data.copyWith(
        disableAnimations: data.disableAnimations || !animations,
      ),
      child: child,
    );
  }
}
