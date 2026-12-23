// Keys of the quick menu: one panel, up / down between lines, left / right to
// adjust (or to move along the tiles), Y to the game profile.
// Opened by the quick-menu key from the home and above a running
// application, where it never pauses it, or above the Guide menu.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/epp_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class QuickMenuInput extends ShellInput {
  QuickMenuInput(super.ref) {
    // Remembers where the player was, whoever closes the menu (in memory).
    ref.listen(modalProvider, (_, next) {
      if (next is QuickMenuState) {
        _last = next;
        if (next.selected != QuickRow.airplane) _airplaneArmedAt = null;
      } else {
        _airplaneArmedAt = null;
      }
    });
  }

  QuickMenuState? _last;
  var _loaded = false;
  Duration? _airplaneArmedAt;
  static const _airplaneConfirmWindow = Duration(seconds: 4);

  /// The quick-menu key: opens, or closes when already up.
  void toggle() {
    if (ref.read(modalProvider) is QuickMenuState) {
      run(close());
      return;
    }
    if (ref.read(modalProvider) != null) return;
    run(_open());
  }

  /// Opens on the profile section, as asked during the launch of a game.
  void openOnProfile() {
    if (ref.read(modalProvider) is QuickMenuState) modal.hide();
    if (ref.read(modalProvider) != null) return;
    run(_open(onProfile: true));
  }

  Future<void> _open({bool onProfile = false}) async {
    final pressed = Stopwatch()..start();
    // One may have been installed since.
    final scanning = ref.read(missingEnhancementsProvider.notifier).refresh();
    final ctrl = lifecycle;
    // Read in parallel with the window opening; the last known values are
    // already in the notifier, so the first frame is not blank.
    Future<void>? loading;
    // Above the Guide menu the input is already isolated and the window shown:
    // only the modal goes up, on the game profile.
    final overGuide = ref.read(overlayProvider) != null;
    // A retained session leaves the home in charge, under the default profile.
    final retained =
        !overGuide && ctrl?.guideState == GuideSessionState.retained;
    if (!overGuide && !retained && ctrl != null && ctrl.hasActive) {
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
    final target = overGuide || onProfile;
    final initial = target
        ? QuickMenuState(selected: QuickRow.performance, loaded: _loaded)
        : QuickMenuState(
            selected: _last?.selected ?? QuickRow.brightness,
            advancedOpen: _last?.advancedOpen ?? false,
            loaded: _loaded,
          );
    final game = !retained && ctrl != null && ctrl.hasActive
        ? ctrl.snapshot
        : null;
    sfx(SoundEffect.menuOpen);
    modal.show(initial);
    Log.quickMenu.info(
      'quick menu displayed ${pressed.elapsedMilliseconds} ms after the press '
      '(over ${game != null ? '"${game.applicationId}"' : 'home'})',
    );
    await Future.wait([
      loading ?? ref.read(quickSettingsProvider.notifier).load(),
      scanning,
      ref.read(connectivityProvider.notifier).load(),
      ref.read(padSensorsProvider.notifier).load(),
      ref.read(audioRoutesProvider.notifier).refresh(),
      ref.read(eppStateProvider.notifier).refresh(),
      ref
          .read(perfMenuProvider.notifier)
          .load(appId: game?.applicationId, appTitle: game?.title),
    ]);
    _loaded = true;
    final current = ref.read(modalProvider);
    if (current is! QuickMenuState) return;
    var next = current.copyWith(loaded: true);
    final lines = _lines(next);
    if (!lines.any((line) => line.contains(next.selected))) {
      final profile = target ? _firstProfileRow(lines) : null;
      next = next.at(
        profile ?? (lines.isEmpty ? next.selected : lines.first.first),
      );
    }
    modal.show(next);
  }

  List<List<QuickItem>> _lines(QuickMenuState menu) => quickLines(
    ref.read(quickSettingsProvider),
    ref.read(perfMenuProvider),
    ref.read(connectivityProvider),
    sensors: ref.read(padSensorsProvider),
    audioRoutes: ref.read(audioRoutesProvider),
    epp: ref.read(eppStateProvider),
    pins: ref.read(quickPinsProvider),
    advancedOpen: menu.advancedOpen,
  );

  static QuickItem? _firstProfileRow(List<List<QuickItem>> lines) =>
      lines.where((line) => line.first.inProfile).firstOrNull?.first;

  Future<void> close() async {
    Log.quickMenu.info('quick menu close requested');
    _airplaneArmedAt = null;
    sfx(SoundEffect.menuClose);
    modal.hide();
    await lifecycle?.closeQuickMenu();
  }

  void handle(NavKey key, QuickMenuState menu) {
    if (menu.help != null) {
      switch (key) {
        case NavKey.a || NavKey.b || NavKey.plus || NavKey.minus:
          sfx(SoundEffect.menuClose);
          modal.show(menu.copyWith(clearHelp: true));
        case NavKey.quickMenu:
          run(close());
        default:
          break;
      }
      return;
    }
    if (menu.tab == QuickMenuTab.performance) {
      switch (key) {
        case NavKey.l || NavKey.r:
          modal.show(menu.copyWith(tab: QuickMenuTab.controls));
          sfx(SoundEffect.section);
        case NavKey.b:
        case NavKey.quickMenu:
          run(close());
        default:
          break;
      }
      return;
    }
    final lines = _lines(menu);
    switch (key) {
      case NavKey.up:
        _move(menu, menu.moved(-1, lines));
      case NavKey.down:
        _move(menu, menu.moved(1, lines));
      case NavKey.plus || NavKey.minus:
        final help = quickRowHelp(
          menu.selected,
          ref.read(missingEnhancementsProvider),
        );
        if (help == null) {
          sfx(SoundEffect.boundary);
        } else {
          sfx(SoundEffect.menuOpen);
          modal.show(menu.copyWith(help: help));
        }
      case NavKey.y:
        _move(menu, menu.at(_firstProfileRow(lines) ?? menu.selected));
      case NavKey.l || NavKey.r:
        modal.show(menu.copyWith(tab: QuickMenuTab.performance));
        sfx(SoundEffect.section);
      case NavKey.a:
        if (menu.selected case final QuickRow row when row.isTile) {
          run(_toggle(row));
        } else if (menu.selected == QuickRow.cpuBoost ||
            menu.selected == QuickRow.smt) {
          run(_adjust(menu, 1));
        }
        if (menu.selected == QuickRow.advanced) {
          _advanced(menu, !menu.advancedOpen);
        }
      case NavKey.x:
        run(_reset());
      case NavKey.left || NavKey.right:
        final direction = key == NavKey.right ? 1 : -1;
        if (menu.selected.isTile) {
          _move(menu, menu.sideways(direction, lines));
        } else if (menu.selected == QuickRow.advanced) {
          _advanced(menu, direction > 0);
        } else {
          run(_adjust(menu, direction));
        }
      case NavKey.b:
      case NavKey.quickMenu:
        run(close());
      default:
        break;
    }
  }

  void _move(QuickMenuState from, QuickMenuState to) {
    if (from == to) {
      sfx(SoundEffect.boundary);
      return;
    }
    moveModal(to);
  }

  void _advanced(QuickMenuState menu, bool open) {
    if (menu.advancedOpen == open) {
      sfx(SoundEffect.boundary);
      return;
    }
    modal.show(menu.copyWith(advancedOpen: open));
    sfx(SoundEffect.section);
  }

  /// A mode hit by a finger.
  void selectProfile(String id) {
    final menu = ref.read(modalProvider);
    if (menu is! QuickMenuState) return;
    final current = ref.read(quickSettingsProvider).profile;
    modal.show(menu.at(QuickRow.performance));
    if (current == null || current == id) return;
    sfx(SoundEffect.move);
    run(
      _write(
        () => ref.read(perfMenuProvider.notifier).serialize(() async {
          final perf = ref.read(perfMenuProvider.notifier);
          await perf.prepare();
          await ref.read(quickSettingsProvider.notifier).selectProfile(id);
          await perf.record(PerfField.performanceProfile, id);
        }),
      ),
    );
  }

  Future<void> _reset() async {
    if (!ref.read(perfMenuProvider).hasOverride) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.move);
    final perf = ref.read(perfMenuProvider.notifier);
    final quick = ref.read(quickSettingsProvider.notifier);
    try {
      await perf.resetGame();
      await quick.load();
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
    final perf = ref.read(perfMenuProvider.notifier);
    final QuickRow row;
    switch (menu.selected) {
      case QuickPin(:final option):
        final obstacle = ref.read(quickPinObstacleProvider(option));
        if (obstacle.unwrapPrevious().value != null) {
          sfx(SoundEffect.boundary);
          return;
        }
        sfx(SoundEffect.move);
        return _write(() => perf.adjustOption(option, direction));
      case final QuickRow own:
        row = own;
    }
    if (!rowEnabled(
      row,
      ref.read(quickSettingsProvider),
      ref.read(perfMenuProvider),
      ref.read(connectivityProvider),
      ref.read(padSensorsProvider),
      ref.read(audioRoutesProvider),
      ref.read(eppStateProvider),
    )) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.move);
    await _write(() async {
      switch (row) {
        case QuickRow.audioOutput:
          await ref.read(audioRoutesProvider.notifier).step(direction);
        case QuickRow.epp:
          await perf.serialize(() async {
            await perf.prepare();
            await ref.read(eppStateProvider.notifier).step(direction);
            final current = ref.read(eppStateProvider).current;
            if (current != null) {
              await perf.record(PerfField.epp, current);
            }
            ref.read(perfProfileApplierProvider).markTouched(PerfField.epp);
          });
        case QuickRow.overlay ||
            QuickRow.fpsLimit ||
            QuickRow.scalingFilter ||
            QuickRow.sharpness:
          await perf.adjust(row, direction);
        case QuickRow.performance ||
            QuickRow.tdp ||
            QuickRow.gpuClock ||
            QuickRow.cpuBoost ||
            QuickRow.smt ||
            QuickRow.cpuCores:
          await perf.serialize(() => _adjustPower(row, direction));
        case QuickRow.wifi ||
            QuickRow.bluetooth ||
            QuickRow.airplane ||
            QuickRow.touchpad ||
            QuickRow.gyroscope ||
            QuickRow.advanced:
          break; // never adjusted
        case QuickRow.brightness || QuickRow.volume:
          await ref.read(quickSettingsProvider.notifier).adjust(row, direction);
      }
    });
  }

  /// Runs a write, a refusal becoming a toast.
  Future<void> _write(Future<void> Function() job) async {
    try {
      await job();
    } on QuickSettingsException catch (error) {
      _failed(error.message);
    } on DisplayPerfException catch (error) {
      _failed(error.message);
    } on PerfOverlayException catch (error) {
      _failed(error.message);
    } on EnhancementException catch (error) {
      _failed(error.message);
    } on AudioRouteException catch (error) {
      _failed(error.message);
    } on EppException catch (error) {
      _failed(error.message);
    }
  }

  /// Profile, TDP and GPU clock: written through the quick settings, recorded
  /// in the performance profile.
  Future<void> _adjustPower(QuickRow row, int direction) async {
    final perf = ref.read(perfMenuProvider.notifier);
    await perf.prepare();
    await ref.read(quickSettingsProvider.notifier).adjust(row, direction);
    final s = ref.read(quickSettingsProvider);
    switch (row) {
      case QuickRow.performance:
        await perf.record(PerfField.performanceProfile, s.profile);
      case QuickRow.tdp:
        // Adjusting the TDP may have switched to the custom profile.
        await perf.record(PerfField.performanceProfile, s.profile);
        await perf.record(PerfField.tdpWatts, s.tdp?.current);
      case QuickRow.cpuBoost:
        await perf.record(PerfField.cpuBoost, s.cpuBoost);
      case QuickRow.smt:
        await perf.record(PerfField.smtEnabled, s.smtEnabled);
      case QuickRow.cpuCores:
        await perf.record(PerfField.cpuCores, s.cpuCores?.current);
      default:
        await perf.record(PerfField.gpuClockMhz, s.gpuClock?.target);
    }
  }

  /// A on a tile flips it.
  Future<void> _toggle(QuickRow row) async {
    if (row == QuickRow.airplane &&
        ref.read(connectivityProvider).airplane == false) {
      final now = ref.read(monotonicClockProvider)();
      final armedAt = _airplaneArmedAt;
      if (armedAt == null || now - armedAt >= _airplaneConfirmWindow) {
        _airplaneArmedAt = now;
        sfx(SoundEffect.move);
        say('Press A again to enable Airplane mode (turns off Bluetooth)');
        return;
      }
      _airplaneArmedAt = null;
    }
    sfx(SoundEffect.move);
    try {
      if (row.sensor case final sensor?) {
        await ref.read(padSensorsProvider.notifier).toggle(sensor);
      } else {
        await ref.read(connectivityProvider.notifier).set(row);
      }
    } on ConnectivityException catch (error) {
      _failed(error.message);
    } on PadSensorsException catch (error) {
      _failed(error.message);
    }
  }

  void _failed(String message) => error(
    strings.labelled('Could not change the setting', strings.text(message)),
  );
}
