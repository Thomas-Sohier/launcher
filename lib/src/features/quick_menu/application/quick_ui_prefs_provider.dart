// Session-synced UI preferences shared between Quick Menu and Settings for
// controls that do not yet have a dedicated Linux backend port.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';

/// Audio output choices used when no multi-route backend list is available.
const List<String> quickAudioOutputOptions = [
  'speakers',
  'usb_headset',
  'hdmi',
];

/// Refresh rate choices for the Performance tab fallback stepper.
const List<int> quickRefreshRateOptions = [60, 120, 144];

/// FPS limit choices for the Performance tab fallback stepper.
const List<int> quickFpsLimitOptions = [0, 30, 40, 60, 90, 120, 144];

/// Session-synced UI preferences for controls without a live backend port yet.
@immutable
class QuickUiPrefs {
  const QuickUiPrefs({
    this.nightLight = false,
    this.micMuted = false,
    this.hdr = false,
    this.colorVibrance = 100,
    this.audioOutput = 'speakers',
    this.refreshHz = 120,
    this.halfRateShading = false,
    this.manualGpuClock = false,
    this.gpuClockMhz = 1100,
    this.touchpad = true,
    this.gyroscope = false,
    this.scalingFilter = ScalingFilter.linear,
    this.fsrSharpness = 2,
    this.overlayLevel = 0,
    this.powerMode = 'balanced',
    this.tdpWatts = 15,
    this.fpsLimit = 60,
    this.cpuBoost = true,
    this.smt = true,
  });

  final bool nightLight;
  final bool micMuted;
  final bool hdr;
  final int colorVibrance;
  final String audioOutput;
  final int refreshHz;
  final bool halfRateShading;
  final bool manualGpuClock;
  final int gpuClockMhz;
  final bool touchpad;
  final bool gyroscope;
  final ScalingFilter scalingFilter;
  final int fsrSharpness;
  final int overlayLevel;
  final String powerMode;
  final int tdpWatts;
  final int fpsLimit;
  final bool cpuBoost;
  final bool smt;

  QuickUiPrefs copyWith({
    bool? nightLight,
    bool? micMuted,
    bool? hdr,
    int? colorVibrance,
    String? audioOutput,
    int? refreshHz,
    bool? halfRateShading,
    bool? manualGpuClock,
    int? gpuClockMhz,
    bool? touchpad,
    bool? gyroscope,
    ScalingFilter? scalingFilter,
    int? fsrSharpness,
    int? overlayLevel,
    String? powerMode,
    int? tdpWatts,
    int? fpsLimit,
    bool? cpuBoost,
    bool? smt,
  }) => QuickUiPrefs(
    nightLight: nightLight ?? this.nightLight,
    micMuted: micMuted ?? this.micMuted,
    hdr: hdr ?? this.hdr,
    colorVibrance: colorVibrance ?? this.colorVibrance,
    audioOutput: audioOutput ?? this.audioOutput,
    refreshHz: refreshHz ?? this.refreshHz,
    halfRateShading: halfRateShading ?? this.halfRateShading,
    manualGpuClock: manualGpuClock ?? this.manualGpuClock,
    gpuClockMhz: gpuClockMhz ?? this.gpuClockMhz,
    touchpad: touchpad ?? this.touchpad,
    gyroscope: gyroscope ?? this.gyroscope,
    scalingFilter: scalingFilter ?? this.scalingFilter,
    fsrSharpness: fsrSharpness ?? this.fsrSharpness,
    overlayLevel: overlayLevel ?? this.overlayLevel,
    powerMode: powerMode ?? this.powerMode,
    tdpWatts: tdpWatts ?? this.tdpWatts,
    fpsLimit: fpsLimit ?? this.fpsLimit,
    cpuBoost: cpuBoost ?? this.cpuBoost,
    smt: smt ?? this.smt,
  );

  @override
  bool operator ==(Object other) =>
      other is QuickUiPrefs &&
      other.nightLight == nightLight &&
      other.micMuted == micMuted &&
      other.hdr == hdr &&
      other.colorVibrance == colorVibrance &&
      other.audioOutput == audioOutput &&
      other.refreshHz == refreshHz &&
      other.halfRateShading == halfRateShading &&
      other.manualGpuClock == manualGpuClock &&
      other.gpuClockMhz == gpuClockMhz &&
      other.touchpad == touchpad &&
      other.gyroscope == gyroscope &&
      other.scalingFilter == scalingFilter &&
      other.fsrSharpness == fsrSharpness &&
      other.overlayLevel == overlayLevel &&
      other.powerMode == powerMode &&
      other.tdpWatts == tdpWatts &&
      other.fpsLimit == fpsLimit &&
      other.cpuBoost == cpuBoost &&
      other.smt == smt;

