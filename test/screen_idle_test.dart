import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_idle.dart';

class _FakeInhibitor implements ScreenSaverInhibitor {
  _FakeInhibitor({this.available = true});

  final bool available;
  final calls = <String>[];
  var _next = 0;

  @override
  Future<int?> inhibit() async {
    calls.add('inhibit');
    return available ? ++_next : null;
  }

  @override
  Future<void> release(int cookie) async => calls.add('release $cookie');

  @override
  Future<void> close() async => calls.add('close');
}

void main() {
  test('holds one inhibition while inputs keep coming', () {
    fakeAsync((async) {
      final inhibitor = _FakeInhibitor();
      final idle = LinuxScreenIdle(inhibitor: inhibitor);

      idle.reportActivity();
      async.elapse(const Duration(seconds: 40));
      idle.reportActivity();
      async.elapse(const Duration(seconds: 40));

      expect(inhibitor.calls, ['inhibit']);

      async.elapse(const Duration(seconds: 21));
      expect(inhibitor.calls, ['inhibit', 'release 1']);

      idle.reportActivity();
      async.flushMicrotasks();
      expect(inhibitor.calls.last, 'inhibit');
    });
  });

  test('stops asking when no screen saver service exists', () {
    fakeAsync((async) {
      final inhibitor = _FakeInhibitor(available: false);
      final idle = LinuxScreenIdle(inhibitor: inhibitor);

      idle.reportActivity();
      async.elapse(const Duration(minutes: 2));
      idle.reportActivity();
      async.elapse(const Duration(minutes: 2));

      expect(inhibitor.calls, ['inhibit']);
    });
  });

  test('dispose releases the inhibition and closes the bus', () {
    fakeAsync((async) {
      final inhibitor = _FakeInhibitor();
      final idle = LinuxScreenIdle(inhibitor: inhibitor);

      idle.reportActivity();
      async.flushMicrotasks();
      idle.dispose();
      async.flushMicrotasks();

      expect(inhibitor.calls, ['inhibit', 'release 1', 'close']);
      idle.reportActivity();
      async.elapse(const Duration(minutes: 2));
      expect(inhibitor.calls, hasLength(3));
    });
  });
}
