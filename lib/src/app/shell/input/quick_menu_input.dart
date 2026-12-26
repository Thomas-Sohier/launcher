// Keys of the quick menu: one panel, up / down between lines, left / right to
// adjust (or to move along the tiles), Y to the game profile.
// Opened by the quick-menu key from the home and above a running
// application, where it never pauses it, or above the Guide menu.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/network/application/network_exception.dart';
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
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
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
    // Refresh open Quick Menu values after background perf mutations finish.
    final removeMutatedListener = ref
        .read(perfProfileApplierProvider)
        .addMutatedListener(_onPerfMutated);
    ref.onDispose(removeMutatedListener);
  }

  void _onPerfMutated() {
    if (!ref.mounted || ref.read(modalProvider) is! QuickMenuState) return;
    run(
      Future.wait([
        ref.read(quickSettingsProvider.notifier).load(),
        ref.read(perfMenuProvider.notifier).refreshLive(),
        ref.read(eppStateProvider.notifier).refresh(),
      ]),
    );
  }

  QuickMenuState? _last;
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
    final complete = ref.read(settingsProvider).quickMenuComplete;
    final target = overGuide || onProfile;
    final machine = ref.read(quickMachineProvider);
    final controlLines = quickControlsLines(machine);
    final lastSelected = _last?.selected;
    final initialControl =
        (lastSelected != null &&
            controlLines.any((line) => line.contains(lastSelected)))
        ? lastSelected
        : initialControlRow(machine);
    final initial = target
        ? QuickMenuState(
            tab: QuickMenuTab.performance,
            selected: QuickRow.performance,
            advancedOpen: complete,
            expandedGraphics: _last?.expandedGraphics ?? QuickSubMenu.mako,
            graphicsExpertsOpen: complete,
          )
        : QuickMenuState(
            selected: initialControl,
            advancedOpen: _last?.advancedOpen ?? complete,
            expandedGraphics: _last?.expandedGraphics ?? QuickSubMenu.mako,
            graphicsExpertsOpen: _last?.graphicsExpertsOpen ?? complete,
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
    ref.read(quickValuesReadProvider.notifier).markRead();
    final current = ref.read(modalProvider);
    if (current is! QuickMenuState) return;
    var next = current;
    final lines = _lines(next);
    if (!lines.any((line) => line.contains(next.selected))) {
      final profile = target ? _firstProfileRow(lines) : null;
      next = next.at(
        profile ?? (lines.isEmpty ? next.selected : lines.first.first),
      );
    }
    modal.show(next);
  }

  Set<QuickSubMenu> _subMenus() {
    final missing = ref.read(missingEnhancementsProvider);
    return {
      if (!missing.containsKey('mako')) QuickSubMenu.mako,
      if (!missing.containsKey('optiscaler')) QuickSubMenu.optiscaler,
    };
  }

  List<List<QuickItem>> _lines(QuickMenuState menu) => quickTabLines(
    menu,
    ref.read(quickMachineProvider),
    subMenus: _subMenus(),
  );

  QuickMenuTab _stepTab(QuickMenuTab tab, int delta) {
    const tabs = QuickMenuTab.values;
    return tabs[(tab.index + delta) % tabs.length];
  }

  /// Switches to [nextTab], placing selection on a valid row of that tab.
  void switchTab(QuickMenuTab nextTab) {
    final menu = ref.read(modalProvider);
    if (menu is! QuickMenuState || menu.tab == nextTab) return;
    _switchTab(menu, nextTab);
  }

  void _switchTab(
    QuickMenuState menu,
    QuickMenuTab nextTab, {
    bool preferProfile = false,
  }) {
    final next = resolveTabSelection(
      menu,
      nextTab,
      ref.read(quickMachineProvider),
      subMenus: _subMenus(),
      preferProfile: preferProfile,
    );
    modal.show(next);
    sfx(SoundEffect.section);
  }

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
    switch (key) {
      case NavKey.b || NavKey.quickMenu:
        run(close());
      case NavKey.l:
        _switchTab(menu, _stepTab(menu.tab, -1));
      case NavKey.r:
        _switchTab(menu, _stepTab(menu.tab, 1));
      default:
        _handleRows(key, menu);
    }
  }

  /// Keys of all three quick menu tabs: controls, graphics, and performance.
  void _handleRows(NavKey key, QuickMenuState menu) {
    final graphics = menu.tab == QuickMenuTab.graphics;
    switch (key) {
      case NavKey.up || NavKey.down:
        final delta = key == NavKey.up ? -1 : 1;
        _move(menu, menu.moved(delta, _lines(menu)));
      // A tab can have no row: the selection is then still the previous tab's.
      case NavKey.plus ||
              NavKey.minus ||
              NavKey.a ||
              NavKey.left ||
              NavKey.right
          when !_lines(menu).any((line) => line.contains(menu.selected)):
        sfx(SoundEffect.boundary);
      case NavKey.plus || NavKey.minus:
        _showHelp(menu);
      case NavKey.x:
        run(_reset());
      case NavKey.y:
        if (menu.tab == QuickMenuTab.performance) {
          final profile = _firstProfileRow(_lines(menu));
          _move(menu, menu.at(profile ?? menu.selected));
        } else {
          _switchTab(menu, QuickMenuTab.performance, preferProfile: true);
        }
      case NavKey.a:
        graphics ? _actOnGraphics(menu) : _press(menu);
      case NavKey.left || NavKey.right:
        final direction = key == NavKey.right ? 1 : -1;
        graphics ? _actOnGraphics(menu, direction) : _slide(menu, direction);
      default:
        break;
    }
  }

  void _showHelp(QuickMenuState menu) {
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
  }

  /// A in the controls tab.
  void _press(QuickMenuState menu) {
    switch (menu.selected) {
      case final QuickRow row when row.isTile:
        run(_toggle(row));
      case final item when isQuickToggleItem(item):
        run(_adjust(menu, 1));
      case QuickRow.volume:
        if (ref.read(quickSettingsProvider).volume == null) {
          sfx(SoundEffect.boundary);
        } else {
          sfx(SoundEffect.move);
          run(
            _write(
              () => ref.read(quickSettingsProvider.notifier).toggleVolumeMute(),
            ),
          );
        }
      case QuickRow.advanced:
        _advanced(menu, !menu.advancedOpen);
      default:
        break;
    }
  }

  /// Left / right in the controls tab.
  void _slide(QuickMenuState menu, int direction) {
    if (menu.selected.isTile) {
      _move(menu, menu.sideways(direction, _lines(menu)));
    } else if (menu.selected == QuickRow.advanced) {
      _advanced(menu, direction > 0);
    } else {
      run(_adjust(menu, direction));
    }
  }

  /// Graphics tab: a section header opens or closes (A flips it), any other
  /// row is adjusted. [direction] is null for A.
  void _actOnGraphics(QuickMenuState menu, [int? direction]) {
    final selected = menu.selected;
    if (selected is! QuickSectionToggle) {
      run(_adjust(menu, direction ?? 1));
      return;
    }
    final sub = selected.subMenu;
    final isOpen = sub == null
        ? menu.graphicsExpertsOpen
        : resolveExpandedGraphics(_subMenus(), menu.expandedGraphics) == sub;
    final open = direction == null ? !isOpen : direction > 0;
    if (sub == null) {
      _graphicsExperts(menu, open);
    } else {
      _graphicsEngine(menu, sub, open: open);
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

  void _graphicsEngine(
    QuickMenuState menu,
    QuickSubMenu sub, {
    required bool open,
  }) {
    final current = resolveExpandedGraphics(_subMenus(), menu.expandedGraphics);
    final isOpen = current == sub;
    if (isOpen == open) {
      sfx(SoundEffect.boundary);
      return;
    }
    modal.show(
      open
          ? menu.copyWith(expandedGraphics: sub)
          : menu.copyWith(clearExpandedGraphics: true),
    );
    sfx(SoundEffect.section);
  }

  void _graphicsExperts(QuickMenuState menu, bool open) {
    if (menu.graphicsExpertsOpen == open) {
      sfx(SoundEffect.boundary);
      return;
    }
    modal.show(menu.copyWith(graphicsExpertsOpen: open));
    sfx(SoundEffect.section);
  }

  /// A mode hit by a finger.
  void selectProfile(String id) {
    final menu = ref.read(modalProvider);
    if (menu is! QuickMenuState) return;
    final current = ref.read(quickSettingsProvider).profile;
    modal.show(
      menu.copyWith(tab: QuickMenuTab.performance).at(QuickRow.performance),
    );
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
      case QuickSectionToggle():
        return;
      case final QuickRow own:
        row = own;
    }
    if (!ref.read(quickMachineProvider).enabled(row)) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.move);
    await _write(() async {
      switch (row) {
        case QuickRow.audioOutput:
          await ref.read(audioRoutesProvider.notifier).step(direction);
        case QuickRow.wireGuard:
          await ref.read(wireGuardProvider.notifier).step(direction);
        case QuickRow.epp:
          await perf.serialize(() async {
            await perf.prepare();
            await ref.read(eppStateProvider.notifier).step(direction);
            final current = ref.read(eppStateProvider).current;
            if (current != null) {
              await perf.record(PerfField.epp, current);
            } else {
              ref.read(perfProfileApplierProvider).markTouched(PerfField.epp);
            }
          });
        case QuickRow.overlay ||
            QuickRow.fpsLimit ||
            QuickRow.scalingFilter ||
            QuickRow.sharpness:
          await perf.adjust(row, direction);
        case QuickRow.gyroMode:
          await ref
              .read(controllerProfileEditorProvider)
              .cycleGyroMode(ref.read(perfMenuProvider).appId, direction);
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
    } on NetworkException catch (error) {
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