  @override
  int get hashCode => Object.hashAll([
    nightLight,
    micMuted,
    hdr,
    colorVibrance,
    audioOutput,
    refreshHz,
    halfRateShading,
    manualGpuClock,
    gpuClockMhz,
    touchpad,
    gyroscope,
    scalingFilter,
    fsrSharpness,
    overlayLevel,
    powerMode,
    tdpWatts,
    fpsLimit,
    cpuBoost,
    smt,
  ]);
}

/// Shared session state for Quick Menu & Settings controls without a backend.
final quickUiPrefsProvider =
    NotifierProvider<QuickUiPrefsNotifier, QuickUiPrefs>(
      QuickUiPrefsNotifier.new,
    );

class QuickUiPrefsNotifier extends Notifier<QuickUiPrefs> {
  @override
  QuickUiPrefs build() => const QuickUiPrefs();

  void setNightLight({required bool enabled}) =>
      state = state.copyWith(nightLight: enabled);

  void toggleNightLight() => setNightLight(enabled: !state.nightLight);

  void setMicMuted({required bool muted}) =>
      state = state.copyWith(micMuted: muted);

  void toggleMicMuted() => setMicMuted(muted: !state.micMuted);

  void setHdr({required bool enabled}) => state = state.copyWith(hdr: enabled);

  void toggleHdr() => setHdr(enabled: !state.hdr);

  void setColorVibrance(int value) =>
      state = state.copyWith(colorVibrance: value.clamp(0, 200));

  void setAudioOutput(String value) =>
      state = state.copyWith(audioOutput: value);

  void cycleAudioOutput(int delta) {
    final normalized = state.audioOutput == 'headphones'
        ? 'usb_headset'
        : state.audioOutput;
    final current = quickAudioOutputOptions.indexOf(normalized);
    final base = current < 0 ? 0 : current;
    final next =
        (base + delta + quickAudioOutputOptions.length) %
        quickAudioOutputOptions.length;
    state = state.copyWith(audioOutput: quickAudioOutputOptions[next]);
  }

  void setRefreshHz(int value) => state = state.copyWith(refreshHz: value);

  void cycleRefreshHz(int delta) {
    final current = quickRefreshRateOptions.indexOf(state.refreshHz);
    final base = current < 0 ? 1 : current;
    final next =
        (base + delta + quickRefreshRateOptions.length) %
        quickRefreshRateOptions.length;
    state = state.copyWith(refreshHz: quickRefreshRateOptions[next]);
  }

  void setHalfRateShading({required bool enabled}) =>
      state = state.copyWith(halfRateShading: enabled);

  void toggleHalfRateShading() =>
      setHalfRateShading(enabled: !state.halfRateShading);

  void setManualGpuClock({required bool enabled}) =>
      state = state.copyWith(manualGpuClock: enabled);

  void toggleManualGpuClock() =>
      setManualGpuClock(enabled: !state.manualGpuClock);

  void setGpuClockMhz(int value, {int min = 600, int max = 1600}) =>
      state = state.copyWith(gpuClockMhz: value.clamp(min, max));

  void setTouchpad({required bool enabled}) =>
      state = state.copyWith(touchpad: enabled);

  void toggleTouchpad() => setTouchpad(enabled: !state.touchpad);

  void setGyroscope({required bool enabled}) =>
      state = state.copyWith(gyroscope: enabled);

  void toggleGyroscope() => setGyroscope(enabled: !state.gyroscope);

  void setScalingFilter(ScalingFilter value) =>
      state = state.copyWith(scalingFilter: value);

  void setFsrSharpness(int value) =>
      state = state.copyWith(fsrSharpness: value.clamp(0, 5));

  void setOverlayLevel(int value) =>
      state = state.copyWith(overlayLevel: value.clamp(0, 3));

  void setPowerMode(String value) => state = state.copyWith(powerMode: value);

  void setTdpWatts(int value) =>
      state = state.copyWith(tdpWatts: value.clamp(5, 30));

  void setFpsLimit(int value) => state = state.copyWith(fpsLimit: value);

  void cycleFpsLimit(int delta) {
    final current = quickFpsLimitOptions.indexOf(state.fpsLimit);
    final base = current < 0 ? 3 : current;
    final next =
        (base + delta + quickFpsLimitOptions.length) %
        quickFpsLimitOptions.length;
    state = state.copyWith(fpsLimit: quickFpsLimitOptions[next]);
  }

  void setCpuBoost({required bool enabled}) =>
      state = state.copyWith(cpuBoost: enabled);

  void toggleCpuBoost() => setCpuBoost(enabled: !state.cpuBoost);

  void setSmt({required bool enabled}) => state = state.copyWith(smt: enabled);

  void toggleSmt() => setSmt(enabled: !state.smt);
}
