// Keys of the Guide menu, over a paused or retained session.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';

class OverlayInput extends ShellInput {
  OverlayInput(super.ref, this._routes);

  final ShellRoutes _routes;

  void handle(NavKey key, OverlayChoice choice) {
    final overlay = ref.read(overlayProvider.notifier);
    switch (key) {
      case NavKey.up:
        overlay.move(-1);
        sfx(SoundEffect.move);
      case NavKey.down:
        overlay.move(1);
        sfx(SoundEffect.move);
      case NavKey.a:
        _confirm(choice);
      case NavKey.b:
        sfx(SoundEffect.menuClose);
        run(lifecycle?.returnToSession()); // reprise rapide
      default:
        break;
    }
  }

  void _confirm(OverlayChoice choice) {
    switch (choice) {
      case OverlayChoice.resume:
        sfx(SoundEffect.menuClose);
        run(lifecycle?.returnToSession());
      case OverlayChoice.power:
        // The same modal as the dock's Power button, drawn above the Guide
        // surface. The Guide keeps `power` as its selection, so B closes the
        // modal and comes back to the exact same row.
        sfx(SoundEffect.menuOpen);
        modal.show(const PowerMenuState());
      case OverlayChoice.home:
        sfx(SoundEffect.select);
        run(lifecycle?.retainSessionAtLauncher());
      case OverlayChoice.quit:
        sfx(SoundEffect.select);
        run(lifecycle?.closeActive());
      case OverlayChoice.settings:
        sfx(SoundEffect.select);
        _routes.openSettings(fromGuide: true);
    }
  }
}
