// Keys of the quick menu (brightness, volume, performance profile, TDP).
// Opened by the quick-menu key from the home and above a running
// application, where it never pauses it.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

class QuickMenuInput extends ShellInput {
  QuickMenuInput(super.ref);

  /// The quick-menu key: opens, or closes when already up.
  void toggle() {
    if (ref.read(modalProvider) is QuickMenuState) {
      run(close());
      return;
    }
    if (ref.read(modalProvider) != null) return;
    run(_open());
  }

  Future<void> _open() async {
    final ctrl = lifecycle;
    // Read in parallel with the window opening; the last known values are
    // already in the notifier, so the first frame is not blank.
    Future<void>? loading;
    if (ctrl != null && ctrl.hasActive) {
      // Above a running application only; the Guide owns the other states.
      if (ctrl.guideState != GuideSessionState.closed) return;
      loading = ref.read(quickSettingsProvider.notifier).load();
      if (!await ctrl.openQuickMenu()) return;
    }
    sfx(SoundEffect.menuOpen);
    modal.show(const QuickMenuState());
    await (loading ?? ref.read(quickSettingsProvider.notifier).load());
    final settings = ref.read(quickSettingsProvider);
    final current = ref.read(modalProvider);
    if (current is QuickMenuState && !rowEnabled(current.selected, settings)) {
      modal.show(const QuickMenuState().moved(1, settings));
    }
  }

  Future<void> close() async {
    sfx(SoundEffect.menuClose);
    modal.hide();
    await lifecycle?.closeQuickMenu();
  }

  void handle(NavKey key, QuickMenuState menu) {
    final settings = ref.read(quickSettingsProvider);
    switch (key) {
      case NavKey.up:
        modal.show(menu.moved(-1, settings));
        sfx(SoundEffect.move);
      case NavKey.down:
        modal.show(menu.moved(1, settings));
        sfx(SoundEffect.move);
      case NavKey.left:
        run(_adjust(menu, -1));
      case NavKey.right:
        run(_adjust(menu, 1));
      case NavKey.b:
      case NavKey.quickMenu:
        run(close());
      default:
        break;
    }
  }

  /// Hardware volume key, from any screen.
  void stepVolume(int direction) => run(_stepVolume(direction));

  Future<void> _stepVolume(int direction) async {
    try {
      await ref.read(quickSettingsProvider.notifier).stepVolume(direction);
    } on QuickSettingsException catch (error) {
      this.error(
        strings.labelled(
          'Could not change the setting',
          strings.text(error.message),
        ),
      );
    }
  }

  Future<void> _adjust(QuickMenuState menu, int direction) async {
    if (!rowEnabled(menu.selected, ref.read(quickSettingsProvider))) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.move);
    try {
      await ref
          .read(quickSettingsProvider.notifier)
          .adjust(menu.selected, direction);
    } on QuickSettingsException catch (error) {
      this.error(
        strings.labelled(
          'Could not change the setting',
          strings.text(error.message),
        ),
      );
    }
  }
}
