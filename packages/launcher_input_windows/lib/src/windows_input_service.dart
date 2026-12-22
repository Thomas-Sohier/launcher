import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';

final _log = Logger('input');

/// XInput button masks from `XINPUT_GAMEPAD`.
const int _dpadUp = 0x0001;
const int _dpadDown = 0x0002;
const int _dpadLeft = 0x0004;
const int _dpadRight = 0x0008;
const int _start = 0x0010;
const int _back = 0x0020;
const int _leftThumb = 0x0040;
const int _rightThumb = 0x0080;
const int _leftShoulder = 0x0100;
const int _rightShoulder = 0x0200;
const int _guide = 0x0400;
const int _a = 0x1000;
const int _b = 0x2000;
const int _x = 0x4000;
const int _y = 0x8000;

const int _stickDeadzone = 16000;
const Duration _pollInterval = Duration(milliseconds: 50);
const Duration _activityThrottle = Duration(seconds: 2);

const Map<int, int> _buttonCodes = {
  _dpadUp: GamepadCode.btnDpadUp,
  _dpadDown: GamepadCode.btnDpadDown,
  _dpadLeft: GamepadCode.btnDpadLeft,
  _dpadRight: GamepadCode.btnDpadRight,
  _start: GamepadCode.btnStart,
  _back: GamepadCode.btnSelect,
  _leftThumb: GamepadCode.btnThumbl,
  _rightThumb: GamepadCode.btnThumbr,
  _leftShoulder: GamepadCode.btnTl,
  _rightShoulder: GamepadCode.btnTr,
  _guide: GamepadCode.btnMode,
  _a: GamepadCode.btnSouth,
  _b: GamepadCode.btnEast,
  _x: GamepadCode.btnWest,
  _y: GamepadCode.btnNorth,
};

const Map<int, NavKey> _codeToNav = {
  GamepadCode.btnSouth: NavKey.a,
  GamepadCode.btnEast: NavKey.b,
  GamepadCode.btnWest: NavKey.x,
  GamepadCode.btnNorth: NavKey.y,
  GamepadCode.btnTl: NavKey.l,
  GamepadCode.btnTr: NavKey.r,
  GamepadCode.btnStart: NavKey.plus,
  GamepadCode.btnSelect: NavKey.minus,
  GamepadCode.btnDpadUp: NavKey.up,
  GamepadCode.btnDpadDown: NavKey.down,
  GamepadCode.btnDpadLeft: NavKey.left,
  GamepadCode.btnDpadRight: NavKey.right,
};

/// Translates a normalized XInput axis transition into navigation events.
///
/// XInput reports positive stick Y upwards. Keeping this small pure function
/// public makes the platform-specific convention testable without loading a
/// native XInput DLL on the test host.
List<NavEvent> windowsAxisNavigationEvents({
  required int previous,
  required int next,
  required NavKey negative,
  required NavKey positive,
}) {
  final events = <NavEvent>[];
  if (previous < 0 && next >= 0) events.add(NavEvent(negative, pressed: false));
  if (previous > 0 && next <= 0) events.add(NavEvent(positive, pressed: false));
  if (next < 0 && previous >= 0) events.add(NavEvent(negative, pressed: true));
  if (next > 0 && previous <= 0) events.add(NavEvent(positive, pressed: true));
  return events;
}

typedef _XInputGetStateNative = Int32 Function(Uint32, Pointer<Uint8>);
typedef _XInputGetState = int Function(int, Pointer<Uint8>);

/// Windows XInput implementation of [InputService].
///
/// XInput is loaded only when [start] is called on Windows. The service polls
/// the four XInput slots and translates their state to the portable evdev
/// button codes used by `launcher_input`.
class WindowsInputService implements InputService {
  WindowsInputService();

  final _guideEvents = StreamController<Binding>.broadcast();
  final _learnedEvents = StreamController<Binding>.broadcast();
  final _deviceEvents = StreamController<List<InputDeviceInfo>>.broadcast();
  final _inputEvents = StreamController<DeviceInputEvent>.broadcast();
  final _keyEvents = StreamController<NavEvent>.broadcast();
  final _activityEvents = StreamController<void>.broadcast();
  final _errorEvents = StreamController<String>.broadcast();
  final _isolationEvents = StreamController<InputIsolationStatus>.broadcast();

