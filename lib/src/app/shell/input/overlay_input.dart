// Keys of the Guide menu, over a paused or retained session.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';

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
      case NavKey.y:
        run(_openGameProfile());
      case NavKey.b:
        sfx(SoundEffect.menuClose);
        run(lifecycle?.returnToSession()); // reprise rapide
      default:
        sfx(SoundEffect.boundary);
    }
  }

  // The modals opened here leave the selection where it is, so closing one
  // comes back to the same row.
  void _confirm(OverlayChoice choice) {
    switch (choice) {
      case OverlayChoice.resume:
        sfx(SoundEffect.menuClose);
        run(lifecycle?.returnToSession());
      case OverlayChoice.home:
        sfx(SoundEffect.select);
        run(lifecycle?.retainSessionAtLauncher());
      case OverlayChoice.switchGame:
        final candidates = ref.read(switchCandidatesProvider);
        if (candidates.isEmpty) return sfx(SoundEffect.boundary);
        sfx(SoundEffect.menuOpen);
        modal.show(SwitchGameState(candidates));
      case OverlayChoice.gameProfile:
        run(_openGameProfile());
      case OverlayChoice.sleep:
        sfx(SoundEffect.select);
        run(sleep());
      case OverlayChoice.quit:
        sfx(SoundEffect.menuOpen);
        modal.show(const CloseGameState());
    }
  }

  /// The configuration page of the running game, which stays paused at the
  /// launcher meanwhile: B comes back to its tile.
  Future<void> _openGameProfile() async {
    final game = lifecycle?.active?.entry;
    if (game == null) return sfx(SoundEffect.boundary);
    sfx(SoundEffect.select);
    await lifecycle?.retainSessionAtLauncher();
    if (!ref.mounted) return;
    // The session may have ended, or the Guide kept it, in the meantime.
    if (lifecycle?.guideState != GuideSessionState.retained) return;
    _routes.openGameConfig(game: game);
  }
}
