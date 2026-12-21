// Keys of the quick menu: a Quick tab (brightness, volume) and a Performance
// tab (scope, HUD, FPS limit, profile, TDP, GPU, scaling), L / R to switch.
// Opened by the quick-menu key from the home and above a running
// application, where it never pauses it.

import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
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
    final pressed = Stopwatch()..start();
    final ctrl = lifecycle;
    // Read in parallel with the window opening; the last known values are
    // already in the notifier, so the first frame is not blank.
    Future<void>? loading;
    if (ctrl != null && ctrl.hasActive) {
      // Above a running application only; the Guide owns the other states.
      if (ctrl.guideState != GuideSessionState.closed) return;
      loading = ref.read(quickSettingsProvider.notifier).load();
      if (!await ctrl.openQuickMenu()) {
        Log.quickMenu.warning(
          'quick menu not opened (${pressed.elapsedMilliseconds} ms after the press)',
        );
        return;
      }
    }
    sfx(SoundEffect.menuOpen);
    modal.show(const QuickMenuState());
    Log.quickMenu.info(
      'quick menu displayed ${pressed.elapsedMilliseconds} ms after the press '
      '(over ${ctrl != null && ctrl.hasActive ? '"${ctrl.snapshot.applicationId}"' : 'home'})',
    );
    final game = ctrl != null && ctrl.hasActive ? ctrl.snapshot : null;
    await Future.wait([
      loading ?? ref.read(quickSettingsProvider.notifier).load(),
      ref.read(connectivityProvider.notifier).load(),
      ref
          .read(perfMenuProvider.notifier)
          .load(appId: game?.applicationId, appTitle: game?.title),
    ]);
    final settings = ref.read(quickSettingsProvider);
    final perf = ref.read(perfMenuProvider);
    final radios = ref.read(connectivityProvider);
    final current = ref.read(modalProvider);
    if (current is QuickMenuState &&
        !rowEnabled(current.selected, settings, perf, radios)) {
      modal.show(const QuickMenuState().moved(1, settings, perf, radios));
    }
  }

  Future<void> close() async {
    Log.quickMenu.info('quick menu close requested');
    sfx(SoundEffect.menuClose);
    modal.hide();
    await lifecycle?.closeQuickMenu();
  }

  void handle(NavKey key, QuickMenuState menu) {
    final settings = ref.read(quickSettingsProvider);
    final perf = ref.read(perfMenuProvider);
    final radios = ref.read(connectivityProvider);
    switch (key) {
      case NavKey.up:
        modal.show(menu.moved(-1, settings, perf, radios));
        sfx(SoundEffect.move);
      case NavKey.down:
        modal.show(menu.moved(1, settings, perf, radios));
        sfx(SoundEffect.move);
      case NavKey.l:
        _tab(menu, QuickTab.quick);
      case NavKey.r:
        _tab(menu, QuickTab.performance);
      case NavKey.a:
        if (menu.selected == QuickRow.scope) run(_reset());
        if (_isRadio(menu.selected)) run(_radio(menu.selected));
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

  void _tab(QuickMenuState menu, QuickTab target) {
    if (menu.tab == target) {
      sfx(SoundEffect.boundary);
      return;
    }
    final next = menu.withTab(
      target,
      ref.read(quickSettingsProvider),
      ref.read(perfMenuProvider),
      ref.read(connectivityProvider),
    );
    if (next == menu) {
      sfx(SoundEffect.boundary);
      return;
    }
    moveModal(next);
  }

  Future<void> _reset() async {
    if (!ref.read(perfMenuProvider).hasOverride) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.move);
    try {
      await ref.read(perfMenuProvider.notifier).resetGame();
      await ref.read(quickSettingsProvider.notifier).load();
    } on Object catch (error) {
      this.error(strings.labelled('Could not change the setting', error));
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
    final row = menu.selected;
    final perf = ref.read(perfMenuProvider.notifier);
    if (!rowEnabled(
      row,
      ref.read(quickSettingsProvider),
      ref.read(perfMenuProvider),
      ref.read(connectivityProvider),
    )) {
      sfx(SoundEffect.boundary);
      return;
    }
    if (_isRadio(row)) return _radio(row, on: direction > 0);
    sfx(SoundEffect.move);
    try {
      switch (row) {
        case QuickRow.scope:
          perf.toggleScope();
        case QuickRow.overlay ||
            QuickRow.fpsLimit ||
            QuickRow.scalingFilter ||
            QuickRow.sharpness:
          await perf.adjust(row, direction);
        case QuickRow.performance || QuickRow.tdp || QuickRow.gpuClock:
          await perf.prepare();
          final quick = ref.read(quickSettingsProvider.notifier);
          await quick.adjust(row, direction);
          final s = ref.read(quickSettingsProvider);
          switch (row) {
            case QuickRow.performance:
              await perf.record(PerfField.performanceProfile, s.profile);
            case QuickRow.tdp:
              await perf.record(PerfField.tdpWatts, s.tdp?.current);
            default:
              await perf.record(PerfField.gpuClockMhz, s.gpuClock?.target);
          }
        case QuickRow.wifi || QuickRow.bluetooth || QuickRow.airplane:
          break; // handled above
        case QuickRow.brightness || QuickRow.volume:
          await ref.read(quickSettingsProvider.notifier).adjust(row, direction);
      }
    } on QuickSettingsException catch (error) {
      _failed(error.message);
    } on DisplayPerfException catch (error) {
      _failed(error.message);
    } on PerfOverlayException catch (error) {
      _failed(error.message);
    }
  }

  static bool _isRadio(QuickRow row) =>
      row == QuickRow.wifi ||
      row == QuickRow.bluetooth ||
      row == QuickRow.airplane;

  /// A on a radio flips it; ← switches it off, → on.
  Future<void> _radio(QuickRow row, {bool? on}) async {
    if (!rowEnabled(
      row,
      ref.read(quickSettingsProvider),
      ref.read(perfMenuProvider),
      ref.read(connectivityProvider),
    )) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.move);
    try {
      await ref.read(connectivityProvider.notifier).set(row, on: on);
    } on ConnectivityException catch (error) {
      _failed(error.message);
    }
  }

  void _failed(String message) => error(
    strings.labelled('Could not change the setting', strings.text(message)),
  );
}