  final List<_XInputState?> _states = List<_XInputState?>.filled(4, null);
  final List<int> _axisX = List<int>.filled(4, 0);
  final List<int> _axisY = List<int>.filled(4, 0);

  List<InputDeviceInfo> _currentDevices = const [];
  List<Binding> _bindings = const [];
  Set<int> _bindingCodes = const {};
  final BindingDetector _detector = BindingDetector(const []);
  BindingLearner? _learner;
  _XInputApi? _api;
  Timer? _timer;
  DateTime? _lastActivity;
  String? _lastError;
  Future<void>? _disposal;
  InputIsolationState _isolationState = InputIsolationState.released;
  bool _started = false;
  bool _disposed = false;

  @override
  List<InputDeviceInfo> get currentDevices => _currentDevices;

  @override
  Stream<Binding> get onGuide => _guideEvents.stream;

  @override
  Stream<Binding> get onLearned => _learnedEvents.stream;

  @override
  Stream<List<InputDeviceInfo>> get onDevices => _deviceEvents.stream;

  @override
  Stream<DeviceInputEvent> get onInput => _inputEvents.stream;

  @override
  Stream<NavEvent> get onKey => _keyEvents.stream;

  @override
  Stream<void> get onActivity => _activityEvents.stream;

  @override
  Stream<String> get onError => _errorEvents.stream;

  @override
  InputIsolationCapabilities get isolationCapabilities =>
      const InputIsolationCapabilities.none(
          limitation: 'XInput has no exclusive hand-off backend.');

  @override
  InputIsolationState get isolationState => _isolationState;

