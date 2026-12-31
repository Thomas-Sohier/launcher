// Keys and touches of the quick menu: one panel, up / down between lines,
// left / right to adjust (or to move along the tiles), Y between the default
// profile and the one of the running game.
// Opened by the quick-menu key from the home and above a running
// application, where it never pauses it, or above the Guide menu.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:switch_launcher/src/app/game_tuner.dart';
import 'package:switch_launcher/src/app/shell/input/press_again.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_editor.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/key_injector_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/navigation/kept_place.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class QuickMenuInput extends ShellInput {
  QuickMenuInput(super.ref) {
    // Remembers where the player was, whoever closes the menu (in memory).
    ref.listen(modalProvider, (_, next) {
      if (next is QuickMenuState) {
        _last = next;
        if (next.selected != QuickRow.airplane) _airplane.disarm();
      } else {
        _airplane.disarm();
      }
    });
    // Refresh open Quick Menu values after background perf mutations finish.
    final removeMutatedListener = ref
        .read(perfProfileApplierProvider)
        .addMutatedListener(_onPerfMutated);
    ref
      ..onDispose(removeMutatedListener)
      ..onDispose(() => _slideTimer?.cancel());
  }

  void _onPerfMutated() {
    if (!ref.mounted || ref.read(modalProvider) is! QuickMenuState) return;
    run(
      _readings.read({
        MachineReading.levels,
        MachineReading.display,
        MachineReading.epp,
      }),
    );
  }

  MachineReadings get _readings => ref.read(machineReadingsProvider.notifier);

  QuickMenuState? _last;
  final _airplane = PressAgain();

  /// A sliding finger: shown at once, written once it rests this long.
  static const slideSettle = Duration(milliseconds: 120);
  Timer? _slideTimer;
  QuickLevel? _slide;

  /// The quick-menu key: opens, or closes when already up.
  void toggle() {
    if (ref.read(modalProvider) is QuickMenuState) {
      run(close());
      return;
    }
    if (ref.read(modalProvider) != null) return sfx(SoundEffect.boundary);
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
    final overRunningApp =
        !overGuide && !retained && ctrl != null && ctrl.hasActive;
    if (overRunningApp) {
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
    final keyboardCheck = overRunningApp
        ? ref.read(keyInjectorProvider).isAvailable()
        : null;
    final complete = ref.read(settingsProvider).quickMenuComplete;
    final target = overGuide || onProfile;
    final initial = target
        ? QuickMenuState(
            tab: QuickMenuTab.performance,
            selected: QuickRow.performance,
            advancedOpen: complete,
            expandedGraphics:
                _last?.expandedGraphics ?? QuickSubMenu.optiscaler,
            graphicsExpertsOpen: complete,
          )
        : withVisibleSelection(
            ref,
            QuickMenuState(
              // Nothing to come back to: any row that does something.
              selected: _last?.selected ?? QuickSectionToggle.graphicsExperts,
              advancedOpen: _last?.advancedOpen ?? complete,
              expandedGraphics:
                  _last?.expandedGraphics ?? QuickSubMenu.optiscaler,
              graphicsExpertsOpen: _last?.graphicsExpertsOpen ?? complete,
            ),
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
    await _readings.read(
      MachineReading.values.toSet(),
      started: {
        MachineReading.levels: ?loading,
        MachineReading.enhancements: scanning,
        MachineReading.display: ref
            .read(perfMenuProvider.notifier)
            .load(appId: game?.applicationId, appTitle: game?.title),
      },
    );
    final canKeyboard = keyboardCheck != null && await keyboardCheck;
    final current = ref.read(modalProvider);
    if (current is! QuickMenuState) return;
    final withKeyboard = canKeyboard
        ? current.copyWith(canOpenExternalKeyboard: true)
        : current;
    // The first row that does something is only known now, unless the player
    // already moved.
    final untouched = current == initial && !target && _last == initial;
    modal.show(
      withVisibleSelection(
        ref,
        untouched && !quickItemActs(ref, withKeyboard.selected)
            ? withKeyboard.at(QuickSectionToggle.graphicsExperts)
            : withKeyboard,
      ),
    );
  }

  List<List<QuickItem>> _lines(QuickMenuState menu) =>
      quickMenuLines(ref, menu);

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
    final next = withVisibleSelection(
      ref,
      menu.copyWith(tab: nextTab),
      preferProfile: preferProfile,
    );
    modal.show(next);
    sfx(SoundEffect.section);
  }

  Future<void> close() async {
    Log.quickMenu.info('quick menu close requested');
    _airplane.disarm();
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
          sfx(SoundEffect.boundary);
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
    switch (key) {
      case NavKey.up || NavKey.down:
        _moveLine(menu, key == NavKey.up ? -1 : 1);
      // The row just went away (the filter stopped sharpening, the GPU went
      // back to automatic): up and down find the next one.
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
        if (ref.read(perfMenuProvider).hasGame) {
          run(_switchScope());
        } else if (menu.tab == QuickMenuTab.performance) {
          _move(menu, menu.at(QuickRow.performance));
        } else {
          _switchTab(menu, QuickMenuTab.performance, preferProfile: true);
        }
      case NavKey.a:
        _press(menu);
      case NavKey.left || NavKey.right:
        _slideKey(menu, key == NavKey.right ? 1 : -1);
      default:
        sfx(SoundEffect.boundary);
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

  /// A: flips a tile, a switch or a section; a slider or a list has nothing to
  /// confirm and bumps, like a row that does nothing.
  void _press(QuickMenuState menu) {
    final item = menu.selected;
    if (!quickItemActs(ref, item)) {
      sfx(SoundEffect.boundary);
      return;
    }
    switch (item) {
      case QuickSectionToggle():
        _section(menu, item);
      case QuickRow.advanced:
        _advanced(menu, !menu.advancedOpen);
      case QuickRow.scope:
        run(_switchScope());
      case QuickRow.wireGuard:
        run(_toggleTunnel());
      case QuickRow.virtualKeyboard:
        _openVirtualKeyboard();
      case QuickRow.optimize:
        _optimize();
      case final QuickRow row when row.isTile || row.systemToggle != null:
        run(_toggle(row));
      case QuickRow.volume:
        sfx(SoundEffect.move);
        run(
          _write(
            () => ref.read(quickSettingsProvider.notifier).toggleVolumeMute(),
          ),
        );
      case QuickPin():
        run(_adjust(menu, 1));
      case _ when isQuickToggleItem(item):
        run(_adjust(menu, 1));
      case _ when menu.tab == QuickMenuTab.graphics:
        run(_adjust(menu, 1));
      default:
        sfx(SoundEffect.boundary);
    }
  }

  /// Left / right.
  void _slideKey(QuickMenuState menu, int direction) {
    final item = menu.selected;
    if (item.isTile) {
      _move(menu, menu.sideways(direction, _lines(menu)));
      return;
    }
    if (!quickItemActs(ref, item)) {
      sfx(SoundEffect.boundary);
      return;
    }
    switch (item) {
      case QuickSectionToggle():
        _section(menu, item, open: direction > 0);
      case QuickRow.advanced:
        _advanced(menu, direction > 0);
      case QuickRow.scope:
        final wanted = direction > 0 ? PerfScope.game : PerfScope.defaults;
        if (ref.read(perfMenuProvider).scope == wanted) {
          sfx(SoundEffect.boundary);
        } else {
          run(_switchScope());
        }
      case QuickRow.hdr:
        run(_toggle(QuickRow.hdr));
      case QuickRow.optimize || QuickRow.virtualKeyboard:
        sfx(SoundEffect.boundary);
      case QuickRow.gpuClock
          when direction < 0 && _gpuAtMinimum(ref.read(quickSettingsProvider)):
        // The switch above is what gives the clock back to the driver.
        sfx(SoundEffect.boundary);
      default:
        run(_adjust(menu, direction));
    }
  }

  static bool _gpuAtMinimum(QuickSettings s) =>
      s.gpuClock != null && !s.gpuClock!.stepped(-1).manual;

  /// Opens or closes a section of the Graphics tab; flips it without [open].
  void _section(QuickMenuState menu, QuickSectionToggle toggle, {bool? open}) {
    final sub = toggle.subMenu;
    final isOpen = sub == null
        ? menu.graphicsExpertsOpen
        : resolveExpandedGraphics(
                ref.read(quickSubMenusProvider),
                menu.expandedGraphics,
              ) ==
              sub;
    final next = open ?? !isOpen;
    if (next == isOpen) {
      sfx(SoundEffect.boundary);
      return;
    }
    modal.show(
      sub == null
          ? menu.copyWith(graphicsExpertsOpen: next)
          : next
          ? menu.copyWith(expandedGraphics: sub)
          : menu.copyWith(clearExpandedGraphics: true),
    );
    sfx(SoundEffect.section);
  }

  /// Between the default profile and the one of the running game: the settings
  /// in force change with it.
  Future<void> _switchScope() async {
    final perf = ref.read(perfMenuProvider);
    if (!perf.hasGame) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.section);
    final quick = ref.read(quickSettingsProvider.notifier);
    final epp = ref.read(eppStateProvider.notifier);
    await _write(() async {
      final refused = await ref
          .read(perfMenuProvider.notifier)
          .setScope(
            perf.scope == PerfScope.game ? PerfScope.defaults : PerfScope.game,
          );
      if (!ref.mounted) return;
      if (refused.isNotEmpty) {
        error(
          strings.labelled(
            'Could not change the setting',
            refused.map((f) => strings.text(perfFieldLabel(f))).join(', '),
          ),
        );
      }
      await Future.wait([quick.load(), epp.refresh()]);
    });
  }

  /// Hides the Quick Menu without releasing view 1 and opens the external
  /// virtual keyboard over the running app.
  void _openVirtualKeyboard() {
    _airplane.disarm();
    sfx(SoundEffect.select);
    modal.hide();
    final injector = ref.read(keyInjectorProvider);
    final ctrl = lifecycle;
    ref
        .read(textEntryProvider.notifier)
        .openExternal(
          title: strings.text('Virtual keyboard'),
          injector: injector,
          onClose: ctrl == null ? null : () => unawaited(ctrl.closeQuickMenu()),
        );
  }

  /// Starts the assistant on the game behind the menu, or stops it.
  void _optimize() {
    final id = ref.read(perfMenuProvider).appId;
    if (id == null) {
      sfx(SoundEffect.boundary);
      return;
    }
    sfx(SoundEffect.move);
    run(ref.read(gameTunerProvider.notifier).toggle(id));
  }

  /// A on WireGuard: cuts the tunnel that is up, else brings the first one up.
  Future<void> _toggleTunnel() async {
    final up = ref.read(wireGuardProvider).tunnels.indexWhere((t) => t.isUp);
    sfx(SoundEffect.move);
    // Position 0 of the list is "off", the tunnels follow.
    await _write(
      () => ref.read(wireGuardProvider.notifier).step(up < 0 ? 1 : -(up + 1)),
    );
  }

  final _column = KeptPlace();

  /// One line up or down, back to the column left through a shorter line.
  void _moveLine(QuickMenuState menu, int delta) {
    final lines = _lines(menu);
    final column = _column.of(
      menu,
      lines
          .firstWhere(
            (line) => line.contains(menu.selected),
            orElse: () => [menu.selected],
          )
          .indexOf(menu.selected),
    );
    final next = menu.moved(delta, lines, column: column);
    _move(menu, next);
    _column.keep(next, column);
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

  /// A value picked by a finger.
  void touch(QuickTouch target) {
    final menu = ref.read(modalProvider);
    if (menu is! QuickMenuState || menu.help != null) return;
    final item = target.item;
    if (!_lines(menu).any((line) => line.contains(item))) return;
    if (menu.selected != item) modal.show(menu.at(item));
    if (!quickItemActs(ref, item) || _pinBlocked(item)) {
      sfx(SoundEffect.boundary);
      return;
    }
    switch (target) {
      case QuickChoice(:final value):
        run(_choose(item, value));
      case QuickStep(:final direction):
        _slideKey(menu.at(item), direction);
      case QuickLevel():
        _slideTo(target);
    }
  }

  bool _pinBlocked(QuickItem item) =>
      item is QuickPin &&
      ref.read(quickPinObstacleProvider(item.option)).unwrapPrevious().value !=
          null;

  Future<void> _choose(QuickItem item, Object value) async {
    final perf = ref.read(perfMenuProvider.notifier);
    switch (item) {
      case QuickRow.scope:
        if (value != ref.read(perfMenuProvider).scope) await _switchScope();
      case QuickRow.performance:
        final current = ref.read(quickSettingsProvider).profile;
        if (current == null || current == value) return;
        sfx(SoundEffect.move);
        await _write(
          () => perf.serialize(() async {
            await perf.prepare();
            await ref
                .read(quickSettingsProvider.notifier)
                .selectProfile(value as String);
            await perf.record(PerfField.performanceProfile, value);
          }),
        );
      case final QuickRow row:
        sfx(SoundEffect.move);
        await _write(() => perf.select(row, value));
      case QuickPin(:final option):
        sfx(SoundEffect.move);
        await _write(() => perf.selectOption(option, value as String));
      case QuickSectionToggle():
        break;
    }
  }

  void _slideTo(QuickLevel level) {
    // Another slider was moving: write it now.
    if (_slide case final before? when before.item != level.item) {
      _commitSlide();
    }
    _slide = level;
    switch (level.item) {
      case QuickRow.sharpness:
        ref
            .read(perfMenuProvider.notifier)
            .previewSharpness(_sharpnessAt(level.fraction));
      case final QuickRow row:
        ref.read(quickSettingsProvider.notifier).preview(row, level.fraction);
      default:
        break;
    }
    _slideTimer?.cancel();
    _slideTimer = Timer(slideSettle, _commitSlide);
  }

  static int _sharpnessAt(double fraction) =>
      (fraction * DisplayPerfPort.maxSharpness).round();

  void _commitSlide() {
    _slideTimer?.cancel();
    _slideTimer = null;
    final level = _slide;
    _slide = null;
    if (level == null) return;
    final perf = ref.read(perfMenuProvider.notifier);
    final quick = ref.read(quickSettingsProvider.notifier);
    run(
      _write(() async {
        switch (level.item) {
          case QuickRow.sharpness:
            await perf.commitSharpness(_sharpnessAt(level.fraction));
          case final QuickRow row
              when row == QuickRow.brightness || row == QuickRow.volume:
            await quick.commit(row, level.fraction);
          case final QuickRow row:
            await perf.serialize(() async {
              await perf.prepare();
              await quick.commit(row, level.fraction);
              await _recordPower(row);
            });
          case QuickPin(:final option):
            await perf.selectOption(
              option,
              quickPinChoiceAt(option, level.fraction),
            );
          case QuickSectionToggle():
            break;
        }
      }),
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
      case final QuickPin pin:
        final option = pin.option;
        if (_pinBlocked(pin)) {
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
            QuickRow.refreshRate ||
            QuickRow.halfRateShading ||
            QuickRow.scalingFilter ||
            QuickRow.sharpness:
          await perf.adjust(row, direction);
        case QuickRow.gyroMode:
          await ref
              .read(controllerProfileEditorProvider)
              .cycleGyroMode(ref.read(perfMenuProvider).targetAppId, direction);
        case QuickRow.performance ||
            QuickRow.tdp ||
            QuickRow.gpuManual ||
            QuickRow.gpuClock ||
            QuickRow.cpuBoost ||
            QuickRow.smt ||
            QuickRow.cpuCores:
          await perf.serialize(() => _adjustPower(row, direction));
        case QuickRow.wifi ||
            QuickRow.bluetooth ||
            QuickRow.airplane ||
            QuickRow.nightLight ||
            QuickRow.microphone ||
            QuickRow.touchpad ||
            QuickRow.gyroscope ||
            QuickRow.hdr ||
            QuickRow.scope ||
            QuickRow.optimize ||
            QuickRow.virtualKeyboard ||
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
    } on SystemToggleException catch (error) {
      _failed(error.message);
    } on ConnectivityException catch (error) {
      _failed(error.message);
    } on PadSensorsException catch (error) {
      _failed(error.message);
    }
  }

  /// Profile, TDP and GPU clock: written through the quick settings, recorded
  /// in the performance profile.
  Future<void> _adjustPower(QuickRow row, int direction) async {
    final perf = ref.read(perfMenuProvider.notifier);
    await perf.prepare();
    await ref.read(quickSettingsProvider.notifier).adjust(row, direction);
    await _recordPower(row);
  }

  Future<void> _recordPower(QuickRow row) async {
    final perf = ref.read(perfMenuProvider.notifier);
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
      if (!_airplane.press(ref.read(monotonicClockProvider)())) {
        sfx(SoundEffect.move);
        say('Press A again to enable Airplane mode (turns off Bluetooth)');
        return;
      }
    }
    sfx(SoundEffect.move);
    await _write(() async {
      if (row.systemToggle case final toggle?) {
        await ref.read(systemTogglesProvider.notifier).flip(toggle);
      } else if (row.sensor case final sensor?) {
        await ref.read(padSensorsProvider.notifier).toggle(sensor);
      } else {
        await ref.read(connectivityProvider.notifier).set(row);
      }
    });
  }

  void _failed(String message) => error(
    strings.labelled('Could not change the setting', strings.text(message)),
  );
}
