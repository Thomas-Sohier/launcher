import 'package:launcher_input/src/input_device_info.dart';

/// Phase of the exclusive input hand-off.
enum InputIsolationState { released, acquiring, acquired, releasing, failed }

/// Why an isolation request did not complete.
enum InputIsolationResultCode {
  acquired,
  released,
  unsupported,
  timeout,
  failed,
  busy,
  notStarted,
  staleGeneration,
}

/// Capabilities exposed by the concrete input backend.
///
/// These flags describe the backend, not a promise that a particular device
/// will accept the operation. Device permissions and hotplug races are still
/// reported by [InputIsolationResult].
class InputIsolationCapabilities {
  const InputIsolationCapabilities({
    required this.evdevGrab,
    required this.neutralState,
    required this.hotplugReacquisition,
    required this.continuousHotplugCoverage,
    this.limitation,
  });

  const InputIsolationCapabilities.none({String? limitation})
      : this(
          evdevGrab: false,
          neutralState: false,
          hotplugReacquisition: false,
          continuousHotplugCoverage: false,
          limitation: limitation,
        );

  /// Linux EVIOCGRAB (or an equivalent exclusive backend) is available.
  final bool evdevGrab;

  /// The backend can inspect and wait for keys/axes to return to neutral.
  final bool neutralState;

  /// Devices discovered after acquisition are attempted automatically.
  final bool hotplugReacquisition;

  /// The backend can atomically cover a device plugged in at any instant.
  /// The evdev polling implementation deliberately reports false here.
  final bool continuousHotplugCoverage;

  final String? limitation;

  bool satisfies(InputIsolationRequirements requirements) {
    return (!requirements.requireEvdevGrab || evdevGrab) &&
        (!requirements.requireNeutralState || neutralState) &&
        (!requirements.requireHotplugCoverage || continuousHotplugCoverage);
  }

  @override
  String toString() => 'InputIsolationCapabilities(evdevGrab:$evdevGrab, '
      'neutralState:$neutralState, hotplugReacquisition:$hotplugReacquisition, '
      'continuousHotplugCoverage:$continuousHotplugCoverage)';
}

/// Guarantees required before a caller is allowed to show an interactive UI.
class InputIsolationRequirements {
  const InputIsolationRequirements({
    this.requireEvdevGrab = true,
    this.requireNeutralState = true,
    this.requireHotplugCoverage = false,
  });

  final bool requireEvdevGrab;
  final bool requireNeutralState;
  final bool requireHotplugCoverage;
}

/// Acknowledgement of an acquisition or release operation.
class InputIsolationResult {
  const InputIsolationResult({
    required this.code,
    required this.state,
    required this.generation,
    this.message,
  });

  const InputIsolationResult.unsupported({String? message})
      : this(
          code: InputIsolationResultCode.unsupported,
          state: InputIsolationState.failed,
          generation: 0,
          message: message,
        );

  final InputIsolationResultCode code;
  final InputIsolationState state;
  final int generation;
  final String? message;

  bool get acquired => code == InputIsolationResultCode.acquired;
  bool get released => code == InputIsolationResultCode.released;
  bool get succeeded => acquired || released;

  @override
  String toString() =>
      'InputIsolationResult(${code.name}, state:${state.name}, '
      'generation:$generation, message:$message)';
}

/// Status changes are observable so orchestration can keep a menu
/// non-interactive until the worker has acknowledged acquisition.
class InputIsolationStatus {
  const InputIsolationStatus({
    required this.state,
    required this.generation,
    this.message,
    this.devices = const [],
  });

  final InputIsolationState state;
  final int generation;
  final String? message;
  final List<InputDeviceInfo> devices;

  bool get isAcquired => state == InputIsolationState.acquired;
}

abstract class InputIsolationService {
  InputIsolationCapabilities get isolationCapabilities;
  InputIsolationState get isolationState;
  Stream<InputIsolationStatus> get onIsolation;

  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  });

  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  });
}

/// Optionnel : un backend qui sait si une application tient le premier plan
/// (InputPlumber règle alors son mode d'interception). Les autres backends
/// l'ignorent.
abstract interface class InputForegroundAware {
  Future<void> setApplicationForeground({required bool foreground});
}
