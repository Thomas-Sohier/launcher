import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_events.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

void main() {
  test('publishes states, signals and titled errors', () async {
    final events = LifecycleEvents();
    final states = expectLater(
      events.states,
      emitsInOrder([LifecycleState.running, emitsDone]),
    );
    final signals = expectLater(
      events.signals,
      emitsInOrder([ControllerSignal.home, emitsDone]),
    );
    final errors = expectLater(
      events.errors,
      emitsInOrder([
        const LifecycleError(LifecycleErrorKind.closeFailed, title: 'Demo'),
        emitsDone,
      ]),
    );
    events
      ..state(LifecycleState.running)
      ..signal(ControllerSignal.home)
      ..error(LifecycleErrorKind.closeFailed, 'detail', title: 'Demo');
    await events.close();
    await Future.wait([states, signals, errors]);
  });

  test('a late error is only logged; a late state or signal throws', () async {
    final events = LifecycleEvents();
    await events.close();
    events.error(LifecycleErrorKind.inputStuck, 'late', title: '');
    expect(() => events.state(LifecycleState.stopped), throwsStateError);
    expect(() => events.signal(ControllerSignal.home), throwsStateError);
  });
}
