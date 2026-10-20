import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

void main() {
  group('Lifecycle FSM', () {
    test(
      'valid path stopped→starting→running→pausing→paused→resuming→running',
      () {
        var s = LifecycleState.stopped;
        for (final to in [
          LifecycleState.starting,
          LifecycleState.running,
          LifecycleState.pausing,
          LifecycleState.paused,
          LifecycleState.resuming,
          LifecycleState.running,
        ]) {
          s = assertTransition(s, to);
          expect(s, to);
        }
      },
    );

    test('illegal transition throws FsmError', () {
      expect(
        () => assertTransition(LifecycleState.stopped, LifecycleState.running),
        throwsA(isA<FsmError>()),
      );
      expect(
        () => assertTransition(LifecycleState.paused, LifecycleState.pausing),
        throwsA(isA<FsmError>()),
      );
    });

    test('transitioning states are recognised', () {
      expect(LifecycleState.starting.isTransitioning, isTrue);
      expect(LifecycleState.pausing.isTransitioning, isTrue);
      expect(LifecycleState.resuming.isTransitioning, isTrue);
      expect(LifecycleState.stopping.isTransitioning, isTrue);
      expect(LifecycleState.running.isTransitioning, isFalse);
      expect(LifecycleState.paused.isTransitioning, isFalse);
    });

    test('running can be interrupted by natural exit or stopping', () {
      expect(
        () => assertTransition(LifecycleState.running, LifecycleState.stopped),
        returnsNormally,
      );
      expect(
        () => assertTransition(LifecycleState.running, LifecycleState.stopping),
        returnsNormally,
      );
    });
  });
}
