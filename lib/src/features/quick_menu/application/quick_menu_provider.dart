import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_writer.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';

/// The menu, or null while it is closed.
final quickMenuStateProvider = modalSliceProvider<QuickMenuState>();

/// Initial visible row when opening on Tab 1 (`QuickMenuTab.controls`),
/// falling back to [QuickRow.brightness] before hardware values load.
QuickItem initialControlRow(QuickMachine machine) {
  final lines = quickControlsLines(machine);
  return lines.isEmpty ? QuickRow.brightness : lines.first.first;
}

/// Switches [menu] to [nextTab] and clamps selection to a visible row of the
/// destination tab so focus is never left on a hidden row.
QuickMenuState resolveTabSelection(
  QuickMenuState menu,
  QuickMenuTab nextTab,
  QuickMachine machine, {
  required Set<QuickSubMenu> subMenus,
  bool preferProfile = false,
}) {
  final nextMenu = menu.copyWith(tab: nextTab);
  final nextLines = quickTabLines(nextMenu, machine, subMenus: subMenus);
  final target = preferProfile
      ? (nextLines.where((line) => line.first.inProfile).firstOrNull?.first ??
            nextMenu.clampedTo(nextLines))
      : nextMenu.clampedTo(nextLines);
  return nextMenu.at(target);
}

/// Highlighted row, or null while the menu is closed.
final quickMenuProvider = Provider<QuickItem?>(
  (ref) => ref.watch(quickMenuStateProvider)?.selected,
);

/// What the machine can do now: the one place gathering it, for the panel and
/// for the keys.
final quickMachineProvider = Provider.autoDispose(
  (ref) => QuickMachine(
    settings: ref.watch(quickSettingsProvider),
    perf: ref.watch(perfMenuProvider),
    radios: ref.watch(connectivityProvider),
    sensors: ref.watch(padSensorsProvider),
    audioRoutes: ref.watch(audioRoutesProvider),
    epp: ref.watch(eppStateProvider),
    controllerProfileSupported: ref
        .watch(controllerProfilePortProvider)
        .isSupported,
    wireGuard: ref.watch(wireGuardProvider),
  ),
);

/// Whether the values have been read once: before that, nothing is declared
/// unavailable.
final quickValuesReadProvider = NotifierProvider<QuickValuesRead, bool>(
  QuickValuesRead.new,
);

class QuickValuesRead extends Notifier<bool> {
  @override
  bool build() => false;

  void markRead() => state = true;
}

final quickSettingsProvider =
    NotifierProvider<QuickSettingsNotifier, QuickSettings>(
      QuickSettingsNotifier.new,
    );

/// Values shown by the menu, read when it opens and updated optimistically as
/// the player adjusts them. A failed write is re-read and rethrown.
class QuickSettingsNotifier extends Notifier<QuickSettings> {
  static const step = 0.05;

  @override
  QuickSettings build() => QuickSettings.unavailable;

  QuickSettingsPort get _port => ref.read(quickSettingsPortProvider);

  /// One step, kept on the 1 % grid so repeated presses do not drift.
  static double _step(double? from, int direction) =>
      (((from ?? 0) + direction * step).clamp(0.0, 1.0) * 100).round() / 100;

  Future<void> load() async {
    if (!ref.mounted) return;
    // Never show the dimmed level of an idle screen as the player's setting.
    final restoring = ref.read(screenBlankerProvider).restoring;
    if (restoring != null) await restoring;
    if (!ref.mounted) return;
    try {
      final read = await _port.read();
      if (!ref.mounted) return;
      state = read;
    } on Object catch (e) {
      Log.quickMenu.warning('quick settings unreadable', e);
      if (!ref.mounted) return;
      state = QuickSettings.unavailable;
    }
  }

  /// Hardware volume key: reads the current level first when the menu has not
  /// loaded it. Throws [QuickSettingsException].
  Future<void> stepVolume(int direction) async {
    if (state.volume == null) await load();
    if (!ref.mounted || state.volume == null) return;
    await adjust(QuickRow.volume, direction);
  }

  /// The indicator at the top left; not while the quick menu, which already
  /// shows the level, is open.
  void _showLevel(LevelKind kind, double value) {
    if (ref.read(modalProvider) is QuickMenuState) return;
    ref.read(levelOsdProvider.notifier).show(kind, value);
  }

  /// Switches to the custom profile, the only one exposing the TDP, and waits
  /// for it. Null when the console has no such profile. Throws
  /// [QuickSettingsException], the previous profile put back.
  Future<TdpRange?> _enableTdp(QuickSettings s) async {
    if (!s.profiles.contains(customProfile)) return null;
    final tdp = await enableCustomTdp(
      _port,
      ref.read(quickDelayProvider),
      previousProfile: s.profile,
    );
    await load();
    if (tdp == null) {
      throw const QuickSettingsException(
        QuickSetting.tdp,
        QuickSettingsNotifier.tdpMissing,
      );
    }
    return tdp;
  }

  static const tdpMissing = 'The power limit control did not appear';

  /// Switches to the performance profile [id] (a segment hit by a finger).
  /// Throws [QuickSettingsException].
  Future<void> selectProfile(String id) async {
    try {
      state = state.copyWith(profile: id);
      await _port.setPerformanceProfile(id);
      await load();
    } on QuickSettingsException {
      await load();
      rethrow;
    }
  }

