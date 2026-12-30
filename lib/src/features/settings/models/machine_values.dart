// The settings the machine keeps, not the configuration: levels, audio output,
// night mode, microphone, sensors, screen refresh, virtual controller. Shared with the quick menu, which reads the same
// providers.

import 'package:flutter/foundation.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/audio/models/audio_route_label.dart';
import 'package:switch_launcher/src/features/controllers/models/detected_controllers.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/power/models/sleep_timer_state.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/editing/row_editor.dart';

@immutable
class MachineValues {
  const MachineValues({
    this.loaded = false,
    this.brightness,
    this.externalScreen = false,
    this.volume,
    this.audioRoutes = const [],
    this.toggles = const SystemToggles(),
    this.sensors = PadSensors.unavailable,
    this.refreshRate,
    this.screenRates = const [],
    this.controllers = DetectedControllers.none,
    this.targetGamepad = GamepadTarget.xb360,
    this.sleepTimerMinutes = 0,
    this.sleepTimerRemainingMinutes,
  });

  /// Whether the machine has answered once: before, nothing is unavailable.
  final bool loaded;

  /// 0..1; null when the machine has no such control.
  final double? brightness;

  /// The session shows on an external screen, which [brightness] is not for.
  final bool externalScreen;
  final double? volume;
  final List<AudioRoute> audioRoutes;
  final SystemToggles toggles;

  /// Null for a sensor the controller does not have.
  final PadSensors sensors;

  /// Hz chosen for the home; 0 when it follows the content. [screenRates]:
  /// what the screen offers, empty when it cannot be changed.
  final int? refreshRate;
  final List<int> screenRates;

  final DetectedControllers controllers;

  /// The virtual controller of the default profile.
  final GamepadTarget targetGamepad;

  /// Active sleep timer preset in minutes (`0` when off).
  final int sleepTimerMinutes;

  /// Remaining whole minutes (rounded up) while the sleep timer is active.
  final int? sleepTimerRemainingMinutes;

  @override
  bool operator ==(Object other) =>
      other is MachineValues &&
      other.loaded == loaded &&
      other.brightness == brightness &&
      other.externalScreen == externalScreen &&
      other.volume == volume &&
      listEquals(other.audioRoutes, audioRoutes) &&
      other.toggles == toggles &&
      other.sensors == sensors &&
      other.refreshRate == refreshRate &&
      listEquals(other.screenRates, screenRates) &&
      other.controllers == controllers &&
      other.targetGamepad == targetGamepad &&
      other.sleepTimerMinutes == sleepTimerMinutes &&
      other.sleepTimerRemainingMinutes == sleepTimerRemainingMinutes;

  @override
  int get hashCode => Object.hash(
    loaded,
    brightness,
    externalScreen,
    volume,
    Object.hashAll(audioRoutes),
    toggles,
    sensors,
    refreshRate,
    Object.hashAll(screenRates),
    controllers,
    targetGamepad,
    sleepTimerMinutes,
    sleepTimerRemainingMinutes,
  );
}

/// Which value of the machine a row sets.
enum MachineSetting {
  brightness,
  volume,
  audioOutput,
  refreshRate,
  tunnel,
  virtualController,
  sleepTimer,
}

/// Preset countdown selector for the sleep timer.
class SleepTimerEditor<S> extends RowEditor<S> {
  const SleepTimerEditor(this.machine);

  final MachineValues Function(S source) machine;

  @override
  int position(S source) {
    final index = sleepTimerMinutesChoices.indexOf(
      machine(source).sleepTimerMinutes,
    );
    return index < 0 ? 0 : index;
  }

  @override
  int min(S source) => 0;

  @override
  int max(S source) => sleepTimerMinutesChoices.length - 1;

  @override
  S write(S source, int position) => source;

  @override
  String label(S source, int position, AppStrings strings) {
    final minutes = sleepTimerMinutesChoices.elementAtOrNull(position) ?? 0;
    if (minutes <= 0) return strings.text('Turned off');
    final values = machine(source);
    final remaining = values.sleepTimerRemainingMinutes;
    if (remaining != null &&
        remaining > 0 &&
        values.sleepTimerMinutes == minutes) {
      return strings.sleepTimerRemaining(remaining);
    }
    return '$minutes min';
  }

  @override
  List<String> labels(S source, AppStrings strings) => [
    for (final minutes in sleepTimerMinutesChoices)
      if (minutes <= 0) strings.text('Turned off') else '$minutes min',
  ];
}

/// Position among the audio outputs. Read only: the machine is written by
/// `SettingsActions`, never by [write].
class AudioRouteEditor<S> extends RowEditor<S> {
  const AudioRouteEditor(this.routes);

  final List<AudioRoute> Function(S source) routes;

  @override
  int position(S source) => routes(source).indexWhere((r) => r.isDefault);
  @override
  int min(S source) => position(source) < 0 ? -1 : 0;
  @override
  int max(S source) => routes(source).length - 1;
  @override
  S write(S source, int position) => source;
  @override
  String label(S source, int position, AppStrings strings) => position < 0
      ? ''
      : labels(source, strings).elementAtOrNull(position) ?? '';
  @override
  List<String> labels(S source, AppStrings strings) =>
      audioRouteLabels(routes(source), strings);
}

/// Position among the rates of the screen, from the slowest.
class RefreshRateEditor<S> extends RowEditor<S> {
  const RefreshRateEditor(this.machine);

  final MachineValues Function(S source) machine;

  @override
  int position(S source) =>
      machine(source).screenRates.indexOf(machine(source).refreshRate ?? -1);
  @override
  int min(S source) => position(source) < 0 ? -1 : 0;
  @override
  int max(S source) => machine(source).screenRates.length - 1;
  @override
  S write(S source, int position) => source;
  @override
  String label(S source, int position, AppStrings strings) {
    final values = machine(source);
    if (position < 0) {
      final refreshRate = values.refreshRate;
      if (refreshRate == 0) return strings.text('Dynamic');
      if (refreshRate != null && refreshRate > 0) return '$refreshRate Hz';
      return '';
    }
    final rate = values.screenRates.elementAtOrNull(position);
    return rate == null ? '' : '$rate Hz';
  }

  @override
  List<String> labels(S source, AppStrings strings) => [
    for (final rate in machine(source).screenRates) '$rate Hz',
  ];
}

/// Off at 0, then one position per tunnel: only one is up at a time.
class TunnelEditor<S> extends RowEditor<S> {
  const TunnelEditor(this.tunnels);

  final List<WireGuardTunnel> Function(S source) tunnels;

  @override
  int position(S source) =>
      tunnels(source).indexWhere((tunnel) => tunnel.isUp) + 1;
  @override
  int min(S source) => 0;
  @override
  int max(S source) => tunnels(source).length;
  @override
  S write(S source, int position) => source;
  @override
  String label(S source, int position, AppStrings strings) => position == 0
      ? strings.text('Turned off')
      : tunnels(source).elementAtOrNull(position - 1)?.name ?? '';
  @override
  List<String> labels(S source, AppStrings strings) => [
    for (var i = 0; i <= max(source); i++) label(source, i, strings),
  ];
}
