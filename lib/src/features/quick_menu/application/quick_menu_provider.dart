import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_writer.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/machine_readings.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/frame_rate_providers.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';

/// The menu, or null while it is closed.
final quickMenuStateProvider = modalSliceProvider<QuickMenuState>();

/// The rows of the tab of a menu, with what decides them now. The panel and
/// the keys both go through here.
List<QuickSectionLines> _sections(Ref ref, QuickMenuState menu) =>
    quickTabSections(
      menu,
      ref.read(quickMachineProvider),
      subMenus: ref.read(quickSubMenusProvider),
      pins: ref.read(quickPinsProvider),
      applies: ref.read(quickEnhancementsProvider).applies,
    );

/// Lines the keys move through for [menu].
List<List<QuickItem>> quickMenuLines(Ref ref, QuickMenuState menu) =>
    quickTabLines(_sections(ref, menu));

/// Sections drawn for the open menu, rebuilt only when its lines change.
final quickSectionsProvider = Provider.autoDispose<QuickLayout>((ref) {
  final menu = ref.watch(
    quickMenuStateProvider.select(
      (m) => m?.copyWith(clearHelp: true).at(QuickRow.brightness),
    ),
  );
  ref
    ..watch(quickMachineProvider)
    ..watch(quickSubMenusProvider)
    ..watch(quickPinsProvider)
    ..watch(quickEnhancementsProvider);
  return QuickLayout(menu == null ? const [] : _sections(ref, menu));
});

/// [sections] compared by value.
@immutable
class QuickLayout {
  const QuickLayout(this.sections);

  final List<QuickSectionLines> sections;

  static bool _sameLines(List<List<QuickItem>> a, List<List<QuickItem>> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!listEquals(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) {
    if (other is! QuickLayout || other.sections.length != sections.length) {
      return false;
    }
    for (var i = 0; i < sections.length; i++) {
      if (other.sections[i].section != sections[i].section ||
          !_sameLines(other.sections[i].lines, sections[i].lines)) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    for (final (:section, :lines) in sections) ...[
      section,
      for (final line in lines) ...line,
    ],
  ]);
}

/// Graphics engines found on this machine.
final quickSubMenusProvider = Provider<Set<QuickSubMenu>>((ref) {
  final missing = ref.watch(missingEnhancementsProvider);
  return {
    for (final sub in QuickSubMenu.values)
      if (!missing.containsKey(sub.enhancement.id)) sub,
  };
});

/// Whether left, right or A act on [item].
bool quickItemActs(Ref ref, QuickItem item) => switch (item) {
  final QuickRow row => ref.read(quickMachineProvider).enabled(row),
  QuickSectionToggle(:final subMenu?) =>
    ref.read(quickSubMenusProvider).contains(subMenu),
  _ => true,
};

/// [menu] with its selection on a row on screen: kept when it is still there,
/// else the first row that does something.
QuickMenuState withVisibleSelection(
  Ref ref,
  QuickMenuState menu, {
  bool preferProfile = false,
}) {
  final lines = quickMenuLines(ref, menu);
  return menu.at(
    preferProfile
        ? QuickRow.performance
        : menu.clampedTo(lines, acts: (item) => quickItemActs(ref, item)),
  );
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
    toggles: ref.watch(systemTogglesProvider),
    externalScreen: ref.watch(onExternalScreenProvider),
    frameRateKnown: ref.watch(frameRatePortProvider).isSupported,
  ),
);

