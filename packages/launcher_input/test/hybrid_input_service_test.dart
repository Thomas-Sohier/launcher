import 'package:launcher_input/launcher_input.dart';
import 'package:test/test.dart';

class _TrackingInput extends ManualInputService
    implements InputForegroundAware {
  _TrackingInput({this.learnable = false});

  final bool learnable;
  bool started = false;
  bool disposed = false;
  bool? foreground;
  int rescanCount = 0;
  int learnCount = 0;
  int cancelLearnCount = 0;
  int acquireCount = 0;
  int releaseCount = 0;
  int _generation = 0;
  InputIsolationState _isoState = InputIsolationState.released;
  List<Binding> lastBindings = const [];
  InputIsolationResultCode nextAcquireCode = InputIsolationResultCode.acquired;
  InputIsolationResultCode nextReleaseCode = InputIsolationResultCode.released;
  Exception? startError;

  @override
  InputIsolationState get isolationState => _isoState;

  @override
  bool get canLearn => learnable;

  @override
  Future<void> start(List<Binding> bindings) async {
    if (startError case final err?) throw err;
    started = true;
    lastBindings = bindings;
    await super.start(bindings);
  }

  @override
  void setBindings(List<Binding> bindings) {
    lastBindings = bindings;
    super.setBindings(bindings);
  }

  @override
  void learnNext() {
    learnCount++;
    super.learnNext();
  }

  @override
  void cancelLearn() {
    cancelLearnCount++;
    super.cancelLearn();
  }

  @override
  void rescan() {
    rescanCount++;
    super.rescan();
  }

  @override
  Future<void> setApplicationForeground({required bool foreground}) async {
    this.foreground = foreground;
  }

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    acquireCount++;
    if (nextAcquireCode == InputIsolationResultCode.acquired) {
      _isoState = InputIsolationState.acquired;
      return InputIsolationResult(
        code: InputIsolationResultCode.acquired,
        state: _isoState,
        generation: ++_generation,
      );
    }
    _isoState = InputIsolationState.failed;
    return InputIsolationResult(
      code: nextAcquireCode,
      state: _isoState,
      generation: _generation,
      message: 'forced failure',
    );
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    releaseCount++;
    if (nextReleaseCode == InputIsolationResultCode.released) {
      _isoState = InputIsolationState.released;
      return InputIsolationResult(
        code: InputIsolationResultCode.released,
        state: _isoState,
        generation: _generation,
      );
    }
    _isoState = InputIsolationState.failed;
    return InputIsolationResult(
      code: nextReleaseCode,
      state: _isoState,
      generation: _generation,
      message: 'forced release failure',
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}

void main() {
  test('merges streams and devices from primary and secondary', () async {
    final primary = _TrackingInput();
    final secondary = _TrackingInput(learnable: true);
    final hybrid = HybridInputService(primary: primary, secondary: secondary);

    final keys = <NavEvent>[];
    final devicesList = <List<InputDeviceInfo>>[];
    final guideEvents = <Binding>[];
    final errors = <String>[];

    final subs = [
      hybrid.onKey.listen(keys.add),
      hybrid.onDevices.listen(devicesList.add),
      hybrid.onGuide.listen(guideEvents.add),
      hybrid.onError.listen((e) => errors.add(e.message)),
    ];

    await hybrid.start([Binding.defaultGuide]);
    expect(primary.started, isTrue);
    expect(secondary.started, isTrue);
    expect(hybrid.canLearn, isFalse);

    const pDev = InputDeviceInfo(
      eventPath: 'ip:builtin',
      name: 'Legion Go',
      isGamepad: true,
    );
    const sDev = InputDeviceInfo(
      eventPath: '/dev/input/event15',
      name: 'DualSense',
      isGamepad: true,
    );
    primary.setDevices(const [pDev]);
    secondary.setDevices(const [sDev]);
    primary.sendKey(NavKey.a);
    secondary.sendKey(NavKey.b);
    secondary.sendBinding(Binding.defaultGuide);
    await Future<void>.delayed(Duration.zero);

    expect(hybrid.currentDevices, [pDev, sDev]);
    expect(devicesList.last, [pDev, sDev]);
    expect(keys.map((e) => e.key), [NavKey.a, NavKey.b]);
    expect(guideEvents, hasLength(1));

    await hybrid.setApplicationForeground(foreground: true);
    expect(primary.foreground, isTrue);
    expect(secondary.foreground, isTrue);

    hybrid.rescan();
    expect(primary.rescanCount, 1);
    expect(secondary.rescanCount, 1);

    hybrid.learnNext();
    hybrid.cancelLearn();
    expect(primary.learnCount, 1);
    expect(secondary.learnCount, 0);
    expect(primary.cancelLearnCount, 1);
    expect(secondary.cancelLearnCount, 0);

    for (final sub in subs) {
      await sub.cancel();
    }
    await hybrid.dispose();
    expect(primary.disposed, isTrue);
    expect(secondary.disposed, isTrue);
    expect(errors, isEmpty);
  });

  test('synchronizes isolation with best-effort secondary', () async {
    final primary = _TrackingInput();
    final secondary = _TrackingInput();
    final hybrid = HybridInputService(primary: primary, secondary: secondary);
    final errors = <String>[];
    final sub = hybrid.onError.listen((e) => errors.add(e.message));

    await hybrid.start([]);

    // No secondary devices: secondary acquire is skipped.
    final acq1 = await hybrid.acquireIsolation();
    expect(acq1.acquired, isTrue);
    expect(primary.acquireCount, 1);
    expect(secondary.acquireCount, 0);
    await hybrid.releaseIsolation(generation: acq1.generation);
    expect(secondary.releaseCount, 0);

    // With a secondary device, both acquire and release run.
    secondary.setDevices(const [
      InputDeviceInfo(
        eventPath: '/dev/input/event20',
        name: 'Xbox Wireless Controller',
        isGamepad: true,
      ),
    ]);
    final acq2 = await hybrid.acquireIsolation();
    expect(acq2.acquired, isTrue);
    expect(primary.acquireCount, 2);
    expect(secondary.acquireCount, 1);
    await hybrid.releaseIsolation(generation: acq2.generation);
    expect(primary.releaseCount, 2);
    expect(secondary.releaseCount, 1);

    // Secondary acquire failure does not fail authoritative primary result.
    secondary.nextAcquireCode = InputIsolationResultCode.timeout;
    final acq3 = await hybrid.acquireIsolation();
    await Future<void>.delayed(Duration.zero);
    expect(acq3.acquired, isTrue);
    expect(errors, hasLength(1));

    // Unsupported secondary isolation does not emit a user-facing error when
    // primary already holds authoritative isolation.
    secondary.nextAcquireCode = InputIsolationResultCode.unsupported;
    final acq4 = await hybrid.acquireIsolation();
    await Future<void>.delayed(Duration.zero);
    expect(acq4.acquired, isTrue);
    expect(errors, hasLength(1));

    await sub.cancel();
    await hybrid.dispose();
  });

  test('primary still starts when secondary fails to start', () async {
    final primary = _TrackingInput();
    final secondary = _TrackingInput()..startError = Exception('no evdev');
    final hybrid = HybridInputService(primary: primary, secondary: secondary);
    final errors = <String>[];
    final sub = hybrid.onError.listen((e) => errors.add(e.message));

    await hybrid.start([]);
    await Future<void>.delayed(Duration.zero);
    expect(primary.started, isTrue);
    expect(errors, hasLength(1));

    await sub.cancel();
    await hybrid.dispose();
  });

  test('acquireIsolation caps best-effort secondary timeout', () async {
    final primary = _TrackingInput();
    final secondary = _TimeoutRecordingInput();
    final hybrid = HybridInputService(primary: primary, secondary: secondary);
    await hybrid.start([]);
    secondary.setDevices(const [
      InputDeviceInfo(
        eventPath: '/dev/input/event20',
        name: 'External Pad',
        isGamepad: true,
      ),
    ]);

    final res = await hybrid.acquireIsolation();
    expect(res.acquired, isTrue);
    expect(
      secondary.lastTimeout,
      lessThanOrEqualTo(const Duration(milliseconds: 350)),
    );
    await hybrid.dispose();
  });
}

class _TimeoutRecordingInput extends _TrackingInput {
  Duration? lastTimeout;

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) {
    lastTimeout = timeout;
    return super.acquireIsolation(requirements: requirements, timeout: timeout);
  }
}
