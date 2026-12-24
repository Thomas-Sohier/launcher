import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_input_linux/src/isolation_state.dart';
import 'package:test/test.dart';

/// Périphérique factice : comme le noyau, refuse un second EVIOCGRAB.
class _Device {
  _Device({this.grabbed = false, this.refuses = false});

  bool grabbed;
  final bool refuses;

  void grab() {
    if (grabbed || refuses) throw StateError('EBUSY');
    grabbed = true;
  }

  void ungrab() => grabbed = false;
}

void _grab(List<_Device> devices) => grabMissing(
      devices,
      isGrabbed: (device) => device.grabbed,
      grab: (device) => device.grab(),
      ungrab: (device) => device.ungrab(),
    );

ReleaseStep _release(IsolationState state,
        {bool stale = false, bool anyGrabbed = true}) =>
    state.release(staleGeneration: stale, anyGrabbed: anyGrabbed);

Matcher _answers(InputIsolationResultCode code) =>
    isA<ReleaseAnswered>().having((step) => step.code, 'code', code);

void main() {
  const free = IsolationFree();
  const acquiring = IsolationAcquiring(1);
  const acquired = IsolationAcquired(1);
  const releasing = IsolationReleasing(1);
  const held = IsolationStillGrabbed(1);

  test('published value is derived from the state', () {
    expect(free.published, InputIsolationState.released);
    expect(const IsolationFree(afterFailure: true).published,
        InputIsolationState.failed);
    expect(acquiring.published, InputIsolationState.acquiring);
    expect(acquired.published, InputIsolationState.acquired);
    expect(releasing.published, InputIsolationState.releasing);
    expect(held.published, InputIsolationState.failed);
  });

  test('only the two waits are transitions', () {
    expect(
      [free, acquiring, acquired, releasing, held]
          .map((state) => state.inTransition),
      [false, true, false, true, false],
    );
  });

  group('acquisition', () {
    test('starts from free and ends acquired or failed', () {
      final started = free.acquire(2)!;
      expect(started.request, 2);
      expect(started.previous, isNull);
      expect(started.succeed().request, 2);
      expect(started.fail().published, InputIsolationState.failed);
      expect(started.fail(), isA<IsolationFree>());
    });

    test('is busy while owned or in transition', () {
      expect(acquiring.acquire(2), isNull);
      expect(acquired.acquire(2), isNull);
      expect(releasing.acquire(2), isNull);
    });

    test('while still grabbed keeps the previous grabs on failure', () {
      final started = held.acquire(2)!;
      expect(started.fail(), same(held));
      expect(started.succeed().request, 2);
    });
  });

  group('cancellation', () {
    test('marks the acquisition in progress', () {
      final next = held.acquire(2)!.cancel(2) as IsolationAcquiring;
      expect(next.cancelled, isTrue);
      expect(next.previous, same(held));
    });

    test('arriving late frees an acquisition nobody owns', () {
      final next = acquiring.succeed().cancel(1);
      expect(next, isA<IsolationFree>());
      expect(next.published, InputIsolationState.released);
    });

    test('arriving late also frees grabs that a failure kept', () {
      expect(held.cancel(1), isA<IsolationFree>());
    });

    test('of another request changes nothing', () {
      for (final IsolationState state in [
        free,
        acquiring,
        acquired,
        releasing,
        held,
      ]) {
        expect(state.cancel(9), same(state));
      }
    });

    test('does not interrupt a release', () {
      expect(releasing.cancel(1), same(releasing));
    });
  });

  group('release', () {
    test('of an acquisition waits for neutral, keeping its owner', () {
      for (final IsolationState state in [acquired, held]) {
        final step = _release(state) as ReleaseStarted;
        expect(step.state.request, 1);
        expect(step.state.succeed().published, InputIsolationState.released);
        expect(step.state.fail().request, 1);
      }
    });

    test('of an acquisition without any device is still performed', () {
      expect(_release(acquired, anyGrabbed: false), isA<ReleaseStarted>());
    });

    test('with nothing held answers at once', () {
      for (final IsolationState state in [free, acquiring, releasing, held]) {
        expect(_release(state, stale: true, anyGrabbed: false),
            _answers(InputIsolationResultCode.released));
      }
      expect(_release(free), _answers(InputIsolationResultCode.released));
    });

    test('of another generation is refused', () {
      for (final IsolationState state in [
        acquiring,
        acquired,
        releasing,
        held,
      ]) {
        expect(_release(state, stale: true),
            _answers(InputIsolationResultCode.staleGeneration));
      }
    });

    test('during a hand-off with grabs is busy', () {
      expect(_release(releasing), _answers(InputIsolationResultCode.busy));
      expect(
          _release(held.acquire(2)!), _answers(InputIsolationResultCode.busy));
    });
  });

  group('grabMissing', () {
    test('skips what is already grabbed', () {
      final devices = [_Device(grabbed: true), _Device()];
      _grab(devices);
      expect(devices.map((d) => d.grabbed), [true, true]);
    });

    test('on failure releases only what it grabbed', () {
      final devices = [
        _Device(grabbed: true),
        _Device(),
        _Device(refuses: true),
      ];
      expect(() => _grab(devices), throwsStateError);
      expect(devices.map((d) => d.grabbed), [true, false, false]);
    });
  });
}
