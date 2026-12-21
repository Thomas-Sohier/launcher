// Whether anything of the launcher's interface can be seen.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

/// True while an application owns the screen and no quick menu is drawn above
/// it: what only feeds the launcher's interface can stop.
final launcherUiHiddenProvider = Provider<bool>(
  (ref) =>
      ref.watch(applicationOnScreenProvider) &&
      ref.watch(modalProvider) is! QuickMenuState,
);
