import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

@immutable
class ControllersNavigationState {
  const ControllersNavigationState({this.selectedIndex = 0});

  final int selectedIndex;

  ControllersNavigationState copyWith({int? selectedIndex}) =>
      ControllersNavigationState(
          selectedIndex: selectedIndex ?? this.selectedIndex);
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
      state = state.copyWith(selectedIndex: 0);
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
}

final controllersDevicesProvider = Provider<List<InputDeviceInfo>>(
  (ref) => ref.watch(connectedGamepadsProvider),
);