  @override
  Stream<InputIsolationStatus> get onIsolation => _isolationEvents.stream;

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
        message: 'Windows input service is not active.',
      );
    }
    const message = 'XInput cannot isolate a remote client input path.';
    _isolationState = InputIsolationState.failed;
    _isolationEvents.add(const InputIsolationStatus(
      state: InputIsolationState.failed,
      generation: 0,
      message: message,
    ));
    return const InputIsolationResult(
      code: InputIsolationResultCode.unsupported,
      state: InputIsolationState.failed,
      generation: 0,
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
        message: 'Windows input service is not active.',
      );
    }
    _isolationState = InputIsolationState.released;
    return const InputIsolationResult(
      code: InputIsolationResultCode.released,
      state: InputIsolationState.released,
      generation: 0,
      message: 'No exclusive isolation was active.',
    );
  }

  @override
  Future<void> start(List<Binding> bindings) async {
    if (_disposed || _started) {
      throw StateError('Input service is single-use.');
    }
    if (!Platform.isWindows) {
      throw UnsupportedError('WindowsInputService requires Windows.');
    }

    _started = true;
    try {
      _api = _XInputApi.open();
      setBindings(bindings);
      _poll();
      _timer = Timer.periodic(_pollInterval, (_) => _poll());
    } catch (_) {
      await dispose();
      rethrow;
    }
  }

  @override
  void setBindings(List<Binding> bindings) {
    _checkActive();
    _bindings = List.unmodifiable(bindings);
    _detector.updateBindings(_bindings);
    _bindingCodes = _bindings.expand((binding) => binding.codes).toSet();
  }

  @override
  bool get canLearn => true;

  @override
  void learnNext() {
    _checkActive();
    _learner = BindingLearner();
  }

  @override
  void cancelLearn() {
    _checkActive();
    _learner = null;
  }

  @override
  void rescan() {
    _checkActive();
    _poll();
  }

  @override
  Future<void> dispose() => _disposal ??= _dispose();

  void _checkActive() {
    if (!_started || _disposed) {
      throw StateError('Input service is not active.');
    }
  }

  void _poll() {
    if (_disposed) return;
    final api = _api;
    if (api == null) return;

    try {
      var devicesChanged = false;
      for (var slot = 0; slot < _states.length; slot++) {
        final next = api.readState(slot);
        final previous = _states[slot];
        if (next == null && previous == null) continue;

        if (next == null) {
          _releaseState(slot, previous!);
          _states[slot] = null;
          _axisX[slot] = 0;
          _axisY[slot] = 0;
          devicesChanged = true;
          continue;
        }

        if (previous == null) {
          devicesChanged = true;
        }
        if (previous == null || previous != next) {
          _notifyActivity();
          _handleState(slot, previous, next);
        }
        _states[slot] = next;
      }

      if (devicesChanged) _publishDevices();
      final longPress = _detector.feedTick();
      if (longPress != null && _learner == null) {
        _guideEvents.add(longPress);
      }
    } catch (error, stackTrace) {
      _reportError('XInput poll failed: $error', stackTrace);
    }
  }

  void _handleState(int slot, _XInputState? previous, _XInputState next) {
    final oldButtons = previous?.buttons ?? 0;
    for (final entry in _buttonCodes.entries) {
      final wasPressed = oldButtons & entry.key != 0;
      final isPressed = next.buttons & entry.key != 0;
      if (wasPressed != isPressed) {
        _handleInputEvent(
          slot,
          InputEvent(evKey, entry.value, isPressed ? 1 : 0),
        );
      }
    }

    final nextX = _normalizeStick(next.leftX);
    final nextY = _normalizeStick(next.leftY);
    _emitRawAxis(slot, 0, next.leftX);
    _emitRawAxis(slot, 1, next.leftY);
    _emitRawAxis(slot, 3, next.rightX);
    _emitRawAxis(slot, 4, next.rightY);
    _emitRawAxis(slot, 2, next.leftTrigger * 257);
    _emitRawAxis(slot, 5, next.rightTrigger * 257);
    _emitAxis(slot, _axisX[slot], nextX, NavKey.left, NavKey.right);
    // XInput's positive Y points up.  The portable navigation contract uses
    // the negative direction for Up, so swap the semantic labels here while
    // keeping the raw axis event untouched for diagnostics.
    _emitAxis(slot, _axisY[slot], nextY, NavKey.down, NavKey.up);
    _axisX[slot] = nextX;
    _axisY[slot] = nextY;
  }

  void _releaseState(int slot, _XInputState state) {
    for (final entry in _buttonCodes.entries) {
      if (state.buttons & entry.key != 0) {
        _handleInputEvent(slot, InputEvent(evKey, entry.value, 0));
      }
    }
    _emitAxis(slot, _axisX[slot], 0, NavKey.left, NavKey.right);
    _emitAxis(slot, _axisY[slot], 0, NavKey.down, NavKey.up);
  }

  void _handleInputEvent(int slot, InputEvent event) {
    _inputEvents.add(DeviceInputEvent(
      eventPath: 'xinput://$slot',
      event: event,
    ));

    final learner = _learner;
    if (learner != null) {
      final learned = learner.feed(event);
      if (learned != null) {
        _learner = null;
        _learnedEvents.add(learned);
      }
      return;
    }

    final fired = _detector.feed(event);
    if (fired != null) _guideEvents.add(fired);
    if (!_bindingCodes.contains(event.code)) {
      final nav = _codeToNav[event.code];
      if (nav != null && !event.isRepeat) {
        _keyEvents.add(NavEvent(nav, pressed: event.isPress));
      }
    }
  }

  void _emitRawAxis(int slot, int code, int value) {
    _inputEvents.add(DeviceInputEvent(
      eventPath: 'xinput://$slot',
      event: InputEvent(evAbs, code, value),
    ));
  }

  void _emitAxis(
      int slot, int previous, int next, NavKey negative, NavKey positive) {
    for (final event in windowsAxisNavigationEvents(
        previous: previous,
        next: next,
        negative: negative,
        positive: positive)) {
      _keyEvents.add(event);
    }
  }

  int _normalizeStick(int value) {
    if (value < -_stickDeadzone) return -1;
    if (value > _stickDeadzone) return 1;
    return 0;
  }

  void _publishDevices() {
    final devices = <InputDeviceInfo>[];
    for (var slot = 0; slot < _states.length; slot++) {
      if (_states[slot] != null) {
        // XInput exposes a stable slot and live state here, but no friendly
        // name, VID/PID, connection transport, firmware or battery details.
        // PnP/HID enumeration cannot be joined to an XInput slot reliably
        // (virtual drivers may also occupy the device list), so keep this
        // deterministic fallback until a verified identity mapping exists.
        devices.add(InputDeviceInfo(
          eventPath: 'xinput://$slot',
          name: 'XInput Controller ${slot + 1}',
          isGamepad: true,
        ));
      }
    }
    _currentDevices = List.unmodifiable(devices);
    _deviceEvents.add(_currentDevices);
  }

  void _notifyActivity() {
    final now = DateTime.now();
    if (_lastActivity == null ||
        now.difference(_lastActivity!) >= _activityThrottle) {
      _lastActivity = now;
      _activityEvents.add(null);
    }
  }

  void _reportError(String message, StackTrace stackTrace) {
    if (_lastError == message) return;
    _lastError = message;
    _log.warning(message, null, stackTrace);
    if (!_errorEvents.isClosed) _errorEvents.add(message);
  }

  Future<void> _dispose() async {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _api?.dispose();
    _api = null;
    await Future.wait([
      _guideEvents.close(),
      _learnedEvents.close(),
      _deviceEvents.close(),
      _inputEvents.close(),
      _keyEvents.close(),
      _activityEvents.close(),
      _errorEvents.close(),
      _isolationEvents.close(),
    ]);
  }
}