  /// Toggles the mute state of the default audio output. Throws
  /// [QuickSettingsException].
  Future<void> toggleVolumeMute() async {
    final s = state;
    if (s.volume == null) return;
    final next = !s.volumeMuted;
    state = s.copyWith(volumeMuted: next);
    try {
      await _port.setVolumeMuted(muted: next);
      _showLevel(LevelKind.volume, next ? 0 : s.volume!);
    } on QuickSettingsException catch (e) {
      Log.quickMenu.warning('toggleVolumeMute ($next) failed', e);
      await load();
      if (ref.mounted && state.volume != null) {
        _showLevel(LevelKind.volume, state.volumeMuted ? 0 : state.volume!);
      }
      rethrow;
    }
  }

  /// Moves [row] by [direction] (-1 / +1). Throws [QuickSettingsException].
  Future<void> adjust(QuickRow row, int direction) async {
    // The idle restoration must not overwrite this change.
    final restoring = row == QuickRow.brightness
        ? ref.read(screenBlankerProvider).restoring
        : null;
    if (restoring != null) await restoring;
    if (!ref.mounted) return;
    final port = _port;
    final s = state;
    Log.quickMenu.fine('adjust ${row.name} ($direction)');
    try {
      switch (row) {
        case QuickRow.brightness:
          final v = _step(s.brightness, direction);
          final keeper = ref.read(quickLevelsKeeperProvider)
            ..markBrightnessTouched();
          state = s.copyWith(brightness: v);
          await port.setBrightness(v);
          _showLevel(LevelKind.brightness, v);
          await keeper.rememberBrightness(v);
        case QuickRow.volume:
          final v = _step(s.volume, direction);
          final unmute = s.volumeMuted && direction > 0;
          final muted = unmute ? false : s.volumeMuted;
          final keeper = ref.read(quickLevelsKeeperProvider)
            ..markVolumeTouched();
          state = s.copyWith(volume: v, volumeMuted: muted);
          if (unmute) {
            await port.setVolumeMuted(muted: false);
          }
          await port.setVolume(v);
          _showLevel(LevelKind.volume, muted ? 0 : v);
          await keeper.rememberVolume(v);
        case QuickRow.performance:
          if (!s.hasProfiles) return;
          final i = s.profiles.indexOf(s.profile!);
          final next =
              s.profiles[(i + direction + s.profiles.length) %
                  s.profiles.length];
          state = s.copyWith(profile: next);
          await port.setPerformanceProfile(next);
          // The TDP interface appears or disappears with the profile.
          await load();
        case QuickRow.tdp:
          final t = s.tdp ?? await _enableTdp(s);
          if (t == null) return;
          final next = t.withCurrent(t.current + direction);
          // The write still goes through when the notifier is gone.
          if (ref.mounted) state = state.copyWith(tdp: next);
          await port.setTdp(next.current);
        case QuickRow.gpuClock:
          final g = s.gpuClock;
          if (g == null) return;
          final next = g.stepped(direction);
          if (next == g) return;
          state = s.copyWith(gpuClock: next);
          await port.setGpuClock(next.target);
          final refreshed = await port.read();
          final refreshedGpu = refreshed.gpuClock;
          if (ref.mounted &&
              state.gpuClock == next &&
              refreshedGpu != null &&
              refreshedGpu.manual == next.manual) {
            state = state.copyWith(gpuClock: refreshedGpu);
          }
        case QuickRow.cpuBoost:
          final current = s.cpuBoost;
          if (current == null) return;
          final next = !current;
          state = s.copyWith(cpuBoost: next);
          await port.setCpuBoost(enabled: next);
        case QuickRow.smt:
          final current = s.smtEnabled;
          if (current == null) return;
          final next = !current;
          state = s.copyWith(smtEnabled: next);
          await port.setSmt(enabled: next);
          // Enabling or disabling SMT changes the online core count.
          await load();
        case QuickRow.cpuCores:
          final c = s.cpuCores;
          if (c == null) return;
          final step = s.smtEnabled == true ? 2 : 1;
          final next = c.withCurrent(c.current + direction * step);
          if (next == c) return;
          state = s.copyWith(cpuCores: next);
          await port.setCpuCores(next.current);
        case QuickRow.wifi || QuickRow.bluetooth || QuickRow.airplane:
          // Radios belong to ConnectivityNotifier.
          return;
        case QuickRow.audioOutput:
          // Output route belongs to AudioRoutesNotifier.
          return;
        case QuickRow.wireGuard:
          // Tunnels belong to WireGuardNotifier.
          return;
        case QuickRow.epp:
          // EPP preference belongs to EppNotifier.
          return;
        case QuickRow.touchpad || QuickRow.gyroscope:
          // Sensors belong to PadSensorsNotifier.
          return;
        case QuickRow.gyroMode:
          // Gyro fallback mode belongs to ControllerProfilesNotifier.
          return;
        case QuickRow.advanced:
          return;
        case QuickRow.overlay ||
            QuickRow.fpsLimit ||
            QuickRow.scalingFilter ||
            QuickRow.sharpness:
          // Display rows belong to PerfMenuNotifier.
          return;
      }
    } on QuickSettingsException catch (e) {
      Log.quickMenu.warning('adjust ${row.name} ($direction) failed', e);
      await load();
      if (ref.mounted) {
        if (row == QuickRow.brightness && state.brightness != null) {
          _showLevel(LevelKind.brightness, state.brightness!);
        } else if (row == QuickRow.volume && state.volume != null) {
          _showLevel(LevelKind.volume, state.volumeMuted ? 0 : state.volume!);
        }
      }
      rethrow;
    }
  }
}
