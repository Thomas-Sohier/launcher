import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/display_perf/application/linux_display_perf.dart';
import 'package:switch_launcher/src/features/system_toggles/application/linux_system_toggles.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/gamescope/shared_x11_session.dart';

class _FakeX11 implements X11Session {
  int closes = 0;
  final Map<String, List<int>> props = {};

  @override
  int get rootWindow => 1;

  @override
  Stream<X11Event> get events => const Stream.empty();

  @override
  Future<List<int>?> readCardinals(int window, String property) async =>
      props[property];

  @override
  Future<void> writeCardinals(
    int window,
    String property,
    List<int> values,
  ) async {
    props[property] = List<int>.of(values);
  }

  @override
  Future<void> close() async => closes++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('SharedX11Session opens once, retries failures, closes once', () async {
    final x11 = _FakeX11();
    var opens = 0;
    final shared = SharedX11Session(() async {
      opens++;
      if (opens == 1) throw const X11Exception('boom');
      return x11;
    });

    await expectLater(shared.open(), throwsA(isA<X11Exception>()));
    expect(opens, 1);

    final results = await Future.wait([shared.open(), shared.open()]);
    expect(results, [x11, x11]);
    expect(opens, 2);

    await shared.close();
    await shared.close();
    expect(x11.closes, 1);
  });

  test('ports sharing a session with ownsSession: false share one open '
      'and do not close it on dispose', () async {
    final x11 = _FakeX11();
    var opens = 0;
    final shared = SharedX11Session(() async {
      opens++;
      return x11;
    });
    final display = LinuxDisplayPerf(session: shared, ownsSession: false);
    final toggles = LinuxSystemToggles(session: shared, ownsSession: false);

    await display.setAllowTearing(allow: true);
    await toggles.write(SystemToggle.nightMode, on: true);
    expect(opens, 1);

    await display.dispose();
    expect(x11.closes, 0);
    await toggles.dispose();
    expect(x11.closes, 0);

    await shared.close();
    expect(x11.closes, 1);
  });
}