/// Whether the levels have been read once: before that, nothing is declared
/// unavailable.
final quickValuesReadProvider = Provider<bool>(
  (ref) => ref.watch(
    machineReadingsProvider.select(
      (done) => done.contains(MachineReading.levels),
    ),
  ),
);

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
      final own = await _underHome();
      if (!ref.mounted) return;
      state = _withOwn(read, own);
    } on Object catch (e) {
      Log.quickMenu.warning('quick settings unreadable', e);
      if (!ref.mounted) return;
      state = QuickSettings.unavailable;
    }
  }

  Future<GamePerfProfile> _underHome() =>
      ref.read(perfProfileApplierProvider).settingsUnderHome();

  /// On the home, power-save holds the mode and the TDP down for now: shows
  /// what the player set ([own]) instead.
  static QuickSettings _withOwn(QuickSettings read, GamePerfProfile own) {
    final profile = own.performanceProfile ?? read.profile;
    if (own.performanceProfile == null && own.tdpWatts == null) return read;
    final watts = own.tdpWatts;
    final tdp = read.tdp;
    return QuickSettings(
      brightness: read.brightness,
      volume: read.volume,
      volumeMuted: read.volumeMuted,
      profiles: read.profiles,
      profile: profile,
      // The other modes expose no TDP.
      tdp: read.profiles.contains(customProfile) && profile != customProfile
          ? null
          : watts == null
          ? tdp
          : tdp?.withCurrent(watts),
      gpuClock: read.gpuClock,
      cpuBoost: read.cpuBoost,
      smtEnabled: read.smtEnabled,
      cpuCores: read.cpuCores,
    );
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
    if (!ref.mounted) return;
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
    final own = ref.mounted ? await _underHome() : GamePerfProfile.empty;
    if (ref.mounted) await load();
    if (tdp == null) {
      throw const QuickSettingsException(
        QuickSetting.tdp,
        QuickSettingsNotifier.tdpMissing,
      );
    }
    // Home power-save lowered it: start from what the player had.
    final watts = own.tdpWatts;
    return watts == null ? tdp : tdp.withCurrent(watts);
  }

  static const tdpMissing = 'The power limit control did not appear';

  /// Switches to the performance profile [id] (a segment hit by a finger).
  /// Throws [QuickSettingsException].
  Future<void> selectProfile(String id) =>
      _guarded(QuickRow.performance, () => _writeProfile(_port, id));

  Future<void> _writeProfile(QuickSettingsPort port, String id) async {
    state = state.copyWith(profile: id);
    await port.setPerformanceProfile(id);
    // The TDP interface appears or disappears with the profile.
    await load();
  }

  /// Sets [row], the brightness or the volume, to [value] (0..1): Settings
  /// shows the level itself, so there is no indicator. Throws
  /// [QuickSettingsException], the level read back.
  Future<void> setLevel(QuickRow row, double value) async {
    assert(row == QuickRow.brightness || row == QuickRow.volume);
    final level = value.clamp(0.0, 1.0);
    if (row == QuickRow.brightness) {
      final restoring = ref.read(screenBlankerProvider).restoring;
      if (restoring != null) await restoring;
      if (!ref.mounted) return;
    }
    final port = _port;
    await _guarded(row, indicator: false, () {
      if (row == QuickRow.brightness) {
        return _writeBrightness(port, level, indicator: false);
      }
      final unmute = state.volumeMuted && level > 0;
      return _writeVolume(
        port,
        level,
        unmute: unmute,
        muted: !unmute && state.volumeMuted,
        indicator: false,
      );
    });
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

  static int _at(double fraction, int min, int max) =>
      (min + (max - min) * fraction.clamp(0.0, 1.0)).round();

  /// Shows [row] at [fraction] (0..1) without writing it, while a finger
  /// slides.
  void preview(QuickRow row, double fraction) {
    final s = state;
    final level = (fraction.clamp(0.0, 1.0) * 100).round() / 100;
    state = switch (row) {
      QuickRow.brightness when s.brightness != null => s.copyWith(
        brightness: level,
      ),
      QuickRow.volume when s.volume != null => s.copyWith(
        volume: level,
        volumeMuted: s.volumeMuted && level == 0,
      ),
      QuickRow.tdp => s.copyWith(
        tdp: s.tdp?.withCurrent(_at(fraction, s.tdp!.min, s.tdp!.max)),
      ),
      QuickRow.gpuClock => s.copyWith(gpuClock: _gpuAt(s, fraction)),
      QuickRow.cpuCores => s.copyWith(cpuCores: _coresAt(s, fraction)),
      _ => s,
    };
  }

  static GpuClockRange? _gpuAt(QuickSettings s, double fraction) {
    final g = s.gpuClock;
    if (g == null) return null;
    final mhz = _at(fraction, g.min, g.effectiveMax);
    return GpuClockRange(
      min: g.min,
      max: g.max,
      // Same grid as the keys.
      current:
          (g.min +
                  ((mhz - g.min) / GpuClockRange.step).round() *
                      GpuClockRange.step)
              .clamp(g.min, g.effectiveMax),
      manual: true,
    );
  }

  static CpuCoresRange? _coresAt(QuickSettings s, double fraction) {
    final c = s.cpuCores;
    if (c == null) return null;
    final count = _at(fraction, c.min, c.max);
    // Both threads of a core go together.
    return c.withCurrent(s.smtEnabled == true ? count - count % 2 : count);
  }

  /// Writes [row] at [fraction] (0..1), where a finger stopped. Throws
  /// [QuickSettingsException].
  Future<void> commit(QuickRow row, double fraction) async {
    preview(row, fraction);
    final s = state;
    final port = _port;
    await _guarded(row, () async {
      switch (row) {
        case QuickRow.brightness:
          if (s.brightness case final v?) await _writeBrightness(port, v);
        case QuickRow.volume:
          if (s.volume case final v?) {
            await _writeVolume(
              port,
              v,
              unmute: !s.volumeMuted,
              muted: s.volumeMuted,
            );
          }
        case QuickRow.tdp:
          final t = s.tdp ?? await _enableTdp(s);
          if (t == null) return;
          await _writeTdp(port, t.withCurrent(_at(fraction, t.min, t.max)));
        case QuickRow.gpuClock:
          await port.setGpuClock(s.gpuClock?.target);
        case QuickRow.cpuCores:
          if (s.cpuCores case final c?) await port.setCpuCores(c.current);
        default:
          return;
      }
    });
  }

  /// The one write of the brightness: shown, kept and remembered.
  Future<void> _writeBrightness(
    QuickSettingsPort port,
    double v, {
    bool indicator = true,
  }) async {
    if (ref.mounted) state = state.copyWith(brightness: v);
    final keeper = ref.read(quickLevelsKeeperProvider)..markBrightnessTouched();
    await port.setBrightness(v);
    if (indicator) _showLevel(LevelKind.brightness, v);
    await keeper.rememberBrightness(v);
  }

  /// The same for the volume, [unmute] lifting the mute first.
  Future<void> _writeVolume(
    QuickSettingsPort port,
    double v, {
    required bool unmute,
    required bool muted,
    bool indicator = true,
  }) async {
    if (ref.mounted) state = state.copyWith(volume: v, volumeMuted: muted);
    final keeper = ref.read(quickLevelsKeeperProvider)..markVolumeTouched();
    if (unmute) await port.setVolumeMuted(muted: false);
    await port.setVolume(v);
    if (indicator) _showLevel(LevelKind.volume, muted ? 0 : v);
    await keeper.rememberVolume(v);
  }

  /// The write still goes through when the notifier is gone.
  Future<void> _writeTdp(QuickSettingsPort port, TdpRange next) async {
    if (ref.mounted) {
      final custom = state.profiles.contains(customProfile);
      state = state.copyWith(tdp: next, profile: custom ? customProfile : null);
    }
    await port.setTdp(next.current);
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
    await _guarded(row, () async {
      switch (row) {
        case QuickRow.brightness:
          await _writeBrightness(port, _step(s.brightness, direction));
        case QuickRow.volume:
          final unmute = s.volumeMuted && direction > 0;
          await _writeVolume(
            port,
            _step(s.volume, direction),
            unmute: unmute,
            muted: !unmute && s.volumeMuted,
          );
        case QuickRow.performance:
          if (!s.hasProfiles) return;
          final i = s.profiles.indexOf(s.profile!);
          final next =
              s.profiles[(i + direction + s.profiles.length) %
                  s.profiles.length];
          await _writeProfile(port, next);
        case QuickRow.tdp:
          final t = s.tdp ?? await _enableTdp(s);
          if (t == null) return;
          await _writeTdp(port, t.withCurrent(t.current + direction));
        case QuickRow.gpuManual:
          final g = s.gpuClock;
          if (g == null) return;
          final next = GpuClockRange(
            min: g.min,
            max: g.max,
            current: g.current.clamp(g.min, g.effectiveMax),
            manual: !g.manual,
          );
          state = s.copyWith(gpuClock: next);
          await port.setGpuClock(next.target);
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
        default:
          // The other rows belong to their own notifiers.
          return;
      }
    });
  }

  /// Runs a write; a refusal reads the state back and goes on up, with the
  /// level indicator when [indicator].
  Future<void> _guarded(
    QuickRow row,
    Future<void> Function() write, {
    bool indicator = true,
  }) async {
    try {
      await write();
    } on QuickSettingsException catch (e) {
      Log.quickMenu.warning('${row.name} refused', e);
      if (ref.mounted) await load();
      if (indicator && ref.mounted) {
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