@immutable
class _XInputState {
  const _XInputState({
    required this.buttons,
    required this.leftX,
    required this.leftY,
    required this.rightX,
    required this.rightY,
    required this.leftTrigger,
    required this.rightTrigger,
  });

  final int buttons;
  final int leftX;
  final int leftY;
  final int rightX;
  final int rightY;
  final int leftTrigger;
  final int rightTrigger;

  @override
  bool operator ==(Object other) =>
      other is _XInputState &&
      buttons == other.buttons &&
      leftX == other.leftX &&
      leftY == other.leftY &&
      rightX == other.rightX &&
      rightY == other.rightY &&
      leftTrigger == other.leftTrigger &&
      rightTrigger == other.rightTrigger;

  @override
  int get hashCode => Object.hash(
        buttons,
        leftX,
        leftY,
        rightX,
        rightY,
        leftTrigger,
        rightTrigger,
      );
}

class _XInputApi {
  _XInputApi(this._getState, this._buffer);

  final _XInputGetState _getState;
  final Pointer<Uint8> _buffer;

  static _XInputApi open() {
    DynamicLibrary? library;
    Object? lastError;
    for (final name in const [
      'xinput1_4.dll',
      'xinput1_3.dll',
      'xinput9_1_0.dll',
    ]) {
      try {
        library = DynamicLibrary.open(name);
        break;
      } catch (error) {
        lastError = error;
      }
    }
    if (library == null) {
      throw UnsupportedError('No XInput runtime found: $lastError');
    }

    final getState =
        library.lookupFunction<_XInputGetStateNative, _XInputGetState>(
      'XInputGetState',
    );
    return _XInputApi(getState, calloc<Uint8>(16));
  }

  _XInputState? readState(int slot) {
    // ERROR_SUCCESS = 0; ERROR_DEVICE_NOT_CONNECTED = 1167.
    if (_getState(slot, _buffer) != 0) return null;
    final bytes = _buffer;
    return _XInputState(
      buttons: (bytes.cast<Uint16>() + 2).value,
      leftTrigger: (bytes + 6).value,
      rightTrigger: (bytes + 7).value,
      leftX: (bytes.cast<Int16>() + 4).value,
      leftY: (bytes.cast<Int16>() + 5).value,
      rightX: (bytes.cast<Int16>() + 6).value,
      rightY: (bytes.cast<Int16>() + 7).value,
    );
  }

  void dispose() => calloc.free(_buffer);
}
