import 'dart:async';

import 'package:launcher_input/src/binding.dart';
import 'package:launcher_input/src/device_input_event.dart';
import 'package:launcher_input/src/input_device_info.dart';
import 'package:launcher_input/src/input_error.dart';
import 'package:launcher_input/src/input_isolation.dart';
import 'package:launcher_input/src/input_service.dart';
import 'package:launcher_input/src/navigation.dart';

/// Explicit event injection for previews, tests and platform adapters.
/// Does not discover hardware or pretend to implement a Windows gamepad driver.
class ManualInputService implements InputService {
  final _guide = StreamController<Binding>.broadcast();
  final _learned = StreamController<Binding>.broadcast();
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();
  final _inputs = StreamController<DeviceInputEvent>.broadcast();
  final _keys = StreamController<NavEvent>.broadcast();
  final _activity = StreamController<void>.broadcast();
  final _errors = InputErrorChannel();
  final _isolation = StreamController<InputIsolationStatus>.broadcast();
  bool _started = false;
  bool _disposed = false;
  bool _learning = false;
  Future<void>? _disposal;
  List<Binding> _bindings = const [];
  List<InputDeviceInfo> _currentDevices = const [];
  InputIsolationState _isolationState = InputIsolationState.released;
  final int _isolationGeneration = 0;

  @override
  List<InputDeviceInfo> get currentDevices => _currentDevices;
  @override
  InputIsolationCapabilities get isolationCapabilities =>
      const InputIsolationCapabilities.none(
          limitation: 'Manual input has no exclusive device backend.');
  @override
  InputIsolationState get isolationState => _isolationState;
  List<Binding> get bindings => _bindings;
  bool get learning => _learning;
  @override
  Stream<Binding> get onGuide => _guide.stream;
  @override
  Stream<Binding> get onLearned => _learned.stream;
  @override
  Stream<List<InputDeviceInfo>> get onDevices => _devices.stream;
  @override
  Stream<DeviceInputEvent> get onInput => _inputs.stream;
  @override
  Stream<NavEvent> get onKey => _keys.stream;
  @override
  Stream<void> get onActivity => _activity.stream;
  @override
  Stream<InputError> get onError => _errors.stream;
  @override
  Stream<InputIsolationStatus> get onIsolation => _isolation.stream;

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (!_started || _disposed) {
      return const InputIsolationResult(
        code: InputIsolationResultCode.notStarted,
        state: InputIsolationState.failed,
        generation: 0,
        message: 'Manual input service is not active.',
      );
    }
    final message = isolationCapabilities.limitation ??
        'Manual input cannot provide exclusive isolation.';
    _isolationState = InputIsolationState.failed;
    _isolation.add(InputIsolationStatus(
      state: _isolationState,
      generation: _isolationGeneration,
      message: message,
    ));
    return InputIsolationResult(
      code: InputIsolationResultCode.unsupported,
      state: _isolationState,
      generation: _isolationGeneration,
      message: message,
    );
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    if (!_started || _disposed) {
      return const InputIsolationResult(
        code: InputIsolationResultCode.notStarted,
        state: InputIsolationState.failed,
        generation: 0,
        message: 'Manual input service is not active.',
      );
    }
    _isolationState = InputIsolationState.released;
    _isolation.add(InputIsolationStatus(
      state: _isolationState,
      generation: _isolationGeneration,
    ));
    return InputIsolationResult(
      code: InputIsolationResultCode.released,
      state: _isolationState,
      generation: _isolationGeneration,
      message: 'No exclusive isolation was active.',
    );
  }

  @override
  Future<void> start(List<Binding> bindings) async {
    if (_disposed || _started) throw StateError('Input service is single-use.');
    _started = true;
    setBindings(bindings);
  }

  void _checkActive() {
    if (!_started || _disposed) {
      throw StateError('Input service is not active.');
    }
  }

  @override
  void setBindings(List<Binding> bindings) {
    _checkActive();
    _bindings = List.unmodifiable(bindings);
  }

  void sendKey(NavKey key, {bool pressed = true}) {
    _checkActive();
    _keys.add(NavEvent(key, pressed: pressed));
    _activity.add(null);
  }

  /// Injecte un événement brut pour les tests et l'écran de diagnostic.
  void sendInput(DeviceInputEvent input) {
    _checkActive();
    _inputs.add(input);
    _activity.add(null);
  }

  void sendError(InputError error) {
    _checkActive();
    _errors.add(error);
  }

  /// Supply a captured gesture; learning consumes it instead of opening Guide.
  void sendBinding(Binding binding) {
    _checkActive();
    if (_learning) {
      _learning = false;
      _learned.add(binding);
    } else if (_bindings.contains(binding)) {
      _guide.add(binding);
    }
    _activity.add(null);
  }

  void setDevices(List<InputDeviceInfo> devices) {
    _checkActive();
    _currentDevices = List.unmodifiable(devices);
    _devices.add(_currentDevices);
  }

  @override
  bool get canLearn => true;

  @override
  void learnNext() {
    _checkActive();
    _learning = true;
  }

  @override
  void cancelLearn() {
    _checkActive();
    _learning = false;
  }

  @override
  void rescan() {
    _checkActive();
    _devices.add(_currentDevices);
  }

  @override
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    _learning = false;
    await Future.wait([
      _guide.close(),
      _learned.close(),
      _devices.close(),
      _inputs.close(),
      _keys.close(),
      _activity.close(),
      _errors.close(),
      _isolation.close(),
    ]);
  }
}
