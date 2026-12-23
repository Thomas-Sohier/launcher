import 'dart:async';

import 'package:launcher_input/src/binding.dart';
import 'package:launcher_input/src/device_input_event.dart';
import 'package:launcher_input/src/input_device_info.dart';
import 'package:launcher_input/src/input_isolation.dart';
import 'package:launcher_input/src/input_service.dart';
import 'package:launcher_input/src/navigation.dart';

/// Combines a [primary] backend (e.g. InputPlumber for built-in controls) with
/// a [secondary] backend (e.g. evdev for external Bluetooth/USB gamepads).
///
/// Event streams and discovered devices are merged from both backends. Isolation
/// and learning authority remain with [primary]; [secondary] isolation is
/// synchronized best-effort when it has active devices.
class HybridInputService implements InputService, InputForegroundAware {
  HybridInputService({
    required this.primary,
    required this.secondary,
  }) {
    _subscriptions
      ..add(primary.onGuide.listen(_guide.add))
      ..add(secondary.onGuide.listen(_guide.add))
      ..add(primary.onLearned.listen(_learned.add))
      ..add(primary.onInput.listen(_inputs.add))
      ..add(secondary.onInput.listen(_inputs.add))
      ..add(primary.onKey.listen(_nav.add))
      ..add(secondary.onKey.listen(_nav.add))
      ..add(primary.onActivity.listen((_) => _activity.add(null)))
      ..add(secondary.onActivity.listen((_) => _activity.add(null)))
      ..add(primary.onError.listen(_errors.add))
      ..add(secondary.onError.listen(_errors.add))
      ..add(primary.onDevices.listen((_) => _emitDevices()))
      ..add(secondary.onDevices.listen((_) => _emitDevices()));
  }

  final InputService primary;
  final InputService secondary;

  final List<StreamSubscription<Object?>> _subscriptions = [];
  final _guide = StreamController<Binding>.broadcast();
  final _learned = StreamController<Binding>.broadcast();
  final _devices = StreamController<List<InputDeviceInfo>>.broadcast();
  final _inputs = StreamController<DeviceInputEvent>.broadcast();
  final _nav = StreamController<NavEvent>.broadcast();
  final _activity = StreamController<void>.broadcast();
  final _errors = StreamController<String>.broadcast();

  bool _secondaryStarted = false;
  bool _disposed = false;
  Future<void>? _disposal;

  @override
  List<InputDeviceInfo> get currentDevices =>
      List<InputDeviceInfo>.unmodifiable([
        ...primary.currentDevices,
        ...secondary.currentDevices,
      ]);

  @override
  Stream<Binding> get onGuide => _guide.stream;

  @override
  Stream<Binding> get onLearned => _learned.stream;

  @override
  Stream<List<InputDeviceInfo>> get onDevices => _devices.stream;

  @override
  Stream<DeviceInputEvent> get onInput => _inputs.stream;

  @override
  Stream<NavEvent> get onKey => _nav.stream;

  @override
  Stream<void> get onActivity => _activity.stream;

  @override
  Stream<String> get onError => _errors.stream;

  @override
  InputIsolationCapabilities get isolationCapabilities =>
      primary.isolationCapabilities;

  @override
  InputIsolationState get isolationState => primary.isolationState;

  @override
  Stream<InputIsolationStatus> get onIsolation => primary.onIsolation;

  @override
  bool get canLearn => primary.canLearn;

  void _emitDevices() {
    if (_disposed || _devices.isClosed) return;
    _devices.add(currentDevices);
  }

  @override
  Future<void> start(List<Binding> bindings) async {
    await primary.start(bindings);
    try {
      await secondary.start(bindings);
      _secondaryStarted = true;
    } on Object catch (error) {
      if (!_errors.isClosed) {
        _errors.add('Secondary input backend failed to start: $error');
      }
    }
    _emitDevices();
  }

  @override
  void setBindings(List<Binding> bindings) {
    primary.setBindings(bindings);
    if (_secondaryStarted) secondary.setBindings(bindings);
  }

  @override
  Future<void> setApplicationForeground({required bool foreground}) async {
    final futures = <Future<void>>[];
    if (primary case final InputForegroundAware p) {
      futures.add(p.setApplicationForeground(foreground: foreground));
    }
    if (_secondaryStarted) {
      if (secondary case final InputForegroundAware s) {
        futures.add(s.setApplicationForeground(foreground: foreground));
      }
    }
    await Future.wait<void>(futures);
  }

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final primaryResult = await primary.acquireIsolation(
      requirements: requirements,
      timeout: timeout,
    );
    if (primaryResult.acquired &&
        _secondaryStarted &&
        secondary.currentDevices.any((device) => device.isGamepad)) {
      try {
        final secondaryResult = await secondary.acquireIsolation(
          requirements: requirements,
          timeout: timeout,
        );
        if (!secondaryResult.acquired &&
            secondaryResult.code != InputIsolationResultCode.unsupported &&
            !_errors.isClosed) {
          _errors.add(
            'Secondary input isolation skipped: ${secondaryResult.message ?? secondaryResult.code.name}',
          );
        }
      } on Object catch (error) {
        if (!_errors.isClosed) {
          _errors.add('Secondary input isolation failed: $error');
        }
      }
    }
    return primaryResult;
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    if (_secondaryStarted &&
        secondary.isolationState == InputIsolationState.acquired) {
      try {
        final secondaryResult =
            await secondary.releaseIsolation(timeout: timeout);
        if (!secondaryResult.released && !_errors.isClosed) {
          _errors.add(
            'Secondary input release failed: ${secondaryResult.message ?? secondaryResult.code.name}',
          );
        }
      } on Object catch (error) {
        if (!_errors.isClosed) {
          _errors.add('Secondary input release failed: $error');
        }
      }
    }
    return primary.releaseIsolation(timeout: timeout, generation: generation);
  }

  @override
  void learnNext() => primary.learnNext();

  @override
  void cancelLearn() => primary.cancelLearn();

  @override
  void rescan() {
    primary.rescan();
    if (_secondaryStarted) secondary.rescan();
  }

  @override
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
    await Future.wait<void>([
      primary.dispose(),
      secondary.dispose(),
    ]);
    await Future.wait<void>([
      _guide.close(),
      _learned.close(),
      _devices.close(),
      _inputs.close(),
      _nav.close(),
      _activity.close(),
      _errors.close(),
    ]);
  }
}
