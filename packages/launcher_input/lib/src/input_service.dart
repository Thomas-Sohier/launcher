import 'package:launcher_input/src/binding.dart';
import 'package:launcher_input/src/device_input_event.dart';
import 'package:launcher_input/src/input_device_info.dart';
import 'package:launcher_input/src/input_error.dart';
import 'package:launcher_input/src/input_isolation.dart';
import 'package:launcher_input/src/navigation.dart';

/// Input boundary consumed by the application. No Flutter, Riverpod or FFI.
/// Services are single-use: start once and dispose when their owner is released.
abstract interface class InputService extends InputIsolationService {
  List<InputDeviceInfo> get currentDevices;
  Stream<Binding> get onGuide;
  Stream<Binding> get onLearned;
  Stream<List<InputDeviceInfo>> get onDevices;
  Stream<DeviceInputEvent> get onInput;
  Stream<NavEvent> get onKey;
  Stream<void> get onActivity;

  /// Errors reported before the first listener are delivered to it.
  Stream<InputError> get onError;

  Future<void> start(List<Binding> bindings);
  void setBindings(List<Binding> bindings);

  /// False when the backend cannot learn a binding (InputPlumber hands
  /// over named actions, not raw buttons): the UI then explains instead of
  /// waiting for a press that will never be learned.
  bool get canLearn;
  void learnNext();
  void cancelLearn();
  void rescan();
  Future<void> dispose();
}
