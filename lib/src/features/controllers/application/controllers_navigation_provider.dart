import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

@immutable
class ControllersNavigationState {
  const ControllersNavigationState({
    this.selectedIndex = 0,
    this.testingDevicePath,
    this.learningGuide = false,
  });

  final int selectedIndex;
  final String? testingDevicePath;
  final bool learningGuide;

  ControllersNavigationState copyWith({
    int? selectedIndex,
    String? testingDevicePath,
    bool clearTesting = false,
    bool? learningGuide,
  }) => ControllersNavigationState(
    selectedIndex: selectedIndex ?? this.selectedIndex,
    testingDevicePath: clearTesting
        ? null
        : testingDevicePath ?? this.testingDevicePath,
    learningGuide: learningGuide ?? this.learningGuide,
  );

  @override
  bool operator ==(Object other) =>
      other is ControllersNavigationState &&
      other.selectedIndex == selectedIndex &&
      other.testingDevicePath == testingDevicePath &&
      other.learningGuide == learningGuide;

  @override
  int get hashCode =>
      Object.hash(selectedIndex, testingDevicePath, learningGuide);
}

final controllersNavigationProvider =
    NotifierProvider<ControllersNavigationNotifier, ControllersNavigationState>(
      ControllersNavigationNotifier.new,
    );

/// Navigation locale à la page : le curseur reste indépendant du focus Home.
class ControllersNavigationNotifier
    extends Notifier<ControllersNavigationState> {
  @override
  ControllersNavigationState build() {
    ref.listen(controllersDevicesProvider, (_, next) => _clamp(next));
    return const ControllersNavigationState();
  }

  List<InputDeviceInfo> get _devices => ref.read(controllersDevicesProvider);

  void _clamp(List<InputDeviceInfo> devices) {
    if (devices.isEmpty || state.selectedIndex >= devices.length) {
      state = state.copyWith(selectedIndex: 0, clearTesting: true);
    }
  }

  bool up() {
    if (state.selectedIndex == 0) return false;
    state = state.copyWith(selectedIndex: state.selectedIndex - 1);
    return true;
  }

  bool down() {
    if (state.selectedIndex >= _devices.length - 1) return false;
    state = state.copyWith(selectedIndex: state.selectedIndex + 1);
    return true;
  }

  void select(int index) {
    if (index >= 0 && index < _devices.length) {
      state = state.copyWith(selectedIndex: index);
    }
  }

  void startTest([int? index]) {
    final devices = _devices;
    final target = index ?? state.selectedIndex;
    if (devices.isNotEmpty && target >= 0 && target < devices.length) {
      state = state.copyWith(
        selectedIndex: target,
        testingDevicePath: devices[target].eventPath,
      );
    }
  }

  void stopTest() =>
      state = state.copyWith(clearTesting: true, learningGuide: false);

  void startGuideLearning() => state = state.copyWith(learningGuide: true);

  void stopGuideLearning() => state = state.copyWith(learningGuide: false);
}

final controllersDevicesProvider = Provider<List<InputDeviceInfo>>(
  (ref) => ref.watch(connectedGamepadsProvider),
);
